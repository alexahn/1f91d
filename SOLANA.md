# Solana and multi-network USDC support

**Yes, partially.** Our architecture in [LOBBY3.md](LOBBY3.md) already supports multiple networks, including Arbitrum and Polygon. Solana would require some schema and payment adapter extensions.

The fundamental architecture would remain unchanged.

## 1. Which networks does our architecture currently accommodate?

| Asset | Network | Current schema compatible? |
|---|---|---|
| USDC | Ethereum | Yes |
| USDC | Base | Yes |
| USDC | Arbitrum One | Yes |
| USDC | Polygon PoS | Yes |
| USDC | Solana | Requires extension |
| ETH | Ethereum | Yes |
| BTC | Bitcoin | Yes |

Schema compatibility still requires implementing and configuring the corresponding payment adapters.

## 2. How would we distinguish USDC across networks?

Our existing `assets` table already distinguishes assets by their network and contract address.

For example, using abbreviated asset IDs and contract addresses for readability:

| ID | Symbol | Network | Asset type | Contract address |
|---|---|---|---|---|
| A1 | USDC | `eip155:1` | `erc20` | `0xA0b8...` |
| A2 | USDC | `eip155:8453` | `erc20` | `0x8335...` |
| A3 | USDC | `eip155:42161` | `erc20` | `0xaf88...` |
| A4 | USDC | `eip155:137` | `erc20` | `0x3c49...` |
| A5 | USDC | `solana:mainnet` | `spl_token` | `EPjFW...` |

A5 illustrates the proposed extension.

Circle officially issues USDC on all five networks. [Circle USDC contract addresses](https://developers.circle.com/stablecoins/usdc-contract-addresses)

## 3. Can Alice and Bob contribute USDC from different networks?

**No. This is intentional in our current architecture.**

We previously agreed to enforce one asset per round, and an asset includes its network.

| Alice's contribution | Bob's contribution | Allowed |
|---|---|---|
| USDC on Ethereum | USDC on Ethereum | Yes |
| USDC on Arbitrum | USDC on Arbitrum | Yes |
| USDC on Polygon | USDC on Polygon | Yes |
| USDC on Ethereum | USDC on Arbitrum | No |
| USDC on Solana | USDC on Polygon | No |

Supporting mixed-network contributions would introduce cross-chain settlement, bridging, additional fees and more complicated refund logic.

I would retain this restriction initially.

## 4. Why does Solana require additional work?

Ethereum, Base, Arbitrum and Polygon are EVM-compatible networks. They can share much of the same payment adapter implementation.

Solana has a different transaction and token model.

Our current `assets` schema explicitly restricts networks and asset types.

```sql
network text NOT NULL CHECK (
    network ~ '^(eip155:[1-9][0-9]*|bitcoin:[a-z0-9-]+)$'
),

asset_type text NOT NULL CHECK (
    asset_type IN ('native','erc20')
)
```

We would need to extend several areas.

| Component | Required change |
|---|---|
| Network identifiers | Allow Solana networks |
| Asset types | Support `spl_token` |
| Contract address | Accommodate token mint addresses |
| Receiving addresses | Support Solana token accounts |
| Transaction identifiers | Accommodate Solana transaction signatures |
| Transfer evidence | Support token transfer instructions |
| Deposit validation | Implement Solana-specific verification |
| Finality | Implement Solana confirmation policies |
| Settlement | Support Solana transfers and SOL network fees |

Solana represents tokens through mint accounts and holds balances in token accounts. [Solana token documentation](https://solana.com/docs/tokens)

## 5. What about proposal progress?

Our existing architecture already handles this correctly under our previous decision to track progress independently by asset.

| Asset | Target | Received | Remaining |
|---|---:|---:|---:|
| USDC on Ethereum | 1,000 | 300 | 700 |
| USDC on Arbitrum | 1,000 | 200 | 800 |
| USDC on Polygon | 1,000 | 400 | 600 |
| USDC on Solana | 1,000 | 100 | 900 |

However, this raises an interesting architectural question.

**Should a proposal seeking 1,000 USDC care which network delivers that USDC?**

We could introduce an additional abstraction called an `asset_group`.

```text
                     USDC
                  Asset Group
                       │
        ┌──────────┬───┴──────┬──────────┐
        │          │          │          │
     Ethereum   Arbitrum   Polygon    Solana
       USDC       USDC       USDC       USDC
```

This would allow us to distinguish between two concepts.

| Concept | Purpose |
|---|---|
| `asset_group` | Proposal funding targets and progress |
| `asset` | Matchmaking, deposits, wallets, payouts and refunds |

Under that model, the previous example becomes:

| Asset group | Target | Received | Remaining |
|---|---:|---:|---:|
| USDC | 1,000 | 1,000 | 0 |

We would only group explicitly approved, equivalent assets, such as native Circle-issued USDC on supported networks.

## 6. My recommendation

I would make the following refinements to our architecture.

- Allow multiple blockchain networks.
- Retain one network and one asset per round.
- Retain one wallet per round.
- Reuse the EVM payment adapter across compatible networks.
- Introduce a separate Solana payment adapter.
- Introduce `asset_groups` for proposal funding targets and aggregate progress.
- Preserve network-specific accounting for every individual payment.

This would allow a proposal to raise 1,000 USDC across Ethereum, Base, Arbitrum, Polygon and Solana without introducing any cross-chain settlement requirements within individual rounds.
