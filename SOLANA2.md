# Solana USDC Round Feasibility and Settlement Costs on Avalanche and Ethereum

I would reconsider Avalanche before raising its minimum denomination. **Based on the measurements I just took, Avalanche and Solana both appear potentially viable at $5 per contributor. Ethereum is considerably more challenging.**

I also created an [interactive round cost calculator](work/round-fee-feasibility.html) so we can experiment with denominations, gas prices, wallet expenses, Solana account creation and Ethereum settlement delays.

## 1. Why did we previously estimate 400,000 gas per round?

I found the source of the discrepancy in [GAS2.md](GAS2.md#ethereum-usdc-gas-costs-for-a-three-way-circle-payout).

Our earlier simulation used 400,000 gas as a hypothetical full-round expense. Subsequent measurements of actual Circle-sponsored transactions revealed that **400,000 gas is approximately the cost of the three-way payout alone.**

Our current architecture uses two operations.

```text
Wallet B
    │
    │ Deploy wallet B
    │ Consolidate 5 USDC
    │ ~343,000 gas
    ▼
Wallet A
    │
    │ Deploy wallet A
    │ Execute batch
    │ ~402,000–454,000 gas
    │
    ├── 9.50 USDC → Winner
    ├── 0.30 USDC → Platform
    └── 0.20 USDC → Judge
```

I recalculated the estimates using our [saved transaction measurements](work/ethereum-circle-usdc-gas.csv).

| Operation | Estimated gas |
|---|---:|
| Consolidation, including wallet B deployment | 342,834 |
| Batched payout, including wallet A deployment | 402,448–453,736 |
| **Total successful round** | **745,282–796,570** |
| Recommended planning assumption | **800,000** |
| Single-contributor refund | 360,000 |

The payout estimate combines an observed two-recipient batch with simulated incremental gas for the third recipient.

My previous answer also used four separate transfers when calculating Circle's estimated expenses. That overlooked the [batched payout strategy in ARCHITECTURE4.md](ARCHITECTURE4.md#circle-payout-batch).

## 2. Why are gas expenses so different between networks?

Gas units represent computational work. The price of that work varies between networks.

```text
USD expense =
    Gas units
    × Gas price
    × Native currency USD price
```

Assuming 800,000 gas and including Circle's 5% processing fee, we get the following examples using December 29 closing cryptocurrency prices.

| Network | Gas price | Currency price | Round gas expense |
|---|---:|---:|---:|
| Ethereum | 0.1 Gwei | $1,536.58 | $0.1291 |
| Ethereum | 1 Gwei | $1,536.58 | $1.2907 |
| Ethereum | 5 Gwei | $1,536.58 | $6.4536 |
| Avalanche | 20 nAVAX | $5.49 | $0.0922 |
| Avalanche | 40 nAVAX | $5.49 | $0.1845 |
| Avalanche | 100 nAVAX | $5.49 | $0.4612 |

Sources include [ETH historical prices](https://www.coingecko.com/en/coins/ethereum/historical_data), [AVAX historical prices](https://www.coingecko.com/en/coins/avalanche/historical_data) and [Circle Gas Station billing](https://developers.circle.com/wallets/gas-station/billing).

Even identical gas consumption can produce dramatically different expenses.

## 3. Is Avalanche feasible?

I queried Avalanche's mainnet RPC directly using [`eth_feeHistory`](https://build.avax.network/docs/rpcs/c-chain/eth/eth_feeHistory).

The sample covered 1,024 blocks on December 30, 2026, spanning approximately 18 minutes.

| Measurement | Gas price | Estimated round expense |
|---|---:|---:|
| Median | 22.16 nAVAX | $0.1022 |
| Mean | 26.44 nAVAX | $0.1219 |
| 95th percentile | 39.57 nAVAX | $0.1825 |

These use each block's base fee plus its median priority fee, with our Ethereum-derived 800,000-gas assumption applied provisionally to Avalanche. Actual Circle Avalanche consumption still requires verification.

### Avalanche profitability at $5 per contributor

| Item | Median scenario | 95th-percentile scenario |
|---|---:|---:|
| Maintenance revenue | $0.3000 | $0.3000 |
| Two Circle wallets | −$0.1000 | −$0.1000 |
| Sponsored gas | −$0.1022 | −$0.1825 |
| **Remaining revenue** | **$0.0978** | **$0.0175** |

I would retain the $5 denomination as a candidate and collect a longer history before making a final decision. A $10 denomination would provide substantially more headroom.

## 4. Is Ethereum feasible?

I reran our historical Ethereum simulation using the saved 720 hourly gas observations, 800,000 gas per round, the updated ETH price and $0.10 in wallet expenses.

The simulation evaluates 696 possible starting hours and allows up to 24 hours of waiting for cheaper gas, using the scheduling strategy in [GAS2.md](GAS2.md#24-hour-payout-and-refund-simulation).

| Per contributor | Maintenance revenue | Average remaining revenue, immediate | Average remaining revenue, with waiting | Unprofitable rounds with waiting |
|---:|---:|---:|---:|---:|
| $5 | $0.30 | −$0.911 | −$0.068 | 37/696 |
| $10 | $0.60 | −$0.611 | $0.207 | 9/696 |
| $20 | $1.20 | −$0.011 | $0.896 | 0/696 |
| $50 | $3.00 | $1.789 | $2.622 | 0/696 |
| $100 | $6.00 | $4.789 | $5.556 | 0/696 |

These are historical simulations. Future congestion could produce substantially different results.

**I would provisionally set Ethereum's minimum denomination at $20 with the proposed postponement policy, or $50 if we require immediate settlement.** Both would still require dynamic eligibility checks and adequate reserves.

## 5. Is Solana feasible?

Solana is particularly interesting because it doesn't require SCA deployment.

Circle supports ordinary externally owned accounts on Solana and provides transaction sponsorship through fee-payer wallets.

The principal additional expense is the creation of **Associated Token Accounts (ATAs)**.

### What is an Associated Token Account?

On Solana, each wallet requires a separate token account for every SPL token it holds.

```text
Round Wallet A
    └── USDC Associated Token Account

Round Wallet B
    └── USDC Associated Token Account
```

Creating these accounts requires a refundable SOL storage deposit, commonly called rent.

I queried Solana mainnet directly using [`getMinimumBalanceForRentExemption`](https://solana.com/docs/rpc/http/getminimumbalanceforrentexemption) for a standard 165-byte token account.

The current result was **754,475 lamports per account**, which also matches [Circle's published estimate](https://developers.circle.com/wallets/gas-fees).

Using [SOL's December 29 closing price of $59.30](https://www.coingecko.com/en/coins/solana/historical_data):

| Operation | SOL | USD |
|---|---:|---:|
| Create one USDC ATA | 0.000754475 | $0.04474 |
| Create two USDC ATAs | 0.001508950 | $0.08948 |
| One transfer, Circle estimate | 0.000038800 | $0.00230 |
| Four transfers | 0.000155200 | $0.00920 |

Solana's actual transaction fee consists of a [base fee of 5,000 lamports per signature plus an optional priority fee](https://solana.com/docs/core/fees).

### Solana profitability at $5 per contributor

Assuming the winner, judge and treasury already have USDC token accounts:

| Item | Amount |
|---|---:|
| Maintenance revenue | $0.30000 |
| Circle wallet A | −$0.05000 |
| Circle wallet B | −$0.05000 |
| USDC token account A | −$0.04474 |
| USDC token account B | −$0.04474 |
| Four transfers | −$0.00920 |
| Gas Station processing fee on transfers | −$0.00046 |
| **Remaining revenue** | **$0.10086** |

This conservatively treats the entire rent deposit as unavailable. Separate account setup transaction expenses and applicable taxes remain to be measured.

### What if recipients have no USDC token accounts?

This is where Solana becomes more complicated.

| Token accounts funded by platform | Remaining revenue |
|---|---:|
| 2 — Round wallets only | $0.101 |
| 3 — One additional recipient | $0.056 |
| 4 — Two additional recipients | $0.011 |
| 5 — Three additional recipients | −$0.033 |

I would require payout recipients to have existing USDC token accounts whenever practical, consistent with our current architecture.

## 6. Can we recover Solana rent deposits?

**Yes, at the protocol level.**

Solana allows an empty token account to be closed and its storage deposit transferred to a designated address.

[Solana token account closure documentation](https://solana.com/docs/tokens/basics/close-account)

If we could reliably reclaim both platform-funded deposits after settlement, the economics would improve considerably.

| Scenario | Remaining revenue |
|---|---:|
| Without rent recovery | $0.101 |
| With full rent recovery, before closure expenses | $0.190 |

However, there are two important limitations.

- [Circle ATA sponsorship](https://developers.circle.com/wallets/gas-station/solana-ata-sponsorship) requires special approval. Circle explicitly warns against repeatedly closing sponsored accounts to reclaim deposits.
- Circle's managed Solana integration does not support arbitrary contract execution. We would need to establish a compatible account closure mechanism for independently funded accounts.

I would therefore exclude rent recovery from our initial profitability assumptions.

## 7. Recommended initial denominations

Based on everything we currently know, I would investigate the following minimum USDC denominations.

| Network | Proposed minimum per contributor |
|---|---:|
| Base | $5 |
| Optimism | $5 |
| Arbitrum | $5 |
| Polygon | $5 |
| Monad | $5 |
| Unichain | $5 |
| Arc | $5 |
| Solana | $5 |
| Avalanche | $5–$10 |
| Ethereum | $20–$50 |

These are provisional starting points. The other EVM networks still require equivalent measurements. All profitability calculations above exclude unmodeled operating expenses, failed transactions, abandoned rounds and refunds.

I would retain our existing dynamic denomination eligibility mechanism. A configured minimum establishes the lowest amount we are willing to consider, while current network expenses determine whether we can actually offer that amount.

**Solana appears economically feasible, and Avalanche looks more promising than Circle's static estimates initially suggested.**

You can experiment with these assumptions in the [interactive round cost calculator](work/round-fee-feasibility.html). I verified its calculations against the historical simulation and checked that changing the wallet expenses, settlement delay and Solana account counts updates the results correctly.
