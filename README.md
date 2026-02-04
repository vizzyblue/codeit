# codeit

## AutoBalancedPool

This repo contains a Solidity auto-balanced pool contract and a lightweight web demo that simulates how deposits are rebalanced toward a target ratio.

### Contract
- `contracts/AutoBalancedPool.sol` implements deposit/withdraw flows and rebalances using an oracle and swapper interface.

### Web app
- `server.js` runs a small Node HTTP API to compute rebalance plans.
- `public/` contains the front-end UI for inputs and results.

#### Run locally
```bash
npm run dev
```

Then open `http://localhost:3000` to use the simulator.

### Notes
This is a simplified reference implementation and omits production concerns such as full ERC20 share tokenization, permissionless swap routing, or detailed accounting around oracle manipulation. Use with caution and extend as needed.
