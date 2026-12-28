# Decoupling Contributor Identity from Round Funding

I think **decoupling contributor identity from payment is a good architectural direction for 1F91D.** I would make each contributor receive a unique deposit address per round and let the payment provider determine whether that requires a separate wallet.

## 1. Current architecture

```text
Alice (identity A)
  └── Verified wallet A ──┐
                           ├──► Round wallet
Bob (identity B)           │
  └── Verified wallet B ──┘
```

Attribution depends on the sending address.

## 2. Proposed architecture

```text
Alice (identity A)
  ├── Personal wallet ───┐
  ├── Exchange wallet ───┼──► Round 101 / Seat 1 address
  └── Business wallet ───┘

Bob (identity B)
  ├── Personal wallet ───┐
  └── Exchange wallet ───┴──► Round 101 / Seat 2 address
```

Attribution depends on the receiving address.

## 3. Comparison

| Capability | Current | Proposed |
|---|---|---|
| Pay from any supported wallet | No | Yes |
| Pay from an exchange | Generally no | Yes, subject to transfer compatibility |
| Change funding wallet after authorization | No | Yes |
| Third-party sponsorship | No, except Bitcoin | Yes |
| Require source ownership proof | Yes, except Bitcoin | No |
| Consistent attribution across networks | No | Yes |
| Establish control of the funding source | Yes, except Bitcoin | No |
| Settlement complexity | Lower | Potentially higher |

## 4. What becomes simpler

We could remove several requirements from `payment_instructions`.

- `source_address`
- `source_proof`
- `source_token_account`
- Source ownership verification
- Source address uniqueness
- Sender matching during deposit attribution

We would still record actual sender information in `finalized_transfers` where available.

Each contributor would explicitly authorize their deposit, refund and award addresses.

## 5. What becomes more complicated

**Settlement.** If two separate wallets each receive 25 USDC, the service must distribute a 48.50 USDC award and 1.50 USDC fee across those balances. This requires consolidation or multiple outgoing transfers, with additional operational complexity and potentially higher fees.

**Refunds.** If someone else funds Alice's seat and the round is cancelled, the refund goes to Alice's explicitly authorized refund address. That policy must be clear to anyone funding a seat.

**Independent participation.** One person could fund both seats. The system would establish two distinct consenting contributors, but could no longer establish two distinct funding sources.

**Partial deposits.** Allowing payment from any wallet is separate from allowing multiple payments toward one contribution. I would initially retain the existing requirement of one exact deposit per seat.

## 6. My recommendation

I would adopt the following model.

```text
Round
├── Seat 1
│   ├── Contributor identity
│   ├── Unique deposit address
│   ├── Refund address
│   └── Award address
└── Seat 2
    ├── Contributor identity
    ├── Unique deposit address
    ├── Refund address
    └── Award address
```

| Responsibility | Determines |
|---|---|
| Signing identity | Who participates |
| Deposit address | Which seat gets credited |
| Funding wallet | Who supplies the funds |
| Refund address | Where refunds go |
| Award address | Where winnings go |

Bitcoin already follows essentially this attribution model.

I would extend it across all supported networks, assuming independent funding sources aren't a fundamental requirement of 1F91D.

**The architectural invariant should be one unique deposit address per contributor per round.** The number of underlying wallets should be an implementation detail of the network and provider adapter.

---

# Round Payouts and Transaction Costs with Two Wallets

I would recommend **consolidating the two contributions into one of the existing round wallets before distributing the payout.** This preserves most of our previous settlement architecture and requires only one additional transfer.

## 1. How we previously handled transaction costs

