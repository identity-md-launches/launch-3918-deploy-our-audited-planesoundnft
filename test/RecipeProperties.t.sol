// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PlaneSoundNFT as Sound} from "src/PlaneSoundNFT.sol";
import {PullPayments} from "src/PullPayments.sol";
import {RecipeGenerator} from "./properties/RecipeGenerator.sol";

contract RecipePropertiesTest is RecipeGenerator {
    /// forge-config: default.fuzz.runs = 512
    function testFuzzLayerOrderUsesDecodedOffsetsAndMelodyLengths(bytes32 seed, uint8 lengthSeed) public {
        Sound.SoundWorldInput memory w = _world(2);
        // The two layers differ only by a trailing zero note. Each melody fits
        // in one storage word, so their lengths distinguish identical packed data.
        uint256 n = bound(lengthSeed, 1, 31);
        w.layers[1] = abi.decode(abi.encode(w.layers[0]), (Sound.SoundLayer));
        w.layers[0].melody = new int8[](n);
        w.layers[1].melody = new int8[](n + 1);
        for (uint256 i; i < n; ++i) {
            w.layers[0].melody[i] = int8(uint8(seed[i]));
            w.layers[1].melody[i] = w.layers[0].melody[i];
        }
        bytes memory original = abi.encode(w);
        assertEq(_mint(w), 1);

        // Reverse the order by changing just the two relative offsets in the
        // layers array. Leave the actual layer data in its original order.
        bytes memory reordered = abi.encode(w);
        // Tuple offset, nine head words, short name, empty CID, array size.
        uint256 first = (1 + 9 + 2 + 1 + 1) * 32;
        for (uint256 i = first; i < first + 32; ++i) {
            (reordered[i], reordered[i + 32]) = (reordered[i + 32], reordered[i]);
        }
        (w.layers[0], w.layers[1]) = (w.layers[1], w.layers[0]);
        bytes memory canonical = abi.encode(w);
        assertNotEq(reordered, canonical);
        assertEq(abi.encode(abi.decode(reordered, (Sound.SoundWorldInput))), canonical);
        bytes32 hash = keccak256(canonical);
        assertEq(sound.recipeHash(w), hash);
        assertFalse(sound.recipeClaimed(hash));

        vm.prank(HOLDER);
        (bool ok, bytes memory result) =
            address(sound).call{value: MINT}(bytes.concat(sound.mintSoundWorld.selector, reordered));
        assertTrue(ok);
        assertEq(abi.decode(result, (uint256)), 2);
        assertEq(sound.recipeHashOf(2), hash);
        assertEq(abi.encode(sound.soundWorld(2)), canonical);
        assertEq(abi.encode(sound.soundWorld(1)), original);
        vm.expectRevert(Sound.DuplicateRecipe.selector);
        _mint(w);
        assertEq(sound.totalSupply(), 2);
        assertEq(sound.pendingWithdrawals(TREASURY), 2 * MINT);
    }

    /// forge-config: default.fuzz.runs = 512
    function testFuzzEveryStoredFieldRoundTrips(bytes32 seed, uint8 layers, uint8 melody) public {
        Sound.SoundWorldInput memory w = _generatedWorld(seed, layers, melody);
        bytes memory encoded = abi.encode(w);
        bytes32 commitment = keccak256(encoded);
        assertEq(sound.recipeHash(w), commitment);
        uint256 id = _mint(w);
        assertEq(abi.encode(sound.soundWorld(id)), encoded);
        assertEq(sound.recipeHashOf(id), commitment);
        assertTrue(sound.recipeClaimed(commitment));
        vm.prank(COMPOSER);
        sound.transferFrom(COMPOSER, HOLDER, id);
        vm.expectRevert(Sound.DuplicateRecipe.selector);
        vm.prank(HOLDER);
        sound.mintSoundWorld{value: MINT}(w);
        assertEq(sound.totalSupply(), 1);
        assertEq(sound.creatorOf(id), COMPOSER);
        assertEq(sound.pendingWithdrawals(TREASURY), MINT);
        assertEq(address(sound).balance, MINT);
    }

    function testEveryRecipeFieldAndArrayOrderIsPartOfIdentity() public {
        Sound.SoundWorldInput memory original = _world(2);
        bytes memory encoded = abi.encode(original);
        bytes32 hash = sound.recipeHash(original);
        _mint(original);
        // Change exactly one field, always starting again from the same original tuple.
        for (uint256 field; field < 23; ++field) {
            Sound.SoundWorldInput memory w = abi.decode(encoded, (Sound.SoundWorldInput));
            if (field == 0) {
                w.name = "Tile & tide";
            } else if (field == 1) {
                ++w.scale;
            } else if (field == 2) {
                ++w.rootCents;
            } else if (field == 3) {
                ++w.speedBps;
            } else if (field == 4) {
                w.boardEnabled = !w.boardEnabled;
            } else if (field == 5) {
                ++w.epoch;
            } else if (field == 6) {
                w.bundleHash = bytes32(uint256(1));
            } else if (field == 7) {
                w.bundleCid = "bafyexample";
            } else if (field == 8) {
                ++w.layers[0].voice;
            } else if (field == 9) {
                ++w.layers[0].gainBps;
            } else if (field == 10) {
                ++w.layers[0].panBps;
            } else if (field == 11) {
                ++w.layers[0].octave;
            } else if (field == 12) {
                ++w.layers[0].detuneCents;
            } else if (field == 13) {
                ++w.layers[0].pulses;
            } else if (field == 14) {
                ++w.layers[0].rotation;
            } else if (field == 15) {
                ++w.layers[0].direction;
            } else if (field == 16) {
                ++w.layers[0].durationCentiBeats;
            } else if (field == 17) {
                w.layers[0].respond = !w.layers[0].respond;
            } else if (field == 18) {
                w.layers[0].muted = !w.layers[0].muted;
            } else if (field == 19) {
                ++w.layers[0].melody[0];
            } else if (field == 20) {
                (w.layers[0], w.layers[1]) = (w.layers[1], w.layers[0]);
            } else if (field == 21) {
                (w.layers[0].melody[0], w.layers[0].melody[2]) = (w.layers[0].melody[2], w.layers[0].melody[0]);
            } else {
                w.layers[0].melody = new int8[](4);
                w.layers[0].melody[0] = -128;
                w.layers[0].melody[2] = 127;
            }
            bytes32 changed = sound.recipeHash(w);
            assertNotEq(changed, hash, "recipe field omitted from commitment");
            assertFalse(sound.recipeClaimed(changed));
            uint256 id = _mint(w);
            assertEq(id, field + 2);
            assertEq(abi.encode(sound.soundWorld(id)), abi.encode(w));
            vm.expectRevert(Sound.DuplicateRecipe.selector);
            _mint(w);
        }
        assertEq(abi.encode(sound.soundWorld(1)), encoded, "later mints changed original storage");
    }

    /// forge-config: default.fuzz.runs = 512
    function testFuzzInvalidLayerAtAnyIndexIsAtomic(uint8 indexSeed, uint8 fieldSeed, bool upper) public {
        Sound.SoundWorldInput memory w = _world(7);
        uint256 index = bound(indexSeed, 0, 6);
        uint256 field = bound(fieldSeed, 0, 9);
        Sound.SoundLayer memory l = w.layers[index];
        if (field == 0) l.voice = 7;
        else if (field == 1) l.gainBps = 3501;
        else if (field == 2) l.panBps = upper ? int16(1001) : int16(-1001);
        else if (field == 3) l.octave = upper ? int8(4) : int8(-4);
        else if (field == 4) l.detuneCents = upper ? int16(1201) : int16(-1201);
        else if (field == 5) l.pulses = 13;
        else if (field == 6) l.rotation = upper ? int8(121) : int8(-121);
        else if (field == 7) l.direction = 4;
        else if (field == 8) l.durationCentiBeats = upper ? uint16(1201) : uint16(9);
        else l.melody = new int8[](upper ? 33 : 0);
        bytes memory errorData = abi.encodeWithSelector(Sound.InvalidLayer.selector, index);
        vm.expectRevert(errorData);
        sound.recipeHash(w);
        vm.expectRevert(errorData);
        _mint(w);
        assertEq(sound.totalSupply(), 0);
        assertEq(sound.creatorOf(1), address(0));
        assertEq(sound.recipeHashOf(1), bytes32(0));
        assertFalse(sound.recipeClaimed(keccak256(abi.encode(w))));
        assertEq(sound.pendingWithdrawals(TREASURY), 0);
        assertEq(address(sound).balance, 0);
        // Correcting the input must work immediately: a validation revert cannot latch the guard.
        Sound.SoundWorldInput memory valid = _world(7);
        assertEq(_mint(valid), 1);
    }

    /// forge-config: default.fuzz.runs = 512
    function testFuzzEveryIncorrectMintFeeIsRejected(uint256 payment) public {
        payment = bound(payment, 0, 1 ether);
        if (payment == MINT) ++payment;
        Sound.SoundWorldInput memory w = _world(1);
        uint256 beforeBalance = COMPOSER.balance;
        vm.expectRevert(PullPayments.IncorrectFee.selector);
        vm.prank(COMPOSER);
        sound.mintSoundWorld{value: payment}(w);
        assertEq(COMPOSER.balance, beforeBalance);
        assertEq(address(sound).balance, 0);
        assertEq(sound.pendingWithdrawals(TREASURY), 0);
        assertEq(sound.totalSupply(), 0);
        assertFalse(sound.recipeClaimed(keccak256(abi.encode(w))));
    }

    function testAllByteValuesInNameAreValidatedAtFinalPosition() public {
        Sound.SoundWorldInput memory w = _world(1);
        bytes memory title = bytes(_repeat("x", 64));
        for (uint256 value; value < 256; ++value) {
            title[63] = bytes1(uint8(value));
            w.name = string(title);
            bool valid =
                value >= 32 && value <= 126 && value != 34 && value != 39 && value != 60 && value != 62 && value != 92;
            if (!valid) vm.expectRevert(Sound.InvalidName.selector);
            bytes32 hash = sound.recipeHash(w);
            if (valid) assertEq(hash, keccak256(abi.encode(w)));
        }
    }
}
