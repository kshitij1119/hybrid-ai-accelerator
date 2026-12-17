from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
MODEL_DIR = ROOT / "model"
OUTPUT_DIR = ROOT / "hardware" / "test_vectors"

MODEL_PATH = MODEL_DIR / "mlp_int8_bitexact.npz"

INT32_MIN = -(2**31)
INT32_MAX = 2**31 - 1


def save_hex(filename, values, bits):
    """
    Save signed integers as two's-complement hexadecimal.
    One value per line.
    """
    values = np.asarray(values).flatten()

    width = bits // 4
    mask = (1 << bits) - 1

    with open(filename, "w") as f:
        for value in values:
            value = int(value)

            if not -(1 << (bits - 1)) <= value < (1 << (bits - 1)):
                raise ValueError(
                    f"{value} does not fit in signed INT{bits}"
                )

            f.write(f"{value & mask:0{width}X}\n")


def mac_reference(activations, weights, bias=0):
    """
    INT8 x INT8 MAC with INT32 result.
    Uses INT64 internally to detect INT32 overflow.
    """
    activations = np.asarray(activations, dtype=np.int8)
    weights = np.asarray(weights, dtype=np.int8)

    acc = np.sum(
        activations.astype(np.int64)
        * weights.astype(np.int64),
        dtype=np.int64
    )

    acc += int(bias)

    if not INT32_MIN <= acc <= INT32_MAX:
        raise OverflowError("INT32 accumulator overflow")

    return np.int32(acc)


def generate_mac_vectors():
    out = OUTPUT_DIR / "mac"
    out.mkdir(parents=True, exist_ok=True)

    # Four activation values
    activations = np.array(
        [12, -7, 25, -16],
        dtype=np.int8
    )

    # Four corresponding weight values
    weights = np.array(
        [3, 5, -2, 4],
        dtype=np.int8
    )

    bias = 100

    expected = mac_reference(
        activations,
        weights,
        bias
    )

    save_hex(out / "activation.hex", activations, 8)
    save_hex(out / "weight.hex", weights, 8)
    save_hex(out / "bias.hex", [bias], 32)
    save_hex(out / "expected_accumulator.hex", [expected], 32)

    print("\nMAC TEST VECTOR")
    print("Activations:", activations)
    print("Weights:", weights)
    print("Bias:", bias)
    print("Expected accumulator:", int(expected))

    print("\nManual calculation:")
    print("12*3 + (-7)*5 + 25*(-2) + (-16)*4 + 100")

    print("Result:", int(expected))


def generate_systolic_vectors(data):
    out = OUTPUT_DIR / "systolic_array"
    out.mkdir(parents=True, exist_ok=True)

    # Use real quantized model weights.
    A = np.array([
        [1, 2, 3, 4],
        [-1, -2, -3, -4],
        [5, 6, 7, 8],
        [2, -2, 2, -2]
    ], dtype=np.int8)

    W = data["W1_q"][:4, :4].T.copy()

    # Matrix multiplication reference.
    expected = A.astype(np.int32) @ W.astype(np.int32)

    save_hex(out / "activation_tile.hex", A, 8)
    save_hex(out / "weight_tile.hex", W, 8)
    save_hex(out / "expected_output_tile.hex", expected, 32)

    print("\nSYSTOLIC ARRAY TEST")
    print("Activation matrix:")
    print(A)

    print("\nWeight matrix:")
    print(W)

    print("\nExpected output:")
    print(expected)


def main():
    if not MODEL_PATH.exists():
        raise FileNotFoundError(MODEL_PATH)

    data = np.load(MODEL_PATH)

    print("Loaded Day 11 reference model.")

    generate_mac_vectors()
    generate_systolic_vectors(data)

    print("\nTest vectors exported successfully.")


if __name__ == "__main__":
    main()