# Exchange Providers for Converting Platform Fees to Gas Currency

Saved the previous response to [FUNDING.md](FUNDING.md#L547) under **Gas Currencies and Platform Fee Conversion with Swap Kit**.

## 1. Is Swap Kit actually a Circle product?

Yes. I verified the relationship. Although Swap Kit is documented under Arc, the [official Arc App Kits page](https://www.arc.io/app-kits) explicitly states:

> App Kits is offered by Circle Technology Services, LLC ("CTS"), a software provider.

Arc itself was [developed by Circle](https://www.circle.com/blog/introducing-arc-an-open-layer-1-blockchain-purpose-built-for-stablecoin-finance).

Interestingly, [Swap Kit integrates with third-party liquidity providers](https://docs.arc.io/app-kit/swap), including LI.FI and Uniswap. We could integrate with those services directly.

I couldn't find a general-purpose Circle REST API for same-network arbitrary ERC-20 conversions. Circle's [Source Swap REST API](https://developers.circle.com/cctp/source-swap) handles cross-chain conversions into USDC, which serves a different purpose.

## 2. Alternative services

For our Go backend, I would investigate these options.

| Service | Interface | Suitable for 1F91D |
|---|---|---|
| [0x Swap API](https://docs.0x.org/evm/0x-swap-api/guides/swap-tokens-with-0x-swap-api) | REST | Excellent candidate for ERC-20 conversions |
| [Uniswap Trading API](https://developers.uniswap.org/docs/trading/swapping-api/start-building/integration-guide) | REST | Direct decentralized exchange integration |
| [0x Gasless API](https://docs.0x.org/evm/gasless-api/guides/understanding-gasless-api) | REST | Sponsored swap execution, subject to approval requirements |
| [Arc Swap Kit](https://docs.arc.io/app-kit/swap) | TypeScript SDK | Convenient Circle Wallets integration |

## 3. My preference is 0x Swap API

0x provides two particularly useful REST endpoints.

| Endpoint | Purpose |
|---|---|
| `GET /swap/allowance-holder/price` | Obtain indicative pricing and liquidity information |
| `GET /swap/allowance-holder/quote` | Obtain an executable swap transaction |

This fits naturally into two parts of our architecture.

### ERC-20 verification

Before admitting a token, determine whether the platform fee can realistically be exchanged for enough gas currency to sustain the round.

### Treasury management

After collecting platform fees, periodically convert accumulated tokens into the network's native currency.

```text
Platform Treasury
    ├── USDC
    ├── DAI
    ├── XYZ
    └── ABC
         │
    0x Swap API
         │
        ETH
         │
Ethereum Operating Wallet
```

We could continue using Circle for wallet management and submit validated swap transactions through its [contract execution API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-developer-transaction-contract-execution). We would need to test compatibility before enabling that integration.

## 4. Architectural recommendation

I would introduce an independent exchange provider abstraction alongside our existing wallet and network providers.

| Responsibility | Candidate provider |
|---|---|
| Wallet creation and management | Circle |
| Blockchain transaction execution | Circle |
| Token exchange quotes | 0x |
| Token exchange routing | 0x |
| Alternative exchange routing | Uniswap |
| Treasury management | 1F91D |

This would allow us to change exchange providers independently of wallet providers.

**I would also make the ability to obtain a viable exchange quote for the actual 3% platform fee a condition of automatic ERC-20 admission.** This directly supports our self-sustaining transaction principle.

---

# Verifying Contribution Denominations and Platform Fees with the 0x Swap API

Yes. I would use the [0x Swap API](https://docs.0x.org/evm/0x-swap-api/guides/swap-tokens-with-0x-swap-api) to automate denomination eligibility using two independent economic checks.

## 1. Minimum contribution value

Use `GET /swap/allowance-holder/price` to determine how much USDC each proposed denomination could obtain on the same network.

Suppose we are verifying an ERC-20 token called XYZ.

| Denomination | Estimated USDC output | Meets 5 USDC minimum |
|---:|---:|:---:|
| 1 XYZ | 0.75 | ❌ |
| 2 XYZ | 1.50 | ❌ |
| 5 XYZ | 3.74 | ❌ |
| 10 XYZ | 7.48 | ✅ |
| 20 XYZ | 14.95 | ✅ |
| 50 XYZ | 37.32 | ✅ |
| 100 XYZ | 74.50 | ✅ |

*Illustrative quotes.*

In this case, **10 XYZ becomes the minimum eligible denomination**, subject to the remaining verification checks.

I would use the conservative `minBuyAmount` returned by 0x when evaluating the threshold and require `liquidityAvailable` to be true.

For six-decimal USDC, our comparison would be:

```go
minBuyAmount >= 5_000_000
```

## 2. Self-sustaining transaction verification

Next, determine whether the platform fee can cover the round's expenses using `GET /swap/allowance-holder/quote`.

For a 10 XYZ contribution on Ethereum:

```text
Contribution A       10 XYZ
Contribution B       10 XYZ
Total pool           20 XYZ

Platform fee        0.6 XYZ
                       │
                   0x Quote
                       │
                      ETH
```

Suppose we obtain these results.

| Measurement | Amount |
|---|---:|
| Platform fee exchange proceeds | 0.000180 ETH |
| Conversion expenses | 0.000020 ETH |
| Round transaction expenses | 0.000120 ETH |
| **Remaining platform revenue** | **0.000040 ETH** |

This denomination passes both economic checks.

## 3. Proposed verification algorithm

```text
Generate standard denominations
    │
    ├── 1, 2, 5, 10, 20, 50, 100 ...
    │
    ▼
Check contribution → USDC
    │
    ├── Below 5 USDC → Exclude
    │
    ▼
Check platform fee → Gas currency
    │
    ├── Insufficient proceeds → Exclude
    │
    ▼
Verify transfer and settlement compatibility
    │
    ▼
Eligible denomination
```

Neither economic check requires executing a swap.

## 4. How the two endpoints fit together

| | `/price` | `/quote` |
|---|---|---|
| Purpose | Indicative pricing | Executable swap quote |
| Minimum denomination screening | Yes | Optional confirmation |
| Preliminary platform fee screening | Yes | |
| Final platform fee verification | | Yes |
| Treasury conversion | | Yes |

I would use `/price` for periodic screening and request firm quotes only for candidates that pass preliminary checks. This follows [0x's documented distinction between indicative prices and firm quotes](https://docs.0x.org/evm/0x-swap-api/guides/swap-tokens-with-0x-swap-api).

## 5. One important consideration

I would retain an independent market price reference alongside 0x to guard against unreliable or manipulated liquidity. Also, a strict $5 USD minimum requires checking the USDC/USD exchange rate because USDC can deviate from its dollar peg.

For simplicity, I would define our initial minimum as **5 USDC per contributor**, consistent with [DENOMINATIONS.md](DENOMINATIONS.md).

Ultimately, our automatic admission policy would have two fundamental economic requirements:

- **Contribution viability:** Each contribution must have a realizable value of at least 5 USDC.
- **Platform viability:** The 3% maintenance fee must have sufficient realizable value to cover all platform-paid transaction expenses.

Both must pass independently for each denomination.
