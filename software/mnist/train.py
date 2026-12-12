import random
import shutil
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
from torchvision import datasets, transforms
from torch.utils.data import DataLoader


# --------------------------------------------------
# Configuration
# --------------------------------------------------

SEEDS = (0, 1, 2)
EPOCHS = 10
BATCH_SIZE = 128
LEARNING_RATE = 1e-3

PROJECT_ROOT = Path(__file__).resolve().parents[2]
DATA_DIR = PROJECT_ROOT / "data"
MODEL_DIR = PROJECT_ROOT / "model"
DOCS_DIR = PROJECT_ROOT / "docs"

MODEL_DIR.mkdir(parents=True, exist_ok=True)
DOCS_DIR.mkdir(parents=True, exist_ok=True)

DEVICE = torch.device("cpu")


# --------------------------------------------------
# Dataset: MNIST, pixels scaled to [0, 1]
# --------------------------------------------------

transform = transforms.ToTensor()

train_dataset = datasets.MNIST(
    root=DATA_DIR, train=True, download=True, transform=transform
)
test_dataset = datasets.MNIST(
    root=DATA_DIR, train=False, download=True, transform=transform
)

test_loader = DataLoader(
    test_dataset, batch_size=1000, shuffle=False, num_workers=0
)


# --------------------------------------------------
# Model: 784 -> 64 -> 10
# --------------------------------------------------

class MNISTMLP(nn.Module):
    def __init__(self):
        super().__init__()
        self.network = nn.Sequential(
            nn.Flatten(),
            nn.Linear(784, 64),
            nn.ReLU(),
            nn.Linear(64, 10),
        )

    def forward(self, x):
        return self.network(x)


def run(seed: int, epochs: int = EPOCHS):
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)

    train_loader = DataLoader(
        train_dataset,
        batch_size=BATCH_SIZE,
        shuffle=True,
        num_workers=0,
    )

    model = MNISTMLP().to(DEVICE)
    optimizer = torch.optim.Adam(model.parameters(), lr=LEARNING_RATE)
    loss_function = nn.CrossEntropyLoss()

    for epoch in range(epochs):
        model.train()
        total_loss = 0.0

        for images, labels in train_loader:
            images, labels = images.to(DEVICE), labels.to(DEVICE)

            optimizer.zero_grad()
            loss = loss_function(model(images), labels)
            loss.backward()
            optimizer.step()

            total_loss += loss.item()

        print(
            f"seed={seed} epoch={epoch + 1}/{epochs} "
            f"loss={total_loss / len(train_loader):.4f}"
        )

    model.eval()
    correct = 0
    total = 0

    with torch.no_grad():
        for images, labels in test_loader:
            predictions = model(images).argmax(dim=1)
            correct += (predictions == labels).sum().item()
            total += labels.size(0)

    accuracy = correct / total
    print(f"seed {seed}: test accuracy {accuracy:.4f}")
    return model, accuracy


def main():
    print(f"Device: {DEVICE}")
    print(f"Training samples: {len(train_dataset)}")
    print(f"Testing samples: {len(test_dataset)}")

    models = {}
    accuracies = {}

    for seed in SEEDS:
        models[seed], accuracies[seed] = run(seed)

    # Seed 0 is the fixed FP32 reference for subsequent quantization work.
    model = models[0]
    W1 = model.network[1].weight.detach().cpu().numpy()
    b1 = model.network[1].bias.detach().cpu().numpy()
    W2 = model.network[3].weight.detach().cpu().numpy()
    b2 = model.network[3].bias.detach().cpu().numpy()

    np.savez(
        MODEL_DIR / "mlp_fp32.npz",
        W1=W1, b1=b1, W2=W2, b2=b2
    )

    np.save(
        MODEL_DIR / "test_images_u8.npy",
        test_dataset.data.numpy()
    )
    np.save(
        MODEL_DIR / "test_labels.npy",
        test_dataset.targets.numpy()
    )

    # Collect activation and output-logit statistics from the seed-0 model.
    images = test_dataset.data.float().div(255).view(-1, 784)

    model.eval()
    with torch.no_grad():
        hidden = torch.relu(model.network[1](images))
        logits = model.network[3](hidden)

    hidden_np = hidden.cpu().numpy()
    logits_np = logits.cpu().numpy()
    percentiles = np.percentile(hidden_np, [99, 99.9, 100])

    stats = f"""# Day 9 - MNIST Training Statistics

## Training configuration

- Architecture: 784 -> 64 -> 10
- Optimizer: Adam
- Learning rate: {LEARNING_RATE}
- Batch size: {BATCH_SIZE}
- Epochs: {EPOCHS}
- Dataset: MNIST (60,000 training / 10,000 test images)
- Input preprocessing: ToTensor(), pixel values in [0, 1]
- Device: {DEVICE}

## Test accuracy

{accuracies}

## Weight statistics

- Maximum absolute W1: {np.abs(W1).max():.6f}
- Maximum absolute W2: {np.abs(W2).max():.6f}

## Bias statistics

- Maximum absolute b1: {np.abs(b1).max():.6f}
- Maximum absolute b2: {np.abs(b2).max():.6f}

## Hidden activation percentiles

- 99th percentile: {percentiles[0]:.6f}
- 99.9th percentile: {percentiles[1]:.6f}
- Maximum: {percentiles[2]:.6f}

## Logit range

- Minimum: {logits_np.min():.6f}
- Maximum: {logits_np.max():.6f}

Seed 0 is the fixed FP32 reference model for Day 10 quantization.
"""

    (DOCS_DIR / "day9_stats.md").write_text(stats, encoding="utf-8")

    torch.save(
        {
            "model_state_dict": model.state_dict(),
            "architecture": "784-64-10",
            "epochs": EPOCHS,
            "seed": 0,
            "test_accuracy": accuracies[0],
        },
        MODEL_DIR / "mnist_mlp.pth",
    )

    archive_path = shutil.make_archive(
        str(PROJECT_ROOT / "day9"), "zip",
        root_dir=PROJECT_ROOT, base_dir="model"
    )

    print("\nDay 9 complete.")
    print(f"Model artifacts: {MODEL_DIR}")
    print(f"Statistics: {DOCS_DIR / 'day9_stats.md'}")
    print(f"Archive: {archive_path}")


if __name__ == "__main__":
    main()
