// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IERC20 {
    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool);
    function transfer(address recipient, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
}

interface IPriceOracle {
    /// @dev Returns token price in 1e18 units (e.g. USD) and the decimals used (kept for compatibility).
    function getPrice(address token) external view returns (uint256 price, uint8 decimals);
}

interface ISwapper {
    /// @dev Swaps `amountIn` of `tokenIn` to `tokenOut`.
    function swap(
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        uint256 minAmountOut,
        address recipient
    ) external returns (uint256 amountOut);
}

contract AutoBalancedPool {
    uint256 public constant BPS_DENOMINATOR = 10_000;

    IERC20 public immutable tokenA;
    IERC20 public immutable tokenB;
    IPriceOracle public oracle;
    ISwapper public swapper;
    address public owner;

    uint256 public targetWeightA; // in BPS
    uint256 public maxSlippageBps; // in BPS
    uint256 public totalShares;

    mapping(address => uint256) public shares;

    bool private locked;

    event Deposit(address indexed account, uint256 amountA, uint256 amountB, uint256 sharesMinted);
    event Withdraw(address indexed account, uint256 sharesBurned, uint256 amountA, uint256 amountB);
    event Rebalance(uint256 amountIn, address tokenIn, address tokenOut, uint256 amountOut);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event TargetWeightUpdated(uint256 newTargetWeightA);
    event MaxSlippageUpdated(uint256 newMaxSlippageBps);
    event OracleUpdated(address newOracle);
    event SwapperUpdated(address newSwapper);

    modifier onlyOwner() {
        require(msg.sender == owner, "not owner");
        _;
    }

    modifier nonReentrant() {
        require(!locked, "reentrant");
        locked = true;
        _;
        locked = false;
    }

    constructor(
        address _tokenA,
        address _tokenB,
        address _oracle,
        address _swapper,
        uint256 _targetWeightA,
        uint256 _maxSlippageBps
    ) {
        require(_tokenA != address(0) && _tokenB != address(0), "zero token");
        require(_oracle != address(0) && _swapper != address(0), "zero dependency");
        require(_targetWeightA <= BPS_DENOMINATOR, "bad weight");
        require(_maxSlippageBps <= BPS_DENOMINATOR, "bad slippage");

        tokenA = IERC20(_tokenA);
        tokenB = IERC20(_tokenB);
        oracle = IPriceOracle(_oracle);
        swapper = ISwapper(_swapper);
        owner = msg.sender;
        targetWeightA = _targetWeightA;
        maxSlippageBps = _maxSlippageBps;
    }

    function transferOwnership(address newOwner) external onlyOwner {
        require(newOwner != address(0), "zero owner");
        emit OwnershipTransferred(owner, newOwner);
        owner = newOwner;
    }

    function updateTargetWeight(uint256 newTargetWeightA) external onlyOwner {
        require(newTargetWeightA <= BPS_DENOMINATOR, "bad weight");
        targetWeightA = newTargetWeightA;
        emit TargetWeightUpdated(newTargetWeightA);
    }

    function updateMaxSlippage(uint256 newMaxSlippageBps) external onlyOwner {
        require(newMaxSlippageBps <= BPS_DENOMINATOR, "bad slippage");
        maxSlippageBps = newMaxSlippageBps;
        emit MaxSlippageUpdated(newMaxSlippageBps);
    }

    function updateOracle(address newOracle) external onlyOwner {
        require(newOracle != address(0), "zero oracle");
        oracle = IPriceOracle(newOracle);
        emit OracleUpdated(newOracle);
    }

    function updateSwapper(address newSwapper) external onlyOwner {
        require(newSwapper != address(0), "zero swapper");
        swapper = ISwapper(newSwapper);
        emit SwapperUpdated(newSwapper);
    }

    function deposit(uint256 amountA, uint256 amountB, uint256 minSharesOut) external nonReentrant returns (uint256 sharesMinted) {
        require(amountA > 0 || amountB > 0, "zero deposit");

        uint256 poolValueBefore = _poolValue();

        if (amountA > 0) {
            require(tokenA.transferFrom(msg.sender, address(this), amountA), "transfer A failed");
        }
        if (amountB > 0) {
            require(tokenB.transferFrom(msg.sender, address(this), amountB), "transfer B failed");
        }

        _rebalanceToTarget();

        uint256 poolValueAfter = _poolValue();
        uint256 addedValue = poolValueAfter - poolValueBefore;

        if (totalShares == 0) {
            sharesMinted = addedValue;
        } else {
            sharesMinted = (addedValue * totalShares) / poolValueBefore;
        }

        require(sharesMinted >= minSharesOut, "slippage shares");

        totalShares += sharesMinted;
        shares[msg.sender] += sharesMinted;

        emit Deposit(msg.sender, amountA, amountB, sharesMinted);
    }

    function withdraw(uint256 sharesToBurn, uint256 minAmountA, uint256 minAmountB) external nonReentrant returns (uint256 amountA, uint256 amountB) {
        require(sharesToBurn > 0, "zero shares");
        require(shares[msg.sender] >= sharesToBurn, "insufficient shares");

        uint256 balanceA = tokenA.balanceOf(address(this));
        uint256 balanceB = tokenB.balanceOf(address(this));

        amountA = (balanceA * sharesToBurn) / totalShares;
        amountB = (balanceB * sharesToBurn) / totalShares;

        require(amountA >= minAmountA && amountB >= minAmountB, "slippage amounts");

        shares[msg.sender] -= sharesToBurn;
        totalShares -= sharesToBurn;

        require(tokenA.transfer(msg.sender, amountA), "transfer A failed");
        require(tokenB.transfer(msg.sender, amountB), "transfer B failed");

        emit Withdraw(msg.sender, sharesToBurn, amountA, amountB);
    }

    function _rebalanceToTarget() internal {
        (uint256 priceA, ) = oracle.getPrice(address(tokenA));
        (uint256 priceB, ) = oracle.getPrice(address(tokenB));
        require(priceA > 0 && priceB > 0, "bad price");

        uint256 balanceA = tokenA.balanceOf(address(this));
        uint256 balanceB = tokenB.balanceOf(address(this));

        uint256 valueA = (balanceA * priceA) / 1e18;
        uint256 valueB = (balanceB * priceB) / 1e18;
        uint256 totalValue = valueA + valueB;

        if (totalValue == 0) {
            return;
        }

        uint256 desiredValueA = (totalValue * targetWeightA) / BPS_DENOMINATOR;

        if (valueA > desiredValueA) {
            uint256 excessValueA = valueA - desiredValueA;
            uint256 amountInA = (excessValueA * 1e18) / priceA;
            _swap(address(tokenA), address(tokenB), amountInA, priceA, priceB);
        } else if (valueA < desiredValueA) {
            uint256 deficitValueA = desiredValueA - valueA;
            uint256 amountInB = (deficitValueA * 1e18) / priceB;
            _swap(address(tokenB), address(tokenA), amountInB, priceB, priceA);
        }
    }

    function _swap(
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        uint256 priceIn,
        uint256 priceOut
    ) internal {
        if (amountIn == 0) {
            return;
        }

        uint256 expectedOut = (amountIn * priceIn) / priceOut;
        uint256 minOut = (expectedOut * (BPS_DENOMINATOR - maxSlippageBps)) / BPS_DENOMINATOR;

        IERC20(tokenIn).approve(address(swapper), amountIn);
        uint256 amountOut = swapper.swap(tokenIn, tokenOut, amountIn, minOut, address(this));

        emit Rebalance(amountIn, tokenIn, tokenOut, amountOut);
    }

    function _poolValue() internal view returns (uint256) {
        (uint256 priceA, ) = oracle.getPrice(address(tokenA));
        (uint256 priceB, ) = oracle.getPrice(address(tokenB));

        uint256 balanceA = tokenA.balanceOf(address(this));
        uint256 balanceB = tokenB.balanceOf(address(this));

        uint256 valueA = (balanceA * priceA) / 1e18;
        uint256 valueB = (balanceB * priceB) / 1e18;

        return valueA + valueB;
    }
}
