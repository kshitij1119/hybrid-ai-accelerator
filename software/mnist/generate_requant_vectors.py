from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parents[2]

MODEL_PATH = ROOT / "model" / "mlp_int8_bitexact.npz"

OUTPUT_DIR = (
    ROOT / "hardware" / "test_vectors" / "requantization"
)

INT32_MIN = -(2**31)
INT32_MAX = 2**31 - 1


def save_hex(filename, values, bits):
    """Write signed integers in two's-complement hexadecimal."""

    values = np.asarray(values).flatten()

    width = bits // 4
    mask = (1 << bits) - 1

    with open(filename, "w") as f:
        for value in values:
            value = int(value)

            if not -(1 << (bits - 1)) <= value < (1 << (bits - 1)):
                raise ValueError(
                    f"{value} does not fit in INT{bits}"
                )

            f.write(f"{value & mask:0{width}X}\n")


def requantize(accumulator, multiplier, exponent):
    """
    Matches the Day 11 Q31 fixed-point requantization.

    multiplier: positive signed INT32 Q31 multiplier
    exponent: scaling exponent from Day 11
    rounding: nearest, ties away from zero
    """

    accumulator = int(accumulator)
    multiplier = int(multiplier)
    exponent = int(exponent)

    if not INT32_MIN <= accumulator <= INT32_MAX:
        raise OverflowError("Accumulator outside INT32 range")

    if not 0 < multiplier <= INT32_MAX:
        raise ValueError("Invalid Q31 multiplier")

    right_shift = 31 - exponent

    if right_shift < 1 or right_shift > 62:
        raise ValueError(
            f"Unsupported right shift: {right_shift}"
        )

    product = accumulator * multiplier

    magnitude = abs(product)

    rounding_offset = 1 << (right_shift - 1)

    rounded = (
        magnitude + rounding_offset
    ) >> right_shift

    result = -rounded if product < 0 else rounded

    return result


def generate_layer(name, multipliers, shifts, acc_min, acc_max, relu):
    """
    Generate test cases for every output channel.

    Each channel receives seven accumulator test values.
    """

    acc_values = [
        acc_min,
        -1000,
        -1,
        0,
        1,
        1000,
        acc_max
    ]

    accumulators = []
    channel_multipliers = []
    channel_shifts = []
    expected_outputs = []

    for channel in range(len(multipliers)):

        M = int(multipliers[channel])
        S = int(shifts[channel])

        for acc in acc_values:

            accumulators.append(acc)
            channel_multipliers.append(M)
            channel_shifts.append(31 - S)

            result = requantize(acc, M, S)

            # Layer 1: ReLU followed by signed INT8 saturation.
            if relu:
                result = max(0, result)
                result = min(127, result)

            # Layer 2: signed INT8 saturation.
            else:
                result = max(-127, min(127, result))

            expected_outputs.append(result)

    accumulators = np.asarray(accumulators, dtype=np.int32)
    channel_multipliers = np.asarray(
        channel_multipliers, dtype=np.int64
    )
    channel_shifts = np.asarray(channel_shifts, dtype=np.int32)
    expected_outputs = np.asarray(
        expected_outputs, dtype=np.int8
    )

    prefix = name.lower()

    save_hex(
        OUTPUT_DIR / f"{prefix}_accumulator.hex",
        accumulators, 32
    )

    save_hex(
        OUTPUT_DIR / f"{prefix}_multiplier.hex",
        channel_multipliers, 32
    )

    save_hex(
        OUTPUT_DIR / f"{prefix}_shift.hex",
        channel_shifts, 32
    )

    save_hex(
        OUTPUT_DIR / f"{prefix}_expected.hex",
        expected_outputs, 8
    )

    print(f"\n{name} REQUANTIZATION")
    print("Output channels:", len(multipliers))
    print("Test cases:", len(accumulators))
    print("Accumulator range:", acc_min, "to", acc_max)
    print("Expected output range:",
          expected_outputs.min(), "to", expected_outputs.max())


def main():

    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    data = np.load(MODEL_PATH)

    print("Loaded Day 11 quantization parameters.")

    generate_layer(
        name="LAYER1",
        multipliers=data["M1"],
        shifts=data["S1"],
        acc_min=int(data["layer1_acc_min"]),
        acc_max=int(data["layer1_acc_max"]),
        relu=True
    )

    generate_layer(
        name="LAYER2",
        multipliers=data["M2"],
        shifts=data["S2"],
        acc_min=int(data["layer2_acc_min"]),
        acc_max=int(data["layer2_acc_max"]),
        relu=False
    )

    print("\nRequantization test vectors exported successfully.")


if __name__ == "__main__":
    main()