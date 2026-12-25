from pathlib import Path
import argparse
import numpy as np
import json


ROOT = Path(__file__).resolve().parents[2]

MODEL_PATH = ROOT / "model" / "mlp_int8_bitexact.npz"
IMAGES_PATH = ROOT / "model" / "test_images_u8.npy"
LABELS_PATH = ROOT / "model" / "test_labels.npy"

OUTPUT_DIR = ROOT / "hardware" / "test_vectors" / "mnist_first_layer"


def pack_int8(values):
    """Pack four signed INT8 values, lane 0 in the lowest byte."""
    values = np.asarray(values, dtype=np.int8)

    if values.size != 4:
        raise ValueError("Exactly four INT8 values are required.")

    packed = 0

    for lane, value in enumerate(values):
        packed |= (int(value) & 0xFF) << (8 * lane)

    return f"{packed:08X}"


def pack_int32(values):
    """Pack four INT32 values, lane 0 in the lowest word."""
    packed = 0

    for lane, value in enumerate(values):
        packed |= (int(value) & 0xFFFFFFFF) << (32 * lane)

    return f"{packed:032X}"


def load_model():
    if not MODEL_PATH.exists():
        raise FileNotFoundError(MODEL_PATH)

    model = np.load(MODEL_PATH)

    required = [
        "W1_q",
        "bias1_q",
        "input_scale",
    ]

    for key in required:
        if key not in model:
            raise KeyError(f"Missing model parameter: {key}")

    weights = model["W1_q"].astype(np.int8)
    biases = model["bias1_q"].astype(np.int32)
    input_scale = float(model["input_scale"])

    if weights.shape != (64, 784):
        raise ValueError(f"Unexpected W1 shape: {weights.shape}")

    if biases.shape != (64,):
        raise ValueError(f"Unexpected bias shape: {biases.shape}")

    if input_scale <= 0:
        raise ValueError("Invalid input scale.")

    return weights, biases, input_scale


def load_image(index):
    images = np.load(IMAGES_PATH)
    labels = np.load(LABELS_PATH)

    if not 0 <= index < len(images):
        raise IndexError(f"Image index must be between 0 and {len(images)-1}")

    image = images[index].reshape(-1)

    if image.size != 784:
        raise ValueError(f"Unexpected image size: {image.size}")

    return image, int(labels[index])


def quantize_input(image, scale):
    # Images are stored as uint8 pixel values [0, 255].
    image_float = image.astype(np.float64) / 255.0

    quantized = np.rint(image_float / scale)
    quantized = np.clip(quantized, -128, 127)

    return quantized.astype(np.int8)


def calculate_reference(activations, weights, biases):
    # Independent INT32 matrix-vector reference.
    results = np.zeros(64, dtype=np.int64)

    for output_channel in range(64):
        accumulator = int(biases[output_channel])

        for k in range(784):
            accumulator += (
                int(activations[k]) *
                int(weights[output_channel, k])
            )

        if not -(2**31) <= accumulator < 2**31:
            raise OverflowError(
                f"INT32 overflow at output channel {output_channel}"
            )

        results[output_channel] = accumulator

    return results.astype(np.int32)


def export_tiles(image_index, activations, weights, biases):
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    activation_lines = []
    weight_lines = []
    reference_lines = []
    metadata = []

    # Sixteen groups, four output channels per group.
    for group in range(16):

        output_start = group * 4
        output_end = output_start + 4

        group_weights = weights[output_start:output_end, :]

        # 196 K tiles per output group.
        for tile in range(196):

            k_start = tile * 4
            k_end = k_start + 4

            activation_tile = activations[k_start:k_end]

            # Shape: four output channels x four K values.
            weight_tile = group_weights[:, k_start:k_end]

            # Each column represents one output channel.
            # Lane ordering matches the packed activation convention.
            activation_lines.append(pack_int8(activation_tile))

            packed_weights = np.concatenate([
                weight_tile[:, 0],
                weight_tile[:, 1],
                weight_tile[:, 2],
                weight_tile[:, 3],
            ])

            # Store four 32-bit words, each containing four weights.
            for row in range(4):
                weight_lines.append(
                    pack_int8(weight_tile[:, row])
                )

            metadata.append({
                "group": group,
                "tile": tile,
                "output_start": output_start,
                "k_start": k_start,
            })

        # Store the four biases for this output group.
        reference_lines.append(
            pack_int32(biases[output_start:output_end])
        )

    # Generate complete independent output reference.
    reference = calculate_reference(
        activations,
        weights,
        biases
    )

    np.savetxt(
        OUTPUT_DIR / f"activations_image_{image_index}.hex",
        activation_lines,
        fmt="%s"
    )

    np.savetxt(
        OUTPUT_DIR / f"weights_image_{image_index}.hex",
        weight_lines,
        fmt="%s"
    )

    np.savetxt(
        OUTPUT_DIR / f"biases_image_{image_index}.hex",
        reference_lines,
        fmt="%s"
    )

    np.savetxt(
        OUTPUT_DIR / f"reference_image_{image_index}.hex",
        reference,
        fmt="%08X"
    )

    with (OUTPUT_DIR / f"metadata_image_{image_index}.json").open("w") as f:
        json.dump(metadata, f, indent=2)

    print("========================================")
    print("MNIST FIRST-LAYER TILE EXPORT")
    print("========================================")
    print(f"Image index:             {image_index}")
    print(f"Input activations:       {len(activations)}")
    print(f"Output neurons:          64")
    print(f"K tiles per group:       196")
    print(f"Output groups:           16")
    print(f"Total tile operations:   {16 * 196}")
    print("----------------------------------------")
    print(f"Expected label:          {label}")
    print(f"Reference output range:  {reference.min()} to {reference.max()}")
    print("----------------------------------------")
    print("PASS: Tile export completed")
    print(f"Output directory: {OUTPUT_DIR}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--image", type=int, default=0)
    args = parser.parse_args()

    weights, biases, input_scale = load_model()

    image, label = load_image(args.image)

    activations = quantize_input(image, input_scale)

    print(f"Input scale: {input_scale}")
    print(f"Quantized activation range: {activations.min()} to {activations.max()}")

    export_tiles(
        args.image,
        activations,
        weights,
        biases
    )

    print(f"Expected label: {label}")


if __name__ == "__main__":
    main()