[ARCHITECTURE1.md, line 45](ARCHITECTURE1.md#L45) establishes the following policy.

> Contributors cover their own sending fees and deliver the exact amount. Reserve settlement and refund costs separately, including gas, rent or fee inputs as applicable.

The architecture also specifies a separately authorized operating budget at [line 1657](ARCHITECTURE1.md#L1657).

| Transaction | Who pays the network fee? |
|---|---|
| Contributor A deposit | Contributor A |
| Contributor B deposit | Contributor B |
| Winner payout | 1F91D |
| Platform fee transfer | 1F91D |
| Judge fee transfer | 1F91D |
| Refund | 1F91D |

The platform absorbs its transaction costs as operating expenses, which its 3% maintenance fee helps cover.

**Network fees never reduce the promised award, judge compensation or refund.**

What we haven't fully specified yet is the mechanism for supplying each wallet with the gas required to execute those transactions.

## 2. Option A — Consolidate into one wallet (recommended)

Using the newer [ARCHITECTURE2.md](ARCHITECTURE2.md#L723) fee structure of 95% for the winner, 3% for maintenance and 2% for the judge, assume each participant contributes 25 USDC.

### Funding

```text
Alice ── 25 USDC ──► Wallet A
Bob   ── 25 USDC ──► Wallet B
```

### Consolidation

```text
Wallet A (25 USDC) ◄── 25 USDC ── Wallet B (25 USDC)

Wallet A balance = 50 USDC
Wallet B balance =  0 USDC
```

### Settlement

```text
Wallet A (50 USDC)
    ├── 47.50 USDC ──► Winner
    ├──  1.50 USDC ──► 1F91D
    └──  1.00 USDC ──► Judge
```

I would always designate the seat 1 wallet as the settlement wallet, regardless of who wins.

**Advantages**

- Each recipient receives exactly one payment.
- Existing payout calculations remain unchanged.
- No additional wallet is required.
- Only one additional transfer is required.
- Settlement and reconciliation remain relatively straightforward.

The consolidation must transfer exactly the accepted contribution. Any unexpected deposits remain subject to reconciliation.

## 3. Option B — Distribute directly from both wallets

We could avoid consolidation entirely.

```text
Wallet A (25 USDC)
    └── 25.00 USDC ──► Winner

Wallet B (25 USDC)
    ├── 22.50 USDC ──► Winner
    ├──  1.50 USDC ──► 1F91D
    └──  1.00 USDC ──► Judge
```

This also requires four outgoing transfers.

The disadvantage is that the winner receives two payments, introducing the possibility of a partially delivered award and requiring changes to our payout accounting.

There is no transfer-count advantage over Option A for ordinary individual transfers.

## 4. Option C — Create a third settlement wallet

```text
Wallet A ── 25 USDC ──┐
                       ├──► Settlement wallet
Wallet B ── 25 USDC ──┘          │
                                 ├──► Winner
                                 ├──► 1F91D
                                 └──► Judge
```

This introduces another wallet and another transaction without a compelling benefit for our use case.

## 5. Transaction cost comparison

Assuming individual account-network transfers without batching or additional gas-funding transactions.

| | Previous design | Option A | Option B | Option C |
|---|---:|---:|---:|---:|
| Wallets | 1 | 2 | 2 | 3 |
| Contributor deposits | 2 | 2 | 2 | 2 |
| Consolidation transfers | 0 | 1 | 0 | 2 |
| Winner transfers | 1 | 1 | 2 | 1 |
| Platform transfers | 1 | 1 | 1 | 1 |
| Judge transfers | 1 | 1 | 1 | 1 |
| **Total transfers** | **5** | **6** | **6** | **7** |
| **Platform-paid transfers** | **3** | **4** | **4** | **5** |

Moving to two wallets increases our platform-paid transfer count by approximately **33%**, assuming the newer three-recipient payout model. Actual network costs will depend on the transactions and gas provisioning.

Under the original `ARCHITECTURE1.md` model without a separate judge fee, platform-paid transfers increase from two to three.

## 6. How should we handle gas?

I would introduce a dedicated **operating wallet per network** to fund transaction expenses.

For example, USDC transfers on Base incur network fees denominated in ETH, as documented in [Base's network fee documentation](https://docs.base.org/specifications/transactions/network-fees).

```text
1F91D Operating Wallet (ETH)
    │
    ├── Gas funding ──► Round Wallet A
    └── Gas funding ──► Round Wallet B
```

We have two approaches.

| Approach | Description |
|---|---|
| Gas provisioning | Transfer sufficient native currency into each wallet to cover outgoing transactions. |
| Gas sponsorship | Use a supported provider mechanism that charges network fees to the platform separately. |

I would prefer gas sponsorship where available. Explicit gas provisioning introduces additional transactions and potentially leaves small residual balances in retired wallets.

We should estimate settlement costs before admitting a round using the provider's fee estimation capability, such as [Circle's transfer fee estimation API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-transfer-estimate-fee).

## 7. When should consolidation occur?

I would consolidate after the judge's decision has been committed.

```text
COLLECTING
    │
    ├── One deposit at deadline
    │       └── REFUNDING ──► REFUNDED
    │
    └── Both deposits confirmed
            │
          FUNDED
            │
          JUDGING
            │
          SETTLING
            ├── Consolidate funds
            ├── Pay winner
            ├── Pay platform
            └── Pay judge
                    │
                COMPLETED
```

Consolidation should be a durable payment operation with its own idempotency key, transaction evidence and retry handling. The deposit scanner must recognize it as an internal transfer so it cannot accidentally credit another contribution.

If only one contributor funds the round, we refund directly from that contributor's assigned wallet, avoiding consolidation entirely.

## 8. Bitcoin remains an exception

Bitcoin can retain its existing architecture of one wallet with two receiving addresses. Its settlement transaction can consume both contributions and produce all three payout outputs together, with separately funded miner fees.

There is no reason to introduce a consolidation transaction when the network and provider already support settlement in one transaction.

## My recommendation

- One unique deposit address per contributor per round.
- Two wallets where necessary to support those addresses.
- Designate one existing wallet as the settlement wallet.
- Consolidate after the judge's decision.
- Maintain a separate platform operating budget for network fees.
- Prefer gas sponsorship where supported.
- Preserve exact payout and refund amounts.
- Allow network-specific optimizations that eliminate consolidation.

**I would also make transaction costs a consideration when determining the minimum eligible contribution for each network.** A 5 USDC contribution from each participant generates only 0.30 USDC in platform revenue. Wallet provisioning, settlement, gas and other operating expenses need to fit sustainably within our economics.

---

# Funding Network Transaction Costs from the Platform Fee

Yes. I would make **the 3% platform fee responsible for covering all settlement transaction costs**. This would simplify our accounting and potentially eliminate the need for a dedicated operating wallet on several networks.

The complication is that some blockchains require transaction fees to be paid in a different currency from the asset being transferred.

## 1. Proposed payout model

Assume Alice and Bob each contribute 25 USDC, and total settlement transaction costs are equivalent to 0.02 USDC.

| Recipient | Percentage | Amount |
|---|---:|---:|
| Winner | 95% | 47.50 USDC |
| Judge | 2% | 1.00 USDC |
| Platform gross fee | 3% | 1.50 USDC |
| Network expenses | | −0.02 USDC |
| **Platform net revenue** | | **1.48 USDC** |

The winner and judge always receive their agreed amounts. The platform absorbs fluctuating transaction costs.

## 2. Is this technically possible?

It depends on the network and asset.

| Round asset | Network fee currency | Can fees come directly from the round asset? |
|---|---|---|
| BTC | BTC | Yes |
| ETH | ETH | Yes |
| SOL | SOL | Yes |
| APT | APT | Yes |
| USDC on Arc | USDC | Yes |
| USDC on Base | ETH | With a compatible paymaster |
| USDC on Ethereum | ETH | With a compatible paymaster |
| USDC on Solana | SOL | Requires separate SOL funding or sponsorship |
| Arbitrary ERC-20 | Network's gas currency | Depends on available payment infrastructure |

Direct deduction also requires our signed settlement rules to permit it.

## 3. Bitcoin is particularly straightforward

Suppose the total contributions amount to 1,000,000 satoshis and the settlement transaction costs 500 satoshis.

```text
Total pool                  1,000,000 sats
    ├── Winner                950,000 sats
    ├── Judge                  20,000 sats
    ├── Platform               29,500 sats
    └── Miner fee                 500 sats
```

Bitcoin's transaction fee is the difference between the total inputs and outputs. We can reduce the platform output accordingly, assuming our wallet provider supports that transaction construction.

[Bitcoin transaction fee documentation](https://developer.bitcoin.org/devguide/transactions.html#transaction-fees-and-change)

Any separate consolidation transaction would also need to be included in the platform's expenses.

## 4. USDC could also work

Circle provides two relevant products.

| Product | How it works |
|---|---|
| [Circle Paymaster](https://developers.circle.com/paymaster) | Compatible smart wallets pay gas using USDC. |
| [Circle Gas Station](https://developers.circle.com/wallets) | The platform sponsors gas and receives a separate bill. |

Circle Paymaster supports Base, Ethereum, Arbitrum, Avalanche, Optimism, Polygon and Unichain through its v0.8 implementation. Circle currently charges a 10% surcharge on the gas expense.

This makes it possible to settle supported USDC rounds without maintaining ETH balances in the round wallets, subject to wallet and provider compatibility.

## 5. The two-wallet complication

The [award settlement rules](ARCHITECTURE3.md#award-settlement) require wallet 2 to transfer its **exact contribution** into wallet 1.

If wallet 2 contains exactly 25 USDC and needs 0.005 USDC to cover consolidation, it cannot transfer the full 25 USDC using its own balance.

We could revise consolidation to permit the following.

```text
Wallet A                    25.000 USDC
Wallet B                    25.000 USDC
    │
    ├── Consolidation fee    0.005 USDC
    └── Transfer to A       24.995 USDC

Wallet A balance            49.995 USDC
    │
    ├── Winner              47.500 USDC
    ├── Judge                1.000 USDC
    ├── Other gas expenses   0.015 USDC
    └── Platform             1.480 USDC
```

The original gross pool remains 50 USDC for calculating awards, judge compensation and platform fees.

This would require changes to our signed terms, consolidation validation and payout constraints.

## 6. The remaining problem is refunds

Suppose Alice deposits 25 USDC and Bob never deposits.

```text
Alice's deposit             25.00 USDC
Platform fee                 0.00 USDC
Refund obligation           25.00 USDC
Refund transaction cost      0.01 USDC
```

We cannot refund the full 25 USDC using only Alice's deposit.

The same problem arises when network expenses exceed the platform fee or a failed transaction consumes gas.

For this reason, **we still need a reserve funded by previously earned platform fees**, even if we eliminate dedicated operating wallets wherever possible.

## 7. My recommendation

I would establish the following settlement policy.

- The winner always receives 95% of the gross pool.
- The judge always receives 2% of the gross pool.
- The platform receives 3% of the gross pool, less settlement expenses.
- Deduct transaction costs directly from the platform allocation wherever technically supported.
- Use gas sponsorship where direct deduction is unavailable.
- Maintain a reserve from previously earned platform fees for refunds, failed transactions and exceptional expenses.
- Require sufficient reserves and viable settlement economics before opening collection.

I would also distinguish these amounts in our accounting.

```text
platform_fee_gross
consolidation_cost
payout_cost
provider_cost
platform_fee_net
```

Record each expense in its actual currency, with a separate valuation where necessary.

**Ultimately, I would eliminate the requirement for a separate operating wallet per network.** Each network adapter should determine how to pay transaction fees, while the platform's 3% maintenance revenue funds those expenses across all rounds.

---

# Paying Gas for ERC-20 Transfers on Ethereum

Saved the previous response to [FUNDING.md](FUNDING.md#L298) under **Funding Network Transaction Costs from the Platform Fee**.

And yes, your understanding is correct. **Every ERC-20 transfer on Ethereum incurs a transaction fee paid in ETH**, regardless of which token is being transferred. [Ethereum gas documentation](https://ethereum.org/en/developers/docs/gas/)

| Token transferred | Network | Gas currency |
|---|---|---|
| USDC | Ethereum | ETH |
| USDT | Ethereum | ETH |
| DAI | Ethereum | ETH |
| Arbitrary ERC-20 | Ethereum | ETH |
| USDC | Base | ETH |
| USDC | Polygon PoS | POL |
| USDC | Solana | SOL |

## How this would work for 1F91D

Suppose we have a round using an arbitrary ERC-20 token called XYZ on Ethereum.

```text
Ethereum Operating Wallet (ETH)
    │
    ├── ETH for gas ──► Wallet A (25 XYZ)
    └── ETH for gas ──► Wallet B (25 XYZ)
```

The operating wallet supplies ETH for consolidation, payouts and refunds. Each round wallet spends that ETH to execute its outgoing transactions.

We could maintain **one operating wallet per network, shared across all supported tokens**.

```text
Ethereum Operating Wallet (ETH)
    ├── USDC rounds
    ├── USDT rounds
    ├── DAI rounds
    └── XYZ rounds
```

## Do we absolutely need an operating wallet?

Only if we manage gas funding ourselves. A compatible [ERC-4337 paymaster](https://eips.ethereum.org/EIPS/eip-4337) or gas sponsorship provider can handle the ETH payment on our behalf.

For arbitrary ERC-20 support, however, I would retain the operating wallet capability because we cannot assume every token will support token-based gas reimbursement.

There is also an important economic consideration. If we collect our 3% platform fee in XYZ but pay transaction expenses in ETH, we must have a way to convert enough XYZ into ETH to replenish our operating balance. An illiquid token could generate substantial nominal platform revenue while continuously depleting our ETH reserves.

---

# Self-Sustaining Round Payouts

**Every transaction should be self-sustaining.** For 1F91D, the goal is for each successful round’s 3% maintenance fee to cover every transaction the platform pays for on that round, including the cost of converting the fee into spendable gas. Measure this across the entire round, even when several transactions precede the fee payment.

## How to tell whether a round pays for itself

Before accepting a contribution amount on a network, estimate what the treasury can obtain for **the actual 3% fee**. Use a fresh quote for that quantity and account for price impact, slippage and conversion expenses. Compare the proceeds and costs in the same currency on the same network.

```text
Net proceeds from the platform fee
    = minimum expected proceeds from selling the fee
    − conversion costs outside the quote

Target for each successful round
    net proceeds ≥ setup + monitoring + gas provisioning
                 + consolidation + payouts + provider charges
```

Count each expense once. For example, exclude swap fees already reflected in the quoted output. If the fee already arrives in the gas currency, use the fee amount directly. If a sponsor bills the platform, include that bill in the cost comparison.

Suppose two seats each contribute 100 XYZ on Ethereum. The winner receives 190 XYZ, the judge receives 4 XYZ and the treasury receives 6 XYZ. If selling 6 XYZ would yield at least 0.0012 ETH after conversion costs and the round costs 0.0010 ETH, it covers its costs with 0.0002 ETH left. These figures are illustrative. A quoted price for one XYZ alone cannot establish that the treasury can sell six.

If the fee cannot cover the expected costs, raise the minimum contribution or pause new rounds for that asset and route. Check actual proceeds and expenses after settlement. Honor existing signed payouts even when costs rise or a quote expires.

## Funding the transactions before the fee arrives

Follow the [network fee policy in Architecture 3](ARCHITECTURE3.md#network-fees-and-minimum-contributions). Use sponsorship or a funded network operating wallet to pay costs when due. The treasury receives the full 3% in the round asset. Convert only earned platform fees and replenish the network reserve. Keep the winner’s 95%, the judge’s 2% and any full refund intact.

A round with only one qualifying deposit earns no fee. Seed the reserve before opening collection, then replenish it from successful rounds to cover refunds, failed attempts and unexpected costs. Track these expenses separately so the platform can check whether a network remains sustainable across all rounds.

## Networks and gas currencies

The [Architecture 3 deployment targets](ARCHITECTURE3.md#network-coverage) include **11 Circle networks using 7 distinct gas currencies**. Bitcoin adds a separate provider route and BTC, bringing the planned total to **12 networks and 8 currencies**. These counts exclude testnets and signing-only integrations.

| Gas or miner fee currency | Networks | Count |
|---|---|---:|
| ETH | Ethereum, Base, Optimism, Unichain, Arbitrum One | 5 |
| POL | Polygon PoS | 1 |
| AVAX | Avalanche C-Chain | 1 |
| MON | Monad | 1 |
| USDC | Arc | 1 |
| SOL | Solana | 1 |
| APT | Aptos | 1 |
| BTC | Bitcoin | 1 |

Track balances by network. For example, Ethereum and Base both use ETH, but ETH held on Ethereum cannot pay a Base transaction directly. [Circle’s native token registry](https://developers.circle.com/wallets/tokens#native-token-ids) identifies the separate balances.

## Converting earned ERC-20 fees with Circle

Circle’s [App Kit Swap](https://docs.arc.io/app-kit/swap) and standalone `@circle-fin/swap-kit` provide a server-side TypeScript interface for supported exchanges. For an Ethereum fee in XYZ, request a same-chain quote with the verified XYZ contract as `tokenIn` and `NATIVE` as `tokenOut` for ETH. [Token and network support](https://docs.arc.io/app-kit/references/supported-blockchains) depends on the adapter and available liquidity. An arbitrary contract address does not guarantee a trade.

1. During [ERC-20 verification](ARCHITECTURE3.md#automated-erc-20-verification), use `estimateSwap()` for the fee amount without executing a trade. Check the minimum output and [fees](https://docs.arc.io/app-kit/concepts/swap-fees), including gas for any approval and the swap itself.
2. After the treasury receives the fee, refresh the quote. Execute an approved [same-chain swap](https://docs.arc.io/app-kit/quickstarts/swap-tokens-same-chain) with `swap()` only if the minimum output is acceptable. The treasury needs gas or sponsorship to make that trade.
3. Reconcile the actual native currency received against the operating reserve. When batching fees from several rounds of the same asset on the same network, allocate proceeds and costs back to each round.

Circle’s [CCTP source swap REST API](https://developers.circle.com/cctp/source-swap) delivers USDC on another blockchain. For the Ethereum example, the treasury needs ETH on Ethereum.

---

# Gas Currencies and Platform Fee Conversion with Swap Kit

Saved the previous response to [FUNDING.md](FUNDING.md#L439) and added a new section titled [Self-Sustaining Round Payouts](FUNDING.md#L488) documenting the principle and proposed implementation.

## 1. How many networks and gas currencies?

Our current [ARCHITECTURE3.md](ARCHITECTURE3.md#network-coverage) targets **12 networks and 8 distinct gas currencies**, including Bitcoin.

| Gas currency | Networks | Count |
|---|---|---:|
| ETH | Ethereum, Base, Optimism, Unichain, Arbitrum One | 5 |
| POL | Polygon PoS | 1 |
| AVAX | Avalanche C-Chain | 1 |
| MON | Monad | 1 |
| USDC | Arc | 1 |
| SOL | Solana | 1 |
| APT | Aptos | 1 |
| BTC | Bitcoin | 1 |
| **Total** | | **12** |

Circle covers 11 of these target networks and 7 gas currencies. Bitcoin requires a separate provider.

Although five networks use ETH, each requires its own network-specific gas balance or sponsorship arrangement.

## 2. Does Circle have a conversion API?

**Yes. Circle offers [Swap Kit](https://docs.arc.io/app-kit/swap)**, available through its App Kit SDK or the standalone `@circle-fin/swap-kit` package.

It provides two particularly useful methods.

| Method | Purpose |
|---|---|
| `estimateSwap()` | Obtain a conversion quote without executing a transaction. |
| `swap()` | Execute the conversion. |

It supports native currencies and tokens with sufficient liquidity, including tokens specified by contract address. Availability depends on the network, wallet adapter and trading liquidity.

[Supported blockchains and tokens](https://docs.arc.io/app-kit/references/supported-blockchains)

This is a TypeScript SDK. I haven't verified an equivalent general-purpose REST endpoint for same-network conversions.

## 3. How this could work for 1F91D

Suppose Alice and Bob each contribute 100 XYZ on Ethereum.

```text
Round pool              200 XYZ
    ├── Winner          190 XYZ
    ├── Judge             4 XYZ
    └── Platform          6 XYZ
            │
        Circle Swap Kit
            │
           ETH
            │
    Ethereum operating wallet
```

We could periodically convert accumulated platform fees into ETH, reducing the conversion overhead associated with individual rounds.

## 4. The fundamental principle

> **Every transaction should be self-sustaining. Each successful round's platform fee should cover all transaction expenses incurred by the platform in executing that round.**

I would incorporate this into our existing ERC-20 verification process.

Before approving a denomination, verify that the realizable value of the 3% platform fee covers:

- Wallet provisioning
- Gas funding
- Consolidation
- Award and fee distribution
- Token conversion costs
- Provider charges

If the economics fail, increase the minimum contribution or suspend that denomination.

We would still maintain operating reserves for refunds, failed transactions and temporary gas price increases.

**The important implication is that token liquidity becomes a fundamental eligibility requirement for supporting arbitrary ERC-20 tokens sustainably.** A token could have a substantial quoted market value while generating insufficient realizable revenue to replenish our gas reserves.
