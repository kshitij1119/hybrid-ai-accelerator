from pathlib import Path
import numpy as np
from torchvision.datasets import MNIST


# ============================================================
# 0. PATHS AND CONFIGURATION
# ============================================================

ROOT = Path(__file__).resolve().parents[2]
MODEL_DIR = ROOT / "model"
DATA_DIR = ROOT / "data"

MODEL_PATH = MODEL_DIR / "mlp_fp32.npz"
QUANT_PATH = MODEL_DIR / "mlp_int8.npz"

CALIBRATION_SIZE = 10000

INT32_MIN = -(2**31)
INT32_MAX = 2**31 - 1


# ============================================================
# 1. LOAD MODEL PARAMETERS
# ============================================================

fp32 = np.load(MODEL_PATH)
quant = np.load(QUANT_PATH)

W1 = fp32["W1"].astype(np.float64)
b1 = fp32["b1"].astype(np.float64)

W2 = fp32["W2"].astype(np.float64)
b2 = fp32["b2"].astype(np.float64)

W1_q = quant["W1_q"].astype(np.int8)
W2_q = quant["W2_q"].astype(np.int8)

W1_scales = quant["W1_scales"].astype(np.float64)
W2_scales = quant["W2_scales"].astype(np.float64)

input_scale = float(quant["input_scale"])
hidden_scale = float(quant["hidden_scale"])

assert W1.shape == (64, 784)
assert W2.shape == (10, 64)

assert W1_q.shape == W1.shape
assert W2_q.shape == W2.shape

assert np.all(W1_scales > 0)
assert np.all(W2_scales > 0)

assert input_scale > 0
assert hidden_scale > 0

print("Model parameters loaded.")
print("W1:", W1.shape)
print("W2:", W2.shape)


# ============================================================
# 2. ROUNDING: NEAREST, TIES AWAY FROM ZERO
# ============================================================

def round_away(x):

    x = np.asarray(x, dtype=np.float64)

    return (
        np.sign(x) * np.floor(np.abs(x) + 0.5)
    ).astype(np.int64)


# ============================================================
# 3. CONVERT REAL MULTIPLIER TO Q31 FORMAT
# ============================================================

def quantize_multiplier(real_multiplier):

    if not np.isfinite(real_multiplier):
        raise ValueError("Multiplier must be finite.")

    if real_multiplier <= 0:
        raise ValueError("Multiplier must be positive.")

    mantissa, exponent = np.frexp(real_multiplier)

    multiplier = int(
        np.floor(mantissa * (1 << 31) + 0.5)
    )

    if multiplier == (1 << 31):
        multiplier //= 2
        exponent += 1

    if multiplier <= 0 or multiplier > INT32_MAX:
        raise ValueError("Q31 multiplier is out of range.")

    return multiplier, exponent


# ============================================================
# 4. INTEGER FIXED-POINT REQUANTIZATION
# ============================================================

def requantize(accumulator, multiplier, exponent):

    accumulator = np.asarray(
        accumulator, dtype=np.int64
    )

    multiplier = int(multiplier)
    exponent = int(exponent)

    if multiplier <= 0 or multiplier > INT32_MAX:
        raise ValueError("Invalid Q31 multiplier.")

    right_shift = 31 - exponent

    if right_shift < 1 or right_shift > 62:
        raise ValueError(
            f"Unsupported right shift: {right_shift}"
        )

    product = accumulator * np.int64(multiplier)

    # Round to nearest, ties away from zero.

    magnitude = np.abs(product)

    # Important: convert shift amount to Python int.
    rounding_offset = np.int64(
        1 << (int(right_shift) - 1)
    )

    rounded = (
        magnitude + rounding_offset
    ) >> right_shift

    result = np.where(
        product < 0,
        -rounded,
        rounded
    )

    return result.astype(np.int64)



# ============================================================
# 5. QUANTIZE BIASES INTO INT32
# ============================================================

def quantize_bias(bias, input_scale, weight_scales):

    bias_scales = input_scale * weight_scales

    bias_q = round_away(
        bias / bias_scales
    )

    if np.any(bias_q < INT32_MIN):
        raise OverflowError("Bias below INT32 range.")

    if np.any(bias_q > INT32_MAX):
        raise OverflowError("Bias above INT32 range.")

    return bias_q.astype(np.int32)


