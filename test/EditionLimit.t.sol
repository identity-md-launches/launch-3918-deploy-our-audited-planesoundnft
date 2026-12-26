// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {PlaneSoundNFT as Sound} from "src/PlaneSoundNFT.sol";
import {BinderFixture} from "./BinderFixture.sol";

contract EditionLimitTest is BinderFixture {
    function setUp() public override {
        super.setUp(); // Edition 1.
        vm.deal(COMPOSER, 9_999 * MINT);
        // The aggregate cost of 9,998 mints exceeds Forge's per-test budget.
        // Refresh only the setup meter between groups. Each batch is gas limited.
        for (uint32 first = 2; first < 10_000; first += 40) {
            if ((first - 2) % 2000 == 0) vm.resetGasMetering();
            this.mintBatch{gas: 16_000_000}(first);
        }
    }

    function mintBatch(uint32 first) external {
        require(msg.sender == address(this));
        Sound.SoundWorldInput memory w = _world(1);
        vm.startPrank(COMPOSER);
        for (uint32 id = first; id < first + 40 && id < 10_000; ++id) {
            w.epoch = id + 7;
            assertEq(sound.mintSoundWorld{value: MINT}(w), id);
        }
        vm.stopPrank();
    }

    function testLastEditionSurvivesFailedMintsAndRemainsUsableAfterSellout() public {
        assertEq(sound.totalSupply(), 9_999);
        assertEq(sound.balanceOf(COMPOSER), 9_999);
        assertEq(sound.pendingWithdrawals(TREASURY), 49.995 ether);
        vm.expectRevert(Sound.DuplicateRecipe.selector);
        _mint(_world(1));

        Sound.SoundWorldInput memory last = _world(7);
        bytes32 hash = keccak256(abi.encode(last));
        // This contract cannot accept a safe mint. All writes for #10,000 must roll back.
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, address(this)));
        sound.mintSoundWorld{value: MINT}(last);
        assertFalse(sound.recipeClaimed(hash));
        assertEq(sound.totalSupply(), 9_999);
        assertEq(sound.creatorOf(10_000), address(0));
        assertEq(address(sound).balance, 49.995 ether);

        assertEq(_mint(last), 10_000);
        assertEq(COMPOSER.balance, 0);
        assertEq(sound.balanceOf(COMPOSER), 10_000);
        assertEq(sound.pendingWithdrawals(TREASURY), 50 ether);
        vm.prank(COMPOSER);
        sound.safeTransferFrom(COMPOSER, HOLDER, 10_000);
        vm.prank(TREASURY);
        sound.claimEarnings();
        assertEq(TREASURY.balance, 50 ether);

        Sound.SoundWorldInput memory extra = _world(2);
        uint256 beforeBalance = HOLDER.balance;
        vm.expectRevert(Sound.SoldOut.selector);
        vm.prank(HOLDER);
        sound.mintSoundWorld{value: MINT}(extra);
        assertEq(HOLDER.balance, beforeBalance);
        assertFalse(sound.recipeClaimed(keccak256(abi.encode(extra))));
        assertEq(sound.totalSupply(), 10_000);
        assertEq(sound.pendingWithdrawals(TREASURY), 0);
        assertEq(address(sound).balance, 0);
        assertEq(sound.recipeHashOf(1), keccak256(abi.encode(_world(1))));
        assertEq(sound.recipeHashOf(10_000), hash);
        assertEq(abi.encode(sound.soundWorld(10_000)), abi.encode(last));
        assertEq(sound.creatorOf(10_000), COMPOSER);
        assertEq(sound.ownerOf(10_000), HOLDER);

        _bind(address(art), 10_000);
        assertEq(binder.boundSound(address(art), 1), 10_000);
        _claim(HOLDER, 0.0008 ether);
        _claim(COMPOSER, 0.0001 ether);
        _claim(TREASURY, 0.0001 ether);
        assertEq(address(binder).balance, 0);
    }
}
