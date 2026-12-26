// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {MainnetPlanes} from "../fixtures/MainnetPlanes.sol";
import {PlaneSoundNFT as Sound} from "src/PlaneSoundNFT.sol";
import {PlaneSoundBinder as Binder} from "src/PlaneSoundBinder.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {SoundWorldHandler} from "./SoundWorldHandler.sol";

/// forge-config: default.invariant.runs = 256
/// forge-config: default.invariant.depth = 64
contract SoundWorldInvariantTest is MainnetPlanes {
    Sound private sound;
    Binder private binder;
    SoundWorldHandler private handler;

    function setUp() public {
        sound = new Sound();
        _loadCollections();
        binder = new Binder(address(sound), address(art), address(level));
        handler = new SoundWorldHandler(sound, binder);
        for (uint256 i; i < 6; ++i) {
            handler.mint(i, i);
        }
        handler.bind(false, 1, 1);
        handler.bind(true, 6, 6);

        bytes4[] memory selectors = new bytes4[](12);
        selectors[0] = handler.mint.selector;
        selectors[1] = handler.transferSound.selector;
        selectors[2] = handler.transferPlane.selector;
        selectors[3] = handler.bind.selector;
        selectors[4] = handler.clear.selector;
        selectors[5] = handler.claim.selector;
        selectors[6] = handler.duplicate.selector;
        selectors[7] = handler.unauthorizedPlaneEdit.selector;
        selectors[8] = handler.wrongFee.selector;
        selectors[9] = handler.forceETH.selector;
        selectors[10] = handler.toggleSoundOperator.selector;
        selectors[11] = handler.transferAsOperator.selector;
        targetContract(address(handler));
        targetSelector(FuzzSelector(address(handler), selectors));
    }

    function invariant_ledgersSupplyRecipesAndBindingsMatchIndependentModel() public view {
        assertFalse(handler.actionFailure(), "unexpected action result or balance change");
        assertFalse(handler.receiver().callbackViolation(), "claim callback violated CEI or reentrancy guard");
        _accounting();
        _soundOwnershipAndRecipes();
        _planeBindings(art);
        _planeBindings(level);
    }

    function _accounting() private view {
        uint256 mintOwed;
        uint256 bindOwed;
        uint256 earned;
        for (uint256 i; i < 6; ++i) {
            address actor = handler.actors(i);
            assertEq(actor.balance, handler.expectedWalletBalance(actor), "wallet != initial ETH - fees + claims");
            uint256 mintCredit = handler.expectedMintCredit(actor);
            uint256 bindCredit = handler.expectedBindCredit(actor);
            assertEq(sound.pendingWithdrawals(actor), mintCredit, "wrong mint creditor");
            assertEq(binder.pendingWithdrawals(actor), bindCredit, "wrong bind creditor");
            assertEq(
                handler.claimedBindCredit(actor) + bindCredit, handler.lifetimeBindCredit(actor), "double or lost claim"
            );
            mintOwed += mintCredit;
            bindOwed += bindCredit;
            earned += handler.lifetimeBindCredit(actor);
        }
        assertEq(address(sound).balance, mintOwed + handler.mintSurplus(), "mint balance != liabilities + forced ETH");
        assertEq(
            address(binder).balance, bindOwed + handler.bindSurplus(), "binder balance != liabilities + forced ETH"
        );
        assertEq(mintOwed + handler.mintPaidOut(), handler.minted() * 0.005 ether, "mint fee conservation");
        assertEq(bindOwed + handler.bindPaidOut(), handler.binds() * 0.001 ether, "bind fee conservation");
        assertEq(earned, handler.binds() * 0.001 ether, "credits must conserve 10,000 bps");
        assertEq(sound.pendingWithdrawals(address(0)), 0);
        assertEq(binder.pendingWithdrawals(address(0)), 0);
    }

    function _soundOwnershipAndRecipes() private view {
        uint256 count = handler.minted();
        assertEq(sound.totalSupply(), count, "unexpected mint or burn");
        assertLe(count, 10_000);
        uint256 balances;
        for (uint256 i; i < 6; ++i) {
            address actor = handler.actors(i);
            assertEq(
                sound.isApprovedForAll(actor, handler.operatorFor(actor)),
                handler.operatorEnabled(actor),
                "operator permission changed without owner action"
            );
            assertEq(sound.balanceOf(actor), handler.expectedSoundBalance(actor), "owner balance");
            balances += sound.balanceOf(actor);
        }
        assertEq(balances, count);
        for (uint256 id = 1; id <= count; ++id) {
            assertEq(sound.ownerOf(id), handler.expectedOwner(id));
            assertEq(sound.creatorOf(id), handler.expectedCreator(id), "creator changed after transfer");
            bytes32 recipe = handler.expectedRecipe(id);
            assertEq(sound.recipeHashOf(id), recipe);
            assertTrue(sound.recipeClaimed(recipe), "recipe released");
            assertEq(keccak256(abi.encode(sound.soundWorld(id))), recipe, "recipe storage mutated");
            (address payee, uint256 royalty) = sound.royaltyInfo(id, type(uint256).max);
            assertEq(payee, handler.expectedCreator(id));
            assertEq(royalty, type(uint256).max / 50);
        }
    }

    function _planeBindings(IERC721 plane) private view {
        for (uint256 id = 1; id <= 6; ++id) {
            assertEq(plane.ownerOf(id), handler.expectedPlaneOwner(address(plane), id));
            uint256 expected = handler.expectedBinding(address(plane), id);
            assertEq(binder.boundSound(address(plane), id), expected, "binding changed without owner action");
            assertLe(expected, handler.minted());
        }
    }

    function afterInvariant() public {
        handler.drain();
        invariant_ledgersSupplyRecipesAndBindingsMatchIndependentModel();
        assertEq(address(sound).balance, handler.mintSurplus(), "mint creditor cannot exit");
        assertEq(address(binder).balance, handler.bindSurplus(), "bind creditor cannot exit");
    }

    function testOperatorGrantCoversLaterMintsButNeverRedirectsFees() public {
        address composer = handler.actors(0);
        address operator = handler.actors(1);
        address buyer = handler.actors(2);
        handler.toggleSoundOperator(1);
        handler.mint(0, 100);
        handler.transferAsOperator(1, 2);
        handler.transferAsOperator(7, 5); // Later mint delivered to an ERC-721 receiver.
        assertEq(sound.ownerOf(7), address(handler.receiver()));
        handler.bind(false, 1, 1);
        assertEq(binder.pendingWithdrawals(buyer), 0.0008 ether);
        assertEq(binder.pendingWithdrawals(operator), 0);
        invariant_ledgersSupplyRecipesAndBindingsMatchIndependentModel();

        handler.transferSound(1, 0, false);
        handler.toggleSoundOperator(1); // Revoke the original grant after the return.
        handler.transferAsOperator(1, 3);
        handler.bind(true, 1, 1);
        assertEq(handler.rejectedCalls(), 1);
        assertEq(sound.ownerOf(1), composer);
        assertEq(binder.pendingWithdrawals(composer), 0.0019 ether);
        assertEq(binder.pendingWithdrawals(buyer), 0.0008 ether);
        assertEq(binder.pendingWithdrawals(operator), 0);
        afterInvariant();
    }

    function testHandlerExercisesRejectionsAliasingTransfersDonationsAndDrain() public {
        handler.mint(4, 17); // Treasury is both creator and holder.
        handler.bind(false, 1, 7);
        handler.transferSound(1, 1, true);
        handler.transferPlane(false, 1, 2);
        handler.unauthorizedPlaneEdit(false, 1, 1, true);
        handler.unauthorizedPlaneEdit(true, 6, 6, false);
        handler.bind(false, 1, 1);
        handler.claim(5, false, true); // Receiver's existing credit survives its refusal.
        handler.claim(5, false, false);
        handler.duplicate(1, 5);
        handler.wrongFee(0, true, false);
        handler.wrongFee(type(uint256).max, false, true);
        handler.clear(false, 1);
        handler.clear(false, 1);
        handler.forceETH(1, true);
        handler.forceETH(1, false);
        invariant_ledgersSupplyRecipesAndBindingsMatchIndependentModel();
        assertGt(handler.rejectedCalls(), 0);
        assertGt(handler.transfers(), 0);
        assertGt(handler.clears(), 0);
        assertGt(handler.claims(), 0);
        afterInvariant();
        // A drained ledger can accrue and pay fresh fees.
        handler.mint(0, 99);
        handler.bind(true, 1, 1);
        afterInvariant();
    }
}
