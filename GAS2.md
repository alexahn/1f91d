# 1F91D Gas Costs and Profitability by Currency, Network and Denomination

For **1F91D**, I would implement an automated profitability check for every currency, network and denomination combination before making it available.

There are two complementary ways to obtain the gas information programmatically.

## 1. Retrieve historical gas consumption

You can query blockchain transaction history to calculate the average gas consumed by a particular token.

[Dune Analytics](https://docs.dune.com/data-catalog/evm/ethereum/raw/transactions) provides historical transaction data that can be queried using SQL and accessed through its REST API.

I prepared a [Dune SQL query for USDT and USDC](./work/ethereum-transfer-gas.dune.sql) that analyzes seven days of direct Ethereum transfers and returns the following metrics.

| Metric | Purpose |
|---|---|
| Sample size | Establish confidence in the results |
| Average gas used | Estimate typical consumption |
| Median gas used | Identify normal consumption |
| 95th percentile gas used | Estimate expensive transfers |
| Maximum gas used | Identify extreme cases |

You can execute saved queries programmatically through the [Dune API](https://docs.dune.com/api-reference/executions/endpoint/execute-query).

This allows us to evaluate currencies before we have processed any transactions ourselves.

## 2. Estimate transaction costs through Circle

Since we're already planning to use Circle Wallets, we can obtain transaction-specific estimates directly through its existing API.

```http
POST https://api.circle.com/v1/w3s/transactions/transfer/estimateFee
```

An example request uses the wallet, token, recipient and transfer amount.

```json
{
  "walletId": "<wallet-id>",
  "tokenId": "<token-id>",
  "destinationAddress": "<recipient-address>",
  "amounts": ["100"]
}
```

Circle returns estimated gas limits, gas prices and network fees at different priority levels.

[Circle transaction fee estimation API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-transfer-estimate-fee)

This is particularly important because our sponsored smart contract wallets can consume considerably more gas than ordinary wallet transfers, especially during their first transaction.

## 3. Calculate profitability per round

Under our current architecture, a successfully completed EVM round requires four outgoing transactions.

| Transaction | Purpose |
|---|---|
| 1 | Consolidate contributions |
| 2 | Pay winner |
| 3 | Collect maintenance fee |
| 4 | Pay judge |

Our maintenance revenue is 3% of the combined contributions.

| Contribution per seat | Total pool | Maintenance revenue |
|---:|---:|---:|
| $5 | $10 | $0.30 |
| $10 | $20 | $0.60 |
| $25 | $50 | $1.50 |
| $50 | $100 | $3.00 |
| $100 | $200 | $6.00 |

Suppose we require a **50% margin** on maintenance revenue, as an illustrative policy.

| Contribution per seat | Maximum total expenses | Average budget per transfer* |
|---:|---:|---:|
| $5 | $0.15 | $0.0375 |
| $10 | $0.30 | $0.0750 |
| $25 | $0.75 | $0.1875 |
| $50 | $1.50 | $0.3750 |
| $100 | $3.00 | $0.7500 |

\*Before accounting for wallet creation, conversion, sponsorship, refunds and other operating expenses.

This explains why some currencies may be economically viable only at higher denominations.

## 4. Automatically determine eligible denominations

I would use the following calculation.

```text
Estimated round cost =
    Network fees
  + Gas sponsorship fees
  + Wallet expenses
  + Conversion expenses
  + Expected refund and retry expenses
  + Other operating expenses
```

```text
Minimum contribution per seat =
    Estimated round cost
    ÷ (0.06 × (1 − Required margin))
```

For example, a 50% required margin gives the following minimum contributions.

| Estimated round cost | Minimum contribution per seat |
|---:|---:|
| $0.05 | $1.67 |
| $0.10 | $3.34 |
| $0.25 | $8.34 |
| $0.50 | $16.67 |
| $1.00 | $33.34 |
| $2.00 | $66.67 |
| $5.00 | $166.67 |

We would round up to the next supported denomination and apply our existing global minimum.

## 5. My recommendation for 1F91D

I would integrate this into our existing currency admission process.

- **Before enabling a currency**, collect historical consumption data and simulate representative transactions.
- **Before opening collection**, obtain fresh fee estimates for the actual payment route and verify profitability.
- **After settlement**, record actual expenses and continuously calculate average and 95th-percentile costs.
- **When costs increase**, temporarily exclude unprofitable denominations from new rounds.
- **When costs decrease**, automatically reconsider previously excluded denominations.

Use conservative estimates, including historical 95th-percentile round costs once sufficient observations exist. An average alone cannot protect us against fee spikes. Existing financial commitments must still be honored.

Our current [`ARCHITECTURE4.md`](./ARCHITECTURE4.md) already provides much of the necessary foundation through `transaction_expenses`, `route_policies` and `denomination_eligibility`.

I also prepared a [PostgreSQL query for actual round payment costs](./work/round-payment-costs.sql) against that schema. I tested both queries' calculation logic with sample data, although I haven't executed the Dune query against live blockchain data.

**I would make profitability a dynamic property of each currency-network-denomination combination.** This allows us to support a currency at $100 per seat even when supporting that same currency at $5 per seat would lose money.
