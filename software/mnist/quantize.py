import numpy as np
import torch
from pathlib import Path
from torchvision import datasets, transforms


# --------------------------------------------------
# 1. Configuration
# --------------------------------------------------

ROOT = Path(__file__).resolve().parents[2]

MODEL_DIR = ROOT / "model"
DATA_DIR = ROOT / "data"
DOCS_DIR = ROOT / "docs"

QMAX = 127

# Calibration dataset size
CALIBRATION_SIZE = 10000


# --------------------------------------------------
# 2. Load FP32 reference model
# --------------------------------------------------

fp32 = np.load(MODEL_DIR / "mlp_fp32.npz")

W1 = fp32["W1"]
b1 = fp32["b1"]

W2 = fp32["W2"]
b2 = fp32["b2"]

print("FP32 model loaded.")

print("W1:", W1.shape)
print("b1:", b1.shape)
print("W2:", W2.shape)
print("b2:", b2.shape)


# --------------------------------------------------
# 3. Load MNIST calibration data
# --------------------------------------------------

transform = transforms.ToTensor()

train_dataset = datasets.MNIST(
    root=DATA_DIR,
    train=True,
    download=True,
    transform=transform
)

calibration_images = (
    train_dataset.data[:CALIBRATION_SIZE]
    .float()
    .div(255)
    .view(-1, 784)
    .numpy()
)

# Test images and labels exported on Day 9
test_images = (
    np.load(MODEL_DIR / "test_images_u8.npy")
    .astype(np.float32)
    .reshape(-1, 784)
    / 255.0
)

test_labels = np.load(
    MODEL_DIR / "test_labels.npy"
)

print("\nCalibration samples:", len(calibration_images))
print("Test samples:", len(test_images))


# --------------------------------------------------
# 4. FP32 reference inference
# --------------------------------------------------

def fp32_inference(x):

    hidden = np.maximum(x @ W1.T + b1, 0)

    logits = hidden @ W2.T + b2

    return hidden, logits


# --------------------------------------------------
# 5. Symmetric INT8 weight quantization
# --------------------------------------------------

def quantize_weights_per_channel(weights):

    # One scale per output channel
    scales = (
        np.max(np.abs(weights), axis=1) / QMAX
    )

    # Avoid division by zero
    scales = np.maximum(scales, 1e-12)

    quantized = np.clip(
        np.rint(weights / scales[:, None]),
        -QMAX,
        QMAX
    ).astype(np.int8)

    return quantized, scales


W1_q, W1_scales = quantize_weights_per_channel(W1)
W2_q, W2_scales = quantize_weights_per_channel(W2)


# --------------------------------------------------
# 6. Quantize input images
# --------------------------------------------------

# Input pixels are already in [0, 1].
INPUT_SCALE = 1.0 / QMAX

def quantize_input(x):

    return np.clip(
        np.rint(x / INPUT_SCALE),
        -QMAX,
        QMAX
    ).astype(np.int8)


# --------------------------------------------------
# 7. Calibrate hidden activation scale
# --------------------------------------------------

cal_hidden, _ = fp32_inference(calibration_images)

hidden_percentile = np.percentile(
    cal_hidden,
    99.9
)

hidden_maximum = np.max(cal_hidden)

HIDDEN_SCALE_PERCENTILE = hidden_percentile / QMAX
HIDDEN_SCALE_MAX = hidden_maximum / QMAX

print("\nCalibration statistics:")
print("Hidden 99.9 percentile:", hidden_percentile)
print("Hidden maximum:", hidden_maximum)

print("Percentile scale:", HIDDEN_SCALE_PERCENTILE)
print("Maximum scale:", HIDDEN_SCALE_MAX)


# --------------------------------------------------
# 8. INT8 inference simulation
# --------------------------------------------------

