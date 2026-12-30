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

---

# Implementation Plan for Circle Gas Station and Treasury Conversion

**Settle each round in its original asset. Use Circle Gas Station for eligible transfers. Convert earned maintenance fees in a separate treasury worker only after settlement.** Start with Circle-issued USDC on Base. This first release needs neither a standing ETH operating wallet nor a swap service.

This is a proposed change to [Architecture 3](ARCHITECTURE3.md#network-fees-and-minimum-contributions). Its current schema still requires native gas quotes for automatic ERC-20 admission. The rollout below includes that migration.

## 1. Choose when to convert

| Approach | Benefit | Cost or failure mode |
|---|---|---|
| Swap during payout | Locks in proceeds sooner if the swap succeeds | Each payout needs its own quote and potentially an approval. An unavailable exchange can leave the round partially settled. |
| Swap each fee immediately after settlement | Reduces exposure to price changes while keeping payout independent | Small trades can cost too much or fall below the provider minimum. |
| Periodically swap collected fees | Shares fixed costs across rounds and lets the platform wait out an exchange outage | The treasury holds the asset between receipt and sale. A larger order can have worse price impact. |

Use the third approach by default. A volatile asset can trigger an earlier run of the same worker. There is no reason to swap USDC into itself. If a route requires immediate conversion for economic safety, keep that route closed until the treasury can handle it.

## 2. Set up sponsored settlement on Base

1. Start in [development on Base Sepolia](ENVIRONMENTS.md#1-application-environments). Pin the [Circle-issued USDC contract](https://developers.circle.com/stablecoins/usdc-contract-addresses) separately for testnet and mainnet. Use two fresh [developer-controlled smart contract accounts](https://developers.circle.com/wallets/gas-station/send-a-gasless-transaction) per round. Keep the maintenance destination under separate treasury authority.
2. Verify testnet sponsorship. For mainnet, configure billing and activate the network's default [Gas Station policy](https://developers.circle.com/wallets/gas-station/policy-management). Eligible [transfer requests](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-developer-transaction-transfer) are sponsored automatically. Contributors cover their own deposits.
3. Set daily spend and operation limits. Apply an application limit to every [estimated transfer fee](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-transfer-estimate-fee), including the first transfer from each wallet. Circle's per-transaction policy limit exempts that first operation, which may also pay for [account deployment](https://developers.circle.com/wallets/signing-apis).
4. Reserve spending capacity locally for all open obligations before admitting another round. Budget the more expensive of full settlement and a full single-seat refund, including deployment, retries and a safety margin. Prioritize these obligations over treasury trades. Local reservations cannot guarantee future sponsorship.

Circle [bills sponsored network costs in USD plus 5% and applicable taxes](https://help.circle.com/support/en/developer-services-product-fee-schedule?id=kb_article_view&sysparm_article=KB0010546). Keep a funded payment method and a fiat reserve through the billing cycle. Selling fees to USDC does not pay the invoice automatically. Arrange any USDC-to-fiat conversion separately.

## 3. Keep exchange out of the payout path

For two contributions of 100 XYZ on a future sponsored route, use the existing [award settlement](ARCHITECTURE3.md#award-settlement) flow.

```text
Wallet B ─── 100 XYZ ───► Wallet A (now 200 XYZ)
                              ├── 190 XYZ ──► Winner
                              ├──   6 XYZ ──► Maintenance treasury
                              └──   4 XYZ ──► Judge
```

Confirm consolidation before paying out. Verify the four movements independently and mark the round `COMPLETED` once every required transfer is final. A hosted judge's 2% remains a separate payment even if the destination matches the treasury. A lone qualifying deposit gets a full refund from its own wallet. The platform pays for the refund and earns no maintenance fee.

After collection opens, never make an award or refund depend on a market price, exchange quote or treasury sale. Continue verifying authorization, destinations, balances and safe execution. If a swap provider is offline, settlement proceeds as usual.

## 4. Change admission and route selection

- **Sponsorship.** Record the selected funding mode on the pinned route. Require a verified account type, network, billing status, working policy and coverage for every required operation. Make the operating wallet optional only for verified sponsored routes. Keep separate funding rules for Bitcoin and other unsupported routes.
- **Economics.** Keep the [final admission check before collection](PRICING.md#3-when-should-the-entry-gate-occur). For XYZ on a sponsored route, check the contribution's realizable USDC value and obtain a fresh quote for selling exactly the 3% fee into approved USDC on the same chain. Two 100 XYZ shares require a 6 XYZ fee quote. A future batch cannot justify an unviable individual fee. Admission never executes a trade.
- **USDC exception.** When the input is the exact approved settlement USDC, use the fee amount directly. Skip both same-asset swap requests. Retain contract, transfer, valuation, peg and cost checks. For two 5 USDC shares the fee budget is 0.30 USDC. Compare that amount with sponsorship, wallet, conversion and other expected costs plus the safety margin in consistent units. Use a current USDC/USD rate when translating dollar costs.
- **Migration.** Update [ERC-20 admission](ERC-20.md#required-exchange-quote-for-automatic-admission) and the [`finish_verification()` trigger](ARCHITECTURE3.md#verification-evidence-and-eligible-routes) together. Replace the unconditional `buy_asset = 'native'` check with evidence tied to the route, policy version and exact target asset ID. Require either a valid USDC quote, verified same-asset evidence or the existing native quote for a self-funded route. Validate units, costs and expiry in each branch. Advance the policy version and reverify new admissions without changing signed obligations.

## 5. Add a treasury worker before enabling non-USDC assets

For the USDC pilot, report confirmed maintenance payouts directly from `payouts`. Before accepting other assets, implement `internal/treasury` in the Go monolith as a scheduled worker with its own spending permissions. The round signer can only fulfill signed round payments. The treasury signer can only spend earned inventory from approved treasury wallets. Keep USDC balances separate by network and environment. Bridging and bank withdrawals are separate operations.

| Proposed record | Invariant |
|---|---|
| `treasury_receipts` | One row per confirmed `maintenance_fee` payout from a completed round, unique on `payout_id`. Record the original asset, exact units, treasury wallet, network and finalized transfer. USDC is already in the target asset. |
| `treasury_conversions` | One order per reserved batch with input and output asset IDs, exact input, minimum output, deadline, operation references, state and actual proceeds. |
| `treasury_allocations` | Link each order to the receipt units it reserves or consumes. Concurrent jobs cannot reserve or sell the same units twice. |

A reconciliation scan can discover confirmed receipts after a crash. Never infer saleable inventory from the wallet balance alone. Exclude participant funds, unexpected deposits, judge fees and subscriptions.

1. **Select.** Start with an hourly scan. Group available receipts by environment, network, treasury wallet and exact token contract. Skip USDC and empty groups. Trigger a quote at a configurable minimum batch value, maximum holding time or exposure limit. Select only the oldest eligible units up to the order cap. A time limit triggers review if a safe sale is unavailable.
2. **Reserve.** In a short database transaction, lock the selected receipts and commit an order with its allocations. Release locks before external calls. Reconcile actual wallet balances against the reserved inventory.
3. **Quote and execute.** For EVM routes, test [0x AllowanceHolder](https://docs.0x.org/evm/0x-swap-api/guides/swap-tokens-with-0x-swap-api) with the treasury account as taker. Verify chain, contracts, spender, recipient, amounts and transaction data. Limit approvals to the required amount and approved spender. Obtain a fresh executable quote after any required approval. Require acceptable net USDC proceeds after slippage and costs. Split or defer an expensive batch. Test sponsorship for both approvals and [contract execution](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-developer-transaction-contract-execution) separately before enabling this route. Transfer sponsorship alone proves neither.
4. **Reconcile.** Persist a distinct durable ID for each approval and swap before dispatch. Verify finalized token debits and USDC credits before consuming the allocations. If submission times out, keep the reservation and reconcile that operation before retrying. Release inventory only after proving it was never spent. A failed trade leaves completed rounds untouched.

For example, ten settled rounds earning 6 XYZ each produce up to 60 XYZ for one swap. Set the minimum batch size from observed fixed costs. If approval and execution cost $0.05 in total and the proposed fixed-cost ceiling is 1% of proceeds, wait for at least $5 of quoted output. These are illustrative values. Check the 60 XYZ quote for price impact independently and use smaller orders if needed. Exposure limits can pause new XYZ admissions while existing payouts continue.

## 6. Handle outages and measure margin

| Event | Required action |
|---|---|
| Sponsorship becomes unavailable | Pause new collection on the affected route and stop discretionary trades. Keep scanning and reconciling funds. Alert operators, restore billing or policy capacity, then resume unresolved payments using their original IDs. |
| A funded payment cannot wait for restoration | Use a separately authorized, tested emergency funding procedure for the pinned wallet, if available. It may require sourcing native gas. Otherwise keep the payment on hold and escalate. Never reduce the signed amount or switch wallets silently. |
| Swap unavailable or quote expired | Leave the fee in the treasury. Requote when eligible and alert on age or exposure limits. Never reopen the round. |
| Gas data incomplete | Keep the cost unknown and reconcile it. Missing data cannot establish zero cost. |

The trade-off in removing a standing operating wallet is that a sponsorship outage can delay payouts. Decide and test the recovery path before accepting live deposits. Do not assume a provider capability flag guarantees funds.

Use [Circle's outbound notifications](https://developers.circle.com/api-reference/wallets/common/transactions-outbound) and [transaction expenses](MARGIN.md#tracking-transaction-expenses-and-reconciling-circle-gas-station-invoices) to compare estimated and observed costs. Deduplicate each charged operation, including failed operations. Reconcile against invoices without adding the invoice twice. Report unsold fees at a timestamped reference value and realized proceeds separately. Use allocations to distribute conversion expenses and proceeds across receipts. Do not record the sale of previously recognized fees as a second fee.

## 7. Rollout and acceptance tests

| Stage | Evidence required to proceed |
|---|---|
| Fixtures and schema | Test sponsored USDC, sponsored XYZ and direct gas funding. Reject wrong contracts, stale evidence and insufficient fees. Simulate duplicate webhooks, competing workers, quota exhaustion and a timeout after submission. |
| Base Sepolia | Start both round wallets with zero ETH. Settle two 5 test USDC shares into 9.50, 0.30 and 0.20 USDC. Test a full 5 USDC refund from either seat. Verify first-use costs, sponsorship and zero exchange calls. |
| Base mainnet, USDC only | After the project's [launch review](LEGAL.md#what-needs-review-before-launch), validate a controlled low-value settlement and refund. Reconcile observed fees with actual billing, confirm alerting and exercise the recovery procedure. Replace preliminary cost assumptions with measured limits. |
| First non-USDC asset | Test the swap on a fork, then validate a small sponsored approval and sale from a treasury account. Demonstrate that two fees can be converted once, a failed conversion leaves both payouts final and USDC proceeds reconcile to the source receipts. |
| Additional networks | Verify the account type, sponsorship, destination setup, fee estimates, USDC contract and treasury execution independently. Enable only the routes that pass. |

Keep separate controls for new admissions and treasury conversions. Disabling either must leave monitoring, reconciliation, awards and refunds operational.

---

# Using the 0x Gasless API for Treasury Swaps

The **[0x Gasless API](https://docs.0x.org/evm/gasless-api/guides/understanding-gasless-api)** allows us to exchange ERC-20 tokens without holding the network's native gas currency. 0x executes the transaction on our behalf and recovers the gas expense from the trade itself.

This is particularly interesting for our treasury architecture because it could eliminate our dependency on Circle Gas Station for swaps.

## 1. How does it work?

Suppose our treasury contains:

| Currency | Balance |
|---|---:|
| XYZ | 100 |
| USDC | 0 |
| ETH | 0 |

We want to exchange our 100 XYZ for USDC on Base.

```text
Treasury Wallet
    100 XYZ
       │
       ▼
Request gasless quote from 0x
       │
       ▼
Sign exchange authorization using Circle
       │
       ▼
Submit signed authorization to 0x
       │
       ▼
0x executes transaction
       │
       ├── Pays ETH gas
       ├── Recovers gas expense from trade
       ├── Collects exchange fee
       └── Delivers USDC to treasury
```

Our treasury never needs to acquire ETH for the swap itself.

## 2. How much does it cost?

According to [0x's published pricing](https://0x.org/pricing), its standard Gasless API charges:

- **0.15% of the exchange value**
- **The gas expense of executing the transaction**

For example, assuming 100 XYZ is worth $100 and ignoring liquidity-related costs:

| Item | Value |
|---|---:|
| XYZ being exchanged | $100.00 |
| 0x transaction fee | −$0.15 |
| Hypothetical gas expense | −$0.02 |
| **USDC received** | **$99.83** |

The gas expense is incorporated into the trade.

## 3. How does this compare with Circle Gas Station?

| Feature | Circle Gas Station | 0x Gasless API |
|---|---|---|
| Ordinary token transfers | Yes | No |
| Round payouts | Yes | No |
| Currency swaps | Requires compatible contract execution | Yes |
| Pays gas upfront | Circle | 0x |
| Gas reimbursement | Platform billing | Trade proceeds |
| Service fee | 5% of gas | 0.15% of trade value |
| Requires SCA on EVM | Yes | No |
| Supports conventional EOAs | No | Yes |
| Requires native currency for eligible swaps | No | No |

These services can complement each other.

## 4. What would the API integration look like?

0x provides four relevant endpoints.

| Endpoint | Purpose |
|---|---|
| `GET /gasless/price` | Obtain indicative pricing |
| `GET /gasless/quote` | Obtain an executable quote |
| `POST /gasless/submit` | Submit signed exchange instructions |
| `GET /gasless/status/{tradeHash}` | Monitor execution |

The most interesting difference from the regular Swap API is that **0x broadcasts the blockchain transaction**.

Our application would use Circle's existing [typed data signing API](https://developers.circle.com/wallets/signing-apis) to sign the EIP-712 authorization returned by 0x.

We would then send that signature to 0x through its [submission endpoint](https://docs.0x.org/api-reference/evm-ap-is/gasless/submit).

## 5. Does it support every ERC-20 token?

There is an important distinction between **gasless approvals** and **gasless swaps**.

### Gasless approvals

Some ERC-20 tokens implement an extension called `permit`, which allows a wallet owner to authorize spending through a signature.

These tokens can potentially complete both approval and exchange without the treasury holding ETH.

### Gasless swaps

0x supports gasless sales of non-native tokens generally, subject to liquidity, compatibility and provider restrictions.

However, tokens without compatible permit functionality require an ordinary on-chain approval before the gasless swap can occur.

| Currency | Gasless approval | Gasless swap |
|---|:---:|:---:|
| Compatible USDC deployment | ✅ | ✅ |
| WETH without permit | ❌ | ✅ |
| Custom ERC-20 with compatible permit | ✅ | ✅ |
| Custom ERC-20 without permit | ❌ | ✅ |
| Native ETH | N/A | ❌ |

For tokens without permit support, we would still need a way to fund the approval transaction when an adequate allowance is unavailable.

[0x Gasless API token compatibility documentation](https://docs.0x.org/evm/gasless-api/guides/understanding-gasless-api)

## 6. Which of our networks does it support?

According to the [0x supported chains matrix](https://docs.0x.org/docs/introduction/supported-chains), all nine of our explicitly named EVM networks support the Gasless API.

| Network | 0x Gasless API |
|---|:---:|
| Ethereum | ✅ |
| Polygon | ✅ |
| Base | ✅ |
| Avalanche | ✅ |
| Optimism | ✅ |
| Monad | ✅ |
| Unichain | ✅ |
| Arbitrum | ✅ |
| Arc | ✅ |
| Solana | ❌ |
| Aptos | ❌ |
| NEAR | ❌ |

Solana has separate swap and sponsorship infrastructure.

## 7. What does this mean for 1F91D?

We could potentially use the following architecture.

```text
Round Wallets (Circle SCAs)
         │
         │ Circle Gas Station
         ▼
    Settlement
         │
         ├── Winner
         ├── Judge
         └── Treasury Wallet
                  │
                  │ Accumulate maintenance fees
                  ▼
             0x Gasless API
                  │
                  ▼
                 USDC
```

This would allow us to separate settlement gas sponsorship from exchange gas sponsorship.

There are two remaining considerations.

- Circle SCAs must be deployed before they can sign typed data, and compatible contract-signature handling must be verified with 0x.
- Tokens without gasless approval support still require an independently funded or sponsored approval.

## 8. My recommendation

I would investigate both exchange execution strategies.

| Strategy | Execution | Gas funding |
|---|---|---|
| A | 0x Swap API + Circle contract execution | Circle Gas Station |
| B | 0x Gasless API + Circle typed data signing | Deducted from trade |
| C | 0x Swap API + conventional treasury wallet | Native gas reserves |

Strategy B is particularly attractive because exchange expenses are recovered directly from earned maintenance fees.

However, **I would retain strategy C as a fallback** until we have verified the other two integrations. Maintaining a native gas reserve in one persistent treasury wallet per network is a comparatively manageable operational responsibility.
