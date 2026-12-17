import os
import shutil
import random
import numpy as np
import torch
import torch.nn as nn

from pathlib import Path
from torchvision import datasets, transforms
from torch.utils.data import DataLoader


# --------------------------------------------------
# 1. Configuration
# --------------------------------------------------

BATCH_SIZE = 128
EPOCHS = 10
LEARNING_RATE = 0.001

PROJECT_ROOT = Path(__file__).resolve().parents[2]

DATA_DIR = PROJECT_ROOT / "data"
MODEL_DIR = PROJECT_ROOT / "model"
DOCS_DIR = PROJECT_ROOT / "docs"

MODEL_DIR.mkdir(parents=True, exist_ok=True)
DOCS_DIR.mkdir(parents=True, exist_ok=True)

DEVICE = torch.device("cpu")

print("Device:", DEVICE)


# --------------------------------------------------
# 2. Load MNIST dataset
# --------------------------------------------------

transform = transforms.ToTensor()

train_dataset = datasets.MNIST(
    root=DATA_DIR,
    train=True,
    download=True,
    transform=transform
)

test_dataset = datasets.MNIST(
    root=DATA_DIR,
    train=False,
    download=True,
    transform=transform
)

test_loader = DataLoader(
    test_dataset,
    batch_size=1000,
    shuffle=False,
    num_workers=0
)

print("Training samples:", len(train_dataset))
print("Testing samples:", len(test_dataset))


# --------------------------------------------------
# 3. Define MLP architecture
# --------------------------------------------------

class MNIST_MLP(nn.Module):

    def __init__(self):
        super().__init__()

        self.network = nn.Sequential(
            nn.Flatten(),
            nn.Linear(784, 64),
            nn.ReLU(),
            nn.Linear(64, 10)
        )

    def forward(self, x):
        return self.network(x)


# --------------------------------------------------
# 4. Training and evaluation
# --------------------------------------------------

def run(seed, epochs=EPOCHS):

    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)

    train_loader = DataLoader(
        train_dataset,
        batch_size=BATCH_SIZE,
        shuffle=True,
        num_workers=0
    )

    model = MNIST_MLP().to(DEVICE)

    optimizer = torch.optim.Adam(
        model.parameters(),
        lr=LEARNING_RATE
    )

    loss_function = nn.CrossEntropyLoss()

    print(f"\nTraining with seed {seed}")

    for epoch in range(epochs):

        model.train()
        total_loss = 0

        for images, labels in train_loader:

            images = images.to(DEVICE)
            labels = labels.to(DEVICE)

            optimizer.zero_grad()

            outputs = model(images)

            loss = loss_function(outputs, labels)

            loss.backward()

            optimizer.step()

            total_loss += loss.item()

        average_loss = total_loss / len(train_loader)

        print(
            f"Epoch {epoch + 1}/{epochs} "
            f"| Loss: {average_loss:.4f}"
        )

    # Evaluation
    model.eval()

    correct = 0
    total = 0

    with torch.no_grad():

        for images, labels in test_loader:

            outputs = model(images)

            predictions = outputs.argmax(dim=1)

            correct += (predictions == labels).sum().item()

            total += labels.size(0)

    accuracy = correct / total

    print(f"Seed {seed} accuracy: {accuracy * 100:.2f}%")

    return model, accuracy


# --------------------------------------------------
# 5. Train three models
# --------------------------------------------------

models = {}
accuracies = {}

for seed in (0, 1, 2):

    models[seed], accuracies[seed] = run(seed)


# --------------------------------------------------
# 6. Select seed 0 as reference model
# --------------------------------------------------

model = models[0]

W1 = model.network[1].weight.detach().numpy()
b1 = model.network[1].bias.detach().numpy()

W2 = model.network[3].weight.detach().numpy()
b2 = model.network[3].bias.detach().numpy()

print("\nWeight dimensions:")
print("W1:", W1.shape)
print("b1:", b1.shape)
print("W2:", W2.shape)
print("b2:", b2.shape)


# --------------------------------------------------
# 7. Export FP32 model parameters
# --------------------------------------------------

np.savez(
    MODEL_DIR / "mlp_fp32.npz",
    W1=W1,
    b1=b1,
    W2=W2,
    b2=b2
)


# --------------------------------------------------
# 8. Export test dataset
# --------------------------------------------------

np.save(
    MODEL_DIR / "test_images_u8.npy",
    test_dataset.data.numpy()
)

np.save(
    MODEL_DIR / "test_labels.npy",
    test_dataset.targets.numpy()
)


# --------------------------------------------------
# 9. Collect activation statistics
# --------------------------------------------------

images = test_dataset.data.float().div(255).view(-1, 784)

model.eval()

with torch.no_grad():

    hidden = torch.relu(model.network[1](images))

    logits = model.network[3](hidden)

hidden = hidden.numpy()
logits = logits.numpy()

activation_percentiles = np.percentile(
    hidden,
    [99, 99.9, 100]
)


# --------------------------------------------------
# 10. Generate Day 9 statistics
# --------------------------------------------------

stats = f"""
# Day 9 - MNIST Training Statistics

## Training configuration

Architecture: 784 -> 64 -> 10
Optimizer: Adam
Learning rate: {LEARNING_RATE}
Batch size: {BATCH_SIZE}
Epochs: {EPOCHS}
Dataset: MNIST
Device: CPU

## Test accuracy

{accuracies}

## Weight statistics

Maximum absolute W1: {np.abs(W1).max():.6f}
Maximum absolute W2: {np.abs(W2).max():.6f}

## Bias statistics

Maximum absolute b1: {np.abs(b1).max():.6f}
Maximum absolute b2: {np.abs(b2).max():.6f}

## Hidden activation percentiles

99th percentile: {activation_percentiles[0]:.6f}
99.9th percentile: {activation_percentiles[1]:.6f}
Maximum: {activation_percentiles[2]:.6f}

## Logit range

Minimum: {logits.min():.6f}
Maximum: {logits.max():.6f}
"""

stats_path = DOCS_DIR / "day9_stats.md"

stats_path.write_text(stats, encoding="utf-8")

print(stats)


# --------------------------------------------------
# 11. Save reference model checkpoint
# --------------------------------------------------

torch.save(
    {
        "model_state_dict": model.state_dict(),
        "architecture": "784-64-10",
        "epochs": EPOCHS,
        "seed": 0,
        "test_accuracy": accuracies[0]
    },
    MODEL_DIR / "mnist_mlp.pth"
)


# --------------------------------------------------
# 12. Create ZIP archive
# --------------------------------------------------

shutil.make_archive(
    str(PROJECT_ROOT / "day9"),
    "zip",
    root_dir=PROJECT_ROOT,
    base_dir="model"
)

print("\nDay 9 completed successfully.")
print("Exported files:", MODEL_DIR)
print("Statistics:", stats_path)
print("ZIP archive:", PROJECT_ROOT / "day9.zip")