bias1_q = quantize_bias(
    b1, input_scale, W1_scales
)

bias2_q = quantize_bias(
    b2, hidden_scale, W2_scales
)


# ============================================================
# 6. GENERATE FIXED-POINT MULTIPLIERS
# ============================================================

def generate_multipliers(input_scale, weight_scales, output_scale):

    multipliers = []
    exponents = []

    for weight_scale in weight_scales:

        real_multiplier = (
            input_scale * weight_scale / output_scale
        )

        multiplier, exponent = quantize_multiplier(
            real_multiplier
        )

        multipliers.append(multiplier)
        exponents.append(exponent)

    return (
        np.array(multipliers, dtype=np.int64),
        np.array(exponents, dtype=np.int32)
    )


# ============================================================
# 7. CHECK INT32 ACCUMULATOR RANGE
# ============================================================

def check_int32_range(accumulator, layer_name):

    minimum = int(accumulator.min())
    maximum = int(accumulator.max())

    if minimum < INT32_MIN or maximum > INT32_MAX:

        raise OverflowError(
            f"{layer_name}: INT32 accumulator overflow. "
            f"Range = {minimum} to {maximum}"
        )

    return minimum, maximum


# ============================================================
# 8. FIRST LAYER: 784 -> 64
# ============================================================

M1, S1 = generate_multipliers(
    input_scale,
    W1_scales,
    hidden_scale
)


def first_layer(x_q):

    # INT8 x INT8.
    #
    # Use INT64 in the software reference to detect
    # overflow before accepting INT32 hardware results.

    accumulator = (
        x_q.astype(np.int64)
        @ W1_q.astype(np.int64).T
    )

    # Add quantized INT32 bias.

    accumulator += bias1_q.astype(np.int64)

    # Verify hardware INT32 accumulator safety.

    acc_min, acc_max = check_int32_range(
        accumulator,
        "Layer 1"
    )

    # Fixed-point requantization.

    output = np.empty_like(accumulator)

    for channel in range(accumulator.shape[1]):

        output[:, channel] = requantize(
            accumulator[:, channel],
            int(M1[channel]),
            int(S1[channel])
        )

    # ReLU.

    output = np.maximum(output, 0)

    # INT8 saturation.

    output = np.clip(output, 0, 127)

    return (
        output.astype(np.int8),
        acc_min,
        acc_max
    )


# ============================================================
# 9. CALIBRATE FINAL OUTPUT SCALE
# ============================================================

train_dataset = MNIST(
    root=str(DATA_DIR),
    train=True,
    download=True
)

calibration_images = (
    train_dataset.data[:CALIBRATION_SIZE]
    .numpy()
    .astype(np.float64) / 255.0
)

calibration_images = calibration_images.reshape(-1, 784)

calibration_q = np.clip(
    round_away(calibration_images / input_scale),
    -127,
    127
).astype(np.int8)

calibration_hidden_q, _, _ = first_layer(
    calibration_q
)

# Calculate FP32 logits for output calibration.
# This is offline calibration, not inference.

calibration_hidden_fp32 = np.maximum(
    calibration_images @ W1.T + b1,
    0
)

calibration_logits_fp32 = (
    calibration_hidden_fp32 @ W2.T + b2
)

output_scale = (
    np.max(np.abs(calibration_logits_fp32)) / 127.0
)

if output_scale <= 0:
    raise ValueError("Invalid output scale.")

print("\nOutput scale:", output_scale)


# ============================================================
# 10. SECOND LAYER: 64 -> 10
# ============================================================

M2, S2 = generate_multipliers(
    hidden_scale,
    W2_scales,
    output_scale
)


def second_layer(hidden_q):

    # INT8 x INT8 -> mathematically exact INT64 reference.

    accumulator = (
        hidden_q.astype(np.int64)
        @ W2_q.astype(np.int64).T
    )

    # Add INT32 bias.

    accumulator += bias2_q.astype(np.int64)

    # Verify INT32 hardware accumulator safety.

    acc_min, acc_max = check_int32_range(
        accumulator,
        "Layer 2"
    )

    # Fixed-point requantization.

    output = np.empty_like(accumulator)

    for channel in range(accumulator.shape[1]):

        output[:, channel] = requantize(
            accumulator[:, channel],
            int(M2[channel]),
            int(S2[channel])
        )

    # No ReLU on the output layer.
    # Preserve negative logits.

    output = np.clip(output, -127, 127)

    return (
        output.astype(np.int8),
        acc_min,
        acc_max
    )


