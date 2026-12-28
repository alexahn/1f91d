# Automated ERC-20 Token Verification for 1F91D

I would build an **automated ERC-20 verification service** that evaluates a token before making it available for contributions, then periodically reevaluates it throughout its lifetime.

We can simulate complete rounds against an actual deployed token contract **without spending real money or broadcasting transactions to the blockchain.**

## 1. Verification pipeline

Suppose Alice requests registration of a previously unknown ERC-20 token called XYZ on Base.

```text
Token registration request
           │
           ▼
    Contract verification
           │
           ▼
    Provider verification
           │
           ▼
    Transfer simulation
           │
           ▼
    Settlement simulation
           │
           ▼
    Economic verification
           │
           ▼
    Quote the 3% platform fee
           │
           ▼
    Eligibility decision
           │
           ▼
    Continuous monitoring
```

Each stage would produce a recorded result that explains why a token passed, failed or requires manual review.

## 2. Contract verification

The first step is establishing what the token actually is.

Our Go service would query an Ethereum-compatible RPC endpoint.

| Method | Purpose |
|---|---|
| `eth_getCode` | Confirm a contract exists at the address |
| `name()` | Retrieve the token name |
| `symbol()` | Retrieve the ticker symbol |
| `decimals()` | Establish the base-unit precision |
| `totalSupply()` | Retrieve the reported supply |
| `balanceOf()` | Check balance-query compatibility |
| `eth_getStorageAt` | Inspect recognized proxy configurations |

We would additionally determine whether the implementation is known, whether its source code is verified and whether the contract can be upgraded.

