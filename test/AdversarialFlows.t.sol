// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {PlaneSoundNFT as Sound} from "src/PlaneSoundNFT.sol";
import {PlaneSoundBinder as Binder} from "src/PlaneSoundBinder.sol";
import {PullPayments} from "src/PullPayments.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {BinderFixture} from "./BinderFixture.sol";

contract ComposableMintReceiver is IERC721Receiver {
    error DeclinedAfterBinding();
    Sound public immutable sound;
    Binder public immutable binder;
    IERC721 public immutable plane;
    address public immutable recipient;
    uint256 public constant planeId = 2;
    bool public decline;
    bool public completeDuringHook;
    bytes public nestedMintError;
    bytes public nestedClaimError;

    constructor(Sound sound_, Binder binder_, IERC721 plane_, address recipient_) {
        sound = sound_;
        binder = binder_;
        plane = plane_;
        recipient = recipient_;
    }

    function mint(Sound.SoundWorldInput memory w, bool decline_) external {
        decline = decline_;
        sound.mintSoundWorld{value: 0.005 ether}(w);
    }

    function onERC721Received(address, address, uint256 id, bytes calldata) external returns (bytes4) {
        if (msg.sender == address(plane)) return IERC721Receiver.onERC721Received.selector;
        require(msg.sender == address(sound), "wrong collection");
        Sound.SoundWorldInput memory w = sound.soundWorld(id);
        bytes32 hash = keccak256(abi.encode(w));
        completeDuringHook = sound.creatorOf(id) == address(this) && sound.ownerOf(id) == address(this)
            && sound.recipeHashOf(id) == hash && sound.recipeClaimed(hash);
        ++w.epoch;
        (bool minted, bytes memory mintError) =
            address(sound).call{value: 0.005 ether}(abi.encodeCall(sound.mintSoundWorld, (w)));
        require(!minted, "nested mint succeeded");
        nestedMintError = mintError;
        (bool claimed, bytes memory claimError) = address(sound).call(abi.encodeCall(sound.claimEarnings, ()));
        require(!claimed, "nested claim succeeded");
        nestedClaimError = claimError;
        sound.transferFrom(address(this), recipient, id);
        binder.bindSound{value: 0.001 ether}(address(plane), planeId, id);
        if (decline) revert DeclinedAfterBinding();
        return IERC721Receiver.onERC721Received.selector;
    }
}

contract RefusingTokenReceiver is IERC721Receiver {
    error DeclinedToken();
    bool private immutable returnWrongSelector;

    constructor(bool wrongSelector) {
        returnWrongSelector = wrongSelector;
    }

    function onERC721Received(address, address, uint256, bytes calldata) external view returns (bytes4) {
        if (returnWrongSelector) return bytes4(0);
        revert DeclinedToken();
    }
}

contract NoTokenHook {}

contract CrossEntryClaimReceiver is IERC721Receiver {
    Binder public immutable binder;
    IERC721 public immutable plane;
    uint256 public constant planeId = 2;
    bool public sawZeroCredit;
    bytes public bindError;
    bytes public clearError;

    constructor(Binder binder_, IERC721 plane_) {
        binder = binder_;
        plane = plane_;
    }

    function claim() external {
        binder.claimEarnings();
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }

    receive() external payable {
        sawZeroCredit = binder.pendingWithdrawals(address(this)) == 0;
        (bool bound, bytes memory bindReason) =
            address(binder).call{value: 0.001 ether}(abi.encodeCall(binder.bindSound, (address(plane), planeId, 1)));
        require(!bound, "bind reentered claim");
        bindError = bindReason;
        (bool cleared, bytes memory clearReason) =
            address(binder).call(abi.encodeCall(binder.clearSound, (address(plane), planeId)));
        require(!cleared, "clear reentered claim");
        clearError = clearReason;
    }
}

