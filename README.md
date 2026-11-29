# NeuralGuard

A small neural network that runs inside a Reactive contract. It watches Transfer events of a test token on
Ethereum Sepolia, scores each transfer, and when the score is positive Reactive Network calls the token back
on Sepolia and freezes the sender.

Loop: Sepolia `Transfer` -> Reactive Network (Lasna) `NeuralGuard.react()` runs the network -> callback -> `GuardToken.flagAccount()` -> sender frozen.

The network is part of the running system: the score is computed on-chain inside `react()`, with integer math only.

## The network
Inputs (all measured per sender, from on-chain events):
1. Transfer size compared with the sender's running average, in powers of two (0 to 12).
2. Number of transfers by this sender within the last 5 origin blocks (1 to 8).
3. 1 if the recipient is new to this sender, else 0.

Layout: 3 inputs, 4 ReLU units, 1 output (flag if the output is above 0). Weights are in `src/NeuralGuard.sol` and `weights.json`.
The weights come from `train.py`, which trains on SYNTHETIC labelled data generated in that script. Accuracy on a held-out
synthetic set is 97.9%. That number says nothing about real-world accuracy; there is no real attack data behind it.
On-chain scores were checked against the Python calculation for all 208 input combinations: 0 differences.

## Deployed (testnets)
- NeuralGuard, Reactive Lasna (chain 5318007): 0x5797aDAd0A06aA54368b0b5186D75d2F0A8F8B6E
- GuardToken, Ethereum Sepolia: 0x5b65E25A3684Aec93eA54a4BA31562C041396b29
- Sepolia callback proxy used: 0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4

## Test results (30 Nov 2026, real transactions)
Full loop for one flagged transfer:
- Sepolia transfer of 400 GRD (new recipient, about 400 times the sender's previous 1 GRD transfer): 0xea8e1370eef36bc7d838ec4e1226036f8854e0537167103ed87644bdb8fedf18
- Reactive transaction that scored it (octaves 12, burst 1, new recipient, score +437): 0xce619d255922f4a10b1842e1e878b8e2d6c6e63ba47dcab828eba21f2d8c3d34
- Sepolia callback that froze the sender (24 seconds after the transfer, two Sepolia blocks): 0xaf16f1c40ed60dadff1ebc71250943e5b31b48d57992fda8ce91424fc7bb4ffa
- A later transfer from the frozen wallet reverted with "sender frozen by guard".

Normal behaviour that was not flagged:
- A wallet sending 5 GRD, then 5 GRD again 36 seconds later: scores -499 and -652.
- The same kind of wallet sending 3 payments of 5 GRD to 3 new recipients within about 25 seconds: scores -499, -435, -305.

Checks run against the deployed contracts:
- `flagAccount` called by a stranger, or by the proxy with a wrong sender address: reverts. `unfreeze`, `react`, `setRecipient` called by a stranger: revert.
- `react` simulated with an out-of-order block number, zero amount, a mint, a wrong contract, a wrong chain, a wrong topic count and empty data: no reverts.

## Known limits
- A sender's first transfer is compared with itself, so a drain as the very first transfer is not caught.
- Five or more transfers to new recipients within 5 blocks are flagged even at normal size. Splitting a drain into many small transfers, or using many wallets, gets around this.
- Tiny model, one token, one chain pair. It is a demo of the pattern, not a security product.
- `mint` on the token is open (max 1000 per call) because it is a test token. The token implements `transfer` only, no approvals. The owner can unfreeze.
- Reactive contracts and callback targets must be funded. A guard that runs out of funds goes into debt and stops receiving events until `coverDebt()` is called.

## Build notes
The contracts import the Reactive Omni library from `../omni/src/...` (repo `Reactive-Network/reactive-lib-omni`, cloned next to `src/` as `omni/`). It is not copied into this repo. Solidity 0.8.29, EVM version cancun.
`train.py` needs Python 3 and numpy. Run `python3 train.py` to regenerate the weights.