def int8_inference(x, hidden_scale):

    # Quantize input
    x_q = quantize_input(x)

    # Layer 1: INT8 x INT8 -> INT32
    acc1 = x_q.astype(np.int32) @ W1_q.astype(np.int32).T

    # Bias is represented in INT32 using
    # input_scale * weight_scale for each output channel.
    bias1_q = np.rint(
        b1 / (INPUT_SCALE * W1_scales)
    ).astype(np.int32)

    acc1 += bias1_q

    # Requantize to hidden INT8.
    # Apply ReLU before converting to signed INT8.
    hidden_multiplier = (
        INPUT_SCALE * W1_scales / hidden_scale
    )

    hidden_float = (
        acc1.astype(np.float64)
        * hidden_multiplier[None, :]
    )

    hidden_q = np.clip(
        np.rint(np.maximum(hidden_float, 0)),
        0,
        QMAX
    ).astype(np.int8)

    # Layer 2: INT8 x INT8 -> INT32
    acc2 = (
        hidden_q.astype(np.int32)
        @ W2_q.astype(np.int32).T
    )

    bias2_q = np.rint(
        b2 / (hidden_scale * W2_scales)
    ).astype(np.int32)

    acc2 += bias2_q

    # Convert final accumulated outputs back to
    # approximate floating-point logits for evaluation.
    logits = (
        acc2.astype(np.float64)
        * (hidden_scale * W2_scales)[None, :]
    )

    return logits, hidden_q


# --------------------------------------------------
# 9. Evaluate FP32 and INT8 accuracy
# --------------------------------------------------

_, fp32_logits = fp32_inference(test_images)

fp32_predictions = np.argmax(fp32_logits, axis=1)

fp32_accuracy = np.mean(
    fp32_predictions == test_labels
)

def evaluate_int8(scale):

    logits, hidden_q = int8_inference(
        test_images,
        scale
    )

    predictions = np.argmax(logits, axis=1)

    accuracy = np.mean(
        predictions == test_labels
    )

    # Count hidden activations that hit the INT8 limit.
    saturation = np.mean(hidden_q == QMAX) * 100

    return accuracy, saturation, logits


accuracy_percentile, sat_percentile, logits_percentile = (
    evaluate_int8(HIDDEN_SCALE_PERCENTILE)
)

accuracy_max, sat_max, logits_max = (
    evaluate_int8(HIDDEN_SCALE_MAX)
)


# --------------------------------------------------
# 10. Report results
# --------------------------------------------------

print("\n========== DAY 10 RESULTS ==========")

print(f"FP32 accuracy: {fp32_accuracy * 100:.2f}%")

print(
    f"INT8 percentile accuracy: "
    f"{accuracy_percentile * 100:.2f}%"
)

print(
    f"INT8 maximum accuracy: "
    f"{accuracy_max * 100:.2f}%"
)

print("\nHidden activation saturation:")

print(f"Percentile scale: {sat_percentile:.4f}%")
print(f"Maximum scale: {sat_max:.4f}%")

print(
    "\nAccuracy difference (percentile):",
    f"{(fp32_accuracy - accuracy_percentile) * 100:.3f}",
    "percentage points"
)

print(
    "Accuracy difference (maximum):",
    f"{(fp32_accuracy - accuracy_max) * 100:.3f}",
    "percentage points"
)


# --------------------------------------------------
# 11. Export quantized model
# --------------------------------------------------

np.savez(
    MODEL_DIR / "mlp_int8.npz",

    W1_q=W1_q,
    b1_q=np.rint(
        b1 / (INPUT_SCALE * W1_scales)
    ).astype(np.int32),

    W2_q=W2_q,
    b2_q=np.rint(
        b2 / (HIDDEN_SCALE_MAX * W2_scales)
    ).astype(np.int32),

    W1_scales=W1_scales,
    W2_scales=W2_scales,

    input_scale=np.array(INPUT_SCALE),
    hidden_scale=np.array(HIDDEN_SCALE_MAX)
)

print("\nQuantized model exported to:")
print(MODEL_DIR / "mlp_int8.npz")