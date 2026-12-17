import numpy as np
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

MODEL_PATH = ROOT / "model" / "mlp_int8_bitexact.npz"
IMAGE_PATH = ROOT / "model" / "test_images_u8.npy"
LABEL_PATH = ROOT / "model" / "test_labels.npy"

OUTPUT_DIR = ROOT / "hardware" / "test_vectors" / "mnist"

NUM_IMAGES = 10

INT32_MIN = -(2**31)
INT32_MAX = 2**31 - 1


def save_hex(filename, values, bits):
    values = np.asarray(values, dtype=np.int64).flatten()

    modulus = 1 << bits
    mask = modulus - 1
    width = bits // 4

    with open(filename, "w") as f:
        for value in values:
            if value < -(1 << (bits - 1)) or value >= (1 << (bits - 1)):
                raise OverflowError(
                    f"{value} does not fit in signed INT{bits}"
                )

            f.write(f"{int(value) & mask:0{width}X}\n")


def round_away(x):
    return (
        np.sign(x) * np.floor(np.abs(x) + 0.5)
    ).astype(np.int64)


def requantize(accumulator, multiplier, exponent):
    right_shift = 31 - int(exponent)

    if not 1 <= right_shift <= 62:
        raise ValueError(f"Unsupported shift: {right_shift}")

    product = int(accumulator) * int(multiplier)

    magnitude = abs(product)
    offset = 1 << (right_shift - 1)

    rounded = (magnitude + offset) >> right_shift

    return -rounded if product < 0 else rounded


def main():
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    model = np.load(MODEL_PATH)

    images = np.load(IMAGE_PATH)
    labels = np.load(LABEL_PATH)

    images = images[:NUM_IMAGES]
    labels = labels[:NUM_IMAGES]

    W1 = model["W1_q"].astype(np.int64)
    W2 = model["W2_q"].astype(np.int64)

    b1 = model["bias1_q"].astype(np.int64)
    b2 = model["bias2_q"].astype(np.int64)

    M1 = model["M1"]
    M2 = model["M2"]

    S1 = model["S1"]
    S2 = model["S2"]

    input_scale = float(model["input_scale"])

    # Match Day 11 input preprocessing.
    images = images.astype(np.float64) / 255.0
    images = images.reshape(NUM_IMAGES, 784)

    quantized_images = np.clip(
        round_away(images / input_scale),
        -127,
        127
    ).astype(np.int8)

    print("Image shape:", images.shape)
    print("Quantized image shape:", quantized_images.shape)
    print(
        "Quantized input range:",
        quantized_images.min(),
        quantized_images.max()
    )

    all_layer1_acc = []
    all_layer1_out = []

    all_layer2_acc = []
    all_layer2_out = []

    for image_index in range(NUM_IMAGES):

        x = quantized_images[image_index].astype(np.int64)

        # Layer 1: 784 -> 64
        acc1 = W1 @ x + b1

        if np.any(acc1 < INT32_MIN) or np.any(acc1 > INT32_MAX):
            raise OverflowError("Layer 1 accumulator overflow")

        out1 = np.zeros(64, dtype=np.int64)

        for channel in range(64):
            value = requantize(
                acc1[channel],
                M1[channel],
                S1[channel]
            )

            out1[channel] = min(127, max(0, value))

        # Layer 2: 64 -> 10
        acc2 = W2 @ out1 + b2

        if np.any(acc2 < INT32_MIN) or np.any(acc2 > INT32_MAX):
            raise OverflowError("Layer 2 accumulator overflow")

        out2 = np.zeros(10, dtype=np.int64)

        for channel in range(10):
            value = requantize(
                acc2[channel],
                M2[channel],
                S2[channel]
            )

            out2[channel] = max(-127, min(127, value))

        all_layer1_acc.append(acc1)
        all_layer1_out.append(out1)

        all_layer2_acc.append(acc2)
        all_layer2_out.append(out2)

        print(
            f"Image {image_index}: "
            f"label={labels[image_index]}, "
            f"prediction={np.argmax(out2)}"
        )

    # Export vectors.
    save_hex(
        OUTPUT_DIR / "input_images.hex",
        quantized_images,
        8
    )

    save_hex(
        OUTPUT_DIR / "layer1_accumulator.hex",
        all_layer1_acc,
        32
    )

    save_hex(
        OUTPUT_DIR / "layer1_output.hex",
        all_layer1_out,
        8
    )

    save_hex(
        OUTPUT_DIR / "layer2_accumulator.hex",
        all_layer2_acc,
        32
    )

    save_hex(
        OUTPUT_DIR / "layer2_output.hex",
        all_layer2_out,
        8
    )

    save_hex(
        OUTPUT_DIR / "labels.hex",
        labels,
        8
    )

    print("\nMNIST test-vector generation completed.")
    print("Images:", NUM_IMAGES)
    print("Layer 1 accumulators:", NUM_IMAGES * 64)
    print("Layer 2 accumulators:", NUM_IMAGES * 10)
    print("Output directory:", OUTPUT_DIR)


if __name__ == "__main__":
    main()