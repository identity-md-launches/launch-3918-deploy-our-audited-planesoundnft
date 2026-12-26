// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {SignedMath} from "@openzeppelin/contracts/utils/math/SignedMath.sol";
import {PlaneSoundNFT as Sound} from "./PlaneSoundNFT.sol";
import {RhythmCard} from "./RhythmCard.sol";

/// @dev Only called on a validated, bounded world read once from storage.
library SoundMetadata {
    using Strings for uint256;
    using Strings for int256;

    function render(uint256 tokenId, Sound.SoundWorldInput memory world) internal pure returns (string memory) {
        string[5] memory scales = ["major", "minor", "pentatonic", "whole", "chromatic"];
        string memory scale = scales[world.scale];
        string memory title = _jsonName(bytes(world.name));
        string memory voices;
        string memory layers;
        string memory rings;
        for (uint256 i; i < world.layers.length; ++i) {
            Sound.SoundLayer memory layer = world.layers[i];
            string memory voice = _voice(layer.voice);
            voices = string.concat(voices, i == 0 ? "" : ", ", voice);
            layers = string.concat(layers, i == 0 ? "" : ",", _layer(layer, voice));
            rings = string.concat(rings, RhythmCard.ring(i, layer.voice, layer.pulses, layer.rotation, layer.muted));
        }
        string memory count = world.layers.length.toString();
        string memory svg = RhythmCard.card(tokenId.toString(), world.name, scale, world.layers.length, rings);
        string memory animation;
        if (bytes(world.bundleCid).length != 0) {
            animation = string.concat(',"animation_url":"ipfs://', world.bundleCid, '/index.html"');
        }
        return string.concat(
            'data:application/json;utf8,{"name":"',
            title,
            '","description":"A Tiled Planes Sound World. Twelve beats on the 10/27 second ein-clock.",',
            '"attributes":[{"trait_type":"Asset type","value":"PlaneSoundNFT"},',
            '{"trait_type":"Layers","value":',
            count,
            '},{"trait_type":"Scale","value":"',
            scale,
            '"},{"trait_type":"Loop beats","value":12},{"trait_type":"Voices","value":"',
            voices,
            '"}],"image":"data:image/svg+xml;base64,',
            Base64.encode(bytes(svg)),
            '"',
            animation,
            ',"properties":{"sound_theme":',
            _theme(world, title, scale, layers),
            "}}"
        );
    }

    function _theme(Sound.SoundWorldInput memory w, string memory title, string memory scale, string memory layers)
        private
        pure
        returns (string memory)
    {
        return string.concat(
            '{"schema":"ein-sound-theme/1","name":"',
            title,
            '","scale":"',
            scale,
            '","rootCents":',
            int256(w.rootCents).toStringSigned(),
            ',"speedBps":',
            uint256(w.speedBps).toString(),
            ',"speed":',
            _decimal(int256(uint256(w.speedBps)), 1000),
            ',"clock":"ein-clock/1","beatSeconds":"10/27","loopBeats":12,"boardEnabled":',
            _bool(w.boardEnabled),
            ',"epoch":',
            uint256(w.epoch).toString(),
            ',"bundleHash":"',
            Strings.toHexString(uint256(w.bundleHash), 32),
            '","bundleCid":"',
            w.bundleCid,
            '","layers":[',
            layers,
            "]}"
        );
    }

    function _layer(Sound.SoundLayer memory layer, string memory voice) private pure returns (string memory) {
        string[4] memory directions = ["forward", "reverse", "pingpong", "orbit"];
        string memory notes;
        for (uint256 j; j < layer.melody.length; ++j) {
            notes = string.concat(notes, j == 0 ? "" : ",", int256(layer.melody[j]).toStringSigned());
        }
        return string.concat(
            '{"voice":"',
            voice,
            '","gainBps":',
            uint256(layer.gainBps).toString(),
            ',"gain":',
            _decimal(int256(uint256(layer.gainBps)), 10_000),
            ',"panBps":',
            int256(layer.panBps).toStringSigned(),
            ',"pan":',
            _decimal(layer.panBps, 1000),
            ',"octave":',
            int256(layer.octave).toStringSigned(),
            ',"detuneCents":',
            int256(layer.detuneCents).toStringSigned(),
            ',"pulses":',
            uint256(layer.pulses).toString(),
            ',"rotation":',
            int256(layer.rotation).toStringSigned(),
            ',"direction":"',
            directions[layer.direction],
            '","durationCentiBeats":',
            uint256(layer.durationCentiBeats).toString(),
            ',"durationBeats":',
            _decimal(int256(uint256(layer.durationCentiBeats)), 100),
            ',"respond":',
            _bool(layer.respond),
            ',"muted":',
            _bool(layer.muted),
            ',"melody":[',
            notes,
            "]}"
        );
    }

    /// @dev The extra leading 1 pads fractional zeros. All inputs are bounded int16 or uint16.
    function _decimal(int256 value, uint256 unit) private pure returns (string memory) {
        uint256 magnitude = SignedMath.abs(value);
        bytes memory fraction = bytes((unit + magnitude % unit).toString());
        fraction[0] = ".";
        return string.concat(value < 0 ? "-" : "", (magnitude / unit).toString(), string(fraction));
    }

    function _voice(uint8 index) private pure returns (string memory) {
        string[7] memory names = ["glass", "bell", "kalimba", "marimba", "musicbox", "pad", "knock"];
        return names[index];
    }

    function _bool(bool value) private pure returns (string memory) {
        return value ? "true" : "false";
    }

    /// @dev Keep fragment, query and percent escapes out of the outer data URI. JSON decodes them losslessly.
    function _jsonName(bytes memory raw) private pure returns (string memory result) {
        for (uint256 i; i < raw.length; ++i) {
            bytes1 c = raw[i];
            if (c == "#") result = string.concat(result, "\\u0023");
            else if (c == "%") result = string.concat(result, "\\u0025");
            else if (c == "?") result = string.concat(result, "\\u003f");
            else result = string(bytes.concat(bytes(result), c));
        }
    }
}
