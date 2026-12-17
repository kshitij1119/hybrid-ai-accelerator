import numpy as np
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
VECTOR_DIR = ROOT / "hardware" / "test_vectors" / "requantization"
MODEL_PATH = ROOT / "model" / "mlp_int8_bitexact.npz"


def read_hex(filename, signed=False, bits=32):
    values = [
        int(line.strip(), 16)
        for line in (VECTOR_DIR / filename).read_text().splitlines()
    ]

    if signed:
        sign_bit = 1 << (bits - 1)
        modulus = 1 << bits
        values = [
            value - modulus if value & sign_bit else value
            for value in values
        ]

    return np.asarray(values, dtype=np.int64)


def day11_reference(accumulator, multiplier, exponent):
    right_shift = 31 - int(exponent)

    product = int(accumulator) * int(multiplier)
    magnitude = abs(product)

    offset = 1 << (right_shift - 1)
    rounded = (magnitude + offset) >> right_shift

    return -rounded if product < 0 else rounded


def validate_layer(layer, model, channels, cases, relu):
    acc = read_hex(f"{layer}_accumulator.hex", signed=True)
    mult = read_hex(f"{layer}_multiplier.hex")
    shifts = read_hex(f"{layer}_shift.hex")
    expected = read_hex(
        f"{layer}_expected.hex",
        signed=True,
        bits=8
    )

    model_m = model[f"M{1 if layer == 'layer1' else 2}"]
    model_s = model[f"S{1 if layer == 'layer1' else 2}"]

    mismatches = 0

    for channel in range(channels):
        for test in range(cases):
            index = channel * cases + test

            # Verify multiplier and shift metadata.
            if mult[index] != model_m[channel]:
                raise AssertionError(
                    f"{layer}: multiplier mismatch at {index}"
                )

            expected_shift = 31 - int(model_s[channel])

            if shifts[index] != expected_shift:
                raise AssertionError(
                    f"{layer}: shift mismatch at {index}"
                )

            # Exact Day 11 arithmetic.
            result = day11_reference(
                acc[index],
                mult[index],
                model_s[channel]
            )

            # Layer-specific activation and saturation.
            if relu:
                result = max(0, result)

            result = max(-127, min(127, result))

            if expected[index] != result:
                mismatches += 1

                if mismatches <= 5:
                    print(
                        f"Mismatch {layer}, index {index}: "
                        f"expected={expected[index]}, actual={result}"
                    )

    print(
        f"{layer}: {len(acc)} cases, "
        f"{mismatches} mismatches"
    )

    if mismatches:
        raise AssertionError(f"{layer} validation FAILED")

    print(f"{layer}: PASS")


def main():
    model = np.load(MODEL_PATH)

    print("Validating against Day 11 Q31 arithmetic...\n")

    validate_layer("layer1", model, 64, 7, relu=True)
    validate_layer("layer2", model, 10, 7, relu=False)

    print("\nALL REQUANTIZATION VECTORS PASSED.")


if __name__ == "__main__":
    main()