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
