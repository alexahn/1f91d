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

## Estimating EVM Transfer Costs with Circle and Anvil Before and During a Round

For 1F91D, I would distinguish between **estimating gas costs for currency eligibility** and **estimating gas costs for an actual round**.

There is also another Circle API that would simplify the first problem considerably.

### 1. Estimating gas costs before enabling a currency

My initial approach would be to maintain dedicated estimation wallets on each supported network.

| Wallet | Purpose |
|---|---|
| Estimation wallet A | Source wallet |
| Estimation wallet B | Destination with an existing token balance |
| Estimation wallet C | Destination with a zero token balance |

We could reuse these wallets across multiple currencies on the same network.

Circle also allows us to provide a `walletId` instead of a `sourceAddress`.

```json
{
  "walletId": "<estimation-wallet-A-id>",
  "destinationAddress": "<estimation-wallet-C-address>",
  "tokenId": "<USDT-token-id>",
  "amounts": ["100"]
}
```

[Circle transfer fee estimation API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-transfer-estimate-fee)

However, there is a potential problem with this approach.

The source wallet may need a sufficient balance of the currency being estimated for the smart contract simulation to succeed. Circle's documentation does not guarantee successful estimation with an unfunded source wallet.

We certainly don't want to purchase every currency simply to determine whether we should support it.

### 2. Circle's fee parameters API

Circle provides another endpoint specifically for retrieving current network fee parameters.

```http
GET /v1/w3s/developer/transactions/feeParameters
```

For Ethereum smart contract accounts, the request would look like this.

```http
GET /v1/w3s/developer/transactions/feeParameters?blockchain=ETH&accountType=SCA
```

This endpoint requires neither a source nor a destination address.

It returns three fee levels (`low`, `medium`, and `high`), including the following parameters.

| Parameter | Description |
|---|---|
| `baseFee` | Current network base fee |
| `priorityFee` | Suggested validator tip |
| `maxFee` | Maximum fee per gas unit |
| `gasPrice` | Gas price where applicable |

We can explicitly specify `SCA` for our smart contract accounts.

[Circle blockchain fee parameters API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/get-fee-parameters)

This gives us the current **price per unit of gas**. We still need to determine how many units each operation consumes.

### 3. Determine gas consumption using Anvil

Our existing architecture already specifies **Anvil** for currency verification.

We could use that same infrastructure to measure gas consumption.

Anvil allows us to fork an EVM network locally and simulate transactions using controlled account balances without spending real money.

