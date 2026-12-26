// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {PlaneRuntime} from "./PlaneRuntime.sol";

/// @dev Execute the actual collection bytecode offline. The snapshot contains only the code.
/// Ownership is set separately for each scenario. No calls are intercepted.
abstract contract MainnetPlanes is Test {
    IERC721 internal constant art = IERC721(0x90066F1aD63Fee0D9240b4aAD0DF456fCC8697E0);
    IERC721 internal constant level = IERC721(0x96f6763D41298f8E4CC7F7A30e8f54c8C30c0DF5);

    function _loadCollections() internal {
        vm.chainId(1);
        vm.etch(address(art), PlaneRuntime.art());
        vm.etch(address(level), PlaneRuntime.cascade());
        _checkCollectionCode();
    }

    function _checkCollectionCode() internal view {
        assertEq(address(art).codehash, 0xf3932fee2e2fc8399cbdc9cb66730d468002713dc8a17e16478b8497755131e9);
        assertEq(address(level).codehash, 0x5ec22e49d4a76bc5aeae24277ea8f9f70024c6f75fbf38f7eb5229983927cb05);
        assertTrue(art.supportsInterface(type(IERC721).interfaceId));
        assertTrue(level.supportsInterface(type(IERC721).interfaceId));
    }

    /// @dev Set fresh ERC-721 owners and balances (mapping slots 2 and 3).
    /// All subsequent approvals and transfers run through the original contracts.
    function _seedPlane(IERC721 collection, uint256 id, address account) internal {
        bytes32 tokenSlot = keccak256(abi.encode(id, uint256(2)));
        bytes32 balanceSlot = keccak256(abi.encode(account, uint256(3)));
        assertEq(vm.load(address(collection), tokenSlot), bytes32(0));
        uint256 balance = collection.balanceOf(account);
        vm.store(address(collection), tokenSlot, bytes32(uint256(uint160(account))));
        vm.store(address(collection), balanceSlot, bytes32(balance + 1));
        if (collection == art) _seedArtIndex(id, account);
        assertEq(collection.ownerOf(id), account);
        assertEq(collection.balanceOf(account), balance + 1);
    }

    /// @dev Art also updates a bitmap and a count per owner and category on transfer.
    /// Keys for IDs 1..4 are from block 26,716,193. Synthetic IDs in the invariant
    /// reuse the first two keys to exercise multiple planes in the same category.
    function _seedArtIndex(uint256 id, address account) private {
        uint256[4] memory keys = [uint256(8), 5, 40, 11];
        uint256 key = keys[(id - 1) % keys.length];
        bytes32 maskSlot = keccak256(abi.encode(account, uint256(14)));
        bytes32 countSlot = keccak256(abi.encode(key, keccak256(abi.encode(account, uint256(15)))));
        uint256 mask = uint256(vm.load(address(art), maskSlot));
        uint256 count = uint256(vm.load(address(art), countSlot));
        vm.store(address(art), keccak256(abi.encode(id, uint256(11))), bytes32(key));
        vm.store(address(art), maskSlot, bytes32(mask | (1 << (key - 1))));
        vm.store(address(art), countSlot, bytes32(count + 1));
    }
}
