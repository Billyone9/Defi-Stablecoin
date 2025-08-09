// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/DecentralizedStableCoin.sol";

contract DecentralizedStableCoinTest is Test {
    DecentralizedStableCoin dsc;
    address owner = address(this);
    address user = address(1);

    function setUp() public {
        dsc = new DecentralizedStableCoin();
    }

    function testConstructorInitializesCorrectly() public view {
        assertEq(dsc.name(), "DecentralizedStableCoin");
        assertEq(dsc.symbol(), "DSC");
        assertEq(dsc.decimals(), 18);
    }

    function testMintRevertsIfToAddressIsZero() public {
        vm.expectRevert(DecentralizedStableCoin.DecentralizedStableCoin__NotZeroAddress.selector);
        dsc.mint(address(0), 100e18);
    }

    function testMintRevertsIfAmountIsZero() public {
        vm.expectRevert(DecentralizedStableCoin.DecentralizedStableCoin__AmountMustBeMoreThanZero.selector);
        dsc.mint(user, 0);
    }

    function testMintSuccess() public {
        bool success = dsc.mint(user, 100e18);
        assertTrue(success);
        assertEq(dsc.balanceOf(user), 100e18);
    }

    function testBurnRevertsIfAmountIsZero() public {
        vm.expectRevert(DecentralizedStableCoin.DecentralizedStableCoin__AmountMustBeMoreThanZero.selector);
        dsc.burn(0);
    }

    function testBurnRevertsIfInsufficientBalance() public {
        vm.expectRevert(DecentralizedStableCoin.DecentralizedStableCoin__BurnerAmaountExceedsBalance.selector);
        dsc.burn(1e18);
    }

    function testBurnSuccess() public {
        dsc.mint(owner, 200e18);
        dsc.burn(50e18);
        assertEq(dsc.balanceOf(owner), 150e18);
    }

    function testOnlyOwnerCanMint() public {
        vm.prank(user);
        vm.expectRevert("Ownable: caller is not the owner");
        dsc.mint(user, 100e18);
    }

    function testOnlyOwnerCanBurn() public {
        dsc.mint(owner, 100e18);
        vm.prank(user);
        vm.expectRevert("Ownable: caller is not the owner");
        dsc.burn(10e18);
    }
}
