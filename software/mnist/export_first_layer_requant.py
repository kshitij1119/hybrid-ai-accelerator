
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parents[2]

MODEL_PATH = ROOT / "model" / "mlp_int8_bitexact.npz"
VECTOR_DIR = ROOT / "hardware" / "test_vectors" / "mnist_first_layer"

IMAGE_INDEX = 0
CHANNELS = 64
LANES = 4


def signed_hex(value, bits):
    value = int(value)
    mask = (1 << bits) - 1
    return f"{value & mask:0{bits // 4}X}"


def requantize(accumulator, bias, multiplier, right_shift):
    biased = int(accumulator) + int(bias)
    product = biased * int(multiplier)

    magnitude = abs(product)
    offset = 1 << (right_shift - 1)

    rounded = (magnitude + offset) >> right_shift

    result = -rounded if product < 0 else rounded

    # First layer: ReLU followed by INT8 saturation.
    result = max(0, result)
    result = min(127, result)

    return result


def load_reference():
    path = VECTOR_DIR / f"reference_image_{IMAGE_INDEX}.hex"

    values = []

    with open(path, "r", encoding="utf-8") as file:
        for line in file:
            raw = int(line.strip(), 16)

            if raw & 0x80000000:
                raw -= 1 << 32

            values.append(raw)

    if len(values) != CHANNELS:
        raise ValueError(
            f"Expected {CHANNELS} reference values, got {len(values)}"
        )

    return np.asarray(values, dtype=np.int64)


def pack_lanes(values, bits):
    result = 0

    for lane, value in enumerate(values):
        result |= (int(value) & ((1 << bits) - 1)) << (lane * bits)

    return result


def main():
    if not MODEL_PATH.exists():
        raise FileNotFoundError(MODEL_PATH)

    if not (VECTOR_DIR / f"reference_image_{IMAGE_INDEX}.hex").exists():
        raise FileNotFoundError("First-layer reference file is missing.")

    data = np.load(MODEL_PATH)

    biases = data["bias1_q"].astype(np.int64)
    multipliers = data["M1"].astype(np.int64)
    exponents = data["S1"].astype(np.int32)

    reference = load_reference()

    if biases.shape != (CHANNELS,):
        raise ValueError("Unexpected bias1_q shape")

    if multipliers.shape != (CHANNELS,):
        raise ValueError("Unexpected M1 shape")

    if exponents.shape != (CHANNELS,):
        raise ValueError("Unexpected S1 shape")

    accumulator_words = []
    bias_words = []
    multiplier_words = []
    shift_words = []
    expected_words = []

    expected_all = []

    for group in range(CHANNELS // LANES):
        start = group * LANES
        end = start + LANES

        accumulators = []
        group_biases = []
        group_multipliers = []
        group_shifts = []
        expected = []

        for channel in range(start, end):
            bias = int(biases[channel])
            multiplier = int(multipliers[channel])
            exponent = int(exponents[channel])

            right_shift = 31 - exponent

            if not 1 <= right_shift <= 62:
                raise ValueError(
                    f"Unsupported shift for channel {channel}: "
                    f"{right_shift}"
                )

            if not 0 < multiplier <= 0x7FFFFFFF:
                raise ValueError(
                    f"Invalid multiplier for channel {channel}"
                )

            # Hardware SIMD adds bias internally.
            mac_only = int(reference[channel]) - bias

            if not -2147483648 <= mac_only <= 2147483647:
                raise OverflowError(
                    f"MAC-only accumulator outside INT32 at {channel}"
                )

            accumulators.append(mac_only)
            group_biases.append(bias)
            group_multipliers.append(multiplier)
            group_shifts.append(right_shift)

            result = requantize(
                mac_only,
                bias,
                multiplier,
                right_shift
            )

            expected.append(result)
            expected_all.append(result)

        accumulator_words.append(
            pack_lanes(accumulators, 32)
        )

        bias_words.append(
            pack_lanes(group_biases, 32)
        )

        multiplier_words.append(
            pack_lanes(group_multipliers, 32)
        )

        shift_words.append(
            pack_lanes(group_shifts, 6)
        )

        expected_words.append(
            pack_lanes(expected, 8)
        )

    files = {
        "requant_accumulator.hex": (accumulator_words, 32),
        "requant_bias.hex": (bias_words, 32),
        "requant_multiplier.hex": (multiplier_words, 32),
        "requant_shift.hex": (shift_words, 6),
        "requant_expected.hex": (expected_words, 8),
    }

    for filename, (values, bits) in files.items():
        path = VECTOR_DIR / filename

        with open(path, "w", encoding="utf-8") as file:
            for value in values:
                file.write(signed_hex(value, bits) + "\n")

    print("=" * 44)
    print("FIRST-LAYER REQUANTIZATION EXPORT")
    print("=" * 44)
    print("Image index:             ", IMAGE_INDEX)
    print("Output channels:         ", CHANNELS)
    print("SIMD groups:             ", CHANNELS // LANES)
    print("Bias addition:           ", "Inside SIMD")
    print("Rounding:                ", "Ties away from zero")
    print("Activation:              ", "ReLU")
    print("Output format:           ", "Signed INT8")
    print("-" * 44)
    print("Expected output range:   ",
          min(expected_all), "to", max(expected_all))
    print("-" * 44)
    print("PASS: Requantization vectors exported")
    print("Directory:", VECTOR_DIR)
    print("=" * 44)


if __name__ == "__main__":
    main()
