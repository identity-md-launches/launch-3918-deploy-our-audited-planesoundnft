// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {PlaneSoundBinder as Binder} from "src/PlaneSoundBinder.sol";
import {PullPayments} from "src/PullPayments.sol";
import {MainnetPlanes} from "./fixtures/MainnetPlanes.sol";
import {SoundFixture} from "./SoundFixture.sol";
import {WalletGas} from "./properties/WalletGas.sol";

/// @dev Runs offline by default. To replay against actual collection and treasury state,
/// select just MainnetSettlementTest on an Ethereum fork at block 26,716,354.
contract MainnetSettlementTest is SoundFixture, MainnetPlanes, WalletGas {
    Binder private binder;
    uint256 private priorMintBalance;
    uint256 private priorBindBalance;

    function setUp() public override {
        uint256 nonce = vm.getNonce(address(this));
        address nftAddress = vm.computeCreateAddress(address(this), nonce);
        address binderAddress = vm.computeCreateAddress(address(this), nonce + 1);
        if (isFork()) {
            assertEq(block.chainid, 1);
            assertEq(block.number, 26_716_354);
            _checkCollectionCode();
        } else {
            _loadCollections();
            for (uint256 i = 1; i <= 4; ++i) {
                _seedPlane(art, i, TREASURY);
            }
            vm.deal(TREASURY, 2 * BIND);
            // Future deployment addresses can already hold ETH. Make both cases
            // nonzero even on a completely empty local chain.
            vm.deal(nftAddress, MINT + 1 wei);
            vm.deal(binderAddress, 1 wei);
        }
        priorMintBalance = nftAddress.balance;
        priorBindBalance = binderAddress.balance;
        super.setUp();
        binder = new Binder(address(sound), address(art), address(level));
        assertEq(address(sound), nftAddress);
        assertEq(address(binder), binderAddress);
    }

    function testOnlyEarnedFeesAreClaimableRegardlessOfDeploymentBalances() public {
        assertEq(art.balanceOf(TREASURY), 4);
        assertEq(art.ownerOf(4), TREASURY);
        uint256 initial = TREASURY.balance;
        vm.startPrank(TREASURY);
        vm.expectRevert(PullPayments.NothingToClaim.selector);
        sound.claimEarnings();
        vm.expectRevert(PullPayments.NothingToClaim.selector);
        binder.claimEarnings();
        vm.stopPrank();

        uint256 id = _mint(_world(7));
        vm.prank(COMPOSER);
        sound.safeTransferFrom(COMPOSER, HOLDER, id);
        vm.startPrank(TREASURY);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 4));
        binder.bindSound{value: BIND}(address(level), 4, id);
        binder.bindSound{value: BIND}(address(art), 4, id);
        art.transferFrom(TREASURY, PLAYER, 4);
        vm.expectRevert(Binder.NotPlaneOwner.selector);
        binder.clearSound(address(art), 4);
        vm.stopPrank();
        assertEq(binder.boundSound(address(art), 4), id);
        vm.prank(PLAYER);
        binder.clearSound(address(art), 4);
        assertEq(binder.boundSound(address(art), 4), 0);
        assertEq(address(sound).balance, priorMintBalance + MINT);
        assertEq(address(binder).balance, priorBindBalance + BIND);
        assertEq(TREASURY.balance, initial - BIND);

        vm.prank(HOLDER);
        binder.claimEarnings();
        vm.prank(COMPOSER);
        binder.claimEarnings();
        assertSameAtWalletGas(TREASURY, address(binder), abi.encodeCall(binder.claimEarnings, ()));
        assertSameAtWalletGas(TREASURY, address(sound), abi.encodeCall(sound.claimEarnings, ()));
        vm.startPrank(TREASURY);
        binder.claimEarnings();
        sound.claimEarnings();
        vm.stopPrank();
        assertEq(HOLDER.balance, 1.0008 ether);
        assertEq(COMPOSER.balance, 0.9951 ether);
        assertEq(TREASURY.balance, initial - BIND + 0.0001 ether + MINT);
        assertEq(address(binder).balance, priorBindBalance);
        assertEq(address(sound).balance, priorMintBalance);
        assertEq(binder.pendingWithdrawals(TREASURY), 0);
        assertEq(sound.pendingWithdrawals(TREASURY), 0);
    }
}
