// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {PlaneSoundBinder as Binder} from "../src/PlaneSoundBinder.sol";
import {PullPayments} from "../src/PullPayments.sol";
import {StdStorage, stdStorage} from "forge-std/Test.sol";
import {BinderFixture} from "./BinderFixture.sol";

contract PlaneSoundBinderTest is BinderFixture {
    using stdStorage for StdStorage;

    function testConfiguration() public view {
        assertEq(binder.BIND_FEE(), BIND);
        assertEq(binder.planeArtNFT(), address(art));
        assertEq(binder.planeLevelCascade(), address(level));
        assertEq(address(binder.soundNFT()), address(sound));
        assertEq(binder.treasury(), TREASURY);
    }

    function testRejectMissingOrAliasedCollections() public {
        address s = address(sound);
        address a = address(art);
        address l = address(level);
        vm.expectRevert(Binder.InvalidCollection.selector);
        new Binder(address(0), a, l);
        vm.expectRevert(Binder.InvalidCollection.selector);
        new Binder(s, address(0), l);
        vm.expectRevert(Binder.InvalidCollection.selector);
        new Binder(s, a, address(0));
        vm.expectRevert(Binder.InvalidCollection.selector);
        new Binder(s, a, a);
        vm.expectRevert(Binder.InvalidCollection.selector);
        new Binder(s, s, l);
        vm.expectRevert(Binder.InvalidCollection.selector);
        new Binder(s, a, s);
    }

    function testBindSplitEventAndClaims() public {
        vm.prank(COMPOSER);
        sound.transferFrom(COMPOSER, HOLDER, 1);
        vm.expectEmit(true, true, true, true, address(binder));
        emit Binder.SoundBound(address(art), 1, 1, PLAYER);
        _bind(address(art), 1);
        assertEq(binder.boundSound(address(art), 1), 1);
        assertEq(binder.boundSound(address(level), 1), 0);
        assertEq(address(binder).balance, BIND);
        assertEq(binder.pendingWithdrawals(PLAYER), 0);
        assertEq(binder.pendingWithdrawals(HOLDER), 800_000_000_000_000);
        assertEq(binder.pendingWithdrawals(COMPOSER), 100_000_000_000_000);
        assertEq(binder.pendingWithdrawals(TREASURY), 100_000_000_000_000);
        assertEq(sound.pendingWithdrawals(TREASURY), MINT);
        vm.expectRevert(PullPayments.NothingToClaim.selector);
        vm.prank(PLAYER);
        binder.claimEarnings();
        _claim(COMPOSER, BIND / 10);
        _claim(TREASURY, BIND / 10);
        _claim(HOLDER, BIND * 8 / 10);
        assertEq(address(binder).balance, 0);
        vm.expectRevert(PullPayments.NothingToClaim.selector);
        vm.prank(HOLDER);
        binder.claimEarnings();
    }

    function testApprovalsAndOutsidersCannotBindOrClear() public {
        _bind(address(art), 1);
        vm.startPrank(PLAYER);
        art.approve(HOLDER, 1);
        art.setApprovalForAll(COMPOSER, true);
        vm.stopPrank();
        address[3] memory others = [HOLDER, COMPOSER, TREASURY];
        for (uint256 i; i < others.length; ++i) {
            vm.deal(others[i], BIND);
            vm.startPrank(others[i]);
            vm.expectRevert(Binder.NotPlaneOwner.selector);
            binder.bindSound{value: BIND}(address(art), 1, 1);
            vm.expectRevert(Binder.NotPlaneOwner.selector);
            binder.clearSound(address(art), 1);
            vm.stopPrank();
        }
        assertEq(address(binder).balance, BIND);
        assertEq(binder.boundSound(address(art), 1), 1);
    }

    function testRebindTransferAndClearArePerPlane() public {
        _mint(_world(2));
        _bind(address(art), 1);
        _bind(address(level), 1);
        _bind(address(art), 2);
        _seedPlane(art, 2, PLAYER);
        vm.startPrank(PLAYER);
        binder.bindSound{value: BIND}(address(art), 2, 1);
        art.transferFrom(PLAYER, HOLDER, 1);
        assertEq(binder.boundSound(address(art), 1), 2);
        vm.expectRevert(Binder.NotPlaneOwner.selector);
        binder.bindSound{value: BIND}(address(art), 1, 1);
        vm.expectRevert(Binder.NotPlaneOwner.selector);
        binder.clearSound(address(art), 1);
        vm.stopPrank();

        vm.startPrank(HOLDER);
        vm.expectEmit(true, true, true, true, address(binder));
        emit Binder.SoundCleared(address(art), 1, 2, HOLDER);
        binder.clearSound(address(art), 1);
        vm.expectRevert(Binder.NoBinding.selector);
        binder.clearSound(address(art), 1);
        assertEq(binder.boundSound(address(art), 1), 0);
        assertEq(binder.boundSound(address(level), 1), 1);
        assertEq(binder.boundSound(address(art), 2), 1);
        assertEq(address(binder).balance, 4 * BIND);
        binder.bindSound{value: BIND}(address(art), 1, 1);
        vm.stopPrank();
        assertEq(binder.pendingWithdrawals(COMPOSER), 5 * BIND * 9 / 10);
        assertEq(binder.pendingWithdrawals(TREASURY), 5 * BIND / 10);
    }

    function testRejectUnknownTargetsAndMissingIds() public {
        vm.startPrank(PLAYER);
        vm.expectRevert(Binder.InvalidCollection.selector);
        binder.bindSound{value: BIND}(address(sound), 1, 1);
        vm.expectRevert(Binder.InvalidCollection.selector);
        binder.clearSound(address(sound), 1);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 2));
        binder.bindSound{value: BIND}(address(art), 2, 1);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 2));
        binder.bindSound{value: BIND}(address(level), 1, 2);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 0));
        binder.bindSound{value: BIND}(address(art), 1, 0);
        vm.stopPrank();
        assertEq(address(binder).balance, 0);
        assertEq(binder.boundSound(address(art), 1), 0);
    }

    function testInvalidSoundRecipientCannotReplaceAnExistingBinding() public {
        _bind(address(art), 1);
        _mint(_world(2));
        // Damage a local recipe's provenance to exercise the binder's defensive check.
        stdstore.target(address(sound)).sig(sound.creatorOf.selector).with_key(2).checked_write(address(0));
        vm.expectRevert(Binder.InvalidSound.selector);
        _bind(address(art), 2);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 3));
        _bind(address(art), 3);
        assertEq(binder.boundSound(address(art), 1), 1);
        assertEq(binder.pendingWithdrawals(address(0)), 0);
        assertEq(address(binder).balance, BIND);
    }

    function testRejectUnderAndOverpayment() public {
        vm.startPrank(PLAYER);
        vm.expectRevert(PullPayments.IncorrectFee.selector);
        binder.bindSound(address(art), 1, 1);
        vm.expectRevert(PullPayments.IncorrectFee.selector);
        binder.bindSound{value: BIND - 1}(address(art), 1, 1);
        vm.expectRevert(PullPayments.IncorrectFee.selector);
        binder.bindSound{value: BIND + 1}(address(art), 1, 1);
        vm.stopPrank();
        assertEq(binder.boundSound(address(art), 1), 0);
        assertEq(address(binder).balance, 0);
    }

    function testAllRecipientsCanCoincide() public {
        vm.deal(TREASURY, MINT);
        vm.prank(TREASURY);
        uint256 id = sound.mintSoundWorld{value: MINT}(_world(2));
        _bind(address(level), id);
        _claim(TREASURY, BIND);
        assertEq(address(binder).balance, 0);
    }

    function testGasFirstBindingWithThreeDistinctPayees() public {
        vm.prank(COMPOSER);
        sound.transferFrom(COMPOSER, HOLDER, 1);
        vm.cool(address(art));
        vm.cool(address(sound));
        vm.cool(address(binder));
        vm.prank(PLAYER);
        uint256 beforeCall = gasleft();
        binder.bindSound{value: BIND}(address(art), 1, 1);
        uint256 spent = beforeCall - gasleft();
        emit log_named_uint("First bind including caller overhead", spent);
        assertLt(spent, 200_000);
        assertEq(binder.boundSound(address(art), 1), 1);
    }

    function testDirectDepositsRejected() public {
        vm.startPrank(PLAYER);
        (bool paidSound,) = address(sound).call{value: MINT}("");
        (bool paidBinder,) = address(binder).call{value: BIND}("");
        vm.stopPrank();
        assertFalse(paidSound);
        assertFalse(paidBinder);
        assertEq(address(sound).balance, MINT);
        assertEq(address(binder).balance, 0);
    }

    function testFuzzHolderChangesAndInterleavedClaims(uint32 sequence, uint16 claimMask) public {
        address[4] memory accounts = [COMPOSER, HOLDER, PLAYER, TREASURY];
        uint256[4] memory owed;
        address current = COMPOSER;
        for (uint256 i; i < 16; ++i) {
            uint256 next = (sequence >> (2 * i)) & 3;
            vm.prank(current);
            sound.transferFrom(current, accounts[next], 1);
            current = accounts[next];
            _bind(i % 2 == 0 ? address(art) : address(level), 1);
            owed[next] += 0.0008 ether;
            owed[0] += 0.0001 ether;
            owed[3] += 0.0001 ether;
            if ((claimMask >> i) & 1 == 1) {
                _claim(current, owed[next]);
                owed[next] = 0;
            }
            assertEq(address(binder).balance, owed[0] + owed[1] + owed[2] + owed[3]);
            for (uint256 j; j < 4; ++j) {
                assertEq(binder.pendingWithdrawals(accounts[j]), owed[j]);
            }
        }
        for (uint256 j; j < 4; ++j) {
            if (owed[j] != 0) _claim(accounts[j], owed[j]);
        }
        assertEq(address(binder).balance, 0);
    }
}
