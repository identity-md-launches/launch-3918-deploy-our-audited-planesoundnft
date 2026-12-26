// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PlaneSoundNFT as Sound} from "../src/PlaneSoundNFT.sol";
import {RhythmCard} from "../src/RhythmCard.sol";
import {SoundFixture} from "./SoundFixture.sol";

contract MetadataTest is SoundFixture {
    string private constant PREFIX = "data:application/json;utf8,";

    function _json(uint256 id) private view returns (string memory) {
        string memory uri = sound.tokenURI(id);
        assertEq(vm.indexOf(uri, string.concat(PREFIX, "{")), 0);
        return vm.replace(uri, PREFIX, "");
    }

    function testExactThemeAndAttributesWithoutBundle() public {
        string memory json = _json(_mint(_world(1)));
        string memory expected = string.concat(
            '{"schema":"ein-sound-theme/1","name":"Tile & Tide","scale":"pentatonic",',
            '"rootCents":-117,"speedBps":1005,"speed":1.005,"clock":"ein-clock/1","beatSeconds":"10/27",',
            '"loopBeats":12,"boardEnabled":true,"epoch":7,',
            '"bundleHash":"0x0000000000000000000000000000000000000000000000000000000000000000",',
            '"bundleCid":"","layers":[{"voice":"glass","gainBps":305,"gain":0.0305,"panBps":-5,',
            '"pan":-0.005,"octave":-2,"detuneCents":31,"pulses":3,"rotation":-1,"direction":"forward",',
            '"durationCentiBeats":108,"durationBeats":1.08,"respond":true,"muted":false,"melody":[-128,0,127]}]}'
        );
        assertTrue(vm.contains(json, string.concat('"properties":{"sound_theme":', expected, "}}")));
        assertEq(vm.parseJsonString(json, ".name"), "Tile & Tide");
        assertGt(bytes(vm.parseJsonString(json, ".description")).length, 0);
        assertEq(vm.parseJsonString(json, ".attributes[0].trait_type"), "Asset type");
        assertEq(vm.parseJsonString(json, ".attributes[0].value"), "PlaneSoundNFT");
        assertEq(vm.parseJsonUint(json, ".attributes[1].value"), 1);
        assertEq(vm.parseJsonString(json, ".attributes[2].value"), "pentatonic");
        assertEq(vm.parseJsonUint(json, ".attributes[3].value"), 12);
        assertEq(vm.parseJsonString(json, ".attributes[4].value"), "glass");
        assertFalse(vm.keyExistsJson(json, ".animation_url"));
    }

    function testBundleAndSevenVoices() public {
        Sound.SoundWorldInput memory w = _world(7);
        w.bundleCid = "bafyexample";
        w.bundleHash = keccak256("sample archive");
        w.boardEnabled = false;
        w.epoch = type(uint32).max;
        string memory json = _json(_mint(w));
        assertEq(vm.parseJsonString(json, ".animation_url"), "ipfs://bafyexample/index.html");
        assertEq(
            vm.parseJsonString(json, ".attributes[4].value"), "glass, bell, kalimba, marimba, musicbox, pad, knock"
        );
        assertEq(vm.parseJsonBytes32(json, ".properties.sound_theme.bundleHash"), w.bundleHash);
        assertEq(vm.parseJsonString(json, ".properties.sound_theme.bundleCid"), w.bundleCid);
        assertEq(vm.parseJsonUint(json, ".properties.sound_theme.epoch"), w.epoch);
        assertFalse(vm.parseJsonBool(json, ".properties.sound_theme.boardEnabled"));
        string[7] memory voices = ["glass", "bell", "kalimba", "marimba", "musicbox", "pad", "knock"];
        string[4] memory directions = ["forward", "reverse", "pingpong", "orbit"];
        for (uint256 i; i < 7; ++i) {
            string memory path = string.concat(".properties.sound_theme.layers[", vm.toString(i), "].");
            assertEq(vm.parseJsonString(json, string.concat(path, "voice")), voices[i]);
            assertEq(vm.parseJsonString(json, string.concat(path, "direction")), directions[i % 4]);
            assertEq(vm.parseJsonBool(json, string.concat(path, "muted")), i % 2 == 1);
            assertEq(vm.parseJsonUint(json, string.concat(path, "pulses")), 3 + i);
            int256[] memory notes = vm.parseJsonIntArray(json, string.concat(path, "melody"));
            assertEq(notes.length, 3);
            assertEq(notes[0], -128);
            assertEq(notes[1], 0);
            assertEq(notes[2], 127);
        }
    }

    function testDataUriAndSvgEscapingAndSingleBase64() public {
        Sound.SoundWorldInput memory w = _world(1);
        w.name = "A&B%22#? / +; , = 12345678901234&";
        string memory json = _json(_mint(w));
        assertEq(vm.parseJsonString(json, ".name"), w.name);
        assertEq(vm.parseJsonString(json, ".properties.sound_theme.name"), w.name);
        assertFalse(vm.contains(json, "%"));
        assertFalse(vm.contains(json, "#"));
        assertFalse(vm.contains(json, "?"));
        string memory svg = RhythmCard.card("1", w.name, "pentatonic", 1, RhythmCard.ring(0, 0, 3, -1, false));
        assertTrue(vm.contains(svg, "A&amp;B%22#?"));
        assertTrue(vm.contains(svg, 'dy="30">&amp;</tspan>'));
        assertEq(vm.parseJsonString(json, ".image"), string.concat("data:image/svg+xml;base64,", vm.toBase64(svg)));
    }

    function testEuclideanHitsAndRotation() public {
        string memory ring = RhythmCard.ring(0, 0, 3, -1, false);
        assertEq(vm.split(ring, ' r="8"').length - 1, 3);
        assertTrue(vm.contains(ring, 'rotate(330)" cy="-204" r="8"'));
        assertTrue(vm.contains(ring, 'rotate(90)" cy="-204" r="8"'));
        assertTrue(vm.contains(ring, 'rotate(210)" cy="-204" r="8"'));
        assertEq(ring, RhythmCard.ring(0, 0, 3, 11, false));
        assertEq(RhythmCard.ring(2, 1, 5, -120, true), RhythmCard.ring(2, 1, 5, 120, true));
        for (uint8 n; n <= 12; ++n) {
            string memory pattern = RhythmCard.ring(6, 6, n, 2, true);
            assertEq(vm.split(pattern, ' r="8"').length - 1, n);
            assertEq(vm.split(pattern, ' r="2"').length - 1, 12 - n);
            assertTrue(vm.contains(pattern, 'opacity=".32"'));
        }
    }

    function testGasSevenFullLayersColdRead() public {
        Sound.SoundWorldInput memory w = _world(7);
        w.name = _repeat("?", 64);
        w.scale = 4;
        w.rootCents = -1200;
        w.speedBps = 4000;
        w.bundleHash = keccak256("maximum");
        w.bundleCid = _repeat("b", 96);
        w.epoch = type(uint32).max;
        for (uint256 i; i < 7; ++i) {
            Sound.SoundLayer memory l = w.layers[i];
            l.gainBps = 3500;
            l.octave = -3;
            l.detuneCents = -1200;
            l.panBps = -1000;
            l.rotation = -120;
            l.pulses = 0; // Inactive markers have longer SVG than active markers.
            l.durationCentiBeats = 1200;
            l.melody = new int8[](32);
            for (uint256 j; j < 32; ++j) {
                l.melody[j] = -128;
            }
        }
        uint256 mintStart = gasleft();
        uint256 id = _mint(w);
        emit log_named_uint("Full mint including caller encoding", mintStart - gasleft());
        vm.cool(address(sound));
        uint256 beforeCall = gasleft();
        string memory uri = sound.tokenURI(id);
        uint256 spent = beforeCall - gasleft();
        emit log_named_uint("Cold tokenURI gas including return copy", spent);
        emit log_named_uint("URI bytes", bytes(uri).length);
        assertLt(spent, 4_000_000);
        string memory json = vm.replace(uri, PREFIX, "");
        assertEq(vm.parseJsonString(json, ".name"), w.name);
        assertEq(vm.parseJsonInt(json, ".properties.sound_theme.layers[6].melody[31]"), -128);
        assertTrue(vm.contains(json, '"pan":-1.000'));
        assertTrue(vm.contains(json, '"durationBeats":12.00'));
    }
}
