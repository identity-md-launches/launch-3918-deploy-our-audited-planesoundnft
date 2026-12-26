// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PlaneSoundNFT as Sound} from "src/PlaneSoundNFT.sol";
import {RecipeGenerator} from "./properties/RecipeGenerator.sol";

contract MetadataPropertiesTest is RecipeGenerator {
    string private constant JSON_PREFIX = "data:application/json;utf8,";
    string private constant SVG_PREFIX = "data:image/svg+xml;base64,";

    /// forge-config: default.fuzz.runs = 128
    function testFuzzJSONRecoversEveryWorldAndLayerField(bytes32 seed, uint8 count, uint8 length) public {
        Sound.SoundWorldInput memory w = _generatedWorld(seed, count, length);
        _assertMetadata(_mint(w), w);
    }

    function testEveryPulseCountOnTheDecodedCard() public {
        Sound.SoundWorldInput memory w = _world(7);
        int8[7] memory rotations = [int8(-120), -119, -13, -1, 0, 13, 120];
        for (uint8 pass; pass < 2; ++pass) {
            for (uint8 i; i < 7; ++i) {
                w.layers[i].pulses = 6 * pass + i;
                w.layers[i].rotation = rotations[i];
                w.layers[i].voice = 6 - i;
                w.layers[i].muted = i % 2 == pass;
            }
            _assertMetadata(_mint(w), w);
        }
    }

    function testDecimalBoundariesAndSmallNegativeFractions() public {
        uint16[7] memory speed = [uint16(250), 251, 999, 1000, 1001, 3999, 4000];
        uint16[7] memory gain = [uint16(0), 1, 9, 10, 99, 1000, 3500];
        int16[7] memory pan = [int16(-1000), -999, -1, 0, 1, 999, 1000];
        uint16[7] memory duration = [uint16(10), 11, 99, 100, 101, 1199, 1200];
        for (uint256 i; i < 7; ++i) {
            Sound.SoundWorldInput memory w = _world(1);
            w.speedBps = speed[i];
            w.layers[0].gainBps = gain[i];
            w.layers[0].panBps = pan[i];
            w.layers[0].durationCentiBeats = duration[i];
            w.epoch = type(uint32).max;
            _assertMetadata(_mint(w), w);
        }
    }

    function testMetadataIsIndependentOfCallerTimeOwnershipAndOtherMints() public {
        Sound.SoundWorldInput memory w = _generatedWorld(bytes32(type(uint256).max), 7, 32);
        uint256 id = _mint(w);
        string memory beforeURI = sound.tokenURI(id);
        vm.warp(block.timestamp + 365 days);
        vm.roll(block.number + 1_000_000);
        vm.prank(COMPOSER);
        sound.transferFrom(COMPOSER, HOLDER, id);
        vm.prank(TREASURY);
        sound.claimEarnings();
        w.epoch = 0;
        _mint(w);
        vm.prank(PLAYER);
        assertEq(sound.tokenURI(id), beforeURI);
        assertEq(sound.creatorOf(id), COMPOSER);
    }

    function testFullMetadataSucceedsUnderFourMillionViewGas() public {
        Sound.SoundWorldInput memory w = _world(7);
        w.name = "?#%&?#%&?#%&?#%&?#%&?#%&?#%&?#%&?#%&?#%&?#%&?#%&?#%&?#%&?#%&?#%&";
        w.bundleCid = _repeat("b", 96);
        w.bundleHash = bytes32(type(uint256).max);
        w.epoch = type(uint32).max;
        w.scale = 4;
        w.rootCents = -1200;
        w.speedBps = 3999;
        for (uint256 i; i < 7; ++i) {
            Sound.SoundLayer memory l = w.layers[i];
            l.voice = 4;
            l.gainBps = 3500;
            l.panBps = -1000;
            l.octave = -3;
            l.detuneCents = -1200;
            l.rotation = -120;
            l.pulses = 0;
            l.direction = 2;
            l.durationCentiBeats = 1200;
            l.muted = true;
            l.melody = new int8[](32);
            for (uint256 j; j < 32; ++j) {
                l.melody[j] = -128;
            }
        }
        uint256 id = _mint(w);
        vm.cool(address(sound));
        uint256 start = gasleft();
        (bool ok, bytes memory result) = address(sound).staticcall{gas: 4_000_000}(abi.encodeCall(sound.tokenURI, (id)));
        uint256 used = start - gasleft();
        assertTrue(ok, "full metadata exceeds view budget");
        emit log_named_uint("Full cold tokenURI including return copy", used);
        assertLt(used, 4_000_000);
        assertEq(abi.decode(result, (string)), sound.tokenURI(id));
        _assertMetadata(id, w);
    }

    function testBase64ReaderKnownVector() public pure {
        assertEq(string(_decodeBase64("PHN2Zz4=")), "<svg>");
        assertEq(string(_decodeBase64("TQ==")), "M");
        assertEq(string(_decodeBase64("TWE=")), "Ma");
        assertEq(string(_decodeBase64("TWFu")), "Man");
    }

    function _assertMetadata(uint256 id, Sound.SoundWorldInput memory w) private {
        string memory uri = sound.tokenURI(id);
        assertEq(vm.indexOf(uri, JSON_PREFIX), 0);
        string memory json = _suffix(uri, bytes(JSON_PREFIX).length);
        assertEq(bytes(json)[0], bytes1("{"), "JSON was base64 encoded");
        assertFalse(vm.contains(json, "#"), "unescaped URI fragment");
        assertFalse(vm.contains(json, "%"), "unescaped URI percent");
        assertFalse(vm.contains(json, "?"), "unescaped URI query");
        assertEq(vm.parseJsonString(json, ".name"), w.name);
        assertEq(vm.parseJsonString(json, ".properties.sound_theme.name"), w.name);
        assertEq(vm.parseJsonString(json, ".properties.sound_theme.schema"), "ein-sound-theme/1");
        assertEq(vm.parseJsonString(json, ".properties.sound_theme.clock"), "ein-clock/1");
        assertEq(vm.parseJsonString(json, ".properties.sound_theme.beatSeconds"), "10/27");
        assertEq(vm.parseJsonUint(json, ".properties.sound_theme.loopBeats"), 12);
        string[5] memory scales = ["major", "minor", "pentatonic", "whole", "chromatic"];
        assertEq(vm.parseJsonString(json, ".properties.sound_theme.scale"), scales[w.scale]);
        assertEq(vm.parseJsonInt(json, ".properties.sound_theme.rootCents"), w.rootCents);
        assertEq(vm.parseJsonUint(json, ".properties.sound_theme.speedBps"), w.speedBps);
        assertEq(vm.parseJsonBool(json, ".properties.sound_theme.boardEnabled"), w.boardEnabled);
        assertEq(vm.parseJsonUint(json, ".properties.sound_theme.epoch"), w.epoch);
        assertEq(vm.parseJsonBytes32(json, ".properties.sound_theme.bundleHash"), w.bundleHash);
        assertEq(vm.parseJsonString(json, ".properties.sound_theme.bundleCid"), w.bundleCid);
        assertEq(vm.parseJsonUint(json, ".attributes[1].value"), w.layers.length);
        assertEq(vm.parseJsonString(json, ".attributes[2].value"), scales[w.scale]);
        assertEq(vm.parseJsonUint(json, ".attributes[3].value"), 12);
        if (bytes(w.bundleCid).length == 0) {
            assertFalse(vm.keyExistsJson(json, ".animation_url"));
        } else {
            assertEq(vm.parseJsonString(json, ".animation_url"), string.concat("ipfs://", w.bundleCid, "/index.html"));
        }
        _assertLayers(json, w.layers);
        assertEq(_scaledDecimals(json, "speed", 3)[0], int256(uint256(w.speedBps)));
        int256[] memory gains = _scaledDecimals(json, "gain", 4);
        int256[] memory pans = _scaledDecimals(json, "pan", 3);
        int256[] memory durations = _scaledDecimals(json, "durationBeats", 2);
        assertEq(gains.length, w.layers.length);
        assertEq(pans.length, w.layers.length);
        assertEq(durations.length, w.layers.length);
        for (uint256 i; i < w.layers.length; ++i) {
            assertEq(gains[i], int256(uint256(w.layers[i].gainBps)));
            assertEq(pans[i], w.layers[i].panBps);
            assertEq(durations[i], int256(uint256(w.layers[i].durationCentiBeats)));
        }
        _assertSVG(vm.parseJsonString(json, ".image"), id, w.layers);
    }

    function _assertLayers(string memory json, Sound.SoundLayer[] memory layers) private view {
        string[7] memory voices = ["glass", "bell", "kalimba", "marimba", "musicbox", "pad", "knock"];
        string[4] memory directions = ["forward", "reverse", "pingpong", "orbit"];
        // Check every element and the first absent index, so omitted/extra layers cannot pass.
        assertFalse(
            vm.keyExistsJson(json, string.concat(".properties.sound_theme.layers[", vm.toString(layers.length), "]"))
        );
        for (uint256 i; i < layers.length; ++i) {
            Sound.SoundLayer memory l = layers[i];
            string memory p = string.concat(".properties.sound_theme.layers[", vm.toString(i), "].");
            assertEq(vm.parseJsonString(json, string.concat(p, "voice")), voices[l.voice]);
            assertEq(vm.parseJsonString(json, string.concat(p, "direction")), directions[l.direction]);
            assertEq(vm.parseJsonUint(json, string.concat(p, "gainBps")), l.gainBps);
            assertEq(vm.parseJsonInt(json, string.concat(p, "panBps")), l.panBps);
            assertEq(vm.parseJsonInt(json, string.concat(p, "octave")), l.octave);
            assertEq(vm.parseJsonInt(json, string.concat(p, "detuneCents")), l.detuneCents);
            assertEq(vm.parseJsonUint(json, string.concat(p, "pulses")), l.pulses);
            assertEq(vm.parseJsonInt(json, string.concat(p, "rotation")), l.rotation);
            assertEq(vm.parseJsonUint(json, string.concat(p, "durationCentiBeats")), l.durationCentiBeats);
            assertEq(vm.parseJsonBool(json, string.concat(p, "respond")), l.respond);
            assertEq(vm.parseJsonBool(json, string.concat(p, "muted")), l.muted);
            int256[] memory notes = vm.parseJsonIntArray(json, string.concat(p, "melody"));
            assertEq(notes.length, l.melody.length);
            for (uint256 j; j < notes.length; ++j) {
                assertEq(notes[j], l.melody[j]);
            }
        }
    }

    /// @dev Parse numeric JSON tokens into integers; this does not call the production decimal formatter.
    function _scaledDecimals(string memory json, string memory key, uint256 precision)
        private
        pure
        returns (int256[] memory values)
    {
        string[] memory parts = vm.split(json, string.concat('"', key, '":'));
        values = new int256[](parts.length - 1);
        for (uint256 i = 1; i < parts.length; ++i) {
            bytes memory token = bytes(parts[i]);
            bool negative = token[0] == "-";
            uint256 n;
            uint256 fractional;
            bool dot;
            for (uint256 j = negative ? 1 : 0; j < token.length && token[j] != "," && token[j] != "}"; ++j) {
                if (token[j] == ".") {
                    assertFalse(dot, "multiple decimal points");
                    dot = true;
                } else {
                    assertTrue(token[j] >= "0" && token[j] <= "9", "not a numeric JSON token");
                    n = 10 * n + uint8(token[j]) - 48;
                    if (dot) ++fractional;
                }
            }
            assertLe(fractional, precision, "inexact playback value");
            n *= 10 ** (precision - fractional);
            values[i - 1] = negative ? -int256(n) : int256(n);
        }
    }

    function _assertSVG(string memory image, uint256 id, Sound.SoundLayer[] memory layers) private {
        assertEq(vm.indexOf(image, SVG_PREFIX), 0);
        string memory encoded = _suffix(image, bytes(SVG_PREFIX).length);
        string memory svg = string(_decodeBase64(encoded));
        assertEq(vm.toBase64(svg), encoded, "invalid base64 padding or payload");
        assertEq(vm.indexOf(svg, "<svg "), 0, "image is not a single base64 SVG");
        assertTrue(vm.contains(svg, "</svg>"));
        assertFalse(vm.contains(svg, "<script"));
        assertTrue(vm.contains(svg, string.concat("SOUND / ", vm.toString(id), "</text>")));
        string[7] memory colors = ["75F4D3", "FFD47D", "FDA284", "FF80B7", "C4ABFF", "88B6FF", "CAED80"];
        uint256 hits;
        for (uint256 i; i < layers.length; ++i) {
            hits += layers[i].pulses;
            string memory radius = vm.toString(204 - 24 * i);
            string memory group = string.concat(
                '<g fill="#',
                colors[layers[i].voice],
                layers[i].muted ? '" opacity=".32">' : '">',
                '<circle r="',
                radius,
                '"'
            );
            assertTrue(vm.contains(svg, group), "voice color or mute applied to wrong ring");
            bool[12] memory expected = _hitPositions(layers[i]);
            for (uint256 beat; beat < 12; ++beat) {
                // Every position must occur once, regardless of rotation or pulse count.
                string memory marker =
                    string.concat('<circle transform="rotate(', vm.toString(beat * 30), ')" cy="-', radius, '"');
                assertEq(vm.split(svg, marker).length - 1, 1);
                assertTrue(
                    vm.contains(svg, string.concat(marker, expected[beat] ? ' r="8"' : ' r="2"')),
                    "wrong hit or rest at this rotation"
                );
            }
        }
        assertEq(vm.split(svg, ' r="8"').length - 1, hits);
        assertEq(vm.split(svg, ' r="2"').length - 1, 12 * layers.length - hits);
    }

    // Enumerate evenly spaced hits instead of using the renderer's per-beat accumulator.
    // Hit k falls on the first beat at or after 12*k/pulses, then rotates clockwise.
    function _hitPositions(Sound.SoundLayer memory layer) private pure returns (bool[12] memory hits) {
        uint256 pulses = layer.pulses;
        for (uint256 k; k < pulses; ++k) {
            uint256 unrotated = (12 * k + pulses - 1) / pulses;
            int256 position = (int256(unrotated) + layer.rotation) % 12;
            if (position < 0) position += 12;
            hits[uint256(position)] = true;
        }
    }

    function _suffix(string memory input, uint256 start) private pure returns (string memory) {
        bytes memory raw = bytes(input);
        bytes memory result = new bytes(raw.length - start);
        for (uint256 i; i < result.length; ++i) {
            result[i] = raw[start + i];
        }
        return string(result);
    }

    function _decodeBase64(string memory text) private pure returns (bytes memory out) {
        bytes memory raw = bytes(text);
        require(raw.length != 0 && raw.length % 4 == 0, "base64 length");
        uint256 padding = raw[raw.length - 1] == "=" ? 1 : 0;
        if (raw[raw.length - 2] == "=") ++padding;
        out = new bytes(raw.length / 4 * 3 - padding);
        uint256 cursor;
        for (uint256 i; i < raw.length; i += 4) {
            uint256 word;
            for (uint256 j; j < 4; ++j) {
                bytes1 c = raw[i + j];
                uint256 v;
                if (c >= "A" && c <= "Z") v = uint8(c) - 65;
                else if (c >= "a" && c <= "z") v = uint8(c) - 71;
                else if (c >= "0" && c <= "9") v = uint8(c) + 4;
                else if (c == "+") v = 62;
                else if (c == "/") v = 63;
                else require(c == "=" && i + j >= raw.length - padding, "base64 alphabet");
                word = (word << 6) | v;
            }
            for (uint256 j; j < 3 && cursor < out.length; ++j) {
                out[cursor++] = bytes1(uint8(word >> (16 - 8 * j)));
            }
        }
    }
}
