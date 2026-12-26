// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {MainnetPlanes} from "../fixtures/MainnetPlanes.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {PlaneSoundNFT as Sound} from "src/PlaneSoundNFT.sol";
import {PlaneSoundBinder as Binder} from "src/PlaneSoundBinder.sol";
import {PullPayments} from "src/PullPayments.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

contract StatefulReceiver is IERC721Receiver {
    bool public rejectETH;
    bool public callbackViolation;

    function setReject(bool reject) external {
        rejectETH = reject;
    }

    receive() external payable {
        require(!rejectETH, "receiver declines payment");
        PullPayments ledger = PullPayments(msg.sender);
        if (ledger.pendingWithdrawals(address(this)) != 0) callbackViolation = true;
        (bool ok, bytes memory reason) = msg.sender.call(abi.encodeCall(ledger.claimEarnings, ()));
        if (
            ok
                || keccak256(reason)
                    != keccak256(abi.encodeWithSelector(ReentrancyGuard.ReentrancyGuardReentrantCall.selector))
        ) {
            callbackViolation = true;
        }
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }
}

/// @notice A model of two independent ledgers, six actors and two collections.
/// @dev Expected balances come from accepted actions and fixed spec amounts, never from ledger getters.
/// Unexpected outcomes set a sticky flag. The runner also fails on any handler revert.
contract SoundWorldHandler is MainnetPlanes {
    uint256 public constant ACTORS = 6;
    uint256 public constant MINT = 0.005 ether;
    uint256 public constant BIND = 0.001 ether;
    address public constant TREASURY = 0x293a101C65A367263141E0F354f1c6fCD190CEf3;

    Sound public immutable sound;
    Binder public immutable binder;
    StatefulReceiver public immutable receiver;
    address[6] public actors;

    uint256 public minted;
    uint256 public binds;
    uint256 public transfers;
    uint256 public clears;
    uint256 public rejectedCalls;
    uint256 public claims;
    uint256 public mintPaidOut;
    uint256 public bindPaidOut;
    uint256 public mintSurplus;
    uint256 public bindSurplus;
    bool public actionFailure;

    mapping(address => uint256) public expectedMintCredit;
    mapping(address => uint256) public expectedBindCredit;
    mapping(address => uint256) public expectedWalletBalance;
    mapping(address => uint256) public lifetimeBindCredit;
    mapping(address => uint256) public claimedBindCredit;
    mapping(address => uint256) public expectedSoundBalance;
    mapping(address => address) public operatorFor;
    mapping(address => bool) public operatorEnabled;
    mapping(uint256 => address) public expectedOwner;
    mapping(uint256 => address) public expectedCreator;
    mapping(uint256 => bytes32) public expectedRecipe;
    mapping(uint256 => bytes) private mintedInputs;
    mapping(address => mapping(uint256 => address)) public expectedPlaneOwner;
    mapping(address => mapping(uint256 => uint256)) public expectedBinding;

    constructor(Sound sound_, Binder binder_) {
        sound = sound_;
        binder = binder_;
        receiver = new StatefulReceiver();
        // Test actors only; the production treasury is the address in the brief.
        actors = [address(0x10001), address(0x10002), address(0x10003), address(0x10004), TREASURY, address(receiver)];
        for (uint256 i; i < ACTORS; ++i) {
            vm.deal(actors[i], 100 ether);
            expectedWalletBalance[actors[i]] = 100 ether;
            operatorFor[actors[i]] = actors[(i + 1) % ACTORS];
            _seedPlane(art, i + 1, actors[i]);
            _seedPlane(level, i + 1, actors[i]);
            expectedPlaneOwner[address(art)][i + 1] = actors[i];
            expectedPlaneOwner[address(level)][i + 1] = actors[i];
        }
    }

    function mint(uint256 actorSeed, uint256 recipeSeed) public {
        // Bound invariant bookkeeping; the separate supply-boundary unit test exercises edition 10,000.
        if (minted >= 64) return;
        address actor = actors[bound(actorSeed, 0, ACTORS - 1)];
        Sound.SoundWorldInput memory w;
        w.name = "Stateful world";
        w.epoch = uint32(minted + 1);
        w.scale = uint8(recipeSeed % 5);
        w.rootCents = int16(int256(recipeSeed % 2401) - 1200);
        w.speedBps = uint16(250 + recipeSeed % 3751);
        w.boardEnabled = recipeSeed % 2 == 0;
        w.layers = new Sound.SoundLayer[](1 + recipeSeed % 2);
        for (uint256 i; i < w.layers.length; ++i) {
            w.layers[i].voice = uint8((recipeSeed % 7 + i) % 7);
            w.layers[i].durationCentiBeats = uint16(10 + recipeSeed % 1191);
            w.layers[i].melody = new int8[](1 + recipeSeed % 4);
            w.layers[i].melody[0] = int8(int256(recipeSeed % 256) - 128);
        }
        uint256 beforeBalance = actor.balance;
        (bool ok, bytes memory result) = _call(actor, address(sound), MINT, abi.encodeCall(sound.mintSoundWorld, (w)));
        if (!ok) {
            actionFailure = true;
            return;
        }
        ++minted;
        if (result.length != 32 || abi.decode(result, (uint256)) != minted) actionFailure = true;
        if (actor.balance + MINT != beforeBalance) actionFailure = true;
        expectedOwner[minted] = actor;
        expectedCreator[minted] = actor;
        expectedRecipe[minted] = keccak256(abi.encode(w));
        mintedInputs[minted] = abi.encode(w);
        ++expectedSoundBalance[actor];
        expectedWalletBalance[actor] -= MINT;
        expectedMintCredit[TREASURY] += MINT;
    }

    function transferSound(uint256 idSeed, uint256 receiverSeed, bool viaApproval) public {
        uint256 id = bound(idSeed, 1, minted);
        address from = expectedOwner[id];
        address to = actors[bound(receiverSeed, 0, ACTORS - 1)];
        address caller = from;
        if (viaApproval) {
            caller = _other(from);
            (bool approved,) = _call(from, address(sound), 0, abi.encodeCall(sound.approve, (caller, id)));
            if (!approved) {
                actionFailure = true;
                return;
            }
        }
        (bool ok,) = _call(caller, address(sound), 0, abi.encodeCall(sound.transferFrom, (from, to, id)));
        _recordTransfer(ok, id, from, to);
    }

    // Account-wide grants survive transfers. Every transfer clears a token-specific approval.
    function toggleSoundOperator(uint256 idSeed) public {
        address owner = expectedOwner[bound(idSeed, 1, minted)];
        bool enable = !operatorEnabled[owner];
        (bool ok,) =
            _call(owner, address(sound), 0, abi.encodeCall(sound.setApprovalForAll, (operatorFor[owner], enable)));
        if (!ok) actionFailure = true;
        else operatorEnabled[owner] = enable;
    }

    function transferAsOperator(uint256 idSeed, uint256 receiverSeed) public {
        uint256 id = bound(idSeed, 1, minted);
        address from = expectedOwner[id];
        address to = actors[bound(receiverSeed, 0, ACTORS - 1)];
        address operator = operatorFor[from];
        bytes memory data = abi.encodeWithSignature("safeTransferFrom(address,address,uint256)", from, to, id);
        (bool ok, bytes memory reason) = _call(operator, address(sound), 0, data);
        if (!operatorEnabled[from]) {
            _expectError(
                ok, reason, abi.encodeWithSelector(IERC721Errors.ERC721InsufficientApproval.selector, operator, id)
            );
            return;
        }
        _recordTransfer(ok, id, from, to);
    }

    function _recordTransfer(bool ok, uint256 id, address from, address to) private {
        if (!ok) {
            actionFailure = true;
            return;
        }
        --expectedSoundBalance[from];
        ++expectedSoundBalance[to];
        expectedOwner[id] = to;
        ++transfers;
        if (sound.getApproved(id) != address(0)) actionFailure = true;
    }

    function transferPlane(bool useLevel, uint256 idSeed, uint256 receiverSeed) public {
        IERC721 plane = _plane(useLevel);
        uint256 id = bound(idSeed, 1, ACTORS);
        address from = expectedPlaneOwner[address(plane)][id];
        address to = actors[bound(receiverSeed, 0, ACTORS - 1)];
        (bool ok,) = _call(from, address(plane), 0, abi.encodeCall(plane.transferFrom, (from, to, id)));
        if (!ok) {
            actionFailure = true;
            return;
        }
        expectedPlaneOwner[address(plane)][id] = to;
        ++transfers;
    }

    function bind(bool useLevel, uint256 planeSeed, uint256 soundSeed) public {
        address plane = address(_plane(useLevel));
        uint256 planeId = bound(planeSeed, 1, ACTORS);
        uint256 soundId = bound(soundSeed, 1, minted);
        address caller = expectedPlaneOwner[plane][planeId];
        uint256[6] memory beforeBalances;
        for (uint256 i; i < ACTORS; ++i) {
            beforeBalances[i] = actors[i].balance;
        }
        (bool ok,) = _call(caller, address(binder), BIND, abi.encodeCall(binder.bindSound, (plane, planeId, soundId)));
        if (!ok) {
            actionFailure = true;
            return;
        }
        expectedBinding[plane][planeId] = soundId;
        expectedWalletBalance[caller] -= BIND;
        _credit(expectedOwner[soundId], 0.0008 ether);
        _credit(expectedCreator[soundId], 0.0001 ether);
        _credit(TREASURY, 0.0001 ether);
        ++binds;
        for (uint256 i; i < ACTORS; ++i) {
            uint256 spent = actors[i] == caller ? BIND : 0;
            if (actors[i].balance + spent != beforeBalances[i]) actionFailure = true;
        }
    }

    function clear(bool useLevel, uint256 idSeed) public {
        address plane = address(_plane(useLevel));
        uint256 id = bound(idSeed, 1, ACTORS);
        (bool ok, bytes memory result) =
            _call(expectedPlaneOwner[plane][id], address(binder), 0, abi.encodeCall(binder.clearSound, (plane, id)));
        if (expectedBinding[plane][id] == 0) {
            _expectError(ok, result, abi.encodeWithSelector(Binder.NoBinding.selector));
        } else if (!ok) {
            actionFailure = true;
        } else {
            expectedBinding[plane][id] = 0;
            ++clears;
        }
    }

    function claim(uint256 actorSeed, bool mintLedger, bool rejectPayment) public {
        address actor = actors[bound(actorSeed, 0, ACTORS - 1)];
        receiver.setReject(rejectPayment);
        PullPayments ledger = mintLedger ? PullPayments(address(sound)) : PullPayments(address(binder));
        uint256 credit = mintLedger ? expectedMintCredit[actor] : expectedBindCredit[actor];
        uint256 beforeBalance = actor.balance;
        (bool ok, bytes memory result) = _call(actor, address(ledger), 0, abi.encodeCall(ledger.claimEarnings, ()));
        if (credit == 0) {
            _expectError(ok, result, abi.encodeWithSelector(PullPayments.NothingToClaim.selector));
        } else if (actor == address(receiver) && rejectPayment) {
            _expectError(ok, result, abi.encodeWithSelector(PullPayments.PaymentFailed.selector));
        } else if (!ok) {
            actionFailure = true;
        } else {
            if (actor.balance != beforeBalance + credit) actionFailure = true;
            expectedWalletBalance[actor] += credit;
            if (mintLedger) {
                expectedMintCredit[actor] = 0;
                mintPaidOut += credit;
            } else {
                expectedBindCredit[actor] = 0;
                claimedBindCredit[actor] += credit;
                bindPaidOut += credit;
            }
            ++claims;
        }
        if (!ok && actor.balance != beforeBalance) actionFailure = true;
    }

    function duplicate(uint256 idSeed, uint256 actorSeed) public {
        uint256 id = bound(idSeed, 1, minted);
        Sound.SoundWorldInput memory w = abi.decode(mintedInputs[id], (Sound.SoundWorldInput));
        address actor = actors[bound(actorSeed, 0, ACTORS - 1)];
        (bool ok, bytes memory reason) = _call(actor, address(sound), MINT, abi.encodeCall(sound.mintSoundWorld, (w)));
        _expectError(ok, reason, abi.encodeWithSelector(Sound.DuplicateRecipe.selector));
    }

    function unauthorizedPlaneEdit(bool useLevel, uint256 idSeed, uint256 soundSeed, bool operatorApproval) public {
        IERC721 plane = _plane(useLevel);
        uint256 id = bound(idSeed, 1, ACTORS);
        uint256 soundId = bound(soundSeed, 1, minted);
        address owner = expectedPlaneOwner[address(plane)][id];
        address caller = _other(owner);
        bytes memory approval = operatorApproval
            ? abi.encodeCall(plane.setApprovalForAll, (caller, true))
            : abi.encodeCall(plane.approve, (caller, id));
        (bool approved,) = _call(owner, address(plane), 0, approval);
        if (!approved) {
            actionFailure = true;
            return;
        }
        (bool ok, bytes memory reason) =
            _call(caller, address(binder), BIND, abi.encodeCall(binder.bindSound, (address(plane), id, soundId)));
        _expectError(ok, reason, abi.encodeWithSelector(Binder.NotPlaneOwner.selector));
        (ok, reason) = _call(caller, address(binder), 0, abi.encodeCall(binder.clearSound, (address(plane), id)));
        _expectError(ok, reason, abi.encodeWithSelector(Binder.NotPlaneOwner.selector));
    }

    function wrongFee(uint256 feeSeed, bool mintLedger, bool useLevel) public {
        uint256 required = mintLedger ? MINT : BIND;
        uint256 fee = bound(feeSeed, 0, 2 * required);
        if (fee == required) ++fee;
        address caller;
        address target;
        bytes memory data;
        if (mintLedger) {
            caller = actors[0];
            target = address(sound);
            Sound.SoundWorldInput memory w = abi.decode(mintedInputs[1], (Sound.SoundWorldInput));
            ++w.epoch;
            data = abi.encodeCall(sound.mintSoundWorld, (w));
        } else {
            address plane = address(_plane(useLevel));
            caller = expectedPlaneOwner[plane][1];
            target = address(binder);
            data = abi.encodeCall(binder.bindSound, (plane, 1, 1));
        }
        (bool ok, bytes memory reason) = _call(caller, target, fee, data);
        _expectError(ok, reason, abi.encodeWithSelector(PullPayments.IncorrectFee.selector));
    }

    function forceETH(uint256 amountSeed, bool mintLedger) public {
        uint256 amount = bound(amountSeed, 1, 0.01 ether);
        address target = mintLedger ? address(sound) : address(binder);
        // Simulate unsolicited value arriving without a call or a credit.
        vm.deal(target, target.balance + amount);
        if (mintLedger) mintSurplus += amount;
        else bindSurplus += amount;
    }

    /// @dev Called by afterInvariant, not a fuzz target: every honest creditor can fully exit.
    function drain() external {
        for (uint256 i; i < ACTORS; ++i) {
            claim(i, true, false);
            claim(i, false, false);
        }
    }

    function _call(address caller, address target, uint256 value, bytes memory data)
        private
        returns (bool ok, bytes memory result)
    {
        vm.prank(caller);
        (ok, result) = target.call{value: value}(data);
    }

    function _expectError(bool ok, bytes memory actual, bytes memory expected) private {
        if (ok || keccak256(actual) != keccak256(expected)) actionFailure = true;
        ++rejectedCalls;
    }

    function _credit(address actor, uint256 amount) private {
        expectedBindCredit[actor] += amount;
        lifetimeBindCredit[actor] += amount;
    }

    function _other(address actor) private view returns (address) {
        return actor == actors[0] ? actors[1] : actors[0];
    }

    function _plane(bool useLevel) private pure returns (IERC721) {
        return useLevel ? level : art;
    }
}
