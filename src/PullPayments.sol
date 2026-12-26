// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @dev Each application keeps its own ledger. Only the credited address can pull its ETH.
abstract contract PullPayments is ReentrancyGuard {
    address public immutable treasury = 0x293a101C65A367263141E0F354f1c6fCD190CEf3;
    mapping(address account => uint256 weiOwed) public pendingWithdrawals;

    error IncorrectFee();
    error NothingToClaim();
    error PaymentFailed();

    event EarningsClaimed(address indexed account, uint256 amount);

    function claimEarnings() external nonReentrant {
        uint256 amount = pendingWithdrawals[msg.sender];
        if (amount == 0) revert NothingToClaim();

        delete pendingWithdrawals[msg.sender];
        emit EarningsClaimed(msg.sender, amount);
        (bool success,) = payable(msg.sender).call{value: amount}("");
        if (!success) revert PaymentFailed();
    }
}
