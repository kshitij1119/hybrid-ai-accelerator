from pathlib import Path

# Three K tiles, four signed INT8 activations per tile.
activations = [
    [5, -3, 7, 2],
    [-4, 6, -2, 1],
    [8, -5, 3, -1],
]

# One uniform signed INT8 weight per tile.
weights = [3, -2, 3]

def signed_to_hex(value):
    return value & 0xFF


def pack_activations(values):
    packed = 0

    for i, value in enumerate(values):
        packed |= signed_to_hex(value) << (8 * i)

    return f"{packed:08X}"


def reference_model():
    total = 0

    for tile, weight in zip(activations, weights):
        partial_sum = sum(tile) * weight
        total += partial_sum

    return total


def main():
    root = Path(__file__).resolve().parents[2]

    vector_dir = root / "hardware" / "test_vectors" / "day30e"
    vector_dir.mkdir(parents=True, exist_ok=True)

    activation_file = vector_dir / "activations.hex"
    expected_file = vector_dir / "expected.hex"

    # Export activation vectors.
    with activation_file.open("w") as f:
        for tile in activations:
            f.write(pack_activations(tile) + "\n")

    # Compute independent software reference.
    expected = reference_model()

    # Four identical output lanes.
    packed_expected = (expected & 0xFFFFFFFF) * 0x01010101000000000100000000000001

    # Explicitly construct the 128-bit expected result.
    expected_128 = (
        ((expected & 0xFFFFFFFF) << 96)
        | ((expected & 0xFFFFFFFF) << 64)
        | ((expected & 0xFFFFFFFF) << 32)
        | (expected & 0xFFFFFFFF)
    )

    with expected_file.open("w") as f:
        f.write(f"{expected_128:032X}\n")

    print("========================================")
    print("DAY 30E: PYTHON GOLDEN MODEL")
    print("========================================")

    for i, (tile, weight) in enumerate(zip(activations, weights)):
        partial = sum(tile) * weight

        print(f"Tile {i}:")
        print(f"  Activations: {tile}")
        print(f"  Weight:      {weight}")
        print(f"  Partial sum: {partial}")

    print("----------------------------------------")
    print(f"Expected INT32 result: {expected}")
    print(f"Expected four lanes:   {expected_128:032X}")
    print(f"Expected SIMD output:  {expected & 0xFF:02X}" * 0 + f"{expected & 0xFF:02X}" * 4)
    print("----------------------------------------")
    print("PASS: Python reference generated")
    print(f"Vectors: {vector_dir}")


if __name__ == "__main__":
    main()