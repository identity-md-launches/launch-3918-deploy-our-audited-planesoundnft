// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {PlaneSoundNFT as Sound} from "../src/PlaneSoundNFT.sol";
import {PullPayments} from "../src/PullPayments.sol";
import {BinderFixture} from "./BinderFixture.sol";

contract ClaimReceiver {
    bool public reject;
    bool public sawZeroCredit;
    bytes4 public nestedError;

    function setReject(bool value) external {
        reject = value;
    }

    function claim(PullPayments ledger) external {
        ledger.claimEarnings();
    }

    receive() external payable {
        if (reject) revert();
        PullPayments ledger = PullPayments(msg.sender);
        sawZeroCredit = ledger.pendingWithdrawals(address(this)) == 0;
        try ledger.claimEarnings() {}
        catch (bytes memory data) {
            nestedError = bytes4(data);
        }
    }
}

contract MintReceiver is IERC721Receiver {
    error Refused();

    bool public reject;
    bool public complete;
    bytes4 public nestedError;

    function mint(Sound sound, Sound.SoundWorldInput memory w, bool refuse) external payable {
        reject = refuse;
        sound.mintSoundWorld{value: sound.MINT_FEE()}(w);
    }

    function onERC721Received(address, address, uint256 tokenId, bytes calldata) external returns (bytes4) {
        if (reject) revert Refused();
        Sound sound = Sound(msg.sender);
        Sound.SoundWorldInput memory w = sound.soundWorld(tokenId);
        complete = sound.recipeClaimed(keccak256(abi.encode(w))) && sound.ownerOf(tokenId) == address(this)
            && sound.creatorOf(tokenId) == address(this) && sound.totalSupply() == tokenId
            && sound.pendingWithdrawals(sound.treasury()) == tokenId * sound.MINT_FEE();
        ++w.epoch;
        try sound.mintSoundWorld{value: sound.MINT_FEE()}(w) {}
        catch (bytes memory data) {
            nestedError = bytes4(data);
        }
        return IERC721Receiver.onERC721Received.selector;
    }
}

contract ReceiversTest is BinderFixture {
    function testRejectingMintHookRollsBackRecipeAndCreditThenSafeRetry() public {
        MintReceiver receiver = new MintReceiver();
        Sound.SoundWorldInput memory w = _world(2);
        bytes32 hash = keccak256(abi.encode(w));
        vm.expectRevert(MintReceiver.Refused.selector);
        receiver.mint{value: MINT}(sound, w, true);
        assertFalse(sound.recipeClaimed(hash));
        assertEq(sound.creatorOf(2), address(0));
        assertEq(sound.recipeHashOf(2), bytes32(0));
        assertEq(sound.totalSupply(), 1);
        assertEq(sound.pendingWithdrawals(TREASURY), MINT);
        assertEq(address(sound).balance, MINT);

        receiver.mint{value: 2 * MINT}(sound, w, false);
        assertTrue(receiver.complete());
        assertEq(receiver.nestedError(), ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        assertEq(sound.ownerOf(2), address(receiver));
        assertEq(sound.totalSupply(), 2);
        assertEq(address(sound).balance, 2 * MINT);
    }

    function testRejectingHolderDoesNotBlockBindOrOtherClaims() public {
        ClaimReceiver receiver = new ClaimReceiver();
        receiver.setReject(true);
        vm.prank(COMPOSER);
        sound.transferFrom(COMPOSER, address(receiver), 1);
        _bind(address(art), 1);
        assertEq(address(receiver).balance, 0);
        vm.expectRevert(PullPayments.PaymentFailed.selector);
        receiver.claim(binder);
        assertEq(binder.pendingWithdrawals(address(receiver)), 0.0008 ether);
        _claim(COMPOSER, 0.0001 ether);
        _claim(TREASURY, 0.0001 ether);
        assertEq(address(binder).balance, 0.0008 ether);
        _retry(receiver, binder, 0.0008 ether);
    }

    function testRejectingTreasuryIsolatedOnBothLedgers() public {
        // Simulate the specified treasury behaving as a contract without changing the production constructor.
        vm.etch(TREASURY, type(ClaimReceiver).runtimeCode);
        ClaimReceiver treasury = ClaimReceiver(payable(TREASURY));
        treasury.setReject(true);
        _mint(_world(2));
        _bind(address(level), 2);
        assertEq(TREASURY.balance, 0);
        vm.expectRevert(PullPayments.PaymentFailed.selector);
        treasury.claim(sound);
        vm.expectRevert(PullPayments.PaymentFailed.selector);
        treasury.claim(binder);
        assertEq(sound.pendingWithdrawals(TREASURY), 2 * MINT);
        assertEq(binder.pendingWithdrawals(TREASURY), BIND / 10);
        _claim(COMPOSER, 0.0009 ether);
        _retry(treasury, sound, 2 * MINT);
        _retry(treasury, binder, BIND / 10);
    }

    function _retry(ClaimReceiver receiver, PullPayments ledger, uint256 amount) private {
        uint256 beforeBalance = address(receiver).balance;
        receiver.setReject(false);
        vm.expectEmit(true, false, false, true, address(ledger));
        emit PullPayments.EarningsClaimed(address(receiver), amount);
        receiver.claim(ledger);
        assertTrue(receiver.sawZeroCredit());
        assertEq(receiver.nestedError(), ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        assertEq(address(receiver).balance - beforeBalance, amount);
        assertEq(address(ledger).balance, 0);
        assertEq(ledger.pendingWithdrawals(address(receiver)), 0);
    }
}
