// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;
import { IPayable } from "../omni/src/interfaces/IPayable.sol";
import { AbstractCallback } from "../omni/src/base/AbstractCallback.sol";

/// Minimal test token on Sepolia (transfer only, no approvals). Accounts flagged by the Reactive neural-net guard are frozen.
contract GuardToken is AbstractCallback {
    string public constant name = "Guard Test Token";
    string public constant symbol = "GRD";
    uint8 public constant decimals = 18;
    uint256 public totalSupply;
    address public owner;
    mapping(address => uint256) public balanceOf;
    mapping(address => bool) public frozen;
    event Transfer(address indexed from, address indexed to, uint256 value);
    event Frozen(address indexed account, uint256 score, uint256 amount);
    event Unfrozen(address indexed account);

    constructor(IPayable proxy, address guard) payable AbstractCallback(proxy, guard) { owner = msg.sender; }

    function mint(address to, uint256 amt) external {
        require(msg.sender == owner || amt <= 1000 ether, "cap");
        totalSupply += amt; balanceOf[to] += amt; emit Transfer(address(0), to, amt);
    }
    function transfer(address to, uint256 amt) external returns (bool) {
        require(!frozen[msg.sender], "sender frozen by guard");
        balanceOf[msg.sender] -= amt; balanceOf[to] += amt;
        emit Transfer(msg.sender, to, amt); return true;
    }
    /// Called by the Reactive callback proxy (first arg is overwritten with the guard's address).
    function flagAccount(address guard, address account, uint256 score, uint256 amount)
        external onlyServiceProvider onlyCallbackSender(guard)
    {
        frozen[account] = true; emit Frozen(account, score, amount);
    }
    function unfreeze(address account) external {
        require(msg.sender == owner, "owner");
        frozen[account] = false; emit Unfrozen(account);
    }
    function coverDebt() external { _coverDebt(); }
}
