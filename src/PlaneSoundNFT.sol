// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC165} from "@openzeppelin/contracts/interfaces/IERC165.sol";
import {IERC2981} from "@openzeppelin/contracts/interfaces/IERC2981.sol";
import {IERC4906} from "@openzeppelin/contracts/interfaces/IERC4906.sol";
import {PullPayments} from "./PullPayments.sol";
import {SoundMetadata} from "./SoundMetadata.sol";

/// @notice Permanent, one-per-recipe Sound Worlds. Token IDs begin at one.
contract PlaneSoundNFT is ERC721, IERC2981, IERC4906, PullPayments {
    uint256 public constant MAX_SUPPLY = 10_000;
    uint256 public constant MINT_FEE = 0.005 ether;

    struct SoundLayer {
        uint8 voice;
        uint16 gainBps;
        int16 panBps;
        int8 octave;
        int16 detuneCents;
        uint8 pulses;
        int8 rotation;
        uint8 direction;
        uint16 durationCentiBeats;
        bool respond;
        bool muted;
        int8[] melody;
    }

    /// @dev This declaration order, including layer and melody order, defines the ABI commitment.
    struct SoundWorldInput {
        string name;
        uint8 scale;
        int16 rootCents;
        uint16 speedBps;
        bool boardEnabled;
        uint32 epoch;
        bytes32 bundleHash;
        string bundleCid;
        SoundLayer[] layers;
    }

    uint256 public totalSupply;
    mapping(uint256 tokenId => address) public creatorOf;
    mapping(bytes32 recipe => bool) public recipeClaimed;
    mapping(uint256 tokenId => bytes32) public recipeHashOf;
    mapping(uint256 tokenId => SoundWorldInput) private _worlds;

    error SoldOut();
    error DuplicateRecipe();
    error InvalidName();
    error InvalidCid();
    error InvalidWorld();
    error InvalidLayerCount();
    error InvalidLayer(uint256 index);

    event SoundWorldMinted(uint256 indexed tokenId, address indexed creator, bytes32 indexed recipeHash);

    constructor() ERC721("Tiled Planes Sound World", "PLNSND") {}

    function mintSoundWorld(SoundWorldInput calldata input) external payable nonReentrant returns (uint256 tokenId) {
        if (msg.value != MINT_FEE) revert IncorrectFee();
        if (totalSupply >= MAX_SUPPLY) revert SoldOut();
        bytes32 hash = recipeHash(input);
        if (recipeClaimed[hash]) revert DuplicateRecipe();

        tokenId = ++totalSupply;
        recipeClaimed[hash] = true;
        recipeHashOf[tokenId] = hash;
        creatorOf[tokenId] = msg.sender;
        _worlds[tokenId] = input;
        pendingWithdrawals[treasury] += msg.value;
        emit SoundWorldMinted(tokenId, msg.sender, hash);
        // All recipe data and credits are final before the ERC-721 receiver hook.
        _safeMint(msg.sender, tokenId);
    }

    /// @notice Preflight the exact tuple accepted by mintSoundWorld. No rounding or trimming.
    function recipeHash(SoundWorldInput calldata input) public pure returns (bytes32) {
        if (!_validName(bytes(input.name))) revert InvalidName();
        if (!_validCid(bytes(input.bundleCid))) revert InvalidCid();
        if (
            input.scale > 4 || input.rootCents < -1200 || input.rootCents > 1200 || input.speedBps < 250
                || input.speedBps > 4000
        ) revert InvalidWorld();

        uint256 count = input.layers.length;
        if (count == 0 || count > 7) revert InvalidLayerCount();
        for (uint256 i; i < count; ++i) {
            _validateLayer(input.layers[i], i);
        }
        // Re-encode the typed value. Calldata layout, padding and trailing data are not identity.
        return keccak256(abi.encode(input));
    }

    function soundWorld(uint256 tokenId) external view returns (SoundWorldInput memory) {
        _requireOwned(tokenId);
        return _worlds[tokenId];
    }

    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);
        return SoundMetadata.render(tokenId, _worlds[tokenId]);
    }

    function royaltyInfo(uint256 tokenId, uint256 salePrice) external view override returns (address, uint256) {
        address creator = creatorOf[tokenId];
        return (creator == address(0) ? treasury : creator, salePrice / 50);
    }

    /// @dev Metadata never changes after mint, so there is no ERC-4906 update to signal.
    function supportsInterface(bytes4 interfaceId) public view override(ERC721, IERC165) returns (bool) {
        return
            interfaceId == 0x49064906 || interfaceId == type(IERC2981).interfaceId
                || super.supportsInterface(interfaceId);
    }

    function _validateLayer(SoundLayer calldata layer, uint256 index) private pure {
        if (
            layer.voice > 6 || layer.gainBps > 3500 || layer.panBps < -1000 || layer.panBps > 1000 || layer.octave < -3
                || layer.octave > 3 || layer.detuneCents < -1200 || layer.detuneCents > 1200 || layer.pulses > 12
                || layer.rotation < -120 || layer.rotation > 120 || layer.direction > 3 || layer.durationCentiBeats < 10
                || layer.durationCentiBeats > 1200 || layer.melody.length == 0 || layer.melody.length > 32
        ) revert InvalidLayer(index);
    }

    function _validName(bytes calldata value) private pure returns (bool) {
        if (value.length == 0 || value.length > 64) return false;
        for (uint256 i; i < value.length; ++i) {
            bytes1 c = value[i];
            if (c < 0x20 || c > 0x7e || c == "<" || c == ">" || c == '"' || c == "'" || c == "\\") {
                return false;
            }
        }
        return true;
    }

    /// @dev A single path component in a base32 or base58btc alphabet. No network resolution.
    function _validCid(bytes calldata value) private pure returns (bool) {
        if (value.length > 96) return false;
        bool lower32 = true;
        bool upper32 = true;
        bool base58 = true;
        for (uint256 i; i < value.length; ++i) {
            bytes1 c = value[i];
            bool upper = c >= "A" && c <= "Z";
            bool lower = c >= "a" && c <= "z";
            bool digit32 = c >= "2" && c <= "7";
            lower32 = lower32 && (lower || digit32);
            upper32 = upper32 && (upper || digit32);
            base58 = base58 && ((c >= "1" && c <= "9") || (upper && c != "I" && c != "O") || (lower && c != "l"));
            if (!lower32 && !upper32 && !base58) return false;
        }
        return true;
    }
}
