// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {PlaneSoundNFT as Sound} from "../src/PlaneSoundNFT.sol";
import {PlaneSoundBinder as Binder} from "../src/PlaneSoundBinder.sol";
import {MainnetPlanes} from "./fixtures/MainnetPlanes.sol";
import {SoundFixture} from "./SoundFixture.sol";
import {WalletGas} from "./properties/WalletGas.sol";

/// @dev No live transactions. These salts are local to the deployment rehearsal.
contract MainnetTest is SoundFixture, MainnetPlanes, WalletGas, IERC721Receiver {
    error BuyerDeclined();

    Binder private binder;
    bytes32 private constant SOUND_SALT = keccak256("PlaneSoundNFT");
    bytes32 private constant BINDER_SALT = keccak256("PlaneSoundBinder");

    function setUp() public override {
        vm.chainId(1);
        vm.deal(COMPOSER, MINT);
        vm.deal(PLAYER, 2 * BIND);
        // Exercise the empty-chain launch constraint before supplying any collection state.
        assertEq(address(art).code.length, 0);
        assertEq(address(level).code.length, 0);
        (sound, binder) = this.deployPair();
    }

    function deployPair() external returns (Sound nft, Binder paired) {
        require(msg.sender == address(this));
        uint256 start = gasleft();
        nft = new Sound{salt: SOUND_SALT}();
        paired = new Binder{salt: BINDER_SALT}(address(nft), address(art), address(level));
        emit log_named_uint("Local CREATE2 batch gas", start - gasleft());
    }

    function testMainnetCreate2OrderAndRuntime() public view {
        assertEq(block.chainid, 1);
        _check(address(sound), SOUND_SALT, type(Sound).creationCode);
        _check(
            address(binder),
            BINDER_SALT,
            bytes.concat(type(Binder).creationCode, abi.encode(address(sound), address(art), address(level)))
        );
        assertEq(address(binder.soundNFT()), address(sound));
        assertEq(binder.planeArtNFT(), 0x90066F1aD63Fee0D9240b4aAD0DF456fCC8697E0);
        assertEq(binder.planeLevelCascade(), 0x96f6763D41298f8E4CC7F7A30e8f54c8C30c0DF5);
        assertEq(sound.treasury(), TREASURY);
        assertEq(binder.treasury(), TREASURY);
        assertEq(sound.totalSupply(), 0);
        assertEq(address(sound).balance + address(binder).balance, 0);
    }

    function testMainnetRejectSwappedOrSubstitutedCollections() public {
        vm.expectRevert(Binder.InvalidCollection.selector);
        new Binder(address(sound), address(level), address(art));
        vm.expectRevert(Binder.InvalidCollection.selector);
        new Binder(address(sound), address(this), address(level));
        vm.expectRevert(Binder.InvalidCollection.selector);
        new Binder(address(sound), address(art), address(this));
        vm.expectRevert(Binder.InvalidCollection.selector);
        new Binder(address(art), address(art), address(level));
        vm.expectRevert(Binder.InvalidCollection.selector);
        new Binder(address(level), address(art), address(level));
    }

    function testMainnetAbsentCollectionCannotTakePayment() public {
        uint256 soundId = _mint(_world(1));
        vm.startPrank(PLAYER);
        vm.expectRevert();
        binder.bindSound{value: BIND}(address(art), 1, soundId);
        vm.expectRevert();
        binder.bindSound{value: BIND}(address(level), 1, soundId);
        vm.stopPrank();
        assertEq(PLAYER.balance, 2 * BIND);
        assertEq(address(binder).balance, 0);
        assertEq(binder.pendingWithdrawals(COMPOSER), 0);
        assertEq(binder.pendingWithdrawals(TREASURY), 0);
    }

    function testMainnetObservedArtOwnershipAndUnissuedLevel() public {
        // At block 26,716,193 Art IDs 1..4 belonged to the treasury and Level had zero mints.
        _loadCollections();
        for (uint256 i = 1; i <= 4; ++i) {
            _seedPlane(art, i, TREASURY);
        }
        uint256 id = _mint(_world(1));
        vm.deal(TREASURY, 2 * BIND);
        vm.prank(PLAYER);
        vm.expectRevert(Binder.NotPlaneOwner.selector);
        binder.bindSound{value: BIND}(address(art), 4, id);
        vm.startPrank(TREASURY);
        binder.bindSound{value: BIND}(address(art), 4, id);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 1));
        binder.bindSound{value: BIND}(address(level), 1, id);
        art.transferFrom(TREASURY, PLAYER, 4);
        vm.expectRevert(Binder.NotPlaneOwner.selector);
        binder.clearSound(address(art), 4);
        vm.stopPrank();
        assertEq(binder.boundSound(address(art), 4), id);
        vm.prank(PLAYER);
        binder.clearSound(address(art), 4);
        assertEq(binder.boundSound(address(art), 4), 0);
        assertEq(address(binder).balance, BIND);
        assertEq(binder.pendingWithdrawals(TREASURY), BIND / 10);
    }

    function testMainnetBothCollectionsAndFullWithdrawal() public {
        _loadCollections();
        _seedPlane(art, 1, PLAYER);
        _seedPlane(level, 1, PLAYER); // Hypothetical Level issuance, same ID as Art.
        uint256 id = _mint(_world(7));
        vm.prank(COMPOSER);
        sound.safeTransferFrom(COMPOSER, HOLDER, id);
        vm.startPrank(PLAYER);
        binder.bindSound{value: BIND}(address(art), 1, id);
        binder.bindSound{value: BIND}(address(level), 1, id);
        level.transferFrom(PLAYER, HOLDER, 1);
        vm.expectRevert(Binder.NotPlaneOwner.selector);
        binder.clearSound(address(level), 1);
        vm.stopPrank();
        assertEq(binder.boundSound(address(level), 1), id);
        vm.prank(HOLDER);
        binder.clearSound(address(level), 1);
        assertEq(binder.boundSound(address(art), 1), id);
        assertEq(binder.boundSound(address(level), 1), 0);
        vm.prank(COMPOSER);
        binder.claimEarnings();
        vm.prank(HOLDER);
        binder.claimEarnings();
        vm.startPrank(TREASURY);
        binder.claimEarnings();
        sound.claimEarnings();
        vm.stopPrank();
        assertEq(COMPOSER.balance, 0.0002 ether);
        assertEq(HOLDER.balance, 0.0016 ether);
        assertEq(TREASURY.balance, 0.0052 ether);
        assertEq(address(binder).balance, 0);
        assertEq(address(sound).balance, 0);
    }

    function testArtBuyerCanEditDuringSafeTransferOnlyIfSaleCompletes() public {
        _loadCollections();
        // Also observed at Mainnet block 26,716,354. Art #4 exists, Level #4 does not.
        for (uint256 i = 1; i <= 4; ++i) {
            _seedPlane(art, i, TREASURY);
        }
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 4));
        level.ownerOf(4);
        _checkHandoff(art, TREASURY);
    }

    function testLevelBuyerCanEditDuringSafeTransferOnlyIfSaleCompletes() public {
        _loadCollections();
        _seedPlane(level, 4, PLAYER); // Hypothetical Level issuance on the deployed runtime.
        _checkHandoff(level, PLAYER);
    }

    function _checkHandoff(IERC721 plane, address seller) private {
        vm.deal(COMPOSER, 2 * MINT);
        _mint(_world(1));
        _mint(_world(2));
        vm.prank(COMPOSER);
        sound.transferFrom(COMPOSER, HOLDER, 2);

        vm.deal(seller, 2 * BIND);
        vm.deal(HOLDER, BIND);
        vm.deal(address(this), BIND);
        address collection = address(plane);
        assertSameAtWalletGas(seller, address(binder), BIND, abi.encodeCall(binder.bindSound, (collection, 4, 1)));
        vm.startPrank(seller);
        binder.bindSound{value: BIND}(collection, 4, 1);
        plane.approve(HOLDER, 4);
        vm.stopPrank();
        assertSameAtWalletGas(seller, address(binder), abi.encodeCall(binder.clearSound, (collection, 4)));

        // The agent holds sound #2 and can transfer the plane, but cannot select its soundtrack.
        vm.startPrank(HOLDER);
        vm.expectRevert(Binder.NotPlaneOwner.selector);
        binder.bindSound{value: BIND}(collection, 4, 2);
        vm.expectRevert(BuyerDeclined.selector);
        plane.safeTransferFrom(seller, address(this), 4, abi.encode(true));
        vm.stopPrank();
        assertEq(plane.ownerOf(4), seller);
        assertEq(plane.getApproved(4), HOLDER);
        assertEq(binder.boundSound(collection, 4), 1);
        assertEq(HOLDER.balance, BIND);
        assertEq(seller.balance, BIND);
        assertEq(address(this).balance, BIND);
        assertEq(address(binder).balance, BIND);
        assertEq(binder.pendingWithdrawals(HOLDER), 0);
        assertEq(binder.pendingWithdrawals(COMPOSER), 0.0009 ether);
        assertEq(binder.pendingWithdrawals(TREASURY), 0.0001 ether);

        bytes memory data = abi.encode(false);
        assertSameAtWalletGas(
            HOLDER,
            collection,
            abi.encodeWithSignature("safeTransferFrom(address,address,uint256,bytes)", seller, address(this), 4, data)
        );
        vm.expectEmit(true, true, true, true, address(binder));
        emit Binder.SoundCleared(collection, 4, 1, address(this));
        vm.expectEmit(true, true, true, true, address(binder));
        emit Binder.SoundBound(collection, 4, 2, address(this));
        vm.prank(HOLDER);
        plane.safeTransferFrom(seller, address(this), 4, data);
        assertEq(plane.ownerOf(4), address(this));
        assertEq(plane.getApproved(4), address(0));
        vm.expectRevert(Binder.NotPlaneOwner.selector);
        vm.prank(seller);
        binder.clearSound(collection, 4);
        assertEq(binder.boundSound(collection, 4), 2);
        assertEq(address(this).balance, 0);
        assertEq(address(binder).balance, 2 * BIND);
        assertEq(binder.pendingWithdrawals(HOLDER), 0.0008 ether);
        assertEq(binder.pendingWithdrawals(COMPOSER), 0.001 ether);
        assertEq(binder.pendingWithdrawals(TREASURY), 0.0002 ether);
    }

    /// @dev The buyer acts as soon as the plane arrives. A refusal must undo both edits.
    function onERC721Received(address operator, address, uint256 id, bytes calldata data) external returns (bytes4) {
        require(msg.sender == address(art) || msg.sender == address(level));
        assertEq(operator, HOLDER);
        assertEq(IERC721(msg.sender).ownerOf(id), address(this));
        binder.clearSound(msg.sender, id);
        binder.bindSound{value: BIND}(msg.sender, id, 2);
        if (abi.decode(data, (bool))) revert BuyerDeclined();
        return IERC721Receiver.onERC721Received.selector;
    }

    /// @dev Mirror the launch floor's reachable opcode scan, skipping PUSH payloads.
    function _check(address app, bytes32 salt, bytes memory init) private view {
        assertLe(init.length, 49_152);
        assertEq(app, vm.computeCreate2Address(salt, keccak256(init), address(this)));
        bytes memory code = app.code;
        assertGt(code.length, 0);
        assertLe(code.length, 24_576);
        bool active = true;
        for (uint256 pc; pc < code.length; ++pc) {
            uint8 op = uint8(code[pc]);
            if (op == 0x5b) active = true;
            if (op >= 0x60 && op <= 0x7f) pc += op - 0x5f;
            if (active && (op == 0xf2 || op == 0xf4 || op == 0xff)) revert("forbidden launch opcode");
            if (op == 0 || op == 0x56 || op == 0xf3 || op == 0xfd || op == 0xfe) active = false;
        }
    }
}
