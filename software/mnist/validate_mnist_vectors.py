import runpy
import numpy as np
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

REFERENCE_SCRIPT = ROOT / "software" / "mnist" / "bit_exact.py"
VECTOR_DIR = ROOT / "hardware" / "test_vectors" / "mnist"

NUM_IMAGES = 10


def read_hex(filename, bits):

    values = []

    with open(VECTOR_DIR / filename, "r") as f:
        for line in f:
            value = int(line.strip(), 16)

            if value >= (1 << (bits - 1)):
                value -= 1 << bits

            values.append(value)

    return np.array(values, dtype=np.int64)


def compare(name, actual, expected):

    actual = np.asarray(actual).flatten()
    expected = np.asarray(expected).flatten()

    if actual.shape != expected.shape:
        print(f"{name}: FAIL - shape mismatch")
        print("Expected:", expected.shape)
        print("Actual:", actual.shape)
        return False

    mismatches = np.where(actual != expected)[0]

    if len(mismatches) == 0:
        print(f"{name}: PASS ({len(actual)} values)")
        return True

    print(f"{name}: FAIL ({len(mismatches)} mismatches)")

    for index in mismatches[:5]:
        print(
            f"Index {index}: "
            f"Day 11={actual[index]}, "
            f"Day 12={expected[index]}"
        )

    return False


def main():

    print("Executing original Day 11 reference...")

    ref = runpy.run_path(str(REFERENCE_SCRIPT))

    x_q = ref["x_q"][:NUM_IMAGES]
    W1 = ref["W1_q"].astype(np.int64)
    W2 = ref["W2_q"].astype(np.int64)

    b1 = ref["bias1_q"].astype(np.int64)
    b2 = ref["bias2_q"].astype(np.int64)

    hidden_q, _, _ = ref["first_layer"](x_q)

    logits_q, _, _ = ref["second_layer"](hidden_q)

    # Reconstruct exact accumulator arrays.

    acc1 = (
        x_q.astype(np.int64) @ W1.T
    ) + b1

    acc2 = (
        hidden_q.astype(np.int64) @ W2.T
    ) + b2

    # Load Day 12 vectors.

    results = []

    results.append(compare(
        "Input images",
        x_q,
        read_hex("input_images.hex", 8)
    ))

    results.append(compare(
        "Layer 1 accumulators",
        acc1,
        read_hex("layer1_accumulator.hex", 32)
    ))

    results.append(compare(
        "Layer 1 outputs",
        hidden_q,
        read_hex("layer1_output.hex", 8)
    ))

    results.append(compare(
        "Layer 2 accumulators",
        acc2,
        read_hex("layer2_accumulator.hex", 32)
    ))

    results.append(compare(
        "Layer 2 outputs",
        logits_q,
        read_hex("layer2_output.hex", 8)
    ))

    results.append(compare(
        "Labels",
        ref["test_labels"][:NUM_IMAGES],
        read_hex("labels.hex", 8)
    ))

    print("\n========== FINAL VALIDATION ==========")

    if all(results):
        print("PASS: All Day 12 MNIST vectors match Day 11.")
        print("Total mismatches: 0")
    else:
        print("FAIL: Differences detected.")
        print("Investigate the first failing stage.")


if __name__ == "__main__":
    main()