from pathlib import Path
import argparse
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
MODEL_DIR = ROOT / "model"
OUTPUT_DIR = ROOT / "hardware/test_vectors/mnist_second_layer"

MODEL_PATH = MODEL_DIR / "mlp_int8_bitexact.npz"
IMAGES_PATH = MODEL_DIR / "test_images_u8.npy"
LABELS_PATH = MODEL_DIR / "test_labels.npy"


def round_away(x):
    x = np.asarray(x, dtype=np.float64)
    return (
        np.sign(x) * np.floor(np.abs(x) + 0.5)
    ).astype(np.int64)


def requantize(accumulator, multiplier, exponent):
    right_shift = 31 - int(exponent)

    if not 1 <= right_shift <= 62:
        raise ValueError(f"Unsupported shift: {right_shift}")

    product = np.asarray(accumulator, dtype=np.int64) * np.int64(multiplier)
    magnitude = np.abs(product)
    offset = np.int64(1 << (right_shift - 1))

    rounded = (magnitude + offset) >> right_shift

    return np.where(product < 0, -rounded, rounded)


def write_hex(path, values, width):
    mask = (1 << (width * 4)) - 1

    with open(path, "w", encoding="utf-8") as f:
        for value in values:
            f.write(f"{int(value) & mask:0{width}x}\n")


def pack_bytes(values):
    result = 0

    for i, value in enumerate(values):
        result |= (int(value) & 0xFF) << (8 * i)

    return result


def pack_int32(values):
    result = 0

    for i, value in enumerate(values):
        result |= (int(value) & 0xFFFFFFFF) << (32 * i)

    return result


def pack_shifts(values):
    result = 0

    for i, value in enumerate(values):
        shift = 31 - int(value)

        if not 0 <= shift <= 63:
            raise ValueError(f"Invalid hardware shift: {shift}")

        result |= shift << (6 * i)

    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--image-index", type=int, default=0)
    args = parser.parse_args()

    model = np.load(MODEL_PATH)

    W1 = model["W1_q"].astype(np.int64)
    W2 = model["W2_q"].astype(np.int64)

    b1 = model["bias1_q"].astype(np.int64)
    b2 = model["bias2_q"].astype(np.int64)

    M1 = model["M1"].astype(np.int64)
    S1 = model["S1"].astype(np.int64)

    M2 = model["M2"].astype(np.int64)
    S2 = model["S2"].astype(np.int64)

    input_scale = float(model["input_scale"])

    assert W1.shape == (64, 784)
    assert W2.shape == (10, 64)

    images = np.load(IMAGES_PATH)
    labels = np.load(LABELS_PATH)

    index = args.image_index

    if not 0 <= index < len(images):
        raise ValueError("Invalid image index")

    image = images[index].astype(np.float64).reshape(784) / 255.0

    # First layer: 784 -> 64
    x_q = np.clip(
        round_away(image / input_scale),
        -127,
        127
    ).astype(np.int64)

    acc1 = x_q @ W1.T + b1

    hidden = np.zeros(64, dtype=np.int64)

    for channel in range(64):
        hidden[channel] = requantize(
            acc1[channel],
            M1[channel],
            S1[channel]
        )

    hidden = np.clip(hidden, 0, 127)

    # Second layer: 64 -> 10
    acc2 = hidden @ W2.T + b2

    logits = np.zeros(10, dtype=np.int64)

    for channel in range(10):
        logits[channel] = requantize(
            acc2[channel],
            M2[channel],
            S2[channel]
        )

    logits = np.clip(logits, -127, 127)

    # Validate INT32 hardware accumulator range.
    if np.any(acc2 < -(2**31)) or np.any(acc2 > 2**31 - 1):
        raise OverflowError("Second-layer INT32 accumulator overflow")

    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    # Export three groups, four output neurons per group.
    for group in range(3):
        base = group * 4

        activations = []
        weights = []

        biases = np.zeros(4, dtype=np.int64)
        multipliers = np.ones(4, dtype=np.int64)
        exponents = np.zeros(4, dtype=np.int64)

        expected_acc = np.zeros(4, dtype=np.int64)
        expected_output = np.zeros(4, dtype=np.int64)

        for lane in range(4):
            channel = base + lane

            if channel < 10:
                biases[lane] = b2[channel]
                multipliers[lane] = M2[channel]
                exponents[lane] = S2[channel]

                expected_acc[lane] = acc2[channel] - b2[channel]
                expected_output[lane] = logits[channel]

        # 16 K tiles, four hidden features per tile.
        for tile in range(16):
            feature_base = tile * 4

            activation_word = pack_bytes(
                hidden[feature_base:feature_base + 4]
            )
            activations.append(activation_word)

            tile_weights = []

            for row in range(4):
                feature = feature_base + row

                for lane in range(4):
                    channel = base + lane

                    if channel < 10:
                        weight = W2[channel, feature]
                    else:
                        weight = 0

                    tile_weights.append(weight)

            weights.append(pack_bytes(tile_weights))

        prefix = f"group_{group}"

        write_hex(
            OUTPUT_DIR / f"{prefix}_activations.hex",
            activations,
            8
        )

        write_hex(
            OUTPUT_DIR / f"{prefix}_weights.hex",
            weights,
            32
        )

        write_hex(
            OUTPUT_DIR / f"{prefix}_bias.hex",
            [pack_int32(biases)],
            32
        )

        write_hex(
            OUTPUT_DIR / f"{prefix}_multiplier.hex",
            [pack_int32(multipliers)],
            32
        )

        write_hex(
            OUTPUT_DIR / f"{prefix}_shift.hex",
            [pack_shifts(exponents)],
            6
        )

        write_hex(
            OUTPUT_DIR / f"{prefix}_expected_acc.hex",
            expected_acc,
            8
        )

        write_hex(
            OUTPUT_DIR / f"{prefix}_expected_output.hex",
            [pack_bytes(expected_output)],
            8
        )

    predicted = int(np.argmax(logits))

    print("=" * 48)
    print("SECOND-LAYER MNIST EXPORT")
    print("=" * 48)
    print(f"Image index:       {index}")
    print(f"Expected label:    {int(labels[index])}")
    print(f"Python prediction: {predicted}")
    print(f"Hidden range:      {hidden.min()} to {hidden.max()}")
    print(f"Accumulator range: {acc2.min()} to {acc2.max()}")
    print(f"Output logits:     {logits.tolist()}")
    print("Output groups:     3")
    print("K tiles/group:     16")
    print("Total K tiles:     48")
    print(f"Export directory:  {OUTPUT_DIR}")
    print("=" * 48)


if __name__ == "__main__":
    main()