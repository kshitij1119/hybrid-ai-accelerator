# Day 20 - Activation Buffer Double-Buffer Controller

## Architecture
- Two physical activation banks.
- Active bank supplies the compute subsystem.
- Fill bank receives the next activation tile.
- Fill bank is always the complement of active bank.

## Safe Swap Conditions
A swap occurs when:
- swap_req = 1
- fill_complete = 1
- compute_done = 1

## Outputs
- active_bank: current compute bank
- fill_bank: current write bank
- swap_ack: one-cycle acknowledgement
- swap_count: successful swap counter

## Verification
All 8 testbench cases passed:
1. Initial bank ownership.
2. Incomplete fill blocks swap.
3. Active computation blocks swap.
4. First safe swap.
5. Single-cycle acknowledgement.
6. Second safe swap.
7. Swap counter.
8. Invalid request rejection.

Two successful swaps verified.

## Limitation
The current interface expects swap_req to be a one-cycle pulse.
Completion signals are trusted inputs; write counts and computation
progress are not independently tracked by this module.
