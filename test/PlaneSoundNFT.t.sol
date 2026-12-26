// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {StdStorage, stdStorage} from "forge-std/Test.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {PlaneSoundNFT as Sound} from "../src/PlaneSoundNFT.sol";
import {PullPayments} from "../src/PullPayments.sol";
import {SoundFixture} from "./SoundFixture.sol";

contract PlaneSoundNFTTest is SoundFixture {
    using stdStorage for StdStorage;

    function testCollectionAndInterfaces() public view {
        assertEq(sound.name(), "Tiled Planes Sound World");
        assertEq(sound.symbol(), "PLNSND");
        assertEq(sound.treasury(), TREASURY);
        assertEq(sound.MINT_FEE(), MINT);
        assertEq(sound.MAX_SUPPLY(), 10_000);
        assertEq(sound.totalSupply(), 0);
        assertTrue(sound.supportsInterface(0x01ffc9a7));
        assertTrue(sound.supportsInterface(0x80ac58cd));
        assertTrue(sound.supportsInterface(0x5b5e139f));
        assertTrue(sound.supportsInterface(0x2a55205a));
        assertTrue(sound.supportsInterface(0x49064906));
        assertFalse(sound.supportsInterface(0xffffffff));
    }

    function testRoundTripAllLayerCountsAndPullMintFees() public {
        // Independent cast abi-encode + cast keccak vector documented in the README.
        assertEq(sound.recipeHash(_world(1)), 0xce501d8d07c1e94371496263614a93fd1d251a530fec6f9c1d171c3d0879015b);
        for (uint256 i = 1; i <= 7; ++i) {
            Sound.SoundWorldInput memory w = _world(i);
            bytes32 hash = keccak256(abi.encode(w));
            assertEq(sound.recipeHash(w), hash);
            vm.expectEmit(true, true, true, true, address(sound));
            emit Sound.SoundWorldMinted(i, COMPOSER, hash);
            uint256 id = _mint(w);
            assertEq(id, i);
            assertEq(sound.creatorOf(id), COMPOSER);
            assertEq(sound.ownerOf(id), COMPOSER);
            assertEq(sound.totalSupply(), i);
            assertEq(sound.balanceOf(COMPOSER), i);
            assertTrue(sound.recipeClaimed(hash));
            assertEq(sound.recipeHashOf(id), hash);
            assertEq(abi.encode(sound.soundWorld(id)), abi.encode(w));
            assertEq(sound.pendingWithdrawals(TREASURY), i * MINT);
            assertEq(address(sound).balance, i * MINT);
        }
        assertEq(TREASURY.balance, 0);
        vm.expectRevert(PullPayments.NothingToClaim.selector);
        vm.prank(COMPOSER);
        sound.claimEarnings();
        vm.prank(TREASURY);
        sound.claimEarnings();
        assertEq(TREASURY.balance, 7 * MINT);
        assertEq(sound.pendingWithdrawals(TREASURY), 0);
        assertEq(address(sound).balance, 0);
        vm.expectRevert(PullPayments.NothingToClaim.selector);
        vm.prank(TREASURY);
        sound.claimEarnings();
    }

    function testDuplicateAcrossAccountsAndAfterTransfer() public {
        Sound.SoundWorldInput memory w = _world(2);
        _mint(w);
        vm.prank(COMPOSER);
        sound.safeTransferFrom(COMPOSER, HOLDER, 1);
        vm.expectRevert(Sound.DuplicateRecipe.selector);
        vm.prank(HOLDER);
        sound.mintSoundWorld{value: MINT}(w);
        assertEq(sound.totalSupply(), 1);
        assertEq(address(sound).balance, MINT);
        w.layers[1].melody[2] = 126;
        assertEq(_mint(w), 2);
        w.epoch++;
        assertEq(_mint(w), 3);
        w.bundleHash = keccak256("archive");
        assertEq(_mint(w), 4);
        w.bundleCid = "bafyexample";
        assertEq(_mint(w), 5);
        assertEq(sound.soundWorld(1).layers[1].melody[2], 127);
    }

    function testSupplyBoundary() public {
        // Set just the counter, then exercise the last successful and first unsuccessful real mint.
        stdstore.target(address(sound)).sig(sound.totalSupply.selector).checked_write(9999);
        assertEq(_mint(_world(1)), 10_000);
        Sound.SoundWorldInput memory next = _world(2);
        vm.expectRevert(Sound.SoldOut.selector);
        _mint(next);
        assertEq(sound.totalSupply(), 10_000);
        assertFalse(sound.recipeClaimed(keccak256(abi.encode(next))));
        assertEq(address(sound).balance, MINT);
    }

    function testCanonicalIdentityIgnoresOuterCalldataLayout() public {
        Sound.SoundWorldInput memory w = _world(2);
        _mint(w);
        // Move the entire tuple by a word, retaining all relative offsets, then append unused data.
        bytes memory standard = abi.encode(w);
        bytes memory shifted = bytes.concat(sound.mintSoundWorld.selector, bytes32(uint256(64)), standard, hex"abcd");
        vm.prank(HOLDER);
        (bool success, bytes memory errorData) = address(sound).call{value: MINT}(shifted);
        assertFalse(success);
        assertEq(errorData, abi.encodeWithSelector(Sound.DuplicateRecipe.selector));
        assertEq(sound.totalSupply(), 1);
        assertEq(address(sound).balance, MINT);
    }

    function testNonzeroStringPaddingCannotClaimTheSameRecipeTwice() public {
        Sound.SoundWorldInput memory w = _world(7);
        w.bundleCid = "bafyexample";
        _mint(w);
        bytes memory data = abi.encodeCall(sound.mintSoundWorld, (w));
        // Selector, tuple offset and nine head words precede the name and CID.
        // Each of these short strings occupies a length word and one data word.
        uint256 nameStart = 4 + 32 + 9 * 32;
        data[nameStart + 63] = 0xff;
        data[nameStart + 127] = 0xff;
        vm.prank(HOLDER);
        (bool success, bytes memory reason) = address(sound).call{value: MINT}(data);
        assertFalse(success);
        assertEq(reason, abi.encodeWithSelector(Sound.DuplicateRecipe.selector));
        assertEq(sound.totalSupply(), 1);
        assertEq(sound.pendingWithdrawals(TREASURY), MINT);
        assertEq(abi.encode(sound.soundWorld(1)), abi.encode(w));
    }

    function testUnmintedReadsAndRoyaltyFallback() public {
        bytes memory reason = abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 1);
        vm.expectRevert(reason);
        sound.tokenURI(1);
        vm.expectRevert(reason);
        sound.soundWorld(1);
        vm.expectRevert(reason);
        sound.ownerOf(1);
        (address receiver, uint256 amount) = sound.royaltyInfo(1, 100);
        assertEq(receiver, TREASURY);
        assertEq(amount, 2);
    }

    function testTransferApprovalAndImmutableProvenance() public {
        _mint(_world(1));
        string memory uri = sound.tokenURI(1);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InsufficientApproval.selector, PLAYER, 1));
        vm.prank(PLAYER);
        sound.transferFrom(COMPOSER, HOLDER, 1);
        vm.prank(COMPOSER);
        sound.approve(PLAYER, 1);
        vm.prank(PLAYER);
        sound.safeTransferFrom(COMPOSER, HOLDER, 1);
        assertEq(sound.getApproved(1), address(0));
        assertEq(sound.ownerOf(1), HOLDER);
        assertEq(sound.creatorOf(1), COMPOSER);
        assertEq(sound.balanceOf(COMPOSER), 0);
        assertEq(address(sound).balance, MINT);
        assertEq(sound.pendingWithdrawals(TREASURY), MINT);
        assertEq(sound.tokenURI(1), uri);
        _checkRoyalty(type(uint256).max);
        _checkRoyalty(49);
        _checkRoyalty(50);
    }

    function _checkRoyalty(uint256 price) internal view {
        (address receiver, uint256 amount) = sound.royaltyInfo(1, price);
        assertEq(receiver, COMPOSER);
        assertEq(amount, price / 50);
    }

    function testFuzzRoyaltyAfterSale(uint256 price) public {
        _mint(_world(1));
        vm.prank(COMPOSER);
        sound.transferFrom(COMPOSER, HOLDER, 1);
        _checkRoyalty(price);
    }

    function testUnderAndOverpayment() public {
        Sound.SoundWorldInput memory w = _world(1);
        vm.expectRevert(PullPayments.IncorrectFee.selector);
        vm.prank(COMPOSER);
        sound.mintSoundWorld{value: MINT - 1}(w);
        vm.expectRevert(PullPayments.IncorrectFee.selector);
        vm.prank(COMPOSER);
        sound.mintSoundWorld{value: MINT + 1}(w);
        assertEq(address(sound).balance, 0);
        assertEq(sound.totalSupply(), 0);
    }
}
