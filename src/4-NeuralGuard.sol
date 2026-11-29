// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;
import { ISystemContract } from "../omni/src/interfaces/ISystemContract.sol";
import { IReactive } from "../omni/src/interfaces/IReactive.sol";
import { AbstractReactive } from "../omni/src/base/AbstractReactive.sol";

/// Reactive contract on Reactive Network (Lasna). Watches Transfer events of GuardToken on Sepolia,
/// scores each with a tiny integer neural net (3 inputs, 4 ReLU units, 1 output) and, if the score
/// is positive, requests a callback that freezes the sender on the token.
contract NeuralGuard is AbstractReactive {
    uint256 private constant TRANSFER_TOPIC = 0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef;
    uint64 private constant GAS_LIMIT = 900000;
    uint256 public immutable originChainId;
    address public immutable token;
    address public immutable deployer;
    address public recipient;
    uint256 public decisions; uint256 public flags;

    struct S { uint256 mean; uint64 lastBlock; uint32 burst; }
    mapping(address => S) public state;
    mapping(address => mapping(address => bool)) private seen;

    int256[3][4] private W1 = [[int256(6),7,-2],[int256(0),-2,-16],[int256(2),0,-13],[int256(-3),-4,-9]];
    int256[4] private B1 = [int256(-40),12,-1,37];
    int256[4] private W2 = [int256(22),-3,-7,-16];
    int256 private constant B2 = -307;

    event Scored(address indexed sender, uint256 octaves, uint256 burst, uint256 isNew, int256 score, bool flagged);

    constructor(uint256 chain_, address token_) payable {
        originChainId = chain_; token = token_; deployer = msg.sender;
        SYSTEM.subscribe(chain_, token_, TRANSFER_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
    }
    function setRecipient(address r) external { require(msg.sender == deployer && recipient == address(0), "once"); recipient = r; }
    function coverDebt() external { _coverDebt(); }

    function bitlen(uint256 x) internal pure returns (uint256 n) { while (x > 0) { n++; x >>= 1; } }

    function score(uint256 a, uint256 b, uint256 c) public view returns (int256 out) {
        int256[3] memory x = [int256(a), int256(b), int256(c)];
        out = B2;
        for (uint256 j = 0; j < 4; j++) {
            int256 h = B1[j];
            for (uint256 i = 0; i < 3; i++) h += x[i] * W1[j][i];
            if (h > 0) out += h * W2[j];
        }
    }

    function react(IReactive.LogRecord calldata log_) external onlySystem {
        if (log_.chainId != originChainId || log_.contractAddress != token || log_.topic0 != TRANSFER_TOPIC || log_.opCode != 3 || log_.data.length != 32) return;
        address from = address(uint160(log_.topic1));
        address to = address(uint160(log_.topic2));
        if (from == address(0)) return; // mints are not scored
        uint256 amt = abi.decode(log_.data, (uint256));
        S storage s = state[from];
        uint256 mean = s.mean == 0 ? amt : s.mean;
        int256 oct = int256(bitlen(amt)) - int256(bitlen(mean)) + 4;
        if (oct < 0) oct = 0;
        if (oct > 12) oct = 12;
        uint32 burst = (s.lastBlock != 0 && log_.blockNumber >= s.lastBlock && log_.blockNumber - s.lastBlock <= 5) ? s.burst + 1 : 1;
        if (burst > 8) burst = 8;
        uint256 isNew = seen[from][to] ? 0 : 1;
        int256 sc = score(uint256(oct), burst, isNew);
        s.mean = (mean * 7 + amt) / 8; if (log_.blockNumber >= s.lastBlock) s.lastBlock = uint64(log_.blockNumber); s.burst = burst;
        seen[from][to] = true;
        decisions++;
        bool flag = sc > 0 && recipient != address(0);
        emit Scored(from, uint256(oct), burst, isNew, sc, flag);
        if (flag) {
            flags++;
            SYSTEM.requestCallbackV_1_0(ISystemContract.CallbackConfiguration_V_1_0({
                chainId: originChainId, recipient: recipient, gasLimit: GAS_LIMIT,
                payload: abi.encodeWithSignature("flagAccount(address,address,uint256,uint256)", address(0), from, uint256(sc), amt)
            }));
        }
    }
}