[Anvil documentation](https://www.getfoundry.sh/anvil/overview)

During currency verification, we could simulate the following operations.

- Transfers to existing token holders.
- Transfers to zero-balance addresses.
- Consolidation transactions.
- Winner payouts.
- Maintenance fee payments.
- Judge compensation.
- Refunds.

We would also need to model or independently measure Circle's smart account deployment, verification and sponsorship overhead.

We could then store the results in PostgreSQL.

| Property | Example value |
|---|---|
| Network | Ethereum |
| Currency | USDT |
| Existing recipient gas | 46,097 |
| Zero-balance recipient gas | 63,197 |
| Smart account deployment gas | To be measured |
| Smart account execution overhead | To be measured |
| Last verified | Timestamp |

The two transfer figures are ordinary ERC-20 examples from our earlier investigation.

### 4. Calculate estimated costs automatically

We could combine three sources of information.

```text
Anvil
    Gas consumption per currency
              │
Circle feeParameters
    Current gas price per network
              │
CoinGecko
    Current native currency USD price
              │
              ▼
    Estimated transaction cost
              │
              ▼
    Estimated round cost
              │
              ▼
    Eligible denominations
```

This would substantially reduce our API requirements.

Suppose we support 1,000 currencies across nine EVM networks.

| Approach | API requests per refresh |
|---|---:|
| Circle `estimateFee` per currency | 1,000 |
| Circle `feeParameters` per network | 9 |

We could refresh network fee parameters every minute with just nine requests per minute.

### 5. Estimating actual round transactions

Once a round has been provisioned, we have the real source and destination addresses.

| Transaction | Source | Destination |
|---|---|---|
| Consolidation | Round wallet B | Round wallet A |
| Winner payout | Round wallet A | Winning proposal wallet |
| Maintenance fee | Round wallet A | Treasury wallet |
| Judge compensation | Round wallet A | Judge wallet |
| Refund A | Round wallet A | Seat A refund address |
| Refund B | Round wallet B | Seat B refund address |

Before collection, we can simulate both potential winners and each refund scenario using the actual addresses. Once funded, Circle's `estimateFee` can provide transaction-specific estimates before submission.

### 6. My recommendation

I would use the following strategy.

| Operation | Frequency | Provider |
|---|---|---|
| Measure token gas consumption | Initial verification and daily | Anvil |
| Retrieve network gas prices | Every minute | Circle |
| Retrieve cryptocurrency prices | Hourly | CoinGecko |
| Calculate eligible denominations | Whenever inputs change | PostgreSQL / Go |
| Simulate actual round | Before collection | Anvil for EVM |
| Estimate actual transaction fees | Before submission | Circle |
| Record actual expenses | After execution | Circle / PostgreSQL |

**This approach could eliminate our need for both Dune and dedicated funded estimation wallets.**

It also addresses the problem of estimating gas consumption for currencies that we have never owned, while preserving Circle's transaction-specific estimates as an additional verification step.

### Clarification on cost coverage and timing

The nine requests above refresh only network prices, assuming one account type per network. The comparison excludes simulation, pricing, and transaction-specific calls. The proposed refresh intervals are planning assumptions. For Ethereum, [network demand affects the base fee per gas](https://eips.ethereum.org/EIPS/eip-1559). An [Anvil fork](https://www.getfoundry.sh/anvil/forking/) captures chain state at a chosen block. It cannot predict the inclusion price of a later transaction.

An ordinary ERC-20 simulation leaves out parts of the sponsored payment. Verify [first-use deployment and subsequent operation costs](https://developers.circle.com/wallets/gas-fees), applicable rollup fees, [sponsorship charges](https://developers.circle.com/wallets/gas-station/billing) and other platform costs before relying on a margin estimate. Include each cost once. If evidence is inadequate, defer new commitments.

Under the [round lifecycle](./ARCHITECTURE4.md#what-each-transition-commits), the round exists before provisioning finishes. During provisioning, the platform verifies both deposit addresses and each contributor signs award and refund destinations. Check each possible outcome and reserve funds before opening collection. Immediately before asking Circle to send each outgoing transfer, refresh its estimate with the funded source, exact amount and confirmed destination. Only after execution can we record the actual charge. A price spike after collection opens is a platform expense and cannot change the signed payouts.

## Gas Consumption, Network Congestion and the Timing of Round Profitability Checks

### 1. Why doesn't Circle's fee parameters API specify a currency?

Different currencies can have different transaction costs. There are two independent variables involved in calculating Ethereum transaction costs.

**Transaction cost = Gas consumed × Price per unit of gas**

| Variable | Determined by | Source |
|---|---|---|
| Gas consumed | Token contract, operation and blockchain state | Anvil |
| Gas price | Network demand and transaction priority | Circle `feeParameters` |
| ETH market price | Cryptocurrency market | CoinGecko |

Suppose the network gas price is 1 Gwei and ETH is worth $1,531.60.

| Currency | Gas consumed | Gas price | Transaction cost |
|---|---:|---:|---:|
| ETH | 21,000 | 1 Gwei | $0.0322 |
| USDT | 46,097 | 1 Gwei | $0.0706 |
| USDC | 45,148 | 1 Gwei | $0.0691 |
| Hypothetical XYZ | 150,000 | 1 Gwei | $0.2297 |

The gas price is identical across these examples, yet their transaction costs differ.

Circle's [fee parameters API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/get-fee-parameters) supplies only one component of the calculation.

**Can we use it for our needs?** Yes, as a source of current network pricing. It cannot independently establish the transaction cost of a particular currency.

### 2. Does Anvil account for current network congestion?

Anvil can fork a blockchain at its latest block, capturing its current state, including account balances and smart contract storage. It also supports configurable gas prices and base fees.

However, its local execution environment does not continuously reproduce live network congestion.

For Ethereum, congestion generally affects the **price of gas** while the computational work required by an ordinary transfer remains the same, assuming identical contract code, inputs and state.

Consider the following hypothetical USDT transfers.

| Network congestion | Gas consumed | Gas price | Cost at $1,531.60 ETH |
|---|---:|---:|---:|
| Very low | 46,097 | 0.1 Gwei | $0.0071 |
| Low | 46,097 | 1 Gwei | $0.0706 |
| Moderate | 46,097 | 5 Gwei | $0.3530 |
| High | 46,097 | 20 Gwei | $1.4121 |
| Very high | 46,097 | 100 Gwei | $7.0602 |

Ethereum adjusts its base fee according to previous block utilization through EIP-1559.

[Anvil forking documentation](https://www.getfoundry.sh/anvil/forking/) · [Ethereum EIP-1559](https://eips.ethereum.org/EIPS/eip-1559)

#### What causes gas consumption itself to change?

- Recipient's existing token balance.
- Sender's remaining token balance.
- Smart contract implementation changes.
- Token-specific restrictions and transfer logic.
- Smart account deployment.
- Additional verification and sponsorship operations.

Certain contracts can also make decisions based on block conditions or gas prices.

TRON is an important exception to the general Ethereum model because its [Dynamic Energy mechanism](https://developers.tron.network/docs/smart-contract-errors) can increase the computational resources charged for heavily utilized contracts.

#### What does this mean for our architecture?

We can independently refresh gas consumption and gas pricing.

| Information | Suggested refresh frequency |
|---|---|
| Token gas consumption | Daily and upon relevant contract changes |
| Network gas price | Every minute |
| Native currency USD price | Hourly |
| Estimated transaction cost | Whenever any input changes |
| Actual round simulation | Immediately before opening collection |

These are proposed starting intervals. We would still need conservative pricing buffers to accommodate subsequent congestion.

### 3. Do we have each contributor's receiving address before a round is created?

**No. Under our current architecture, we obtain those addresses after the round is created but before accepting contributions.**

See [ARCHITECTURE4.md — What each transition commits](./ARCHITECTURE4.md#what-each-transition-commits).

There are three different types of addresses involved.

| Address | Purpose | When obtained |
|---|---|---|
| Round deposit address | Receives a contribution | During provisioning |
| Contributor award address | Receives the award if the contributor wins | During provisioning |
| Contributor refund address | Receives a refund if applicable | During provisioning |

Our current workflow follows these steps.

```text
Lobby created
      │
Second contributor joins
      │
Both contributors endorse
      │
      ▼
ROUND CREATED
      │
      ▼
PROVISIONING
      │
      ├── Create round wallet A
      ├── Create round wallet B
      ├── Obtain contributor A award address
      ├── Obtain contributor A refund address
      ├── Obtain contributor B award address
      ├── Obtain contributor B refund address
      ├── Verify judge payment address
      └── Verify treasury address
      │
      ▼
AUTHORIZING
      │
      ├── Both contributors authorize terms
      └── Final profitability assessment
      │
      ▼
COLLECTING
```

At this point, all the addresses needed to simulate every potential settlement outcome are available.

The wallet that actually sends a contribution can belong to a third party and does not determine the award or refund destination.

### 4. What does “before submission” mean?

It means immediately before our application submits an outgoing blockchain transaction through Circle.

```text
Judge selects winner
        │
        ▼
Estimate consolidation fee
        │
Submit consolidation
        │
Confirm consolidation
        │
        ▼
Estimate award transfer fee
        │
Submit award transfer
        │
        ▼
Estimate maintenance transfer fee
        │
Submit maintenance transfer
        │
        ▼
Estimate judge transfer fee
        │
Submit judge transfer
```

However, **this would be too late to determine whether we should accept the round financially**.

By this stage, we have already accepted the contributors' money and incurred a contractual obligation.

We therefore need to distinguish three separate assessments.

| Assessment | Timing | Purpose |
|---|---|---|
| Currency eligibility | Before offering a denomination | Determine whether the currency is economically viable |
| Round profitability | Before opening collection | Determine whether to accept the financial obligation |
| Transaction fee estimation | Before each outgoing transfer | Determine current execution costs and funding requirements |

### 5. What happens if gas prices increase after we accept contributions?

This is the financial risk we must address.

Suppose two contributors each deposit $5.

| Item | Amount |
|---|---:|
| Total contributions | $10.00 |
| Maintenance revenue | $0.30 |
| Estimated round expenses | $0.10 |
| Expected profit | $0.20 |
| Expected margin | 66.67% |

Now suppose network congestion increases substantially while the judge is evaluating the proposals.

| Item | Amount |
|---|---:|
| Maintenance revenue | $0.30 |
| Actual round expenses | $0.50 |
| Actual profit | −$0.20 |
| Actual margin | −66.67% |

We must still fulfill the original agreement.

This is why I would incorporate historical gas price volatility into our admission calculations alongside current gas prices.

For example, we could evaluate the following initial policy.

```text
Budgeted gas price = MAX(
    Current estimated gas price,
    Historical 95th-percentile gas price
)
```

We would then apply an additional safety allowance based on the expected duration of the round. This reduces risk without guaranteeing profitability.

### 6. My revised recommendation

Anvil and Circle's fee parameters API can form the basis of our preliminary EVM profitability calculations. I would qualify my earlier recommendation regarding their sufficiency.

We need to establish that our simulations accurately represent Circle Gas Station's actual execution overhead before relying on them in production.

| Component | Responsibility |
|---|---|
| Anvil | Simulate token-specific computational requirements |
| Circle `feeParameters` | Retrieve current network pricing |
| Circle `estimateFee` | Obtain transaction-specific estimates |
| Circle Gas Station | Sponsor qualifying transactions |
| CoinGecko | Convert network expenses into USD |
| PostgreSQL | Maintain historical consumption and pricing statistics |
| Go application | Determine eligibility, profitability and reserves |

**The most important principle is that our final profitability decision must occur before we accept any contributions.** All subsequent fee estimates serve execution, expense tracking and risk management purposes.

## Multi-Network Fee Estimation with Anvil, Circle and BitGo

### 1. Is it feasible to run Anvil for multiple networks?

Yes. We can run multiple independent Anvil instances on the same server, each connected to a different blockchain through its respective RPC endpoint.

For example, run each command in a separate process.

```bash
anvil --fork-url "$ETHEREUM_RPC_URL" --port 8545
anvil --fork-url "$POLYGON_RPC_URL"  --port 8546
anvil --fork-url "$BASE_RPC_URL"     --port 8547
```

Each instance would have its own blockchain state, configuration and simulation environment.

[Anvil configuration reference](https://www.getfoundry.sh/reference/anvil/anvil)

We have two implementation options.

| Approach | Description |
|---|---|
| Persistent instances | Maintain an Anvil instance for every supported EVM network |
| On-demand instances | Start an Anvil instance when verification is required and terminate it afterward |

**I would initially use on-demand instances**, with a small pool of workers processing verification requests.

This would reduce idle resource consumption. We could also pin simulations to specific block numbers to make results reproducible.

We must still verify Anvil's compatibility with each network's execution rules. EVM compatibility alone does not guarantee identical simulation results.

### 2. Is our understanding of Anvil and Circle correct?

Yes, with one qualification.

Anvil can retrieve and simulate gas prices, but its local environment is unsuitable as our authoritative source of continuously changing network congestion.

I would divide responsibilities as follows.

| Component | Responsibility |
|---|---|
| Anvil | Estimate computational gas consumption |
| Circle `feeParameters` | Retrieve current network fee parameters |
| Circle `estimateFee` | Estimate specific managed-wallet transactions |
| CoinGecko | Retrieve native currency USD prices |
| PostgreSQL | Maintain historical measurements |
| Go | Calculate profitability and eligibility |

For conventional Ethereum transactions, the calculation is straightforward.

```text
Estimated transaction cost in USD =
    Gas consumed
    × Gas price in Gwei
    × Native currency USD price
    ÷ 1,000,000,000
```

**Even our EVM networks do not all calculate transaction fees identically.**

- **Ethereum** charges according to gas consumed and effective gas price.
- **Base** also charges applicable Ethereum data publication fees and potentially operator fees.
- **Arbitrum** incorporates Ethereum data publication costs into its gas estimation.
- **Monad** charges according to the submitted gas limit, even when execution consumes fewer gas units.

Sources — [Base fees](https://docs.base.org/base-chain/network-information/network-fees) · [Arbitrum fees](https://docs.arbitrum.io/arbitrum-essentials/how-to-estimate-gas) · [Monad gas pricing](https://docs.monad.xyz/developer-essentials/gas-pricing)

Consequently, we need network-specific fee calculations even when sharing Anvil infrastructure.

### 3. What are our non-EVM networks?

Our current [ARCHITECTURE4.md network coverage](./ARCHITECTURE4.md#network-coverage) includes **12 networks planned for launch**, consisting of nine EVM and three non-EVM networks.

| Network | Native fee currency | EVM | Wallet provider |
|---|---|:---:|---|
| Ethereum | ETH | Yes | Circle |
| Polygon | POL | Yes | Circle |
| Base | ETH | Yes | Circle |
| Avalanche C-Chain | AVAX | Yes | Circle |
| Optimism | ETH | Yes | Circle |
| Monad | MON | Yes | Circle |
| Unichain | ETH | Yes | Circle |
| Arbitrum One | ETH | Yes | Circle |
| Arc | USDC | Yes | Circle |
| **Solana** | **SOL** | **No** | **Circle** |
| **Aptos** | **APT** | **No** | **Circle** |
| **Bitcoin** | **BTC** | **No** | **BitGo** |

NEAR is deferred for future consideration. TRON is outside our current launch plan.

### 4. How would we estimate fees on Solana?

Solana uses **Compute Units (CU)** to measure computational work.

Its fee structure includes base transaction fees, optional prioritization fees, and account creation and rent funding requirements where applicable.

Solana provides native RPC methods for transaction simulation and fee estimation.

| RPC method | Purpose |
|---|---|
| `simulateTransaction` | Simulate execution and determine compute consumption |
| `getFeeForMessage` | Determine the fee for a constructed transaction message |
| `getRecentPrioritizationFees` | Retrieve recent prioritization fee information |
| `getMinimumBalanceForRentExemption` | Determine account funding requirements |

[Solana transaction simulation](https://solana.com/docs/rpc/http/simulatetransaction) · [Solana fee calculation](https://solana.com/developers/docs/core/fees/fee-structure)

#### Important consideration for 1F91D

When transferring an SPL token such as USDC, the recipient must have an appropriate Associated Token Account (ATA) under our proposed integration.

Creating one can require additional SOL funding.

Since we create two fresh round wallets, we must account for token account provisioning alongside transaction fees.

Circle Gas Station supports sponsoring eligible ATA rent deposits.

[Circle Gas Station documentation](https://developers.circle.com/wallets/gas-station)

### 5. How would we estimate fees on Aptos?

Aptos uses gas units, making its estimation model conceptually similar to Ethereum.

Aptos provides two relevant REST endpoints.

| Endpoint | Purpose |
|---|---|
| `GET /v1/estimate_gas_price` | Retrieve current gas pricing |
| `POST /v1/transactions/simulate` | Simulate transaction execution |

Aptos also charges for persistent storage creation. These charges are incorporated into the reported gas usage, with applicable storage refunds accounted for separately.

For example, transferring a fungible asset to an account receiving that asset for the first time can require additional storage.

[Aptos transaction simulation](https://aptos.dev/rest-api/operations/simulate_transaction) · [Aptos payment fees](https://aptos.dev/build/guides/payments)

#### Can we use Circle for Solana and Aptos?

Yes. Circle's [fee parameters endpoint](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/get-fee-parameters) explicitly lists both networks.

```http
GET /v1/w3s/developer/transactions/feeParameters?blockchain=SOL
```

```http
GET /v1/w3s/developer/transactions/feeParameters?blockchain=APTOS
```

Circle's transfer estimation API also supports both networks.

We would use their native simulation capabilities to supplement Circle's estimates and verify currency-specific behavior.

### 6. How would we estimate fees on Bitcoin?

Bitcoin has no gas consumption model.

Transaction fees principally depend on transaction virtual size and the prevailing fee rate.

```text
Transaction fee in satoshis =
    Transaction virtual size in vbytes
    × Fee rate in satoshis per vbyte
```

BitGo provides a fee estimation endpoint.

```http
GET /api/v2/btc/tx/fee
```

The response includes fee-rate estimates per kilobyte, which we would normalize into compatible units.

[BitGo fee estimation documentation](https://developers.bitgo.com/cookbooks/estimate-fees)

For Bitcoin, we can calculate transaction size based on the number and type of inputs and outputs, multisignature requirements and transaction structure.

Our current Bitcoin architecture requires two transactions for a successful round.

| Transaction | Purpose |
|---|---|
| 1 | Consolidate the second contribution into the first wallet |
| 2 | Pay the winner, maintenance treasury and judge through three outputs |

Our [Bitcoin miner fee policy](./ARCHITECTURE4.md#bitcoin-miner-fees) already specifies that both miner fees are deducted from our maintenance allocation. We must ensure the remaining maintenance proceeds satisfy our profitability requirements.

### 7. How would I structure this in our Go application?

I would extend our existing network adapter architecture with fee estimation capabilities.

```go
type FeeEstimator interface {
    EstimateTransfer(
        ctx context.Context,
        request TransferRequest,
    ) (FeeEstimate, error)

    EstimateRound(
        ctx context.Context,
        request RoundRequest,
    ) (RoundFeeEstimate, error)
}
```

We could provide four implementations.

```text
FeeEstimator
    │
    ├── EVMFeeEstimator
    │       ├── Anvil
    │       ├── Circle
    │       └── Network-specific fee rules
    │
    ├── SolanaFeeEstimator
    │       ├── Solana RPC
    │       └── Circle
    │
    ├── AptosFeeEstimator
    │       ├── Aptos REST API
    │       └── Circle
    │
    └── BitcoinFeeEstimator
            └── BitGo
```

Each implementation would return standardized cost information expressed in native currency units and USD, including applicable setup costs, provider expenses and uncertainty allowances.

The profitability service could then operate independently of the underlying blockchain.

### 8. My recommendation

I would adopt the following configuration.

| Network family | Networks | Simulation | Current fee pricing |
|---|---:|---|---|
| EVM | 9 | Anvil and chain-specific RPC | Circle and chain-specific RPC |
| Solana | 1 | Solana RPC | Circle / Solana RPC |
| Aptos | 1 | Aptos REST API | Circle / Aptos REST API |
| Bitcoin | 1 | Transaction construction and sizing | BitGo |

This covers all twelve planned networks with four fee-estimation implementations.

**We could potentially eliminate Dune entirely from our infrastructure.** We would still need reliable RPC access, including suitable fork and simulation support, and production validation of our estimates against actual provider charges.

The common denominator across all networks should be the **estimated total cost of completing a round in USD**, regardless of whether the underlying blockchain charges for gas, compute units, storage or transaction size.

## Scheduling Payouts and Refunds to Control Gas Expenses

The proposal combines three mechanisms.

1. **Dynamic settlement scheduling** — Execute transactions when network fees are favorable.
2. **Historical expense tracking** — Use our actual transaction expenses to estimate future costs.
3. **Dynamic denomination eligibility** — Suspend denominations that become unprofitable.

The initial proposal and simulation below used different deadlines for payouts and refunds. The [24-hour simulation](#24-hour-payout-and-refund-simulation) evaluates the revised proposal using the same deadline for both.

### 1. Postponing payouts when gas prices are excessive

Suppose we establish the following configurable parameters. These are illustrative starting values.

| Parameter | Value |
|---|---:|
| Platform maintenance fee | 3% |
| Maximum transaction expense as a percentage of revenue | 50% |
| Retry interval | 5 minutes |
| Maximum payout postponement | 6 hours |
| Maximum refund postponement | 1 hour |

For a round with two $5 contributions, the preferred expense limit would be $0.15.

| Property | Amount |
|---|---:|
| Total contributions | $10.00 |
| Platform revenue | $0.30 |
| Maximum expense budget | $0.15 |

The settlement worker could operate as follows.

```text
Settlement worker retrieves round
              │
              ▼
Estimate remaining transaction costs
              │
              ▼
Within remaining expense budget?
         │           │
        YES          NO
         │           │
         ▼           ▼
      Execute    Deadline reached?
                     │       │
                    YES      NO
                     │       │
                     ▼       ▼
                  Execute   Reschedule
                            +5 minutes
```

The worker would release the round immediately after rescheduling it and continue processing other rounds.

#### Circle payout batching

Our latest [ARCHITECTURE4.md](./ARCHITECTURE4.md#circle-payout-batch) already incorporates Circle's atomic payout batching. Consequently, some rounds will require only two blockchain submissions.

| Operation | Individual transfers | Batched transfers |
|---|---:|---:|
| Consolidation | 1 | 1 |
| Winner, maintenance and judge payouts | 3 | 1 combined batch |
| **Total** | **4** | **2** |

Circle provides estimation endpoints for both circumstances.

- [Estimate transfer fee](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-transfer-estimate-fee)
- [Estimate contract execution fee](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-transaction-estimate-fee)

We should estimate the complete batch when batching is enabled. We must also deduct expenses already incurred, including consolidation, from the remaining budget.

### 2. Would postponement actually save us money?

The first simulation used 714 possible settlement starting times from the hourly Ethereum observations for November 25 through December 24, 2026.

- $0.30 maintenance revenue.
- $0.15 preferred transaction expense limit.
- 200,000 total gas units.
- ETH at $1,531.60.
- Circle's 5% Gas Station processing fee.
- Retry every hour until the expense falls below the threshold or the deadline arrives.

| Maximum waiting period | Average gas expense | Rounds exceeding revenue | Average savings |
|---|---:|---:|---:|
| Immediate execution | $0.2712 | 51 | — |
| 1 hour | $0.2634 | 47 | 2.9% |
| 3 hours | $0.2362 | 33 | 12.9% |
| 6 hours | $0.1898 | 20 | 30.0% |

**A six-hour waiting period reduced average gas expenditure by approximately 30% in this historical simulation.**

However, 13 rounds became more expensive while waiting, and the most expensive simulated settlement still cost $62.08.

This illustrative historical replay uses [GasNow data](https://gasnow.tools/gas-history/ethereum.html). It treats the settlement as one expense at a single hourly price, excludes other operating expenses and cannot establish the savings achievable with five-minute retries.

### 3. What happens when the maximum waiting period expires?

Once the judge has selected a winner, we have a financial obligation to that winner. Refunding the contributors because network fees increased would violate the current agreement.

| Situation | Required action |
|---|---|
| Payout is affordable | Execute immediately |
| Payout is expensive | Postpone within the agreed limit |
| Payout deadline expires | Execute the payout regardless of profitability |
| Refund is affordable | Execute immediately |
| Refund is expensive | Postpone within the agreed limit |
| Refund deadline expires | Execute the refund regardless of profitability |

Execution would remain subject to technical safety and provider availability.

The maximum postponement period should be disclosed in the terms contributors authorize. A fee-based delay would require an update to our existing settlement policy.

### 4. How would we handle refunds?

A refunded round generates no maintenance revenue. Therefore, we need an independent expense budget for refunds.

| Network | Illustrative preferred maximum refund cost |
|---|---:|
| Ethereum | $0.10 |
| Base | $0.01 |
| Arbitrum | $0.01 |
| Solana | $0.01 |
| Aptos | $0.01 |

We could derive these thresholds from historical refund expenses. The original proposal suggested shorter postponement periods for refunds because contributors are waiting for their money to be returned.

We should also incorporate the cost of refunded rounds into our profitability calculations for successful rounds. Bitcoin would retain its separate signed miner-fee deduction policy.

### 5. Would Circle's API rate limits be a problem?

Circle documents 10 requests per second for both transfer and contract execution fee estimation. See [Circle's API rate limits](https://developers.circle.com/api-reference/wallets/rate-limits).

Assuming one estimation request per waiting round, the average requests per second would be as follows.

| Waiting rounds | Every minute | Every 5 minutes | Every 15 minutes |
|---:|---:|---:|---:|
| 100 | 1.67 | 0.33 | 0.11 |
| 500 | 8.33 | 1.67 | 0.56 |
| 1,000 | 16.67 | 3.33 | 1.11 |
| 5,000 | 83.33 | 16.67 | 5.56 |
| 10,000 | 166.67 | 33.33 | 11.11 |

Three individual estimation calls would triple the corresponding demand. We can reduce the number of requests.

1. Estimate the operation's gas requirements.
2. Store the estimate with its timestamp and relevant transaction details.
3. Periodically retrieve current network pricing through `feeParameters`.
4. Recalculate preliminary expenses locally.
5. Request a fresh transaction-specific estimate when execution appears affordable or the deadline approaches.

This allows thousands of pending rounds to share network pricing observations. Distribute requests over time, invalidate stale estimates, prioritize approaching deadlines and reserve API capacity for actual settlement.

### 6. Can we obtain the actual gas used by our transactions?

Circle's [outbound transaction notification](https://developers.circle.com/api-reference/wallets/common/transactions-outbound) provides the following fields.

| Field | Description |
|---|---|
| `networkFee` | Network fee in native currency |
| `networkFeeInUSD` | Network expense in USD |
| `txHash` | Blockchain transaction hash |
| `userOpHash` | Smart account operation hash, when applicable |

For ordinary EVM transactions, retrieve the transaction receipt using `eth_getTransactionReceipt`. For sponsored smart contract accounts, use `eth_getUserOperationReceipt` where supported.

| Field | Description |
|---|---|
| `actualGasUsed` | Gas consumed by the individual operation, including applicable deployment and verification |
| `actualGasCost` | Actual network expense attributed to that operation |

[ERC-7769 documentation](https://eips.ethereum.org/EIPS/eip-7769)

A bundler can combine multiple unrelated user operations into one blockchain transaction. We must avoid attributing the entire bundle's expense to our individual payout. Our existing architecture already anticipates collecting these measurements in `transaction_expenses`.

### 7. Using our own historical transaction data

Our production data would eventually be the best source of information for estimating our operating expenses. It would naturally reflect our smart contract wallet implementation, Circle Gas Station overhead, initial wallet deployment costs, batching, recipient distribution, timing, postponement, failed transactions and retries. Dune's public transaction history would have difficulty representing these characteristics accurately.

Calculate statistics independently for each combination of network, currency, wallet provider, account type, settlement method, denomination and transaction purpose.

The following figures illustrate a possible report using our own data. They are hypothetical.

| Network | Currency | Average round cost | P95 round cost | Sample size |
|---|---|---:|---:|---:|
| Ethereum | USDT | $0.180 | $0.420 | 1,000 |
| Ethereum | USDC | $0.165 | $0.390 | 1,000 |
| Base | USDC | $0.012 | $0.025 | 1,000 |
| Polygon | USDC | $0.018 | $0.035 | 1,000 |

#### How many previous rounds should we use?

| Sample | Purpose |
|---|---|
| Last 10 rounds | Detect sudden changes |
| Last 100 rounds | Estimate recent operating conditions |
| Last 1,000 rounds | Establish longer-term transaction expenses |
| Last 30 days | Measure current monthly economics |
| Last 90 days | Measure longer-term volatility |

Combine time-based and transaction-count-based windows because an infrequently used currency might take months to accumulate 100 transactions.

Deliberately postponing expensive transactions means our completed transaction history will disproportionately contain inexpensive transactions. This is the intended effect of scheduling. Measure the cost of that policy using actual expenses, including expensive deadline executions. Keep estimates that caused postponement and outstanding rounds separately to measure waiting and remaining exposure.

### 8. Dynamically disabling unprofitable denominations

Integrate historical expense measurements directly into denomination eligibility. Suppose we require a minimum 50% margin on maintenance revenue.

```text
Minimum contribution per seat =
    Expected total round expense
    ÷ (0.06 × (1 − Required margin))
```

The expected expense should include the allocated cost of refunds, unsuccessful rounds, wallet charges, sponsorship and conversion.

| Expected round expense | Minimum contribution | Next eligible standard denomination |
|---:|---:|---:|
| $0.01 | $0.34 | $5 |
| $0.05 | $1.67 | $5 |
| $0.10 | $3.34 | $5 |
| $0.20 | $6.67 | $10 |
| $0.30 | $10.00 | $10 |
| $0.50 | $16.67 | $20 |
| $1.00 | $33.34 | $50 |
| $2.00 | $66.67 | $100 |

This example respects our current $5 global minimum and standard denomination sequence. Actual eligibility still requires sufficient liquidity and recoverable maintenance revenue.

Use different thresholds for suspension and reactivation to prevent denominations from repeatedly appearing and disappearing when costs fluctuate near a boundary. For example, suspend when expected margin falls below 40% and reactivate when it recovers above 50% for a sustained period. These percentages would be configurable.

Historical averages cannot guarantee profitability on every individual transaction. We still need operating reserves for exceptional losses.

### 9. How would we implement this in our database?

Our existing `payment_submissions` table already contains a `next_check_at` column, which is useful for this purpose. Consider retaining the following information on settlement records.

| Column | Purpose |
|---|---|
| `estimated_fee_usd` | Most recent estimated expense |
| `fee_budget_usd` | Preferred expense ceiling |
| `fee_estimated_at` | Estimate timestamp |
| `first_deferred_at` | Beginning of postponement |
| `fee_deadline_at` | Maximum permitted postponement |
| `deferral_count` | Number of postponed executions |
| `next_check_at` | Next scheduled worker evaluation |
| `deferral_reason` | Reason for postponement |

Preserve historical estimates in a separate observations table. The worker could use our existing PostgreSQL `FOR UPDATE SKIP LOCKED` approach to claim eligible work across concurrent Go workers.

The postponement deadline would remain fixed across retries and worker restarts. An ambiguous submitted transaction would enter reconciliation before any replacement could be attempted.

### 10. Do we still need Anvil or Dune?

| Component | Recommendation |
|---|---|
| Dune | Defer integration |
| Anvil | Retain for initial currency verification and regression testing |
| Circle `feeParameters` | Use for shared network pricing |
| Circle `estimateFee` | Use for transaction-specific verification |
| Actual transaction receipts | Primary historical gas measurements |
| PostgreSQL | Historical expense analysis and scheduling |
| Go settlement workers | Dynamic execution scheduling |
| Go admission service | Dynamic denomination eligibility |

Anvil remains useful because we initially have no transaction history for a newly discovered currency. It also allows us to verify token behavior and settlement compatibility independently of profitability.

#### Overall recommendation

1. **Use actual historical expenses to determine which denominations we offer.**
2. **Postpone expensive settlements within an explicitly agreed waiting period.**
3. **Always honor the original financial outcome once the deadline is reached, subject to execution safety.**
4. **Maintain sufficient reserves for transactions that remain unprofitable despite postponement.**

The platform can improve its cost estimates as it processes more transactions while actively reducing the expenses it incurs. We could potentially eliminate Dune, substantially reduce Circle API consumption, and support smaller denominations than a policy based exclusively on conservative historical gas prices would permit.

## 24-Hour Payout and Refund Simulation

> The 200,000-gas round and 60,000-gas refund below were illustrative. For Ethereum USDC with two fresh Circle smart accounts, use the [revised estimates based on historical operations](#ethereum-usdc-gas-costs-for-a-three-way-circle-payout) when assessing profitability.

In the historical Ethereum simulation, allowing up to 24 hours of waiting reduced average payout gas expenses by **81.55%** and average refund gas expenses by **75.01%**. Most submissions went through immediately. No baseline payout waited longer than 16 hours and no baseline refund waited longer than 11 hours.

The revised proposal allows up to **24 hours of fee-related waiting for either a payout or a refund**. Start the clock when the outcome is first ready to execute. Use one deadline for the whole outcome, including consolidation. Retries and worker restarts cannot extend it. At the deadline, price alone stops being a reason to wait. Confirmation and recovery after an uncertain send can still take longer.

### Historical sample and assumptions

We used the [archived hourly observations](./work/ethereum-hourly-gas.html) from [GasNow's Ethereum history](https://gasnow.tools/gas-history/ethereum.html) for November 25 through December 24, 2026 UTC. All comparisons below use the same **696 starting hours**. We retained the last 24 of the 720 observations for follow-up. The earlier six-hour test had 714 possible starts, which explains the change in immediate execution cost.

For each possible start, check the price immediately and then hourly. Execute at the first price within budget or at the deadline, whichever comes first. Each start represents a separate hypothetical payout or refund. The replay never selects the cheapest future hour.

| Input | Successful round | Single refund |
|---|---:|---:|
| Maximum postponement | 24 hours | 24 hours |
| Simulation retry interval | 1 hour | 1 hour |
| Simulated starting times | 696 | 696 |
| Maintenance revenue | $0.30 | $0 |
| Preferred gas expense including processing | $0.15 | $0.10 |
| Assumed gas units | 200,000 | 60,000 |
| ETH price | $1,531.60 | $1,531.60 |
| Circle processing fee | 5% | 5% |
| Highest affordable gas price | 0.4664 Gwei | 1.0364 Gwei |

We kept the previous ETH valuation of $1,531.60 and included 5% for [Circle Gas Station processing](https://developers.circle.com/wallets/gas-station/billing). The 200,000 units represent consolidation and all payouts priced together. The new 60,000-unit refund assumption represents a simple transfer. Neither quantity has been measured on the production route. A first transfer from a fresh sponsored wallet can also require deployment.

### Payout simulation results

| Maximum wait | Mean payout cost | Payouts above $0.15 | Payouts above $0.30 | Savings |
|---|---:|---:|---:|---:|
| Immediate | $0.27684 | 95 | 51 | — |
| 1 hour | $0.26910 | 69 | 47 | 2.80% |
| 3 hours | $0.24131 | 42 | 33 | 12.83% |
| 6 hours | $0.19367 | 25 | 20 | 30.04% |
| 12 hours | $0.05872 | 6 | 4 | 78.79% |
| 16 hours | $0.05107 | 0 | 0 | 81.55% |
| **24 hours** | **$0.05107** | **0** | **0** | **81.55%** |

### Refund simulation results

| Maximum wait | Mean refund cost | Refunds above $0.10 | Savings |
|---|---:|---:|---:|
| Immediate | $0.08305 | 44 | — |
| 1 hour | $0.08080 | 30 | 2.71% |
| 3 hours | $0.07233 | 21 | 12.91% |
| 6 hours | $0.03130 | 11 | 62.31% |
| 12 hours | $0.02075 | 0 | 75.01% |
| 16 hours | $0.02075 | 0 | 75.01% |
| **24 hours** | **$0.02075** | **0** | **75.01%** |

### Waiting times

| With a 24-hour limit | Successful round | Single refund |
|---|---:|---:|
| Mean savings versus immediate execution | 81.55% | 75.01% |
| Immediate submissions | 601 of 696 (86.35%) | 652 of 696 (93.68%) |
| Delayed submissions | 95 | 44 |
| Mean wait across all starts | 37.6 min | 15.4 min |
| Mean wait among delayed starts | 4.59 h | 4.07 h |
| Longest wait | 16 h | 11 h |
| Submissions at the deadline | 0 | 0 |
| Highest expense | $0.14956 | $0.09939 |

In this sample, 16 hours achieved the same savings as 24 hours for both baseline cases. The mean payout gas expense left about $0.249 of the $0.30 maintenance fee for other expenses and profit. Refunds earn no maintenance fee and must be funded separately.

### Profitability and projected savings

With two $5 contributions, the platform earns a 3% maintenance fee on the $10 pool.

| Financial metric | Immediate execution | Up to 24 hours of waiting |
|---|---:|---:|
| Platform revenue | $0.3000 | $0.3000 |
| Average gas expense | $0.2768 | $0.0511 |
| Remaining revenue | $0.0232 | $0.2489 |
| Margin after gas | 7.72% | **82.98%** |

The following projections multiply the simulated average payout expenses, rounded to five decimal places, by the number of successful rounds.

| Successful rounds | Immediate gas expenses | Postponed gas expenses | Savings |
|---:|---:|---:|---:|
| 1,000 | $276.84 | $51.07 | $225.77 |
| 10,000 | $2,768.40 | $510.70 | $2,257.70 |
| 100,000 | $27,684 | $5,107 | $22,577 |
| 1,000,000 | $276,840 | $51,070 | $225,770 |

These projections exclude refunds, wallet charges, conversion expenses, taxes and other operating costs.

### Sensitivity to gas consumption

Keeping the same budgets and 24-hour limit, higher gas requirements produced some expensive deadline submissions.

| Scenario | Gas units | Mean immediate | Mean with waiting | Reached deadline | Still over budget | Highest cost after waiting |
|---|---:|---:|---:|---:|---:|---:|
| Successful round | 400,000 | $0.55368 | $0.14599 | 12 | 11 | $33.06 |
| Single refund | 200,000 | $0.27684 | $0.07857 | 10 | 9 | $16.53 |

One refund in the higher-gas case first met the budget exactly at hour 24. Nine of the higher-gas payouts cost more than the entire maintenance fee. Measure execution on both fresh wallets, including the actual payout batch and each possible single-seat refund, before relying on the thresholds.

### Transaction history and expense forecasting

The scheduling policy deliberately favors inexpensive transactions. Their frequency in our completed transaction history helps us estimate what we actually spend under that policy.

| Information | Purpose |
|---|---|
| Actual transaction expenses, including forced executions and charged failures | Calculate realized costs and profitability |
| Deferred transaction estimates and pending outcomes | Measure congestion, waiting times and outstanding financial exposure |

Only actual expenses contribute to realized expense averages. Keep these measurements separate by route, operation and policy version.

### Recommended initial scheduling policy

| Configuration | Proposed value |
|---|---:|
| Maximum payout postponement | 24 hours |
| Maximum refund postponement | 24 hours |
| Preferred payout expense limit | 50% of maintenance revenue |
| Preferred refund expense limit | Network-specific |
| Network fee refresh interval | 1 minute |
| Deferred transaction review interval | 5 minutes |
| Forced execution at the deadline | Yes, subject to execution safety |

Use the original payout or refund readiness time to set the deadline. Validate the proposed policy against production measurements before relying on projected savings. The deadline limits how long the platform can delay submission for price reasons.

The simulation uses hourly averages as price observations. It cannot reproduce five-minute retries, quote changes between consolidation and payout, transaction inclusion delays or a queue of workers competing for the same cheap hour. The starting windows overlap. The results describe one historical month and do not guarantee future coverage. Wallet charges, taxes, exchange costs and other overhead are excluded.

### Reproduce the comparison

Run this Python 3 example from the project root. It reads the saved hourly prices locally. Each output row gives the outcome, gas units, allowed wait in hours, average USD expense, percentage saved, counts over the target and at the deadline, and maximum wait in hours.

```python
from decimal import Decimal as D
from pathlib import Path
import json

source = Path("work/ethereum-hourly-gas.html").read_text(encoding="utf-8")
raw = source.split("const days = ", 1)[1].split("const hours =", 1)[0]
days = json.loads(raw, parse_float=D, parse_int=D)
assert len(days) == 30 and all(len(day) == 24 for day in days)
prices = [price for day in days for price in day]
starts = len(prices) - 24
for outcome, gas, budget in [
    ("payout", 200_000, D("0.15")), ("refund", 60_000, D("0.10")),
    ("payout", 400_000, D("0.15")), ("refund", 200_000, D("0.10")),
    ("payout", 750_000, D("0.15")), ("payout", 800_000, D("0.15")),
    ("refund", 360_000, D("0.10")),
]:
    fees = [p * gas * D("1e-9") * D("1531.60") * D("1.05") for p in prices]
    baseline = sum(fees[:starts])
    for limit in (0, 1, 3, 6, 12, 16, 24):
        waits = []
        paid = []
        for start in range(starts):
            delay = 0
            while delay < limit and fees[start + delay] > budget:
                delay += 1
            waits.append(delay)
            paid.append(fees[start + delay])
        savings = 100 * (1 - sum(paid) / baseline)
        print(outcome, gas, limit, round(sum(paid) / starts, 5),
              round(savings, 2), sum(x > budget for x in paid),
              waits.count(limit) if limit else 0, max(waits))
```

## Ethereum USDC Gas Costs for a Three-Way Circle Payout

**About 400,000 gas is plausible for the three-way payout alone.** The earlier simulation underestimated the cost of a successful round. With two fresh Circle smart contract accounts, consolidation and payout together could use **745,000 to 797,000 gas**. The estimate depends on which recipients already hold USDC.

### Historical Circle Gas Station operations

We screened 7,028 Ethereum mainnet operations sponsored by [Circle's Gas Station paymaster](https://developers.circle.com/wallets/gas-station/contract-addresses) between December 2 and December 30, 2026 UTC. The screen covered blocks 26,540,192 through 26,740,191. Only a subset matched the transfers we needed to price.

We used the [ERC-4337 EntryPoint events](https://github.com/eth-infinitism/account-abstraction/blob/v0.6.0/contracts/interfaces/IEntryPoint.sol) to read each operation's `actualGasUsed`, including verification and any account deployment. We matched the deployment event by user operation hash and checked the USDC calls against the transfer logs. An outer transaction can include multiple operations, so assigning its entire gas usage to one payout can distort the result.

| Observed operation | Gas used | Ethereum transaction |
|---|---:|---|
| Existing wallet, one USDC transfer | 183,055 | [Receipt](https://etherscan.io/tx/0x8b66bb67cb79615722aa0ea5420ddc970136f2fe90a0272d124ccef7da6a8c13) |
| Existing wallet, two USDC transfers | 226,887 | [Receipt](https://etherscan.io/tx/0xb3f9307c9ffce3b5d9e17868285e0170ee413c7e3da78c305b1876944791ea8d) |
| Existing wallet, three USDC transfers to two distinct recipients | 239,229 | [Receipt](https://etherscan.io/tx/0x7216f7093de9c6e8e78bebc4c07e1279785db28ebf7b665e7b60b2daad447ae9) |
| Fresh wallet, one transfer to a recipient holding USDC | 342,843 | [Receipt](https://etherscan.io/tx/0xe282656e5a86a1cc52c1965369b2305b56a43a2ea97d2b4b2f7b03d2aef065db) |
| Fresh wallet, one transfer to a recipient with zero USDC | 359,924 | [Receipt](https://etherscan.io/tx/0x9ffd84e99232a278e704b2960b04d01095c7ad9ab013bfc24bf40051566624c3) |
| **Fresh wallet, two USDC transfers to distinct recipients** | **386,637** | [Receipt](https://etherscan.io/tx/0x226d01c4494b1ffbb57d2bc449e476e2682ef10a5019671533628ff1059cd1f7) |

The closest match deployed a wallet and used [Circle's `executeBatch`](https://developers.circle.com/wallets/batch-operations) to pay two recipients who already held USDC. We found one such example and no exact match for a fresh wallet paying three distinct USDC recipients. The [measurement file](./work/ethereum-circle-usdc-gas.csv) contains the 16 single transfers and one batch used for the estimates, plus eight simulated calls.

### Estimating the third payment

We used [`eth_simulateV1`](https://geth.ethereum.org/docs/interacting-with-geth/rpc/ns-eth#eth-simulatev1) at Ethereum block 26,735,888 to compare calls from the same deployed smart wallet against the same starting state. The [proposed payout](./ARCHITECTURE4.md#circle-payout-batch) pays the winner $9.50, maintenance $0.30 and the judge $0.20.

| Simulated wallet call with funded recipients | Gas used |
|---|---:|
| One USDC transfer | 71,906 |
| Two transfers in a batch | 115,131 |
| Three transfers in a batch | 130,942 |

The third transfer added **15,811 gas**. Adding that difference to the 386,637-gas historical operation gives **402,448 gas**. Using only the difference counts deployment and sponsorship overhead once. The simulation did not measure how a larger call changes the bundler's verification and data charges.

### Effect of recipient USDC balances

Each recipient starting with zero USDC added about 17,100 gas in the simulation. The relevant balance is the recipient's balance of this token, even if the address already holds ETH.

| Recipients starting with zero USDC | Estimated gas for the three-way payout |
|---:|---:|
| 0 | 402,448 |
| 1 | 419,548 |
| 2 | 436,648 |
| 3 | 453,736 |

If the maintenance treasury holds USDC and one or both other recipients start with zero, an initial payout estimate of **420,000 to 440,000 gas** is reasonable.

### Gas for a complete round

The [round architecture](./ARCHITECTURE4.md#circle-payout-batch) uses two fresh wallets. With [Circle's lazy deployment](https://developers.circle.com/wallets/signing-apis), wallet B can deploy when it consolidates its $5 into wallet A. Wallet A can deploy when it distributes the $10 pool. The contributors pay for the deposits.

Wallet A already holds USDC from its contributor. The 16 historical first transfers to recipients with positive USDC balances had a median of **342,834 gas**, rounded to the nearest unit.

| Platform operation | Estimated gas |
|---|---:|
| Consolidation from B to A, including B's deployment | 342,834 |
| Three-way batch from A, including A's deployment | 402,448–453,736 |
| **Successful round** | **745,282–796,570** |

For planning, use **800,000 gas per successful round** and **360,000 gas per single-seat refund** on this Ethereum USDC route. These assumptions replace the earlier 200,000 and 60,000 figures. Neither is a guaranteed ceiling.

### Revised 24-hour simulation

We repeated the [historical comparison](#24-hour-payout-and-refund-simulation) using the same 696 starting hours, hourly retries, $1,531.60 per ETH and [Circle's 5% processing fee](https://developers.circle.com/wallets/gas-station/billing). The preferred spending limits remained $0.15 for a successful round and $0.10 for a refund. Both had a 24-hour deadline.

| Successful round | 200,000 gas | 750,000 gas | 800,000 gas |
|---|---:|---:|---:|
| Maintenance revenue | $0.3000 | $0.3000 | $0.3000 |
| Mean gas expense with processing | $0.0511 | $0.2467 | $0.2669 |
| Revenue left after gas | $0.2489 | $0.0533 | $0.0331 |
| Margin after gas | 82.98% | 17.76% | 11.04% |
| Immediate submissions | 601 | 373 | 353 |
| Reached the 24-hour deadline | 0 | 40 | 45 |
| Gas expense exceeded $0.30 | 0 | 25 | 29 |
| Starts tested | 696 | 696 | 696 |

| Single-seat refund | 60,000 gas | 360,000 gas |
|---|---:|---:|
| Mean expense with processing | $0.02075 | $0.12479 |
| Immediate submissions | 652 | 436 |
| Reached the 24-hour deadline | 0 | 19 |
| Gas expense exceeded $0.10 | 0 | 18 |

The [Python example](#reproduce-the-comparison) includes the revised scenarios. The test applies one hourly price to all operations in a round. Actual sequential execution and five-minute retries can change the result.

### Implications for $5 contributions

Batching keeps the incremental cost of additional recipients relatively small. Deploying both wallets appears to be the largest avoidable cost. Investigate whether one deployment can be eliminated while preserving contribution attribution, security and refund guarantees.

At 800,000 gas, only about $0.033 of the $0.30 fee remains on average before refunds, wallet charges, taxes and other operating expenses. Reassess the $5 Ethereum USDC denomination with measured production costs. Evaluate Base, Arbitrum, Polygon and other networks independently.
