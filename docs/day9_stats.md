# Day 9 - MNIST Training Statistics

## Training configuration

- Architecture: 784 -> 64 -> 10
- Optimizer: Adam
- Learning rate: 0.001
- Batch size: 128
- Epochs: 10
- Dataset: MNIST (60,000 training / 10,000 test images)
- Input preprocessing: ToTensor(), pixel values in [0, 1]
- Device: CPU

## Test accuracy

| Seed | Test accuracy |
|---|---:|
| 0 | 97.40% |
| 1 | 97.41% |
| 2 | 97.19% |
| Mean | 97.33% |

Seed 0 is the fixed FP32 reference model for subsequent quantization work.

## Weight statistics

| Parameter | Maximum absolute value |
|---|---:|
| W1 (64 x 784) | 0.799470 |
| W2 (10 x 64) | 1.165160 |

## Bias statistics

| Parameter | Maximum absolute value |
|---|---:|
| b1 (64) | 0.282452 |
| b2 (10) | 0.197619 |

## Hidden activation percentiles

| Statistic | Value |
|---|---:|
| 99th percentile | 7.711145 |
| 99.9th percentile | 10.745461 |
| Maximum | 17.462786 |

## Logit range

- Minimum: -35.465797
- Maximum: 23.452272

## Notes

- The three-seed results show a 0.22 percentage-point spread between the highest and lowest test accuracies.
- The FP32 seed-0 model is the baseline for Day 10 post-training quantization.
- Activation percentiles and extrema are recorded to inform quantization-scale selection; the scale will be validated empirically rather than chosen from these statistics alone.
- Test images and labels are exported by the training script for repeatable software/RTL comparisons.
