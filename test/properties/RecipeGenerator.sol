// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PlaneSoundNFT as Sound} from "src/PlaneSoundNFT.sol";
import {SoundFixture} from "../SoundFixture.sol";

/// @dev Generates only schema-valid inputs without discarding fuzz cases.
abstract contract RecipeGenerator is SoundFixture {
    function _generatedWorld(bytes32 seed, uint256 layerSeed, uint256 melodySeed)
        internal
        pure
        returns (Sound.SoundWorldInput memory w)
    {
        uint256 r = uint256(seed);
        bytes memory alphabet =
            bytes(" !#$%&()*+,-./0123456789:;=?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[]^_`abcdefghijklmnopqrstuvwxyz{|}~");
        bytes memory title = new bytes(bound(uint8(r), 1, 64));
        for (uint256 i; i < title.length; ++i) {
            title[i] = alphabet[uint8(seed[i % 32]) % alphabet.length];
        }
        w.name = string(title);
        w.scale = uint8(bound(uint8(r >> 8), 0, 4));
        w.rootCents = int16(bound(int256(int16(uint16(r >> 16))), -1200, 1200));
        w.speedBps = uint16(bound(uint16(r >> 32), 250, 4000));
        w.boardEnabled = r & 1 != 0;
        w.epoch = uint32(r >> 48);
        w.bundleHash = seed;
        if (r & 2 != 0) {
            bytes memory cidAlphabet = bytes("abcdefghijklmnopqrstuvwxyz234567");
            bytes memory cid = new bytes(bound(uint8(r >> 80), 1, 96));
            for (uint256 i; i < cid.length; ++i) {
                cid[i] = cidAlphabet[uint8(seed[i % 32]) % cidAlphabet.length];
            }
            w.bundleCid = string(cid);
        }
        uint256 count = bound(layerSeed, 1, 7);
        w.layers = new Sound.SoundLayer[](count);
        for (uint256 i; i < count; ++i) {
            uint256 bits = uint256(keccak256(abi.encode(seed, i)));
            Sound.SoundLayer memory l;
            l.voice = uint8(bound(uint8(bits), 0, 6));
            l.gainBps = uint16(bound(uint16(bits >> 8), 0, 3500));
            l.panBps = int16(bound(int256(int16(uint16(bits >> 24))), -1000, 1000));
            l.octave = int8(bound(int256(int8(uint8(bits >> 40))), -3, 3));
            l.detuneCents = int16(bound(int256(int16(uint16(bits >> 48))), -1200, 1200));
            l.pulses = uint8(bound(uint8(bits >> 64), 0, 12));
            l.rotation = int8(bound(int256(int8(uint8(bits >> 72))), -120, 120));
            l.direction = uint8(bound(uint8(bits >> 80), 0, 3));
            l.durationCentiBeats = uint16(bound(uint16(bits >> 88), 10, 1200));
            l.respond = bits & 1 != 0;
            l.muted = bits & 2 != 0;
            l.melody = new int8[](bound(melodySeed, 1, 32));
            for (uint256 j; j < l.melody.length; ++j) {
                l.melody[j] = int8(uint8(uint256(keccak256(abi.encode(seed, i, j)))));
            }
            w.layers[i] = l;
        }
    }
}