# ============================================================
# 11. FIXED-POINT REQUANTIZATION VERIFICATION
# ============================================================

def test_requantization():

    test_values = np.array(
        [
            0,
            1,
            -1,
            4,
            -4,
            100,
            -100,
            100000,
            -100000
        ],
        dtype=np.int64
    )

    test_multiplier, test_exponent = (
        quantize_multiplier(0.125)
    )

    actual = requantize(
        test_values,
        test_multiplier,
        test_exponent
    )

    expected = round_away(
        test_values * 0.125
    )

    print("\n========== REQUANTIZATION TEST ==========")

    print("Expected:", expected)
    print("Actual:  ", actual)

    assert np.array_equal(actual, expected)

    print("PASS: Positive and negative rounding verified.")


# ============================================================
# 12. LOAD TEST DATA
# ============================================================

test_images = np.load(
    MODEL_DIR / "test_images_u8.npy"
).astype(np.float64) / 255.0

test_labels = np.load(
    MODEL_DIR / "test_labels.npy"
).astype(np.int64)

test_images = test_images.reshape(-1, 784)

assert len(test_images) == len(test_labels)


# ============================================================
# 13. RUN COMPLETE INT8 INFERENCE
# ============================================================

x_q = np.clip(
    round_away(test_images / input_scale),
    -127,
    127
).astype(np.int8)

# First layer.

hidden_q, layer1_acc_min, layer1_acc_max = first_layer(
    x_q
)

# Second layer.

logits_q, layer2_acc_min, layer2_acc_max = second_layer(
    hidden_q
)

# Classification.

predictions = np.argmax(
    logits_q.astype(np.int32),
    axis=1
)

accuracy = (
    np.mean(predictions == test_labels) * 100
)


# ============================================================
# 14. SATURATION MEASUREMENTS
# ============================================================

hidden_saturation = (
    np.mean(hidden_q == 127) * 100
)

output_saturation = (
    np.mean(np.abs(logits_q.astype(np.int16)) == 127) * 100
)


# ============================================================
# 15. RUN VERIFICATION AND PRINT RESULTS
# ============================================================

test_requantization()

print("\n========== DAY 11 RESULTS ==========")

print(f"INT8 fixed-point accuracy: {accuracy:.2f}%")

print("\nData types:")
print("Input:", x_q.dtype)
print("Hidden output:", hidden_q.dtype)
print("Final output:", logits_q.dtype)

print("\nActual INT32 accumulator ranges:")

print(
    f"Layer 1: {layer1_acc_min} to {layer1_acc_max}"
)

print(
    f"Layer 2: {layer2_acc_min} to {layer2_acc_max}"
)

print("\nSaturation:")

print(
    f"Hidden activation saturation: {hidden_saturation:.6f}%"
)

print(
    f"Output saturation: {output_saturation:.6f}%"
)

print("\nOutput ranges:")

print(
    "Hidden INT8:",
    int(hidden_q.min()),
    "to",
    int(hidden_q.max())
)

print(
    "Final INT8 logits:",
    int(logits_q.min()),
    "to",
    int(logits_q.max())
)


# ============================================================
# 16. EXPORT HARDWARE REFERENCE PARAMETERS
# ============================================================

np.savez(
    MODEL_DIR / "mlp_int8_bitexact.npz",

    W1_q=W1_q,
    W2_q=W2_q,

    bias1_q=bias1_q,
    bias2_q=bias2_q,

    W1_scales=W1_scales,
    W2_scales=W2_scales,

    input_scale=input_scale,
    hidden_scale=hidden_scale,
    output_scale=output_scale,

    M1=M1,
    S1=S1,

    M2=M2,
    S2=S2,

    layer1_acc_min=layer1_acc_min,
    layer1_acc_max=layer1_acc_max,

    layer2_acc_min=layer2_acc_min,
    layer2_acc_max=layer2_acc_max
)

print("\nExported:")
print("model/mlp_int8_bitexact.npz")

print("\nDay 11 reference model execution completed.")