Services such as [Sourcify](https://docs.sourcify.dev/docs/exact-match-vs-match/) can help establish whether published source code corresponds to deployed bytecode.

The [ERC-20 specification](https://eips.ethereum.org/EIPS/eip-20) makes certain metadata methods optional. We could require reliable decimal information as an additional 1F91D eligibility condition.

A successful result might look like this.

```json
{
  "symbol": "XYZ",
  "network": "eip155:8453",
  "decimals": 18,
  "contract_exists": true,
  "source_verified": true,
  "upgradeable": false,
  "balance_queries_supported": true,
  "status": "PASSED"
}
```

Source verification establishes code identity. It doesn't establish that the code is trustworthy.

## 3. Provider verification

We would determine whether Circle or another configured provider can administer the token.

Our existing [provider architecture](ARCHITECTURE1.md#selecting-and-pinning-a-provider) already anticipates most of these requirements.

- Wallet creation
- Token balance retrieval
- Deposit monitoring
- Outgoing transfers
- Transaction broadcasting
- Transaction confirmation
- Network fee estimation

Circle provides an [estimate transfer fee endpoint](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-transfer-estimate-fee) that accepts a token contract address.

We could use that alongside provider capability checks and independently verified blockchain data.

A successful fee estimate would be supporting evidence. We'd still need to establish that the provider can reliably execute and reconcile the payment.

## 4. Simulating actual transfers

We can use either of the following tools.

| Technology | Capability |
|---|---|
| [Anvil](https://www.getfoundry.sh/anvil/index.html) | Creates a local blockchain fork using existing blockchain state |
| [Geth `eth_simulateV1`](https://geth.ethereum.org/docs/interacting-with-geth/rpc/ns-eth) | Simulates multiple transactions and blocks without publishing them |

For example, a local fork of Base would allow us to evaluate XYZ's deployed contract against its state at a particular block.

We could provision simulated accounts with XYZ in that isolated environment and execute transfers between them.

```text
                 Simulated blockchain

    Alice                            Bob
   1,000 XYZ                      1,000 XYZ
       │                              │
       │ 100 XYZ              100 XYZ │
       └──────────────┬───────────────┘
                      ▼
                 Round Wallet
                   200 XYZ
```

For every transfer, we would verify the following conditions.

1. The transaction succeeds.
2. The contract's return value is compatible with our transfer adapter.
3. The sender's balance decreases by precisely the expected amount.
4. The recipient's balance increases by precisely the expected amount.
5. The expected `Transfer` event is emitted by the correct contract.
6. Gas consumption remains within our supported limits.

All calculations would use integer base units.

### Example of a transfer tax

Suppose XYZ charges a 2% transfer tax.

| Measurement | Expected | Actual |
|---|---:|---:|
| Alice's starting balance | 1,000 XYZ | 1,000 XYZ |
| Alice's ending balance | 900 XYZ | 900 XYZ |
| Round wallet balance | 100 XYZ | 98 XYZ |
| Transaction succeeded | Yes | Yes |
| Verification passed | Yes | **No** |

The blockchain transaction succeeded, but the token failed our settlement requirements.

We would reject the token under our current exact-contribution policy.

## 5. Simulating complete rounds

I would go considerably further than testing individual transfers. We should simulate every financial outcome supported by 1F91D.

Using our proposed 3% platform fee and 2% judge fee, suppose Alice and Bob contribute 100 XYZ each.

### Scenario A — Alice wins

| Recipient | Expected amount |
|---|---:|
| Alice | 190 XYZ |
| Platform | 6 XYZ |
| Judge | 4 XYZ |
| Remaining round balance | 0 XYZ |

### Scenario B — Bob wins

Repeat the same simulation with Bob receiving the award.

### Scenario C — Alice contributes, Bob fails to contribute

| Recipient | Expected amount |
|---|---:|
| Alice | 100 XYZ |
| Platform | 0 XYZ |
| Judge | 0 XYZ |
| Remaining round balance | 0 XYZ |

Repeat with Bob as the sole contributor.

### Scenario D — Both contribute and the round requires full refunds

If permitted by the signed dispute policy, verify that both contributors receive their original contributions in full.

### Scenario E — Delayed settlement

Advance simulated blockchain time and block production, then repeat settlement checks to identify certain time-dependent restrictions and balance changes.

### Why complete round simulation matters

Suppose XYZ restricts individual transfers to a maximum of 150 tokens.

| Operation | Amount | Result |
|---|---:|---|
| Alice deposits | 100 XYZ | Pass |
| Bob deposits | 100 XYZ | Pass |
| Platform fee | 6 XYZ | Pass |
| Judge fee | 4 XYZ | Pass |
| Winner's award | 190 XYZ | **Fail** |

We could successfully collect both contributions and subsequently discover that we cannot pay the winner.

**This is precisely the situation we want to identify before accepting a single real contribution.**

It also suggests that eligibility should sometimes be determined at the denomination level. A token might support a 50 XYZ contribution while failing at 100 XYZ.

## 6. Economic verification

Technical compatibility is only half the problem. We also need to establish whether the contributions have sufficient economic value.

I'd evaluate the following.

| Measurement | Purpose |
|---|---|
| Reference price | Determine approximate USDC value |
| Available liquidity | Establish whether the token can reasonably be exchanged |
| Trading volume | Establish market activity |
| Price history | Identify unstable or anomalous valuations |
| Price-source agreement | Identify unreliable pricing |
| Estimated liquidation value | Evaluate the realizable value of a contribution |
| Settlement costs | Determine whether the denomination is economical |

Check the value of the contribution and the cost of settling the round separately. Request quotes without signing, approving or executing any swaps.

For example, suppose 100 XYZ has a reported market value of 10 USDC.

| Measurement | Token A | Token B |
|---|---:|---:|
| Reported value | 10 USDC | 10 USDC |
| Estimated exchange proceeds | 9.97 USDC | 0.84 USDC |
| Minimum required | 5 USDC | 5 USDC |
| Contribution value check | Pass | Fail |

This gives us additional evidence of realizable value. Exchange quotes can themselves be unreliable, so we should consider liquidity, price history and independent references together. [Chainlink's market data guidance](https://docs.chain.link/data-feeds/selecting-data-feeds#liquidity-and-its-distribution) discusses these risks.

### Required exchange quote for automatic admission

**Automatically admit an ERC-20 contribution amount only when a fresh exchange quote shows that the 3% platform fee can cover the round's costs.** Apply this check separately to each network, token contract, payment provider route and contribution amount. Keep all contract, transfer, settlement, refund and valuation checks.

1. Compute the exact fee on both contributions using the [ruleset calculation](ARCHITECTURE3.md#templates-and-rulesets). For two 100 XYZ contributions, request a quote to sell **6 XYZ**. A price for one token, the whole contribution or a future batch of fees cannot establish viability.
2. Ask an approved [exchange provider](EXCHANGE.md) for a route from the verified token contract to the **native gas currency on the same network**. Require available liquidity, a minimum output after slippage and a validity deadline. Verify the pair, chain, exact input, treasury compatibility and consistency with independent market data. An indicative price alone is insufficient.
3. Express all costs in the gas currency's base units. Subtract approval, swap and other conversion expenses outside the quoted minimum exactly once. The remaining proceeds must cover wallet setup, monitoring, gas provisioning, consolidation, payouts and provider charges. Include sponsorship charges when applicable. Keep a separate reserve for full refunds, which earn no fee.

For example, the same 6 XYZ fee on Base could produce either result. These amounts are illustrative.

| Minimum ETH output | Additional conversion costs | Round costs | Decision |
|---:|---:|---:|---|
| 0.0012 ETH | 0.0002 ETH | 0.0010 ETH | Pass at break-even |
| 0.0011 ETH | 0.0002 ETH | 0.0010 ETH | Exclude this amount |

Missing, expired, mismatched or uneconomical quotes block automatic admission for the affected amount and route. Record the reason and retry transient failures. If no amount qualifies on any route, keep the token out of automatic admission. A [manual valuation](DENOMINATIONS.md#currencies-without-reliable-exchange-rates) alone cannot substitute for a quote. Any operator approval follows the separate review policy and still requires a funded settlement and refund plan.

Only the treasury may exchange earned fees after settlement. Preserve the [signed payouts and full refunds](FUNDING.md#self-sustaining-round-payouts) even if an exchange route later disappears.

## 7. Persisting verification results

The [Architecture 3 verification schema](ARCHITECTURE3.md#verification-evidence-and-eligible-routes) defines the current table and enforces quote evidence when a worker publishes an automatic pass. The initial table sketch below shows the relationship to `assets`.

```sql
CREATE TABLE asset_verifications (
    id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    asset_id            uuid NOT NULL REFERENCES assets,
    provider_asset_id   uuid NOT NULL,
    policy_version      integer NOT NULL,
    block_number        numeric(78, 0) NOT NULL,
    block_hash          text NOT NULL,
    contract_code_hash  text NOT NULL,
    implementation_hash text,
    status              text NOT NULL CHECK (
        status IN (
            'PENDING',
            'PASSED',
            'FAILED',
            'REVIEW_REQUIRED'
        )
    ),
    results             jsonb NOT NULL DEFAULT '{}',
    verified_at         timestamptz,
    expires_at          timestamptz,
    created_at          timestamptz NOT NULL DEFAULT now(),

    FOREIGN KEY (provider_asset_id, asset_id)
        REFERENCES provider_assets (id, asset_id)
);
```

The following excerpt shows the economic evidence for a hypothetical zero-decimal XYZ on Base. Store a quote under each approved share amount in `results.fee_quotes`. Keep the original provider response by reference. Amounts are integer strings in the respective assets' base units.

```json
{
  "fee_quotes": {
    "100": {
      "exchange": "fixture",
      "quote_id": "xyz-base-6",
      "network": "eip155:8453",
      "sell_token": "0x1111111111111111111111111111111111111111",
      "sell_units": "6",
      "buy_asset": "native",
      "min_out_units": "1200000000000000",
      "conversion_cost_units": "200000000000000",
      "round_cost_units": "1000000000000000",
      "quoted_at": "2026-12-27T12:00:00Z",
      "expires_at": "2026-12-27T12:01:00Z"
    }
  },
  "rejected_denominations": [
    {
      "amount": "50",
      "reason": "FEE_QUOTE_INSUFFICIENT"
    }
  ]
}
```

Keep `100` in the verification row's `eligible_denominations` only if every other check passes. Cap the verification expiry at the earliest deadline of all required checks, including each accepted quote. Refresh quotes asynchronously before expiry. Keep historical evidence for each decision.

## 8. Continuous monitoring

A token that passes verification today might become incompatible tomorrow.

For example, an administrator might upgrade its contract or change its transfer restrictions. Standard upgradeable proxy implementations can be monitored using [ERC-1967](https://eips.ethereum.org/EIPS/eip-1967), although custom proxy implementations require additional handling.

I'd initially consider the following monitoring schedule.

| Check | Suggested frequency |
|---|---|
| Market price and liquidity | Every 5–15 minutes for active assets |
| Platform fee quotes | Before expiry or immediately on material changes to liquidity, routing or costs |
| Contract and implementation changes | Every finalized block or monitored change |
| Full transfer and settlement simulation | Daily for active assets |
| Provider availability | Before round provisioning |
| Verification and quote freshness | Before creating or reusing an offer, admitting a seat, promoting a match and opening collection |
| Actual destination compatibility | Before opening funding |
| Actual transfer evidence | Every deposit and payout |

These are proposed starting intervals that we could adjust according to activity, cost and risk.

If only one amount or route fails, remove it from new admissions and retain independently verified alternatives. If the failure affects the entire token, take the following steps.

- Suspend new lobbies and admissions.
- Disable new ruleset generation for that asset.
- Identify affected rounds.
- Preserve existing financial obligations.
- Pause unsafe operations and reconcile outstanding funds.
- Resume eligibility only after successful reevaluation.

## 9. How much can we automate?

| Verification category | Automation feasibility |
|---|---|
| Contract identification | High |
| Token metadata | High |
| Exact transfer verification | High |
| Refund simulation | High |
| Award and fee simulation | High |
| Denomination generation | High |
| Provider compatibility | High, with integration testing |
| Market valuation | Moderate to high |
| Upgradeability assessment | Moderate |
| Future contract behavior | Cannot guarantee |
| Economic legitimacy | Cannot guarantee |

A deliberately malicious contract could behave differently depending on the addresses involved, transaction amounts, blockchain state or future administrative changes. It could also misrepresent balances and events.

Consequently, successful simulations establish compatibility under tested conditions. They cannot establish universal safety.

## 10. How I would structure the Go implementation

I'd introduce a verification package independent of the round lifecycle.

```text
internal/
├── payment/
│   ├── networks/
│   └── providers/
│
├── verification/
│   ├── service.go
│   ├── contract.go
│   ├── provider.go
│   ├── simulation.go
│   ├── settlement.go
│   ├── pricing.go
│   ├── liquidity.go
│   ├── eligibility.go
│   └── monitoring.go
│
└── denominations/
    └── generator.go
```

The verification service would run asynchronously using background workers. The lobby and matchmaking services would consult recorded eligibility results without having to execute blockchain simulations themselves.

## My recommendation

I'd establish three levels of asset admission.

| Classification | Admission policy |
|---|---|
| Established assets | Explicit approval and automated monitoring |
| New tokens with recognized, reviewed implementations | Automatic admission requires a [viable fee quote](#required-exchange-quote-for-automatic-admission) for every approved amount and route, alongside all other checks |
| Unknown, complex or unverifiable contracts | Automated screening followed by manual review |

Initially, I would require manual approval for unfamiliar contract implementations even when they pass every simulation. Over time, we could expand automatic admission as we establish a reliable library of reviewed implementations and verification policies.

**The objective should be to automate the verification of our financial requirements.** No set of simulations can prove that every arbitrary ERC-20 contract is safe.

That would allow 1F91D to accommodate a substantially larger ecosystem of currencies while retaining its existing requirements for equal contributions, exact awards, fee collection and full refunds.

## Simulating mainnet ERC-20 tokens with Anvil and Geth

**We can simulate transactions against mainnet blockchain state without requiring a testnet deployment of the token.**

This is particularly useful for 1F91D because many third-party ERC-20 tokens may have no corresponding testnet deployment.

### 1. Testnet vs. mainnet fork

| Feature | Public testnet | Local mainnet fork |
|---|---|---|
| Requires testnet contract address | Yes | No |
| Uses actual mainnet contract code | Not necessarily | Yes |
| Uses existing mainnet token balances | No | Yes, simulated copies |
| Requires real money for transactions | No | No |
| Requires testnet faucets | Sometimes | No |
| Transactions publicly visible | Yes | No |
| Can simulate arbitrary deployed ERC-20 tokens | Only those deployed there | Yes, subject to chain and simulator compatibility |
| Changes actual mainnet state | No | No |

### 2. How Anvil works

Suppose a collective wants to register XYZ, which exists exclusively on Base mainnet.

We could start Anvil using a Base mainnet RPC endpoint.

```bash
anvil --fork-url "$BASE_MAINNET_RPC_URL" \
      --fork-block-number "$BLOCK_NUMBER"
```

Anvil creates a local environment that retrieves blockchain state from the selected block as needed.

```text
          Base Mainnet
               │
               │ Read blockchain state
               ▼
          Local Anvil Fork
               │
       ┌───────┼───────┐
       ▼       ▼       ▼
     Alice    Bob    Round Wallet
       │       │       │
       └───────┴───────┘
          Simulated
          transactions
```

All simulated state changes remain local. We can discard the environment when verification finishes. See the [Anvil forking documentation](https://getfoundry.sh/anvil/forking/).

### 3. How would we obtain XYZ for simulation?

Anvil's default accounts have simulated native currency, but they don't automatically possess arbitrary ERC-20 tokens.

We can use existing token-holder balances within the isolated fork to provision our simulated participants, or establish controlled test balances where the token implementation is understood.

We don't need to purchase XYZ, obtain its issuer's cooperation or move anyone's real funds to simulate ordinary on-chain transfers.

### 4. How Geth differs

Geth provides an RPC method called [`eth_simulateV1`](https://geth.ethereum.org/docs/interacting-with-geth/rpc/ns-eth).

It allows us to simulate multiple sequential transactions and blocks against existing blockchain state without publishing them.

| Capability | Anvil | Geth simulation |
|---|---|---|
| Simulate deposits | Yes | Yes |
| Simulate awards | Yes | Yes |
| Simulate refunds | Yes | Yes |
| Simulate multiple blocks | Yes | Yes |
| Maintain an interactive local blockchain | Yes | State changes last only for the simulation request |
| Requires testnet information | No | No |

We would need a compatible node or RPC provider supporting the simulation method on the selected network.

### 5. What information would we actually need?

For reproducible automated token verification, we would need the following.

| Information | Required |
|---|---|
| Mainnet network identifier | Yes |
| Mainnet RPC endpoint | Yes |
| Mainnet token contract address | Yes |
| Token decimal precision | Yes |
| Reference block number and hash | Yes |
| Suitable simulated token balances | Yes |
| Testnet network identifier | No |
| Testnet contract address | No |
| Testnet token faucet | No |
| Mainnet private keys | No |

### 6. Do we still need testnets for 1F91D?

**Yes, for a different purpose.** I would retain our existing testing strategy and introduce mainnet forks as an additional testing layer.

| Testing layer | Purpose |
|---|---|
| Internal simulated provider | Business logic, concurrency and round lifecycle |
| Anvil mainnet forks | Actual ERC-20 contract behavior and settlement compatibility |
| Geth simulations | Automated transaction verification where supported |
| Public testnets | Circle API integration, wallet provisioning, broadcasting and transaction monitoring |
| Controlled mainnet testing | Final production validation where warranted |

A local fork cannot establish that Circle will successfully process a particular transaction through its production infrastructure.

For example, Base mainnet and Base Sepolia have different chain identifiers and USDC contract addresses. We still need those separate configurations when testing Circle itself. See the [Base network documentation](https://docs.base.org/get-started/connect-to-base) and [Circle token identifiers](https://developers.circle.com/wallets/tokens).

### Recommendation

I'd use **Anvil as our initial ERC-20 verification engine** because it allows us to simulate complete, stateful rounds in an isolated environment.

This means we could register a previously unknown ERC-20 token using its mainnet network and contract address, retrieve its metadata, simulate its behavior, and evaluate its eligibility without maintaining a corresponding testnet asset registry.

That considerably simplifies our proposed [open token registration architecture](DENOMINATIONS.md#open-erc-20-token-registration-and-on-demand-rulesets).

## How Anvil simulates custom ERC-20 transfer rules

**The ERC-20 token's transfer logic lives on the blockchain itself.** This is what makes simulation with Anvil possible.

Anvil doesn't need prior knowledge of XYZ's behavior. It retrieves and executes XYZ's actual deployed contract code.

### 1. Where does an ERC-20 token live?

When someone creates an ERC-20 token, they typically write a smart contract in Solidity, compile it into bytecode and deploy it to an Ethereum-compatible blockchain.

```text
Base Blockchain
│
├── USDC Contract
│   ├── Executable code
│   ├── Account balances
│   └── Transfer rules
│
├── XYZ Contract
│   ├── Executable code
│   ├── Account balances
│   └── Transfer rules
│
└── ABC Contract
    ├── Executable code
    ├── Account balances
    └── Transfer rules
```

Each contract has its own address, executable code and persistent state.

The blockchain's nodes execute that code whenever someone invokes a contract function. [Ethereum smart contract documentation](https://ethereum.org/en/developers/docs/smart-contracts/)

The token issuer doesn't need to operate a dedicated server to process ordinary transfers.

### 2. What does the ERC-20 standard enforce?

ERC-20 defines a common interface and expected behavior for fungible tokens.

| Function | Purpose |
|---|---|
| `totalSupply()` | Retrieve total supply |
| `balanceOf()` | Retrieve an account balance |
| `transfer()` | Transfer tokens |
| `approve()` | Authorize spending |
| `allowance()` | Retrieve authorized spending amount |
| `transferFrom()` | Transfer authorized tokens |

The standard also defines events such as `Transfer` and `Approval`.

However, Ethereum does not automatically certify or enforce ERC-20 compliance when a contract is deployed. Developers can introduce additional restrictions or implement functions incorrectly.

[Official ERC-20 specification](https://eips.ethereum.org/EIPS/eip-20)

### 3. How can two ERC-20 tokens behave differently?

Consider two hypothetical implementations of the same transfer function.

#### Token ABC — Ordinary transfers

```solidity
function transfer(address to, uint256 amount)
    public returns (bool)
{
    balances[msg.sender] -= amount;
    balances[to] += amount;

    emit Transfer(msg.sender, to, amount);

    return true;
}
```

#### Token XYZ — Restricted transfers

```solidity
function transfer(address to, uint256 amount)
    public returns (bool)
{
    require(amount <= maxTransferAmount);

    balances[msg.sender] -= amount;
    balances[to] += amount;

    emit Transfer(msg.sender, to, amount);

    return true;
}
```

Both expose the same function. XYZ imposes an additional transfer limit.

These are simplified illustrations of how contract behavior can differ.

### 4. How does Anvil know about that restriction?

**Anvil runs the Ethereum Virtual Machine (EVM) locally.**

When we fork Base mainnet, Anvil can retrieve the contract's deployed bytecode and associated state through an RPC endpoint.

```text
              Base Mainnet
                   │
                   │ Retrieve contract code
                   │ and blockchain state
                   ▼
             Local Anvil Fork
                   │
                   ▼
          Ethereum Virtual Machine
                   │
                   ▼
          Execute XYZ transfer()
                   │
           ┌───────┴───────┐
           ▼               ▼
       100 XYZ          190 XYZ
       Success          Rejected
```

Anvil doesn't need the original Solidity source code. It doesn't even need to understand why the transfer restriction exists. It simply executes the deployed instructions.

If XYZ has a maximum transfer amount of 150 tokens, our simulated 190-token award would fail because the contract itself rejects it.

[Anvil forking documentation](https://getfoundry.sh/anvil/forking/)

### 5. Could an ERC-20 issuer operate custom servers?

Absolutely. However, smart contracts cannot independently make ordinary HTTP requests to external servers during execution. Blockchain nodes must be able to reproduce the same transaction results deterministically.

External systems can still influence contract behavior through several mechanisms.

| Mechanism | Example |
|---|---|
| Administrative transactions | An issuer pauses transfers |
| Address restrictions | An issuer updates a blacklist |
| Oracles | An external service publishes prices on-chain |
| Contract upgrades | An administrator replaces the underlying implementation |
| External authorization | A transfer requires an issuer-provided signature |

[Ethereum oracle documentation](https://ethereum.org/en/developers/docs/oracles/)

Anvil can simulate the existing on-chain state of these mechanisms. It cannot predict future administrative decisions or automatically reproduce external services.

### 6. What can Anvil actually verify for 1F91D?

| Behavior | Can Anvil simulate it? |
|---|---|
| Existing transfer taxes | Yes |
| Existing maximum transfer limits | Yes |
| Current transfer restrictions | Yes |
| Current account balances | Yes |
| Contract-to-contract interactions | Yes, with compatible chain support |
| Current pause status | Yes |
| Award and refund execution | Yes, given the required inputs |
| Future administrative decisions | No |
| Future contract upgrades | No |
| External server availability | No |
| Circle's production infrastructure | No |

This is why continuous monitoring remains necessary.

The particularly useful insight for our architecture is that **we don't need to write an individual payment implementation for every ERC-20 token.** We can use a common ERC-20 adapter and execute each token's own contract to evaluate whether it satisfies our settlement requirements.
