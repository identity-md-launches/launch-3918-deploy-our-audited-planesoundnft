// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {PlaneSoundNFT as Sound} from "src/PlaneSoundNFT.sol";
import {PullPayments} from "src/PullPayments.sol";
import {BinderFixture} from "./BinderFixture.sol";
import {WalletGas} from "./properties/WalletGas.sol";

/// @dev Storage writes make both callbacks cost more than an ETH transfer stipend.
contract WalletReceiver is IERC721Receiver {
    uint256 public payments;
    uint256 public receivedToken;
    bytes public receivedData;

    event PaymentReceived(uint256 amount);
    event TokenReceived(address operator, address from, uint256 id, bytes data);

    receive() external payable {
        require(PullPayments(msg.sender).pendingWithdrawals(address(this)) == 0, "credit not cleared");
        payments += msg.value;
        emit PaymentReceived(msg.value);
    }

    function onERC721Received(address operator, address from, uint256 id, bytes calldata data)
        external
        returns (bytes4)
    {
        receivedToken = id;
        receivedData = data;
        emit TokenReceived(operator, from, id, data);
        return IERC721Receiver.onERC721Received.selector;
    }
}

contract SoundWalletGasTest is BinderFixture, WalletGas, IERC721Receiver {
    bool private acceptReinvestment;

    function testWalletGasClaimCanFundANewMintAtomically() public {
        vm.deal(address(this), MINT);
        uint256 id = sound.mintSoundWorld{value: MINT}(_world(2));
        // Five fees as holder and composer, then five as composer alone,
        // earn exactly enough for a new mint with no other ETH in this wallet.
        for (uint256 i; i < 5; ++i) {
            _bind(address(art), id);
        }
        sound.transferFrom(address(this), HOLDER, id);
        for (uint256 i; i < 5; ++i) {
            _bind(address(level), id);
        }
        assertEq(address(this).balance, 0);
        assertEq(binder.pendingWithdrawals(address(this)), MINT);

        bytes32 hash = sound.recipeHash(_world(3));
        vm.expectRevert(PullPayments.PaymentFailed.selector);
        binder.claimEarnings();
        assertEq(binder.pendingWithdrawals(address(this)), MINT);
        assertEq(address(binder).balance, 10 * BIND);
        assertEq(sound.totalSupply(), 2);
        assertFalse(sound.recipeClaimed(hash));
        assertEq(sound.pendingWithdrawals(TREASURY), 2 * MINT);
        assertEq(address(sound).balance, 2 * MINT);
        _claim(HOLDER, 0.004 ether);
        _claim(TREASURY, 0.001 ether);

        acceptReinvestment = true;
        assertSameAtWalletGas(address(this), address(binder), abi.encodeCall(binder.claimEarnings, ()));
        binder.claimEarnings();
        assertEq(address(this).balance, 0);
        assertEq(address(binder).balance, 0);
        assertEq(binder.pendingWithdrawals(address(this)), 0);
        assertEq(sound.totalSupply(), 3);
        assertEq(sound.ownerOf(3), address(this));
        assertEq(sound.creatorOf(3), address(this));
        assertEq(sound.recipeHashOf(3), hash);
        assertEq(sound.pendingWithdrawals(TREASURY), 3 * MINT);
        assertEq(address(sound).balance, 3 * MINT);
    }

    receive() external payable {
        require(msg.sender == address(binder));
        require(binder.pendingWithdrawals(address(this)) == 0);
        sound.mintSoundWorld{value: msg.value}(_world(3));
    }

    function onERC721Received(address, address, uint256 id, bytes calldata) external view returns (bytes4) {
        require(msg.sender == address(sound));
        if (id == 3 && !acceptReinvestment) revert("decline follow-up mint");
        return IERC721Receiver.onERC721Received.selector;
    }

    function testWalletGasMintToEOA() public {
        Sound.SoundWorldInput memory w = _world(7);
        assertSameAtWalletGas(HOLDER, address(sound), MINT, abi.encodeCall(sound.mintSoundWorld, (w)));
        assertEq(sound.totalSupply(), 1, "helper must restore state");
        vm.prank(HOLDER);
        assertEq(sound.mintSoundWorld{value: MINT}(w), 2);
        assertEq(sound.ownerOf(2), HOLDER);
    }

    function testWalletGasMintWithReceiverHook() public {
        WalletReceiver receiver = new WalletReceiver();
        vm.deal(address(receiver), MINT);
        Sound.SoundWorldInput memory w = _world(2);
        assertSameAtWalletGas(address(receiver), address(sound), MINT, abi.encodeCall(sound.mintSoundWorld, (w)));
        vm.prank(address(receiver));
        sound.mintSoundWorld{value: MINT}(w);
        assertEq(receiver.receivedToken(), 2);
        assertEq(sound.creatorOf(2), address(receiver));
    }

    function testWalletGasSafeTransferWithAndWithoutData() public {
        WalletReceiver receiver = new WalletReceiver();
        assertSameAtWalletGas(
            COMPOSER,
            address(sound),
            abi.encodeWithSignature("safeTransferFrom(address,address,uint256)", COMPOSER, address(receiver), 1)
        );
        bytes memory data = hex"00112233ff";
        assertSameAtWalletGas(
            COMPOSER,
            address(sound),
            abi.encodeWithSignature(
                "safeTransferFrom(address,address,uint256,bytes)", COMPOSER, address(receiver), 1, data
            )
        );
        vm.prank(COMPOSER);
        sound.safeTransferFrom(COMPOSER, address(receiver), 1, data);
        assertEq(receiver.receivedData(), data);
        assertEq(sound.ownerOf(1), address(receiver));
    }

    function testWalletGasMintLedgerClaimToEOA() public {
        assertSameAtWalletGas(TREASURY, address(sound), abi.encodeCall(sound.claimEarnings, ()));
        uint256 beforeBalance = TREASURY.balance;
        vm.prank(TREASURY);
        sound.claimEarnings();
        assertEq(TREASURY.balance - beforeBalance, MINT);
        assertEq(sound.pendingWithdrawals(TREASURY), 0);
    }

    function testWalletGasMintLedgerClaimToStorageWritingTreasury() public {
        vm.etch(TREASURY, type(WalletReceiver).runtimeCode);
        assertSameAtWalletGas(TREASURY, address(sound), abi.encodeCall(sound.claimEarnings, ()));
        vm.prank(TREASURY);
        sound.claimEarnings();
        assertEq(WalletReceiver(payable(TREASURY)).payments(), MINT);
        assertEq(address(sound).balance, 0);
    }

    function testWalletGasBinderClaimToStorageWritingHolder() public {
        WalletReceiver receiver = new WalletReceiver();
        vm.prank(COMPOSER);
        sound.transferFrom(COMPOSER, address(receiver), 1);
        _bind(address(art), 1);
        assertSameAtWalletGas(address(receiver), address(binder), abi.encodeCall(binder.claimEarnings, ()));
        vm.prank(address(receiver));
        binder.claimEarnings();
        assertEq(receiver.payments(), 0.0008 ether);
        assertEq(binder.pendingWithdrawals(address(receiver)), 0);
        assertEq(binder.pendingWithdrawals(COMPOSER), 0.0001 ether);
    }

    function testWalletGasBindReplaceClearAndAllEOAClaims() public {
        vm.prank(COMPOSER);
        sound.transferFrom(COMPOSER, HOLDER, 1);
        bytes memory data = abi.encodeCall(binder.bindSound, (address(art), 1, 1));
        assertSameAtWalletGas(PLAYER, address(binder), BIND, data);
        _bind(address(art), 1);
        assertSameAtWalletGas(PLAYER, address(binder), BIND, data);
        assertSameAtWalletGas(PLAYER, address(binder), abi.encodeCall(binder.clearSound, (address(art), 1)));
        assertSameAtWalletGas(HOLDER, address(binder), abi.encodeCall(binder.claimEarnings, ()));
        assertSameAtWalletGas(COMPOSER, address(binder), abi.encodeCall(binder.claimEarnings, ()));
        assertSameAtWalletGas(TREASURY, address(binder), abi.encodeCall(binder.claimEarnings, ()));
        assertEq(binder.boundSound(address(art), 1), 1);
        _claim(HOLDER, 0.0008 ether);
        _claim(COMPOSER, 0.0001 ether);
        _claim(TREASURY, 0.0001 ether);
    }
}
