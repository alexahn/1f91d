# Paying Gas for Round Payouts with Operating Wallets and Circle Gas Station

Yes. This is precisely the problem that **Circle Gas Station** solves, and I think it could simplify our funding architecture considerably.

Let's first understand how gas works without Circle.

## 1. How gas is normally paid

Suppose we have a wallet on Ethereum containing:

| Currency | Balance |
|---|---:|
| XYZ | 100 |
| ETH | 0 |

We want to transfer 100 XYZ to the winner.

Ethereum requires ETH to compensate the network for executing the ERC-20 transfer.

For a conventional wallet, the sending wallet must possess sufficient ETH to pay the transaction fee.

**Our transaction would fail because we have no ETH**, even though we have sufficient XYZ.

Ethereum calculates the transaction fee using the following formula.

```text
Transaction fee = Gas used × Effective gas price
```

For example, assuming hypothetical gas consumption and pricing:

```text
Gas used             60,000 units
Gas price             5 Gwei
Transaction fee       0.0003 ETH
ETH market price      $3,000

Transaction cost      $0.90
```

[Ethereum gas documentation](https://ethereum.org/en/developers/docs/gas/)

## 2. Solution A — Operating wallets

This is the approach we previously discussed.

We maintain a separate operating wallet containing ETH.

```text
Operating wallet
    10 ETH
       │
       │ Transfer 0.0005 ETH
       ▼
Round wallet
    100 XYZ
    0.0005 ETH
       │
       │ Transfer 100 XYZ
       │ Consume 0.0003 ETH
       ▼
Winner
    100 XYZ
```

The resulting round wallet balance would be:

| Currency | Balance |
|---|---:|
| XYZ | 0 |
| ETH | 0.0002 |

There are several disadvantages.

- Funding the round wallet with ETH incurs another transaction fee.
- We need to estimate gas requirements beforehand.
- Gas prices can change.
- Unused ETH remains in temporary round wallets.
- Recovering residual ETH incurs additional transaction costs.
- We need to maintain sufficient operating balances across multiple networks.

## 3. Solution B — Circle Gas Station

Circle provides a product specifically designed to eliminate this problem.

[Circle Gas Station documentation](https://developers.circle.com/wallets/gas-station)

With Gas Station, Circle sponsors the network transaction fee and subsequently charges our platform's credit card.

```text
Round wallet
    100 XYZ
    0 ETH
       │
       │ Transfer 100 XYZ
       │
       ├──────────── Circle Gas Station
       │                    │
       │                    │ Sponsors ETH gas
       │                    ▼
       │              Ethereum network
       ▼
Winner
    100 XYZ


Circle
    │
    │ Charges network fee + service fee
    ▼
Platform credit card
```

The resulting round wallet balance would be:

| Currency | Balance |
|---|---:|
| XYZ | 0 |
| ETH | 0 |

The winner receives the entire 100 XYZ, and we never need to deposit ETH into the round wallet.

## 4. How does Circle accomplish this?

On EVM-compatible networks, Circle uses a mechanism called **account abstraction (ERC-4337)** and a smart contract called a **Paymaster**.

Circle provides two relevant types of wallets.

| Feature | EOA | SCA |
|---|---|---|
| Full name | Externally Owned Account | Smart Contract Account |
| Receive ERC-20 tokens | Yes | Yes |
| Send ERC-20 tokens | Yes | Yes |
| Circle Gas Station sponsorship on EVM | No | Yes |
| Requires native gas balance when sponsored | N/A | No |

With an SCA, a transaction submitter called a bundler submits the operation to Ethereum, and Circle's Paymaster covers the associated gas costs through the ERC-4337 infrastructure.

We would therefore need to create our EVM round wallets as developer-controlled SCAs.

[Circle wallet account types and supported networks](https://developers.circle.com/wallets/supported-blockchains)

## 5. Does Circle have an API for this?

Yes. Interestingly, we don't even need a separate sponsorship API call for each transaction.

We configure a Gas Station sponsorship policy through the Circle Developer Console for each supported network.

Circle automatically sponsors qualifying transactions.

We continue using the standard developer-controlled wallet APIs.

| Operation | API endpoint |
|---|---|
| Create wallet | `POST /v1/w3s/developer/wallets` |
| Estimate transaction fee | `POST /v1/w3s/transactions/transfer/estimateFee` |
| Transfer tokens | `POST /v1/w3s/developer/transactions/transfer` |

We can configure sponsorship policies with limits including:

- Maximum expenditure per day.
- Maximum expenditure per transaction.
- Maximum daily operations.
- Blocked addresses.

One important caveat for our temporary round wallets is that Circle's per-transaction spending limit does not apply to the first transaction from an SCA. We should enforce our own expenditure limits as well.

[Circle sponsorship policy management](https://developers.circle.com/wallets/gas-station/policy-management) · [Gasless transaction guide](https://developers.circle.com/wallets/gas-station/send-a-gasless-transaction)

## 6. How much does Circle Gas Station cost?

Circle charges the actual network transaction cost plus a **5% processing fee**, and applicable taxes.

| Network transaction cost | Circle fee | Total before taxes |
|---:|---:|---:|
| $0.001 | $0.00005 | $0.00105 |
| $0.01 | $0.0005 | $0.0105 |
| $0.10 | $0.005 | $0.105 |
| $0.50 | $0.025 | $0.525 |
| $1.00 | $0.05 | $1.05 |
| $5.00 | $0.25 | $5.25 |

The 5% applies to the gas expense itself. SCA operations can also consume more gas than ordinary transfers, so we should compare actual total costs during testing.

[Circle Gas Station billing](https://developers.circle.com/wallets/gas-station/billing)

## 7. Which of our networks support Gas Station?

According to [Circle's current support matrix](https://developers.circle.com/wallets/gas-station), all eleven of our proposed Circle networks support Gas Station.

| Network | Gas currency | Gas Station | Required wallet type |
|---|---|:---:|---|
| Ethereum | ETH | ✅ | SCA |
| Base | ETH | ✅ | SCA |
| Arbitrum | ETH | ✅ | SCA |
| Optimism | ETH | ✅ | SCA |
| Unichain | ETH | ✅ | SCA |
| Polygon | POL | ✅ | SCA |
| Avalanche | AVAX | ✅ | SCA |
| Monad | MON | ✅ | SCA |
| Arc | USDC | ✅ | SCA |
| Solana | SOL | ✅ | EOA |
| Aptos | APT | ✅ | EOA |
| Bitcoin | BTC | ❌ | Separate provider |

## 8. What does this mean for 1F91D?

This could significantly simplify our architecture.

| Responsibility | Operating wallets | Circle Gas Station |
|---|---|---|
| Maintain native gas balances | Required | Unnecessary for sponsored transactions |
| Fund temporary round wallets | Required | Unnecessary |
| Recover residual gas balances | Required | Unnecessary |
| Manage gas currency inventory | Required | Unnecessary |
| Convert platform fees into native gas currencies | Required for replenishment | Unnecessary |
| Estimate transaction expenses | Required | Required |
| Maintain operating capital | Required | Required |

We would still need to budget for sponsorship failures, spending limits and billing interruptions.

## 9. We could also simplify our exchange requirements

This is perhaps the most interesting consequence.

Previously, we proposed verifying two exchange routes for each denomination.

| Verification | Example |
|---|---|
| Contribution liquidity | 100 XYZ → USDC |
| Platform fee conversion | 6 XYZ → ETH |

If Circle sponsors our gas expenses, we could instead evaluate:

| Verification | Example |
|---|---|
| Contribution liquidity | 100 XYZ → USDC |
| Platform fee conversion | 6 XYZ → USDC |

We would no longer need to obtain ETH specifically to fund sponsored transactions.

We could accumulate platform fees in our treasury, periodically convert them into USDC, and subsequently convert USDC into fiat to reimburse our operating expenses.

## 10. My recommendation

I would strongly consider making **Circle Gas Station our primary gas payment mechanism** wherever supported.

Our architecture could then consist of:

- Two developer-controlled wallets per round.
- Circle Gas Station for transaction fee sponsorship.
- A treasury for collecting platform fees.
- A pricing service for denomination eligibility.
- An exchange service for converting accumulated revenue into USDC.
- A centralized operating account for paying Circle invoices.

I would retain operating wallet support as a fallback for unsupported providers and sponsorship failures.

This preserves our self-sustaining transaction principle while substantially reducing the complexity of managing multiple gas currencies across multiple networks.

---

# Circle Gas Station on Base and Estimated Gas Costs per Round

## 1. Is Circle Gas Station free on testnet?

**Yes.** Circle automatically configures a default gas sponsorship policy on Base Sepolia, subject to daily limits. We can test the complete settlement workflow without spending real money.

See [Circle Wallets FAQ](https://help.circle.com/support/en/circle-wallets-faqs?id=kb_article_view&sysparm_article=KB0010611) and [Gas Station policy management](https://developers.circle.com/wallets/gas-station/policy-management).

## 2. Does Gas Station increase gas costs?

Yes. Your assumption is correct.

Circle Gas Station uses [ERC-4337 smart contracts](https://developers.circle.com/wallets/gas-station/contract-addresses) to sponsor transactions. This introduces additional computational overhead through account validation, transaction execution and sponsorship verification.

There are three additional costs to consider.

- **Smart account execution** consumes additional gas.
- **Smart account deployment** occurs on the wallet's first transaction through [lazy deployment](https://developers.circle.com/wallets/signing-apis).
- **Circle's processing fee** adds 5% to sponsored gas expenses on mainnet, plus applicable taxes, according to its [billing policy](https://developers.circle.com/wallets/gas-station/billing).

## 3. Actual Gas Station transaction costs on Base

I found three successful USDC transfers on Base mainnet using Circle's published Gas Station paymaster contract, all from May 22, 2026.

| Transaction | Gas used | Estimated cost including Circle's 5% |
|---|---:|---:|
| [Transaction 1](https://basescan.org/tx/0xe5dcf0224ee2ea529b2de7bd8c1b76559f2115655970c1dbbe5bc76c8ed17b87) | 202,641 | $0.00305 |
| [Transaction 2](https://basescan.org/tx/0x3a197378d65a3061a5aa0326b56688cfb07ca0b928175df1dbb496481cb455fb) | 204,255 | $0.00339 |
| [Transaction 3](https://basescan.org/tx/0x9b384f77f23c312aa2c6d15af7437b3f5b2d83dba0d3fd7177281879a1d667ce) | 204,459 | $0.00414 |

These estimates use the recorded `actualGasCost` from each ERC-4337 operation and the historical ETH price of $2,063.78. All three used existing smart accounts.

For comparison, [Pimlico's independent benchmarks](https://docs.pimlico.io/guides/conceptual/erc-4337-gas-overhead) measured a median of 45,059 gas for ordinary USDC transfers on Base.

Circle Gas Station therefore consumed approximately **4.5 times as much gas** in these examples.

## 4. What does this mean for 1F91D?

Our architecture introduces an important additional expense because **every round provisions two fresh smart contract accounts**.

| Operation | Account deployment required |
|---|---|
| Contributor A deposits | No |
| Contributor B deposits | No |
| Wallet B consolidates into Wallet A | Yes |
| Wallet A pays winner | Yes |
| Wallet A pays platform | No |
| Wallet A pays judge | No |

We would incur two account deployments per successfully settled round.

Using the observed transfer costs and allowing for deployment overhead, I would initially model the following illustrative scenarios.

| Total gas expense per round | Maintenance revenue on $10 pool | Remaining revenue |
|---:|---:|---:|
| $0.02 | $0.30 | $0.28 |
| $0.03 | $0.30 | $0.27 |
| $0.05 | $0.30 | $0.25 |
| $0.10 | $0.30 | $0.20 |

These are planning scenarios. The actual first-transaction deployment cost still needs to be measured, and wallet service fees are separate.

## 5. My recommendation

I would continue with Circle Gas Station for development and provisionally budget **$0.05 per successfully settled round** for production gas expenses.

During development, we should measure the gas consumption of three distinct operations.

- First outgoing USDC transfer from a fresh wallet.
- Subsequent outgoing USDC transfer.
- Refund from a fresh wallet.

Circle also provides a [transaction fee estimation API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-transfer-estimate-fee) that we can incorporate into our pricing logic.

The most important question for our architecture is ultimately whether the convenience of Gas Station justifies deploying two new smart contracts for every round. At a $5 minimum contribution on Base, the preliminary economics look promising.
