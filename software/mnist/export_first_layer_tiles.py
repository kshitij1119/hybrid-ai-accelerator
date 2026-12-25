
from pathlib import Path
import argparse
import json

import numpy as np


ROOT = Path(__file__).resolve().parents[2]

MODEL_PATH = ROOT / "model" / "mlp_int8_bitexact.npz"
IMAGES_PATH = ROOT / "model" / "test_images_u8.npy"
LABELS_PATH = ROOT / "model" / "test_labels.npy"

DEFAULT_OUTPUT_DIR = (
    ROOT / "hardware" / "test_vectors" / "mnist_first_layer"
)

INPUT_FEATURES = 784
OUTPUT_NEURONS = 64
TILE_SIZE = 4

K_TILES_PER_GROUP = INPUT_FEATURES // TILE_SIZE
OUTPUT_GROUPS = OUTPUT_NEURONS // TILE_SIZE


def pack_int8(values):
    """
    Pack four signed INT8 values into one 32-bit word.

    Lane 0 occupies bits [7:0].
    Lane 1 occupies bits [15:8].
    Lane 2 occupies bits [23:16].
    Lane 3 occupies bits [31:24].
    """

    if len(values) != 4:
        raise ValueError("pack_int8 requires exactly four values")

    result = 0

    for lane, value in enumerate(values):
        byte_value = int(value) & 0xFF
        result |= byte_value << (lane * 8)

    return result


def pack_int32(values):
    """
    Pack four signed INT32 values into one 128-bit word.

    Lane 0 occupies bits [31:0].
    Lane 1 occupies bits [63:32].
    Lane 2 occupies bits [95:64].
    Lane 3 occupies bits [127:96].
    """

    if len(values) != 4:
        raise ValueError("pack_int32 requires exactly four values")

    result = 0

    for lane, value in enumerate(values):
        word_value = int(value) & 0xFFFFFFFF
        result |= word_value << (lane * 32)

    return result


def load_model():
    """Load the trained INT8 model parameters."""

    if not MODEL_PATH.exists():
        raise FileNotFoundError(
            f"Model file not found: {MODEL_PATH}"
        )

    data = np.load(MODEL_PATH)

    weights = data["W1_q"].astype(np.int8)
    biases = data["bias1_q"].astype(np.int32)
    input_scale = float(data["input_scale"])

    if weights.shape != (OUTPUT_NEURONS, INPUT_FEATURES):
        raise ValueError(
            f"Unexpected W1 shape: {weights.shape}"
        )

    if biases.shape != (OUTPUT_NEURONS,):
        raise ValueError(
            f"Unexpected bias1 shape: {biases.shape}"
        )

    if input_scale <= 0:
        raise ValueError("Input scale must be positive")

    return weights, biases, input_scale


def load_image(image_index):
    """Load one MNIST test image and its label."""

    if not IMAGES_PATH.exists():
        raise FileNotFoundError(
            f"Test images not found: {IMAGES_PATH}"
        )

    if not LABELS_PATH.exists():
        raise FileNotFoundError(
            f"Test labels not found: {LABELS_PATH}"
        )

    images = np.load(IMAGES_PATH)
    labels = np.load(LABELS_PATH)

    if image_index < 0 or image_index >= len(images):
        raise IndexError(
            f"Image index {image_index} is outside "
            f"the available range 0 to {len(images) - 1}"
        )

    image = images[image_index]

    if image.size != INPUT_FEATURES:
        raise ValueError(
            f"Expected 784 image pixels, got {image.size}"
        )

    image = image.reshape(INPUT_FEATURES).astype(np.uint8)
    label = int(labels[image_index])

    return image, label


def quantize_input(image, input_scale):
    """
    Convert uint8 MNIST pixels into signed INT8 activations.

    Reference operation:
        normalized = pixel / 255.0
        quantized = round(normalized / input_scale)

    np.rint uses round-to-nearest, ties-to-even.
    """

    normalized = image.astype(np.float64) / 255.0

    quantized = np.rint(normalized / input_scale)

    quantized = np.clip(
        quantized,
        -128,
        127
    ).astype(np.int8)

    return quantized