contract AdversarialFlowsTest is BinderFixture {
    function testMintHookCanTransferAndBindCompletedRecipeWithOriginalCreator() public {
        ComposableMintReceiver receiver = _composer();
        receiver.mint(_world(2), false);
        bytes memory guarded = abi.encodeWithSelector(ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        assertTrue(receiver.completeDuringHook());
        assertEq(receiver.nestedMintError(), guarded);
        assertEq(receiver.nestedClaimError(), guarded);
        assertEq(sound.totalSupply(), 2);
        assertEq(sound.ownerOf(2), HOLDER);
        assertEq(sound.creatorOf(2), address(receiver));
        assertEq(binder.boundSound(address(art), receiver.planeId()), 2);
        assertEq(binder.pendingWithdrawals(HOLDER), 0.0008 ether);
        assertEq(binder.pendingWithdrawals(address(receiver)), 0.0001 ether);
        assertEq(binder.pendingWithdrawals(TREASURY), 0.0001 ether);
        assertEq(sound.pendingWithdrawals(TREASURY), 2 * MINT);
        (address payee, uint256 royalty) = sound.royaltyInfo(2, 1 ether);
        assertEq(payee, address(receiver));
        assertEq(royalty, 0.02 ether);
    }

    function testDecliningMintHookRollsBackTransferNestedBindingAndBothLedgers() public {
        ComposableMintReceiver receiver = _composer();
        Sound.SoundWorldInput memory w = _world(2);
        uint256 balance = address(receiver).balance;
        vm.expectRevert(ComposableMintReceiver.DeclinedAfterBinding.selector);
        receiver.mint(w, true);
        assertEq(address(receiver).balance, balance);
        assertEq(sound.totalSupply(), 1);
        assertFalse(sound.recipeClaimed(keccak256(abi.encode(w))));
        assertEq(sound.creatorOf(2), address(0));
        assertEq(sound.recipeHashOf(2), bytes32(0));
        assertEq(sound.balanceOf(HOLDER), 0);
        assertEq(binder.boundSound(address(art), receiver.planeId()), 0);
        assertEq(binder.pendingWithdrawals(HOLDER), 0);
        assertEq(binder.pendingWithdrawals(address(receiver)), 0);
        assertEq(binder.pendingWithdrawals(TREASURY), 0);
        assertEq(address(binder).balance, 0);
        assertEq(address(sound).balance, MINT);
        assertEq(sound.pendingWithdrawals(TREASURY), MINT);
        // The rejected recipe is still mintable, and both guards have been reset.
        receiver.mint(w, false);
        assertEq(sound.ownerOf(2), HOLDER);
        assertEq(binder.boundSound(address(art), receiver.planeId()), 2);
    }

    function testRejectedSafeTransfersRestoreOwnerApprovalAndProvenance() public {
        bytes32 recipe = sound.recipeHashOf(1);
        string memory uri = sound.tokenURI(1);
        vm.prank(COMPOSER);
        sound.approve(PLAYER, 1);
        address[3] memory recipients = [
            address(new NoTokenHook()),
            address(new RefusingTokenReceiver(true)),
            address(new RefusingTokenReceiver(false))
        ];
        for (uint256 i; i < recipients.length; ++i) {
            if (i == 2) vm.expectRevert(RefusingTokenReceiver.DeclinedToken.selector);
            else vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, recipients[i]));
            vm.prank(PLAYER);
            sound.safeTransferFrom(COMPOSER, recipients[i], 1, hex"ff00");
            assertEq(sound.ownerOf(1), COMPOSER);
            assertEq(sound.getApproved(1), PLAYER);
            assertEq(sound.balanceOf(COMPOSER), 1);
            assertEq(sound.balanceOf(recipients[i]), 0);
            assertEq(sound.creatorOf(1), COMPOSER);
            assertEq(sound.recipeHashOf(1), recipe);
            assertTrue(sound.recipeClaimed(recipe));
            assertEq(sound.tokenURI(1), uri);
            assertEq(address(sound).balance, MINT);
        }
        vm.prank(PLAYER);
        sound.safeTransferFrom(COMPOSER, HOLDER, 1);
        assertEq(sound.ownerOf(1), HOLDER);
        assertEq(sound.getApproved(1), address(0));
    }

    function testClaimGuardAlsoBlocksBindAndClearFromReceiver() public {
        CrossEntryClaimReceiver receiver = new CrossEntryClaimReceiver(binder, art);
        _seedPlane(art, receiver.planeId(), address(receiver));
        vm.deal(address(receiver), 1 ether);
        vm.prank(COMPOSER);
        sound.transferFrom(COMPOSER, address(receiver), 1);
        uint256 planeId = receiver.planeId();
        vm.prank(address(receiver));
        binder.bindSound{value: BIND}(address(art), planeId, 1);
        uint256 beforeBalance = address(receiver).balance;
        receiver.claim();
        bytes memory guarded = abi.encodeWithSelector(ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        assertTrue(receiver.sawZeroCredit());
        assertEq(receiver.bindError(), guarded);
        assertEq(receiver.clearError(), guarded);
        assertEq(address(receiver).balance, beforeBalance + 0.0008 ether);
        assertEq(binder.pendingWithdrawals(address(receiver)), 0);
        assertEq(binder.boundSound(address(art), receiver.planeId()), 1);
        assertEq(address(binder).balance, 0.0002 ether);
        _claim(COMPOSER, 0.0001 ether);
        _claim(TREASURY, 0.0001 ether);
    }

    /// forge-config: default.fuzz.runs = 512
    function testFuzzWrongBindFeeCannotReplaceExistingBinding(uint256 payment, bool useLevel) public {
        address plane = useLevel ? address(level) : address(art);
        _bind(plane, 1);
        _mint(_world(2));
        payment = bound(payment, 0, 0.1 ether);
        if (payment == BIND) ++payment;
        uint256 beforeBalance = PLAYER.balance;
        vm.expectRevert(PullPayments.IncorrectFee.selector);
        vm.prank(PLAYER);
        binder.bindSound{value: payment}(plane, 1, 2);
        assertEq(PLAYER.balance, beforeBalance);
        assertEq(binder.boundSound(plane, 1), 1);
        assertEq(binder.pendingWithdrawals(COMPOSER), 0.0009 ether);
        assertEq(binder.pendingWithdrawals(TREASURY), 0.0001 ether);
        assertEq(address(binder).balance, BIND);
    }

    function testAllFivePayeeAliasPartitionsConserveAndWithdrawExactFees() public {
        address[5] memory creators = [COMPOSER, COMPOSER, COMPOSER, TREASURY, TREASURY];
        address[5] memory holders = [HOLDER, COMPOSER, TREASURY, HOLDER, TREASURY];
        address[3] memory payees = [COMPOSER, HOLDER, TREASURY];
        vm.deal(TREASURY, 1 ether);
        for (uint256 scenario; scenario < 5; ++scenario) {
            Sound.SoundWorldInput memory w = _world(1);
            w.epoch = uint32(scenario + 100);
            vm.prank(creators[scenario]);
            uint256 id = sound.mintSoundWorld{value: MINT}(w);
            vm.prank(creators[scenario]);
            sound.transferFrom(creators[scenario], holders[scenario], id);
            _bind(address(art), id);
            uint256 sum;
            for (uint256 i; i < payees.length; ++i) {
                uint256 expected;
                if (payees[i] == holders[scenario]) expected += 0.0008 ether;
                if (payees[i] == creators[scenario]) expected += 0.0001 ether;
                if (payees[i] == TREASURY) expected += 0.0001 ether;
                sum += expected;
                assertEq(binder.pendingWithdrawals(payees[i]), expected);
                if (expected != 0) _claim(payees[i], expected);
            }
            assertEq(sum, BIND);
            assertEq(address(binder).balance, 0);
        }
    }

    function _composer() private returns (ComposableMintReceiver receiver) {
        receiver = new ComposableMintReceiver(sound, binder, art, HOLDER);
        _seedPlane(art, receiver.planeId(), address(receiver));
        vm.deal(address(receiver), 1 ether);
    }
}
