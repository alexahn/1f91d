# Choosing USDC as the Standard Treasury Currency Across Networks

I would recommend **using USDC as our standard treasury currency across all 11 proposed Circle networks**. I think your preference for price stability outweighs the potential liquidity advantages of holding each network's gas currency.

There is also an important distinction between the currency we ultimately want to hold and the currencies used to facilitate an exchange.

## 1. Does every network have USDC liquidity?

I checked public liquidity pools for all 11 networks in our architecture and found USDC markets on every one.

| Network | Gas currency | Example liquidity pool |
|---|---|---|
| Ethereum | ETH | [WETH/USDC](https://www.geckoterminal.com/eth/pools/0x88e6a0c2ddd26feeb64f039a2c41296fcb3f5640) |
| Polygon PoS | POL | [WPOL/USDC](https://www.geckoterminal.com/polygon_pos/pools/0xb6e57ed85c4c9dbfef2a68711e9d6f36c56e0fcb) |
| Base | ETH | [WETH/USDC](https://www.geckoterminal.com/base/pools/0x6c561b446416e1a00e8e93e221854d6ea4171372) |
| Avalanche | AVAX | [WAVAX/USDC](https://www.geckoterminal.com/avax/pools/0xf01449c0ba930b6e2caca3def3ccbd7a3e589534) |
| Optimism | ETH | [WETH/USDC](https://www.geckoterminal.com/optimism/pools/0x1fb3cf6e48f1e7b10213e7b6d87d4c073c7fdb7b) |
| Monad | MON | [MON/USDC](https://www.geckoterminal.com/monad/pools/0x18a9fc874581f3ba12b7898f80a683c66fd5877fd74b26a85ba9a3a79c549954) |
| Unichain | ETH | [ETH/USDC](https://www.geckoterminal.com/unichain/pools/0x3258f413c7a88cda2fa8709a589d221a80f6574f63df5a5b6774485d8acc39d9) |
| Arbitrum One | ETH | [WETH/USDC](https://www.geckoterminal.com/arbitrum/pools/0xc6962004f452be9203591991d15f6b388e09e8d0) |
| Arc | USDC | [EURC/USDC](https://www.geckoterminal.com/arc/pools/0xeb0fd02fb8044d5514fb6e165ee134fd547eff0378bb33b76f4b81d8b03bd1ae) |
| Solana | SOL | [SOL/USDC](https://www.geckoterminal.com/solana/pools/Czfq3xZZDmsdGdUyrNLtRhGc47cXcZtLG4crryfu44zE) |
| Aptos | APT | [APT/USDC](https://www.geckoterminal.com/aptos/pools/0x925660b8618394809f89f8002e2926600c775221f43bf1919782b297a79400d8) |

However, the existence of liquidity pools doesn't guarantee sufficient liquidity for every asset or transaction amount. I verified market availability, but haven't obtained executable quotes for our individual denominations.

## 2. What if an ERC-20 token only has liquidity against ETH?

This is where exchange aggregators become particularly useful.

Suppose we support a fictional ERC-20 token called XYZ on Ethereum.

| Trading pair | Liquidity |
|---|---|
| XYZ/USDC | None |
| XYZ/WETH | $5 million |
| WETH/USDC | $100 million |

We could still request a swap from XYZ to USDC.

The [0x Swap API](https://docs.0x.org/evm/0x-swap-api/guides/swap-tokens-with-0x-swap-api) supports routing through intermediate currencies.

```text
         XYZ
          │
          ▼
      XYZ/WETH
          │
          ▼
      WETH/USDC
          │
          ▼
         USDC
```

This can be executed in a single swap transaction.

We don't need to manage the intermediate WETH balance ourselves. The additional exchange step may increase transaction costs and trading fees, which we can account for when evaluating the quote.

**We can benefit from the liquidity of the gas currency without having to hold it.**

## 3. Does using the gas currency guarantee liquidity?

No. Suppose someone creates an ERC-20 token with extremely limited trading activity.

| Trading pair | Available liquidity |
|---|---:|
| XYZ/ETH | $20 |
| XYZ/USDC | $0 |
| XYZ/USDT | $0 |

ETH itself has abundant liquidity, but exchanging XYZ into ETH remains problematic.

The limiting factor is often the asset we are selling.

Our existing denomination eligibility checks address precisely this problem.

## 4. USDC versus gas currencies

| Consideration | USDC | Gas currency |
|---|---|---|
| Price stability | High, subject to peg risk | Generally volatile |
| Liquidity | Network-dependent | Network-dependent |
| Accounting simplicity | High | Lower |
| Revenue predictability | High | Lower |
| Exchange routing | May require multiple hops | Potentially fewer hops |
| Exposure to market downturns | Lower | Higher |
| Number of treasury currencies | One | Seven across our Circle networks |
| Ability to pay gas directly | Generally no | Yes |

Since we intend to use Circle Gas Station, the final advantage of holding gas currencies becomes considerably less important. [Circle bills sponsored gas expenses in fiat currency](https://developers.circle.com/wallets/gas-station).

## 5. Exchange provider coverage

There is one implementation consideration worth noting.

The [0x Swap API currently supports](https://docs.0x.org/docs/introduction/supported-chains) all nine EVM networks in our proposed architecture. We would need separate integrations for same-network swaps on Solana and Aptos.

| Network family | Potential exchange provider |
|---|---|
| EVM | [0x Swap API](https://docs.0x.org/evm/0x-swap-api/introduction) |
| Solana | [Jupiter](https://developers.jup.ag/docs/api-reference/swap/order) |
| Aptos | [Panora](https://docs.panora.exchange/developer/swap/api) |

This fits naturally into our existing service-oriented monolith design.

## 6. My recommendation

I would establish the following fundamental principles.

- **Reference currency:** USDC.
- **Treasury currency:** USDC.
- **Settlement currency:** The original round currency.
- **Gas payment:** Circle Gas Station wherever supported.
- **Exchange timing:** Periodically, independently of round settlement.
- **Asset eligibility:** Require a viable exchange route into Circle-issued USDC on the same network.
- **Exchange routing:** Allow intermediate currencies, including gas currencies.
- **Exchange failure:** Retain the collected asset and retry later. Suspend new admissions if exposure becomes excessive.

Bitcoin would remain a separate exception.

I would also make the treasury currency configurable per network in our database, even if every initial configuration points to USDC. This gives us flexibility should we eventually encounter a network where another treasury currency makes more sense.

For now, I see no compelling reason to maintain multiple volatile treasury currencies when we can use USDC across all 11 proposed Circle networks.
