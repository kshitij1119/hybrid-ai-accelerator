# Verification Results

## Summary

The accelerator has progressed beyond software-only vector generation. RTL modules and the integrated streaming datapath have been exercised in simulation, including an end-to-end MNIST inference testbench.

The automated MNIST subset run reported:

| Metric | Result |
|---|---:|
| Images attempted | 100 |
| Images verified | 100 |
| Failed images | 0 |
| Script/runtime errors | 0 |
| Subset verification rate | 100% |

These results were reported from the Windows run of scripts/run_mnist_validation.ps1. They describe testbench verification on the selected 100 images, not 100% classification accuracy across MNIST.

## What the end-to-end test checks

For each selected image, the validation flow:
1. Exports the image's quantized input, first-layer weights, biases, and expected reference values.
2. Simulates first-layer K-tile execution through the RTL accelerator.
3. Checks first-layer post-processed hidden activations against the generated expected values.
4. Supplies the verified hidden activations to the second-layer RTL execution.
5. Checks second-layer accumulator and post-processed output values against the Python reference.
6. Compares the final predicted class with the expected label.

The testbench is hardware/tb/mnist_end_to_end_tb.v; the automation entry point is scripts/run_mnist_validation.ps1.

## Other simulation coverage

The repository also contains focused testbenches and verification records for:
- Signed MAC arithmetic and active/shadow PE weights.
- 4×4 weight-stationary systolic-array operation.
- Activation, weight, and accumulator buffers and their controllers.
- K-tile accumulation, including seeded partial sums.
- Four-lane SIMD fixed-point post-processing.
- Streaming accelerator integration and back-to-back jobs.

See the individual verification notes in this directory for block-level details.

## Reproduction

From the repository root in Windows PowerShell:

    . "C:\oss-cad-suite\oss-cad-suite\environment.ps1"
    powershell -ExecutionPolicy Bypass -File scripts\run_mnist_validation.ps1

The script creates local logs and a CSV summary in logs\mnist_100\. Those generated files are excluded from version control; rerun the script to regenerate them.

## Interpretation and limitations

- A 100/100 testbench pass rate means all checks in this selected subset passed. It is not the MNIST model's accuracy metric.
- The software reference model reports 97.40% FP32 accuracy and 97.37% INT8 bit-exact accuracy on its evaluation set. Those are software results, not an independently measured full-dataset RTL accuracy result.
- This is functional RTL simulation evidence. It does not establish FPGA functionality, timing closure, maximum clock frequency, resource utilization, power, or performance improvement.
- Full 10,000-image RTL test-set validation has not been reported as completed.
- FPGA synthesis, implementation, bitstream generation, and physical-board validation remain outstanding.

All performance and FPGA claims should be updated only after corresponding tool reports or board measurements are available.
