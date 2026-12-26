// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {PullPayments} from "./PullPayments.sol";

interface IPlaneSoundNFT is IERC721 {
    function creatorOf(uint256 tokenId) external view returns (address);
}

/// @notice A plane carries its soundtrack through transfers. Only its present owner can edit it.
contract PlaneSoundBinder is PullPayments {
    uint256 public constant BIND_FEE = 0.001 ether;
    uint256 public constant HOLDER_BPS = 8000;
    uint256 public constant CREATOR_BPS = 1000;
    uint256 private constant BPS = 10_000;

    address private constant MAINNET_ART = 0x90066F1aD63Fee0D9240b4aAD0DF456fCC8697E0;
    address private constant MAINNET_CASCADE = 0x96f6763D41298f8E4CC7F7A30e8f54c8C30c0DF5;

    IPlaneSoundNFT public immutable soundNFT;
    address public immutable planeArtNFT;
    address public immutable planeLevelCascade;

    /// @dev Sound token IDs start at 1. Zero means no binding.
    mapping(address collection => mapping(uint256 planeTokenId => uint256 soundTokenId)) public boundSound;

    error InvalidCollection();
    error NotPlaneOwner();
    error InvalidSound();
    error NoBinding();

    event SoundBound(
        address indexed planeContract, uint256 indexed planeTokenId, uint256 indexed soundTokenId, address binder
    );
    event SoundCleared(
        address indexed planeContract, uint256 indexed planeTokenId, uint256 indexed soundTokenId, address binder
    );

    /// @dev Preserve the original constructor ABI and reject swapped or substituted Mainnet targets.
    /// The launch supplies the preceding Sound deployment. No external calls during construction.
    constructor(address soundNFT_, address planeArtNFT_, address planeLevelCascade_) {
        if (
            soundNFT_ == address(0) || planeArtNFT_ == address(0) || planeLevelCascade_ == address(0)
                || soundNFT_ == planeArtNFT_ || soundNFT_ == planeLevelCascade_ || planeArtNFT_ == planeLevelCascade_
        ) revert InvalidCollection();
        if (planeArtNFT_ != MAINNET_ART || planeLevelCascade_ != MAINNET_CASCADE) revert InvalidCollection();
        soundNFT = IPlaneSoundNFT(soundNFT_);
        planeArtNFT = planeArtNFT_;
        planeLevelCascade = planeLevelCascade_;
    }

    /// @notice Every paid binding, including a replacement, snapshots the current sound holder.
    function bindSound(address planeContract, uint256 planeTokenId, uint256 soundTokenId)
        external
        payable
        nonReentrant
    {
        if (msg.value != BIND_FEE) revert IncorrectFee();
        _checkPlaneOwner(planeContract, planeTokenId);
        address holder = soundNFT.ownerOf(soundTokenId);
        address creator = soundNFT.creatorOf(soundTokenId);
        if (holder == address(0) || creator == address(0) || soundTokenId == 0) revert InvalidSound();

        boundSound[planeContract][planeTokenId] = soundTokenId;
        uint256 holderShare = msg.value * HOLDER_BPS / BPS;
        uint256 creatorShare = msg.value * CREATOR_BPS / BPS;
        // Separate additions also work when two or all three recipients coincide.
        pendingWithdrawals[holder] += holderShare;
        pendingWithdrawals[creator] += creatorShare;
        pendingWithdrawals[treasury] += msg.value - holderShare - creatorShare;
        emit SoundBound(planeContract, planeTokenId, soundTokenId, msg.sender);
    }

    /// @notice Clearing is free and does not undo earnings from prior binds.
    function clearSound(address planeContract, uint256 planeTokenId) external nonReentrant {
        _checkPlaneOwner(planeContract, planeTokenId);
        uint256 previous = boundSound[planeContract][planeTokenId];
        if (previous == 0) revert NoBinding();
        delete boundSound[planeContract][planeTokenId];
        emit SoundCleared(planeContract, planeTokenId, previous, msg.sender);
    }

    function _checkPlaneOwner(address planeContract, uint256 planeTokenId) private view {
        if (planeContract != planeArtNFT && planeContract != planeLevelCascade) revert InvalidCollection();
        if (IERC721(planeContract).ownerOf(planeTokenId) != msg.sender) revert NotPlaneOwner();
    }
}
