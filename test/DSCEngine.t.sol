// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {Test, console} from "forge-std/Test.sol";
import {DSCEngine} from "../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../src/DecentralizedStableCoin.sol";
import {MockV3Aggregator} from "@chainlink/contracts/src/v0.8/tests/MockV3Aggregator.sol";
import {ERC20Mock} from "@openzeppelin/contracts/mocks/ERC20Mock.sol";

contract DSCEngineTest is Test {
    DSCEngine public dsce;
    DecentralizedStableCoin public dsc;
    ERC20Mock public weth;
    ERC20Mock public wbtc;
    MockV3Aggregator public ethUsdPriceFeed;
    MockV3Aggregator public btcUsdPriceFeed;

    address public USER = makeAddr("user");
    address public LIQUIDATOR = makeAddr("liquidator");
    uint256 public constant AMOUNT_COLLATERAL = 10 ether;
    uint256 public constant STARTING_ERC20_BALANCE = 1000 ether;
    uint256 public constant MINT_AMOUNT = 100 ether;

    function setUp() public {
        // Remove ALL variable declarations (keep only assignments)
        weth = new ERC20Mock();
        wbtc = new ERC20Mock();

        weth.mint(USER, STARTING_ERC20_BALANCE);
        wbtc.mint(USER, STARTING_ERC20_BALANCE);

        ethUsdPriceFeed = new MockV3Aggregator(8, 2000e8);
        btcUsdPriceFeed = new MockV3Aggregator(8, 30000e8);

        dsc = new DecentralizedStableCoin();

        address[] memory tokenAddresses = new address[](2);
        tokenAddresses[0] = address(weth);
        tokenAddresses[1] = address(wbtc);

        address[] memory priceFeedAddresses = new address[](2);
        priceFeedAddresses[0] = address(ethUsdPriceFeed);
        priceFeedAddresses[1] = address(btcUsdPriceFeed);

        dsce = new DSCEngine(tokenAddresses, priceFeedAddresses, address(dsc));
        dsc.transferOwnership(address(dsce));
    }
    // Helper function to deposit collateral and mint DSC

    function _depositCollateralAndMintDsc() private {
        vm.startPrank(USER);
        weth.approve(address(dsce), AMOUNT_COLLATERAL);
        dsce.depositCollateralAndMintDsc(address(weth), AMOUNT_COLLATERAL, MINT_AMOUNT);
        vm.stopPrank();
    }

    //////////////////////
    // Constructor Tests
    //////////////////////
    function testRevertsIfTokenLengthDoesntMatchPriceFeeds() public {
        address[] memory tokenAddresses = new address[](1);
        tokenAddresses[0] = address(weth);

        address[] memory priceFeedAddresses = new address[](2);
        priceFeedAddresses[0] = address(ethUsdPriceFeed);
        priceFeedAddresses[1] = address(btcUsdPriceFeed);

        vm.expectRevert(DSCEngine.DSCEngine__TokenAddressesAndPriceFeedAddressesAmountsDontMatch.selector);
        new DSCEngine(tokenAddresses, priceFeedAddresses, address(dsc));
    }

    //////////////////////
    // Price Tests
    //////////////////////
    function testGetTokenAmountFromUsd() public view {
        uint256 usdAmount = 100 ether; // $100
        // $100 / $2000 = 0.05 ETH
        uint256 expectedWeth = 0.05 ether;
        uint256 actualWeth = dsce.getTokenAmountFromUsd(address(weth), usdAmount);
        assertEq(expectedWeth, actualWeth);
    }

    function testGetUsdValue() public view {
        uint256 ethAmount = 1 ether;
        uint256 expectedUsd = 2000 ether;
        uint256 actualUsd = dsce.getUsdValue(address(weth), ethAmount);
        assertEq(expectedUsd, actualUsd);
    }

    //////////////////////
    // depositCollateral Tests
    //////////////////////
    function testRevertsIfCollateralZero() public {
        vm.startPrank(USER);
        weth.approve(address(dsce), AMOUNT_COLLATERAL);
        vm.expectRevert(DSCEngine.DSCEngine__NeedsMoreThanZero.selector);
        dsce.depositCollateral(address(weth), 0);
        vm.stopPrank();
    }

    function testRevertsWithUnapprovedCollateral() public {
        ERC20Mock randomToken = new ERC20Mock();
        vm.startPrank(USER);
        vm.expectRevert(abi.encodeWithSelector(DSCEngine.DSCEngine__TokenNotAllowed.selector, address(randomToken)));
        dsce.depositCollateral(address(randomToken), AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    function testCanDepositCollateralAndGetAccountInfo() public {
        vm.startPrank(USER);
        weth.approve(address(dsce), AMOUNT_COLLATERAL);
        dsce.depositCollateral(address(weth), AMOUNT_COLLATERAL);
        vm.stopPrank();

        (uint256 totalDscMinted, uint256 collateralValueInUsd) = dsce.getAccountInformation(USER);
        uint256 expectedDepositAmount = dsce.getUsdValue(address(weth), AMOUNT_COLLATERAL);
        assertEq(totalDscMinted, 0);
        assertEq(collateralValueInUsd, expectedDepositAmount);
    }

    //////////////////////
    // depositCollateralAndMintDsc Tests
    //////////////////////
    function testCanMintDsc() public {
        _depositCollateralAndMintDsc();
        uint256 userBalance = dsc.balanceOf(USER);
        assertEq(userBalance, MINT_AMOUNT);
    }

    function testRevertsIfMintAmountBreaksHealthFactor() public {
        // Setup
        address user = address(1);
        uint256 amountCollateral = 10 ether;
        ERC20Mock collateral = ERC20Mock(dsce.getCollateralTokens()[0]);

        vm.startPrank(user);

        // Fund and approve
        deal(address(collateral), user, amountCollateral);
        collateral.approve(address(dsce), amountCollateral);

        // Deposit
        dsce.depositCollateral(address(collateral), amountCollateral);

        // Attempt to mint obviously too much (10,001 DSC)
        uint256 badMintAmount = 10001 ether;

        vm.expectRevert(
            abi.encodeWithSelector(
                DSCEngine.DSCEngine__BreaksHealthFactor.selector,
                999900009999000099 // Expected HF value
            )
        );
        dsce.mintDsc(badMintAmount);

        vm.stopPrank();
    }
    //////////////////////
    // mintDsc Tests
    //////////////////////

    function testRevertsIfMintFails() public {
        // Setup collateral deposit
        vm.startPrank(USER);
        weth.approve(address(dsce), AMOUNT_COLLATERAL);
        dsce.depositCollateral(address(weth), AMOUNT_COLLATERAL);
        vm.stopPrank();

        // Mock the DSC mint function to always return false
        vm.mockCall(address(dsc), abi.encodeWithSelector(dsc.mint.selector), abi.encode(false));

        // Attempt to mint DSC - should revert
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__MintFailed.selector);
        dsce.mintDsc(1 ether);
        vm.stopPrank();
    }
    //////////////////////
    // redeemCollateral Tests
    //////////////////////

    function testCanRedeemCollateral() public {
        _depositCollateralAndMintDsc();

        uint256 initialEngineBalance = weth.balanceOf(address(dsce));
        uint256 initialUserBalance = weth.balanceOf(USER);

        vm.startPrank(USER);
        dsce.redeemCollateral(address(weth), AMOUNT_COLLATERAL / 2);
        vm.stopPrank();

        uint256 finalEngineBalance = weth.balanceOf(address(dsce));
        uint256 finalUserBalance = weth.balanceOf(USER);

        assertEq(finalEngineBalance, initialEngineBalance - AMOUNT_COLLATERAL / 2);
        assertEq(finalUserBalance, initialUserBalance + AMOUNT_COLLATERAL / 2);
    }

    function testRevertsIfRedeemBreaksHealthFactor() public {
        // Setup (same as before)
        vm.startPrank(USER);
        weth.approve(address(dsce), AMOUNT_COLLATERAL);
        dsce.depositCollateralAndMintDsc(address(weth), AMOUNT_COLLATERAL, MINT_AMOUNT);
        vm.stopPrank();

        // Attempt to redeem all collateral (which would break health factor)
        vm.startPrank(USER);

        // CHANGE THIS LINE:
        // Old: vm.expectRevert(custom error 0xe580cc61...);
        // New:
        vm.expectRevert(abi.encodeWithSelector(DSCEngine.DSCEngine__BreaksHealthFactor.selector, 0));

        dsce.redeemCollateral(address(weth), AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    //////////////////////
    // redeemCollateralForDsc Tests
    //////////////////////
    function testCanRedeemCollateralForDsc() public {
        _depositCollateralAndMintDsc();

        uint256 initialDscBalance = dsc.balanceOf(USER);
        uint256 initialCollateral = dsce.getCollateralBalanceOfUser(USER, address(weth));

        vm.startPrank(USER);
        dsc.approve(address(dsce), MINT_AMOUNT / 2);
        dsce.redeemCollateralForDsc(address(weth), AMOUNT_COLLATERAL / 2, MINT_AMOUNT / 2);
        vm.stopPrank();

        uint256 finalDscBalance = dsc.balanceOf(USER);
        uint256 finalCollateral = dsce.getCollateralBalanceOfUser(USER, address(weth));

        assertEq(finalDscBalance, initialDscBalance - MINT_AMOUNT / 2);
        assertEq(finalCollateral, initialCollateral - AMOUNT_COLLATERAL / 2);
    }

    //////////////////////
    // burnDsc Tests
    //////////////////////
    function testCanBurnDsc() public {
        _depositCollateralAndMintDsc();

        uint256 initialBalance = dsc.balanceOf(USER);

        vm.startPrank(USER);
        dsc.approve(address(dsce), MINT_AMOUNT / 2);
        dsce.burnDsc(MINT_AMOUNT / 2);
        vm.stopPrank();

        uint256 finalBalance = dsc.balanceOf(USER);
        assertEq(finalBalance, initialBalance - MINT_AMOUNT / 2);
    }

    //////////////////////
    // liquidate Tests
    //////////////////////
    function testCanLiquidate() public {
        // Setup (same as before)
        weth = new ERC20Mock();
        wbtc = new ERC20Mock();
        address user = address(1);
        address liquidator = address(2);

        ethUsdPriceFeed = new MockV3Aggregator(18, 2000e8);
        btcUsdPriceFeed = new MockV3Aggregator(18, 30000e8);

        dsc = new DecentralizedStableCoin();
        address[] memory tokenAddresses = new address[](2);
        tokenAddresses[0] = address(weth);
        tokenAddresses[1] = address(wbtc);
        address[] memory priceFeedAddresses = new address[](2);
        priceFeedAddresses[0] = address(ethUsdPriceFeed);
        priceFeedAddresses[1] = address(btcUsdPriceFeed);
        DSCEngine engine = new DSCEngine(tokenAddresses, priceFeedAddresses, address(dsc));
        dsc.transferOwnership(address(engine));

        // Setup user position (same as before)
        uint256 collateralToDeposit = 10e18;
        weth.mint(user, collateralToDeposit);

        vm.startPrank(user);
        weth.approve(address(engine), collateralToDeposit);
        engine.depositCollateralAndMintDsc(address(weth), collateralToDeposit, 500e18);
        vm.stopPrank();

        // Price drop (same as before)
        ethUsdPriceFeed.updateAnswer(99e8);

        // Verify health factor (same as before)
        uint256 userHealthFactor = engine.getHealthFactor(user);
        assertLt(userHealthFactor, 1e18);

        // Prepare liquidator - FIXED APPROACH
        uint256 dscToCover = 50e18;

        // 1. Mint WETH to liquidator (for collateral)
        weth.mint(liquidator, 1000e18);

        // 2. Have liquidator mint their own DSC by depositing collateral
        vm.startPrank(liquidator);
        weth.approve(address(engine), 1000e18);
        engine.depositCollateralAndMintDsc(address(weth), 10e18, dscToCover);
        vm.stopPrank();

        // 3. Approve engine to spend liquidator's DSC
        vm.prank(liquidator);
        dsc.approve(address(engine), dscToCover);

        // Liquidate
        vm.prank(liquidator);
        engine.liquidate(address(weth), user, dscToCover);

        // Verify liquidation occurred
        uint256 liquidatorWethBalance = weth.balanceOf(liquidator);
        assertGt(liquidatorWethBalance, 0);
    }

    function testRevertsIfLiquidateHealthFactorNotImproved() public {
        // 1. User deposits collateral and mints HUGE debt to make position very risky
        uint256 hugeDebt = 500 ether; // 500 DSC (much more debt)
        vm.startPrank(USER);
        weth.approve(address(dsce), AMOUNT_COLLATERAL);
        dsce.depositCollateralAndMintDsc(address(weth), AMOUNT_COLLATERAL, hugeDebt);
        vm.stopPrank();

        // 2. Make ETH price drop to $50 (from $2000) - massive drop
        ethUsdPriceFeed.updateAnswer(50e8);

        // Verify health factor is dangerously low (should be ~0.5)
        uint256 userHealthFactor = dsce.getHealthFactor(USER);
        assertLt(userHealthFactor, 1e18);

        // 3. Prepare liquidator with tiny amount
        uint256 tinyLiquidation = 1 wei; // Extremely small amount
        weth.mint(LIQUIDATOR, STARTING_ERC20_BALANCE);

        // Liquidator gets exactly 1 wei of DSC
        vm.startPrank(LIQUIDATOR);
        weth.approve(address(dsce), STARTING_ERC20_BALANCE);
        dsce.depositCollateralAndMintDsc(address(weth), 1 ether, tinyLiquidation);
        dsc.approve(address(dsce), tinyLiquidation);
        vm.stopPrank();

        // 4. Attempt liquidation - should revert for not improving health factor
        vm.expectRevert(DSCEngine.DSCEngine__HealthFactorNotImproved.selector);
        vm.prank(LIQUIDATOR);
        dsce.liquidate(address(weth), USER, tinyLiquidation);
    }
    //////////////////////
    // View Function Tests
    //////////////////////

    function testGetHealthFactor() public {
        // Setup - update price feed to expected $2000 (2000e8)
        ethUsdPriceFeed.updateAnswer(2000e8);

        // Deposit 10 ETH and mint 100 DSC
        vm.startPrank(USER);
        weth.approve(address(dsce), AMOUNT_COLLATERAL);
        dsce.depositCollateralAndMintDsc(address(weth), AMOUNT_COLLATERAL, 100e18);
        vm.stopPrank();

        // Verify calculations
        uint256 collateralValue = dsce.getUsdValue(address(weth), AMOUNT_COLLATERAL);
        console.log("Collateral Value:", collateralValue); // Should be 20,000e18 (10 * 2000)

        (uint256 totalDscMinted,) = dsce.getAccountInformation(USER);
        console.log("DSC Minted:", totalDscMinted); // Should be 100e18

        // Expected health factor calculation:
        // (collateralValue * threshold / precision) * precision / totalDscMinted
        // (20,000e18 * 50 / 100) * 1e18 / 100e18 = 100e18
        uint256 expectedHealthFactor =
            (collateralValue * dsce.getLiquidationThreshold() / dsce.getLiquidationPrecision()) * 1e18 / totalDscMinted;

        uint256 actualHealthFactor = dsce.getHealthFactor(USER);
        console.log("Actual Health Factor:", actualHealthFactor);
        console.log("Expected Health Factor:", expectedHealthFactor);

        assertEq(actualHealthFactor, expectedHealthFactor);
    }

    function testGetCollateralTokens() public view {
        address[] memory collateralTokens = dsce.getCollateralTokens();
        assertEq(collateralTokens.length, 2);
        assertEq(collateralTokens[0], address(weth));
        assertEq(collateralTokens[1], address(wbtc));
    }

    function testGetCollateralBalanceOfUser() public {
        _depositCollateralAndMintDsc();
        uint256 balance = dsce.getCollateralBalanceOfUser(USER, address(weth));
        assertEq(balance, AMOUNT_COLLATERAL);
    }
}
