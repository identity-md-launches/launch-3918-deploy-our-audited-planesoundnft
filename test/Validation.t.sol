// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PlaneSoundNFT as Sound} from "../src/PlaneSoundNFT.sol";
import {SoundFixture} from "./SoundFixture.sol";

contract ValidationTest is SoundFixture {
    function _reject(Sound.SoundWorldInput memory w, bytes4 reason) internal {
        if (reason == Sound.InvalidLayer.selector) {
            vm.expectRevert(abi.encodeWithSelector(reason, w.layers.length - 1));
        } else {
            vm.expectRevert(reason);
        }
        _mint(w);
        assertFalse(sound.recipeClaimed(keccak256(abi.encode(w))));
        assertEq(sound.totalSupply(), 0);
        assertEq(sound.pendingWithdrawals(TREASURY), 0);
        assertEq(address(sound).balance, 0);
    }

    function testWorldBounds() public {
        _reject(_world(0), Sound.InvalidLayerCount.selector);
        _reject(_world(8), Sound.InvalidLayerCount.selector);
        Sound.SoundWorldInput memory w = _world(1);
        w.scale = 5;
        _reject(w, Sound.InvalidWorld.selector);
        w.scale = 4;
        w.rootCents = -1201;
        _reject(w, Sound.InvalidWorld.selector);
        w.rootCents = 1201;
        _reject(w, Sound.InvalidWorld.selector);
        w.rootCents = 1200;
        w.speedBps = 249;
        _reject(w, Sound.InvalidWorld.selector);
        w.speedBps = 4001;
        _reject(w, Sound.InvalidWorld.selector);
    }

    function testLastLayerBounds() public {
        Sound.SoundWorldInput memory w = _world(7);
        Sound.SoundLayer memory l = w.layers[6];
        l.voice = 7;
        _reject(w, Sound.InvalidLayer.selector);
        l.voice = 6;
        l.gainBps = 3501;
        _reject(w, Sound.InvalidLayer.selector);
        l.gainBps = 3500;
        l.panBps = -1001;
        _reject(w, Sound.InvalidLayer.selector);
        l.panBps = 1001;
        _reject(w, Sound.InvalidLayer.selector);
        l.panBps = 1000;
        l.octave = -4;
        _reject(w, Sound.InvalidLayer.selector);
        l.octave = 4;
        _reject(w, Sound.InvalidLayer.selector);
        l.octave = 3;
        l.detuneCents = -1201;
        _reject(w, Sound.InvalidLayer.selector);
        l.detuneCents = 1201;
        _reject(w, Sound.InvalidLayer.selector);
        l.detuneCents = 1200;
        l.pulses = 13;
        _reject(w, Sound.InvalidLayer.selector);
        l.pulses = 12;
        l.rotation = -121;
        _reject(w, Sound.InvalidLayer.selector);
        l.rotation = 121;
        _reject(w, Sound.InvalidLayer.selector);
        l.rotation = 120;
        l.direction = 4;
        _reject(w, Sound.InvalidLayer.selector);
        l.direction = 3;
        l.durationCentiBeats = 9;
        _reject(w, Sound.InvalidLayer.selector);
        l.durationCentiBeats = 1201;
        _reject(w, Sound.InvalidLayer.selector);
        l.durationCentiBeats = 1200;
        l.melody = new int8[](0);
        _reject(w, Sound.InvalidLayer.selector);
        l.melody = new int8[](33);
        _reject(w, Sound.InvalidLayer.selector);
        l.melody = new int8[](32);
        assertEq(_mint(w), 1);
    }

    function testValidExtremes() public {
        Sound.SoundWorldInput memory w;
        w.name = " ";
        w.rootCents = -1200;
        w.speedBps = 250;
        w.layers = new Sound.SoundLayer[](1);
        w.layers[0] = Sound.SoundLayer(0, 0, -1000, -3, -1200, 0, -120, 0, 10, false, false, new int8[](1));
        assertEq(_mint(w), 1);
        assertEq(abi.encode(sound.soundWorld(1)), abi.encode(w));
        w.name = _repeat("~", 64);
        w.scale = 4;
        w.rootCents = 1200;
        w.speedBps = 4000;
        w.boardEnabled = true;
        w.epoch = type(uint32).max;
        w.bundleHash = bytes32(type(uint256).max);
        w.bundleCid = _repeat("l", 96);
        w.layers[0] = Sound.SoundLayer(6, 3500, 1000, 3, 1200, 12, 120, 3, 1200, true, true, new int8[](32));
        assertEq(_mint(w), 2);
        assertEq(abi.encode(sound.soundWorld(2)), abi.encode(w));
    }

    function testNameLengthsAndUnsafeBytes() public {
        Sound.SoundWorldInput memory w = _world(1);
        w.name = "";
        _reject(w, Sound.InvalidName.selector);
        w.name = _repeat("a", 65);
        _reject(w, Sound.InvalidName.selector);
        bytes memory bad = hex"001f0a3c3e22275c7f80ff";
        for (uint256 i; i < bad.length; ++i) {
            w.name = string(bytes.concat("last", bad[i]));
            _reject(w, Sound.InvalidName.selector);
        }
    }

    function testCidLengthsAlphabetsAndInjection() public {
        Sound.SoundWorldInput memory w = _world(1);
        w.bundleCid = _repeat("a", 97);
        _reject(w, Sound.InvalidCid.selector);
        bytes memory bad = hex"000a203c3e22275c2f3a3f232e2526307fff";
        for (uint256 i; i < bad.length; ++i) {
            w.bundleCid = string(bytes.concat("bafy", bad[i]));
            _reject(w, Sound.InvalidCid.selector);
        }
        w.bundleCid = "QmIlO1";
        _reject(w, Sound.InvalidCid.selector);
        w.bundleCid = "QmYwAPJzv5CZsnAzt8auVZRnGiRA8Y3T9xE74Jvhvz6xn3";
        _mint(w);
        w.bundleCid = "bafyabcdefghijklmnopqrstuvwxyz234567";
        _mint(w);
        w.bundleCid = "BAFYABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
        _mint(w);
    }

    /// @dev Each prefix identifies exactly one alphabet. A valid final byte
    /// must still belong to that alphabet, even if another accepts it too.
    function testFuzzCidRequiresOneAlphabetForTheEntireComponent(bytes1 tail) public {
        _checkAlphabet("bl", "abcdefghijklmnopqrstuvwxyz234567", tail);
        _checkAlphabet("BI", "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567", tail);
        _checkAlphabet("Qm1", "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz", tail);
    }

    function _checkAlphabet(bytes memory prefix, bytes memory alphabet, bytes1 tail) private {
        Sound.SoundWorldInput memory w = _world(1);
        w.bundleCid = string(bytes.concat(prefix, tail));
        for (uint256 i; i < alphabet.length; ++i) {
            if (tail == alphabet[i]) {
                assertEq(sound.recipeHash(w), keccak256(abi.encode(w)));
                return;
            }
        }
        _reject(w, Sound.InvalidCid.selector);
    }

    function testFuzzNameByte(uint8 x) public {
        Sound.SoundWorldInput memory w = _world(1);
        w.name = string(bytes.concat("prefix", bytes1(x), "suffix"));
        if (x < 32 || x > 126 || x == 34 || x == 39 || x == 60 || x == 62 || x == 92) {
            _reject(w, Sound.InvalidName.selector);
        } else {
            assertEq(sound.soundWorld(_mint(w)).name, w.name);
        }
    }

    function testFuzzNestedRoundTrip(uint8 n, uint8 length, int8 note, bytes32 bundle, uint32 epoch, int16 cents)
        public
    {
        Sound.SoundWorldInput memory w = _world(1 + n % 7);
        w.bundleHash = bundle;
        w.epoch = epoch;
        w.rootCents = cents % 1201;
        w.scale = n % 5;
        Sound.SoundLayer memory last = w.layers[w.layers.length - 1];
        last.melody = new int8[](1 + length % 32);
        last.melody[last.melody.length - 1] = note;
        last.panBps = cents % 1001;
        last.rotation = note % 121;
        uint256 id = _mint(w);
        assertEq(abi.encode(sound.soundWorld(id)), abi.encode(w));
        assertEq(sound.recipeHashOf(id), keccak256(abi.encode(w)));
        vm.expectRevert(Sound.DuplicateRecipe.selector);
        _mint(w);
    }
}
