// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {PlaneSoundNFT as Sound} from "../src/PlaneSoundNFT.sol";

abstract contract SoundFixture is Test {
    address internal constant COMPOSER = address(0xC0FFEE);
    address internal constant HOLDER = address(0xB0B);
    address internal constant PLAYER = address(0xA11CE);
    address internal constant TREASURY = 0x293a101C65A367263141E0F354f1c6fCD190CEf3;
    uint256 internal constant MINT = 0.005 ether;
    uint256 internal constant BIND = 0.001 ether;

    Sound internal sound;

    function setUp() public virtual {
        sound = new Sound();
        vm.deal(COMPOSER, 1 ether);
        vm.deal(HOLDER, 1 ether);
        vm.deal(PLAYER, 1 ether);
    }

    function _world(uint256 count) internal pure returns (Sound.SoundWorldInput memory w) {
        w.name = "Tile & Tide";
        w.scale = 2;
        w.rootCents = -117;
        w.speedBps = 1005;
        w.boardEnabled = true;
        w.epoch = 7;
        w.layers = new Sound.SoundLayer[](count);
        for (uint8 i; i < count; ++i) {
            Sound.SoundLayer memory l;
            l.voice = i % 7;
            l.gainBps = 305;
            l.panBps = -5;
            l.octave = -2;
            l.detuneCents = 31;
            l.pulses = 3 + i;
            l.rotation = -1;
            l.direction = i % 4;
            l.durationCentiBeats = 108;
            l.respond = true;
            l.muted = i % 2 == 1;
            l.melody = new int8[](3);
            l.melody[0] = -128;
            l.melody[1] = 0;
            l.melody[2] = 127;
            w.layers[i] = l;
        }
    }

    function _mint(Sound.SoundWorldInput memory w) internal returns (uint256) {
        vm.prank(COMPOSER);
        return sound.mintSoundWorld{value: MINT}(w);
    }

    function _repeat(bytes1 c, uint256 count) internal pure returns (string memory) {
        bytes memory value = new bytes(count);
        for (uint256 i; i < count; ++i) {
            value[i] = c;
        }
        return string(value);
    }
}