def calculate_reference(activations, weights, biases):
    """
    Calculate the complete first-layer INT32 output.

    Each neuron:
        output = bias + sum(activation[k] * weight[k])

    Bias is included exactly once per neuron.
    """

    reference = np.zeros(
        OUTPUT_NEURONS,
        dtype=np.int32
    )

    for neuron in range(OUTPUT_NEURONS):

        accumulator = int(biases[neuron])

        for k in range(INPUT_FEATURES):

            activation = int(activations[k])
            weight = int(weights[neuron, k])

            accumulator += activation * weight

        if accumulator < -2147483648:
            raise OverflowError(
                f"INT32 underflow at neuron {neuron}"
            )

        if accumulator > 2147483647:
            raise OverflowError(
                f"INT32 overflow at neuron {neuron}"
            )

        reference[neuron] = accumulator

    return reference


def write_hex_file(path, values, width):
    """Write integer values as fixed-width hexadecimal."""

    with open(path, "w", encoding="utf-8") as file:

        for value in values:
            file.write(
                f"{int(value) & ((1 << (width * 4)) - 1):0{width}x}\n"
            )


def export_tiles(image_index, output_dir):
    """Export all first-layer hardware tile inputs and references."""

    weights, biases, input_scale = load_model()

    image, label = load_image(image_index)

    activations = quantize_input(
        image,
        input_scale
    )

    reference = calculate_reference(
        activations,
        weights,
        biases
    )

    output_dir.mkdir(
        parents=True,
        exist_ok=True
    )

    activation_words = []
    weight_words = []
    bias_words = []

    metadata = {
        "image_index": image_index,
        "expected_label": label,
        "input_features": INPUT_FEATURES,
        "output_neurons": OUTPUT_NEURONS,
        "tile_size": TILE_SIZE,
        "k_tiles_per_group": K_TILES_PER_GROUP,
        "output_groups": OUTPUT_GROUPS,
        "total_tile_operations": (
            K_TILES_PER_GROUP * OUTPUT_GROUPS
        ),
        "input_scale": input_scale,
        "activation_min": int(activations.min()),
        "activation_max": int(activations.max()),
        "reference_min": int(reference.min()),
        "reference_max": int(reference.max()),
        "groups": []
    }

    for group_idx in range(OUTPUT_GROUPS):

        output_start = group_idx * TILE_SIZE
        output_end = output_start + TILE_SIZE

        group_weights = weights[
            output_start:output_end,
            :
        ]

        group_biases = biases[
            output_start:output_end
        ]

        # Four INT32 biases packed into one 128-bit word.
        bias_words.append(
            pack_int32(group_biases)
        )

        group_metadata = {
            "group_index": group_idx,
            "output_neurons": list(
                range(output_start, output_end)
            ),
            "tiles": []
        }

        for tile_idx in range(K_TILES_PER_GROUP):

            k_start = tile_idx * TILE_SIZE
            k_end = k_start + TILE_SIZE

            # Four consecutive input activations.
            activation_tile = activations[
                k_start:k_end
            ]

            activation_word = pack_int8(
                activation_tile
            )

            activation_words.append(
                activation_word
            )

            # Shape: [4 output neurons, 4 input features].
            weight_tile = group_weights[
                :,
                k_start:k_end
            ]

            # One 32-bit word per systolic-array row.
            # Each word contains four output-channel weights.
            #
            # Row 0: weights for input feature k_start
            # Row 1: weights for input feature k_start + 1
            # Row 2: weights for input feature k_start + 2
            # Row 3: weights for input feature k_start + 3

            for row in range(TILE_SIZE):

                weight_word = pack_int8(
                    weight_tile[:, row]
                )

                weight_words.append(
                    weight_word
                )

            group_metadata["tiles"].append({
                "tile_index": tile_idx,
                "k_start": k_start,
                "k_end": k_end - 1,
                "activation_word": (
                    f"{activation_word:08x}"
                )
            })

        metadata["groups"].append(
            group_metadata
        )

    # --------------------------------------------------
    # Write activation memory image.
    # 16 groups x 196 tiles = 3136 words.
    # --------------------------------------------------

    activation_path = (
        output_dir /
        f"activations_image_{image_index}.hex"
    )

    write_hex_file(
        activation_path,
        activation_words,
        8
    )

    # --------------------------------------------------
    # Write weight memory image.
    # 16 groups x 196 tiles x 4 rows = 12544 words.
    # --------------------------------------------------

    weight_path = (
        output_dir /
        f"weights_image_{image_index}.hex"
    )

    write_hex_file(
        weight_path,
        weight_words,
        8
    )

    # --------------------------------------------------
    # Write packed bias memory image.
    # 16 groups x 1 word = 16 words.
    # Each word is 128 bits.
    # --------------------------------------------------

    bias_path = (
        output_dir /
        f"biases_image_{image_index}.hex"
    )

    write_hex_file(
        bias_path,
        bias_words,
        32
    )

    # --------------------------------------------------
    # Write reference outputs.
    #
    # IMPORTANT:
    # Signed INT32 values are stored as 32-bit
    # two's-complement hexadecimal.
    #
    # This format is compatible with $readmemh.
    # --------------------------------------------------

    reference_path = (
        output_dir /
        f"reference_image_{image_index}.hex"
    )

    write_hex_file(
        reference_path,
        reference,
        8
    )

    # --------------------------------------------------
    # Write metadata.
    # --------------------------------------------------

    metadata_path = (
        output_dir /
        f"metadata_image_{image_index}.json"
    )

    with open(
        metadata_path,
        "w",
        encoding="utf-8"
    ) as file:

        json.dump(
            metadata,
            file,
            indent=4
        )

    # --------------------------------------------------
    # Export summary.
    # --------------------------------------------------

    print()
    print("=" * 40)
    print("MNIST FIRST LAYER TILE EXPORT")
    print("=" * 40)

    print(f"Image index:             {image_index}")
    print(f"Expected label:          {label}")
    print(f"Input activations:       {len(activations)}")
    print(f"Output neurons:          {OUTPUT_NEURONS}")
    print(f"K tiles per group:       {K_TILES_PER_GROUP}")
    print(f"Output groups:           {OUTPUT_GROUPS}")

    print(
        "Total tile operations:   "
        f"{K_TILES_PER_GROUP * OUTPUT_GROUPS}"
    )

    print("-" * 40)

    print(f"Input scale:             {input_scale}")
    print(
        "Quantized activation range: "
        f"{activations.min()} to {activations.max()}"
    )

    print(
        "Reference output range: "
        f"{reference.min()} to {reference.max()}"
    )

    print("-" * 40)

    print(f"Activation words:        {len(activation_words)}")
    print(f"Weight words:            {len(weight_words)}")
    print(f"Bias words:              {len(bias_words)}")
    print(f"Reference values:        {len(reference)}")

    print("-" * 40)

    print("PASS: Tile export completed")
    print(f"Output directory: {output_dir}")

    print("=" * 40)


def main():

    parser = argparse.ArgumentParser(
        description=(
            "Export MNIST first-layer INT8 hardware tiles."
        )
    )

    parser.add_argument(
        "--image-index",
        type=int,
        default=0,
        help="MNIST test image index (default: 0)"
    )

    parser.add_argument(
        "--output-dir",
        type=Path,
        default=DEFAULT_OUTPUT_DIR,
        help="Output directory for hardware test vectors"
    )

    args = parser.parse_args()

    export_tiles(
        image_index=args.image_index,
        output_dir=args.output_dir
    )


if __name__ == "__main__":
    main()
