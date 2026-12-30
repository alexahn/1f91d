# Network Support Across Circle Wallets, Circle Gas Station, and 0x Swap and Gasless APIs

Comparing [0x's supported networks](https://docs.0x.org/docs/introduction/supported-chains) with [Circle Wallets' supported networks](https://developers.circle.com/wallets/supported-blockchains), **all nine of Circle's explicitly supported EVM networks support both the 0x Swap API and Gasless API.**

## 1. Networks supported by both Circle and 0x

| Network | Chain ID | Circle Gas Station | 0x Swap API | 0x Gasless API |
|---|---:|:---:|:---:|:---:|
| Ethereum | 1 | ✅ | ✅ | ✅ |
| Arbitrum One | 42161 | ✅ | ✅ | ✅ |
| Arc | 5042 | ✅ | ✅ | ✅ |
| Avalanche C-Chain | 43114 | ✅ | ✅ | ✅ |
| Base | 8453 | ✅ | ✅ | ✅ |
| Monad | 143 | ✅ | ✅ | ✅ |
| Optimism | 10 | ✅ | ✅ | ✅ |
| Polygon PoS | 137 | ✅ | ✅ | ✅ |
| Unichain | 130 | ✅ | ✅ | ✅ |
| Solana | — | ✅ | ✅* | ❌ |
| Aptos | — | ✅ | ❌ | ❌ |
| NEAR | — | ❌ | ❌ | ❌ |

\* Solana has a separate [0x Solana Swap API](https://docs.0x.org/solana/solana-swap-api/introduction), which also supports [sponsored swaps](https://docs.0x.org/solana/guides/sponsored-swaps) through a designated fee-paying wallet.

Sources include [Circle Gas Station network coverage](https://developers.circle.com/wallets/gas-station).

## 2. Additional networks supported through Circle's generic EVM integration

Circle also provides signing-only support for other EVM-compatible networks. The following additional networks appear in the 0x matrix.

| Network | Chain ID | 0x Swap API | 0x Gasless API |
|---|---:|:---:|:---:|
| Berachain | 80094 | ✅ | ✅ |
| BNB Smart Chain | 56 | ✅ | ✅ |
| Elysium | 99901 | ✅ | ✅ |
| HyperEVM | 999 | ✅ | ✅ |
| Ink | 57073 | ✅ | ✅ |
| Linea | 59144 | ✅ | ❌ |
| Mantle | 5000 | ✅ | ✅ |
| Plasma | 9745 | ✅ | ✅ |
| Robinhood | 4663 | ✅ | ✅ |
| Scroll | 534352 | ✅ | ✅ |
| Sonic | 146 | ✅ | ✅ |
| Tempo | 4217 | ✅ | ✅ |
| World Chain | 480 | ✅ | ✅ |
| X Layer | 196 | ✅ | ✅ |

These are potential integrations requiring independent compatibility verification. Circle's generic EVM integration requires us to handle transaction broadcasting, monitoring and gas funding ourselves.

## 3. What this means for 1F91D

If we prioritize networks with the greatest overlap in infrastructure support, the nine explicitly supported EVM networks are particularly attractive.

They all share:

- Circle developer-controlled wallets.
- Circle Gas Station.
- ERC-20 token standards.
- 0x Swap API.
- 0x Gasless API.

This would allow us to reuse substantially the same payment, settlement and exchange implementation across all nine networks.

We could additionally support Solana through a separate 0x integration. Aptos would require another exchange provider.

**The nine EVM networks offer the most consistent infrastructure coverage for our architecture.** We would still need to verify the interoperability of Circle wallets, gas sponsorship and 0x execution before enabling each route.
