# 1F91D · Architecture 5 · Implementation reference

Two contributors each propose a project, endorse the other project and agree to let one judge choose the winner. Each seat owes the same contribution in the same asset on the same network. A contributor or a third party can fund either seat. A winner who receives an award reports how the funds were used.

**Launch on 11 networks, including Bitcoin.** Use [BitGo for Bitcoin](#bitcoin-through-bitgo) and Circle Wallets for the other [10 networks](#network-coverage). Every round uses two independent wallets, one per seat. Both providers broadcast transactions. [Signing-only networks](#signing-only-networks) remain disabled. Any fungible currency on a launch network can enter discovery. New agreements require a verified active CoinGecko listing under the [currency policy](#listing-and-price-identity).

**Collection opening is the final economic admission check.** Require the 3% maintenance fee to cover expected costs and test both winners and all refund paths. New account-network agreements use [transaction cost recovery](#transaction-cost-recovery) for unexpectedly expensive operations. Each contributor explicitly accepts the $4 allowance per transaction, deductions and permanent assignment of skipped balances to the platform. Prior agreements retain their signed amounts. Bitcoin keeps its separate [miner fee policy](#bitcoin-miner-fees).

**Account for every incoming transfer.** Only two qualifying deposits can form a winning pool. Without a timely decision, process both refunds. Handle early, excess, duplicate and late deposits separately, including on cancelled rounds. Require verified payment evidence or an explicit signed disposition for each amount. Closing a round alone never extinguishes an obligation.

**Settlement and cost reporting have separate completion rules.** Once all pool transfers are verified or permanently skipped, allow up to 24 hours by default for missing execution costs. In the absence of a review hold, close with the recorded outcome even if some costs are still unknown. Continue reconciling them without reopening the round. Only [financially finalized rounds](#finalizing-a-round) can expand [currency capacity](#currency-ramping) or supply [cost history](#comparable-gas-history).

## Contents

| Implementing… | Start here | Related reference |
| --- | --- | --- |
| A first end-to-end round | [1. System design](#1-system-design) | [Delivery sequence](#delivery-sequence) · [Base walkthrough](#from-lobby-creation-to-collection) |
| Shutdown or crash recovery | [API and worker lifecycle](SHUTDOWN.md) | [Lost Circle response](CRASH_RECOVERY.md#circle-transfer-with-a-lost-response) · [API and database boundaries](CRASH_RECOVERY.md) · [Restart procedure](CRASH_RECOVERY.md#restart-procedure) |
| Deployment or a new chain | [2. Environments and networks](#2-environments-and-networks) | [Launch matrix](#network-coverage) · [BitGo](#bitcoin-through-bitgo) · [Signing-only networks](#signing-only-networks) · [Extensions](#adding-networks-and-currencies) · [Network rules](#network-specific-rules) · [Registry](#network-and-provider-registry) · [Fly deployment](#fly-deployment) · [Identifiers and seeds](#identifiers-and-seeds) |
| Proposals, judges and offers | [3. Agreements and identities](#3-agreements-and-identities) | [Targets](#proposal-progress) · [Subscriptions](#judges-and-subscriptions) · [Seat wallets](#one-independent-wallet-per-contributor-per-round) · [Keys and model revisions](#internal-judge-identities-and-models) |
| Matchmaking and deadlines | [4. Lifecycle](#4-lifecycle) | [Transition effects](#what-each-transition-commits) · [State and deadline table](#round-transitions-and-deadlines) · [Finalizing](#finalizing-a-round) · [Settling with skips](#settling-with-skips) · [Currency ramping](#currency-ramping) · [Departures](#departures-and-timeouts) · [Availability](#when-eligibility-changes) |
| A token or payment route | [5. Asset verification](#5-asset-verification) | [Standards](#verification-across-standards) · [Simulation](#reproducible-simulation) · [Monitoring](#monitoring-and-suspension) · [Selection](#selecting-and-pinning-a-provider) · [Policy versions](#independent-policy-versions) |
| A denomination or quote | [6. Pricing and admission](#6-pricing-and-admission) | [Listings](#listing-and-price-identity) · [Batches](#reference-price-schedule) · [Calculation](#evaluate-one-share-on-one-route) · [Expiry](#cache-expiry-and-reassessment) · [Services and workers](#services-and-workers) · [Slippage](#slippage-and-recoverability) |
| Gas and working capital | [7. Funding network costs](#7-funding-network-costs) | [Sponsorship](#circle-gas-station) · [Reservations](#reserve-before-spending) · [Direct funding](#direct-funding) · [Bitcoin fees](#bitcoin-miner-fees) · [Cost estimates](#estimating-a-round) · [History](#comparable-gas-history) · [Deferral](#scheduling-payouts-and-refunds) · [$4 policy](#transaction-cost-recovery) |
| A client or verifier | [8. Signed API](#8-signed-api) | [Envelope](#one-signed-command-format) · [Permissions](#public-status-and-restricted-reads) · [Fields](#signed-mutation-fields) · [Terms](#frozen-round-terms) · [Routes](#browse-join-and-review) |
| A command handler or worker | [9. Transactions and recovery](#9-transactions-and-recovery) | [AdvanceRound](#centralized-round-progression) · [Round worker](#scheduling-round-checks) · [Locks](#one-command-one-result) · [Promotion](#creating-a-round-and-opening-collection) · [Races](#which-request-wins) · [Retries](#durable-provider-operations) · [Future broadcasts](#application-broadcasts) |
| Payment notifications | [Webhook delivery](#webhook-delivery) | [Circle](#circle-wallet-notifications) · [BitGo](#bitgo-bitcoin-notifications) · [Acknowledgment](#acknowledgment-and-retries) · [Processing](#processing-notifications) · [Storage](#webhook-subscriptions-and-inbox) · [Recovery](#webhook-operations-and-recovery) · [Tests](#webhook-and-replay-tests) |
| Funds in a round | [10. Deposits and settlement](#10-deposits-and-settlement) | [Adapters](#network-and-provider-adapters) · [BTC settlement](#bitcoin-settlement) · [Finality](#collection-windows-and-finality) · [Shared discovery](#shared-transfer-discovery) · [Refunds](#deposit-attribution-and-refunds) · [Payouts](#award-settlement) · [Circle batches](#circle-payout-batch) · [Transfer resolution](#tracking-every-transfer) |
| Earned inventory | [11. Treasury](#11-treasury) | [Reservations and execution](#conversion-worker) · [Recovery](#conversion-recovery) · [Gasless swaps](#treasury-swap-execution) |
| Provider limits and earnings | [12. Operations and reporting](#12-operations-and-reporting) | [Usage](#count-every-attempt) · [Reconciliation](#reconciling-outbound-transactions) · [Provisional costs](#provisional-pool-costs) · [Billing](#expenses-and-reconciliation) · [Margin](#financial-reports) · [Incidents](#incident-response) |
| Storage or migrations | [13. PostgreSQL schema](#13-postgresql-schema) | [Indexes](#access-patterns-and-indexes) · [Actual cost](#cached-pool-cost) · [Retry schedule](#finalization-work) · [Financial guards](#guard-the-financial-transitions) · [Installation](#install-the-schema) |
| Release evidence | [14. Validation and rollout](#14-validation-and-rollout) | [Progression tests](#round-progression-and-finalization-tests) · [Lifecycle cases](#pairing-and-money-movement) · [Economic cases](#pricing-and-capacity-cases) · [Treasury cases](#treasury-and-reporting-cases) |

## 1. System design

### Reading the reference

The lifecycle and signed amounts are protocol rules. The initial release uses managed payment routes with sponsored gas, direct funding or Bitcoin miner fees deducted at settlement. It includes treasury conversion where required. Base USDC is the running example. Network coverage, currency listing, technical verification and current denomination eligibility are independent decisions. Provider limits and cost estimates are planning inputs to verify. The SQL specifies a fresh database. Go interfaces and transaction sketches describe responsibilities the implementation must supply.

A **share** or **denomination** is what one seat owes. The **pool** is two shares. A **payment route** binds an asset on one network to a wallet provider, account type and execution mode. In `managed` mode the provider submits transactions to the network. Key custody and the party providing the first signature are separate decisions. In the future `application` mode Circle signs and the service submits the signed transaction to a blockchain node. This submission is called broadcasting. A **route policy** selects how it settles and pays costs. An **exchange route** describes a potential sale of an exact amount. A **verification** records technical compatibility. An **assessment** decides whether one share on a specific payment route is currently affordable and sufficiently liquid.

### A round in numbers

For this example use Circle-issued USDC on Base, with Base Sepolia as its development counterpart. Use two fresh Circle developer-controlled smart contract accounts (SCAs), each starting with zero ETH. Each contributor signs both seats' destinations and the common agreement. Payment instructions become actionable only after the second signature and final admission commit.

```text
Alice or sponsor ── 5 USDC ──► seat 1 wallet A
Bob or sponsor   ── 5 USDC ──► seat 2 wallet B

Two qualifying deposits and a signed decision
    1. B ── 5 USDC ──► A   wait for finality
    2. A executes one batch
       ├── 9.50 USDC ──► winning proposal's award address
       ├── 0.30 USDC ──► maintenance treasury
       └── 0.20 USDC ──► judge's frozen payment destination

Only B funded by the cutoff, after both scans are complete
    B ── 5 USDC ──► seat 2 refund address    no fees or consolidation
Both funded, no accepted decision before decide_by
    A ── 5 USDC ──► seat 1 refund address
    B ── 5 USDC ──► seat 2 refund address    no fees or consolidation
```

Funders pay to send their deposits. In this example each outgoing operation costs at most $4. The platform covers all of it. Gas sponsorship and third-party funding of a contribution are independent. This sponsored USDC route needs funded billing and can run without a standing ETH wallet or exchange calls. Other routes can require both operating funds and exchange support. It still needs pricing, transfer checks and reserves. On this [batched route](#circle-payout-batch), all three payouts confirm together. Only the 9.50 USDC award counts toward [proposal progress](#proposal-progress). A completed round never waits for a treasury sale.

### Boundaries and ownership

Build a service-oriented Go monolith. Use the same domain code for HTTP handlers, scheduled jobs, fixture runs and reconciliation. PostgreSQL is the durable source of truth for decisions and work. Providers and chains supply evidence about external effects. Give processes separate credentials and database permissions for each authority, even if they use the same binary.

```text
Public and signed API ──► proposals, judges, matchmaking, rounds
                                             │
Network readers and forks ──► verification   │     Wallet and payment workers
                                      │      │            │       │
                                      ▼      ▼            ▼       └─► isolated round signer
Listing, price and quote APIs ──► pricing ◄─► PostgreSQL ◄─┘
                                             │
                           ┌─────────────────┴──────────────────┐
                           ▼                                    ▼
                  Usage and financial reports         Confirmed maintenance
                                                                │
                                                                ▼
                                                     Isolated treasury worker
```

| Go package under `internal/` | Responsibility and boundary |
| --- | --- |
| `commands` | Render and verify versioned bytes. Supply signer and action to the domain handler, which checks permission. |
| `proposals`, `judges`, `matchmaking` | Own targets, revisions, assignments, matches and promotion into a new round. Lobby and review expiration end here. |
| `round` | Own [`AdvanceRound()`](#centralized-round-progression), the single place that evaluates an existing round, changes its state, checks financial completion and schedules follow-up work. Use one transaction for accepted commands, observations, progression, audit and durable work. |
| `denominations`, `verification` | Generate standard shares and test contract, provider and settlement behavior. Approve only the combinations actually tested. |
| `price`, `liquidity`, `gas` | Serve reference observations, size-specific exchange proceeds and comparable costs respectively. Each owns its cache and data adapters. |
| `admission` | Combine all three with technical evidence, costs, limits and policy. Publish time-limited eligibility with reasons and evidence IDs. |
| `cache`, `worker` | Provide process-local storage, coalesced refresh, singleton polling, concurrent job leases and fencing. |
| `exchange` | Normalize indicative prices and executable quotes. Keep exchange routing independent of custody and chain verification. |
| `webhooks` | Authenticate provider callbacks and commit them to the [PostgreSQL inbox](#webhook-subscriptions-and-inbox). Workers route verified notifications to the existing payment and treasury services. The HTTP handler has no spending or credit authority. |
| `payment` | Own wallet provisioning, budget checks, scans, evidence, submission and reconciliation. `networks/` interprets chain data. `providers/` manages wallet APIs. The round signer can fulfill committed instructions only. |
| `treasury` | Reconcile earned maintenance inventory, reserve receipts, authorize and verify conversions with separate keys. Never spend participant funds. |
| `usage`, `finance` | Instrument outbound transports, reconcile fees and invoices and project reports. A missing metric cannot stop a payment. |

The isolated round signer checks committed instructions before authorizing a provider operation. Circle holds the wallet keys, signs and broadcasts. For Bitcoin, 1F91D signs locally through BitGo Express. BitGo applies wallet policy, co-signs and broadcasts. The reconciliation worker checks finality independently in both cases. Treasury and operating wallets use separate credentials and spending authority. Contributor and judge signatures authorize application commands independently of wallet signatures.

A round handler may query a stored admission result inside a transaction. A scan, judgment, refund or payout after opening must be able to run with pricing and exchange services offline. A worker commits intent before making an external call and commits verified results after it. Assume the process can stop between any two steps.

### Decisions and records

| Decision | When | Durable record |
| --- | --- | --- |
| Which assets count toward a goal? | Publication | Signed revision, proposal targets and explicit group members |
| Which asset and exact share? | Offer resolution | Immutable ruleset and template |
| Which judge? | Before listing, rechecked at pairing and promotion | Signer, mode and selection on the lobby, then fixed assignment on the round |
| Whose proposals are under review? | Pairing | Match with two membership IDs and immutable revisions |
| Which payment route and cost funding method? | Second endorsement | Round, route policy, promotion assessment, reservation and two provisioning jobs |
| Where and when may funds move? | Freeze before authorization | Resolved instructions, common text and two authorization links |
| Is it safe to start taking money? | Second authorization | Final assessment on the round, budget reservation, preflight evidence, event and `collect_from` |
| Which provider events need attention? | Before acknowledging delivery | Approved subscription and durable `webhook_notifications` row, with independent recovery from shared history |
| Which funds count? | Network finality | Finalized transfers, classifications, deposits and continuous scan checkpoints |
| Which amounts became payable? | Decision, collection close, judging timeout or nonqualifying receipt | Exclusive pool outcome, per-transfer resolution, submissions and exact payouts |
| When is settlement terminal? | All pool steps resolved, then actual costs complete or collection of those costs times out | Outcome and skips determine `state`. `finished_at` records closure. |
| Can a round supply cost history? | Complete verified execution costs, including charged retries | `finalized` and `cached_pool_cost_usd`, subject to outcome, route and measurement checks |
| What did the platform earn and spend? | Confirmation, conversion and invoice reconciliation | Fee valuations, receipts, allocations, transaction expenses and provider adjustments |

### Delivery sequence

1. Install the schema on a clean database. Build the renderer, exact amount types, transaction helpers, adapters and deterministic clock and provider fixtures. Instrument HTTP from the first call.
2. Build and verify routes on [all 11 launch networks](#network-coverage). Exercise EVM and Solana through Circle. Use Bitcoin Testnet4 to prove [BitGo wallet provisioning](#bitcoin-through-bitgo), recovery, consolidation, net maintenance receipts, exact award and judge outputs and a net refund from either seat. Ship [webhook delivery](#webhook-delivery) and [shared transfer discovery](#shared-transfer-discovery) together. Test both timely notifications and complete provider silence.
3. Ship listing reconciliation, price and quote workers, treasury accounting and conversion with the initial deployment. Prove that a newly listed eligible currency can progress from discovery to a live denomination without an application release.
4. Run the [release checks](#release-gates) on each managed network. A missing required network blocks launch. An ineligible currency remains unavailable for new funding. Activate verified routes together. After launch isolate incidents to affected routes and preserve existing obligations. Defer the signing-only worker and application broadcast infrastructure until [expansion](#enabling-a-signing-only-network).

[Contents](#contents)

## 2. Environments and networks

### Deployment boundary

Use two application environments. Fixtures, fork tests and public testnet runs are development configurations. They do not require separate application environments or an `environments` table.

| Setting | Development | Production |
| --- | --- | --- |
| API and `DEPLOYMENT_ID` | `localhost:8080`, `development.1f91d` | `api.1f91d.com`, `1f91d.com` |
| `APP_ENV` / `NETWORK_ENV` | `development` / `testnet` | `production` / `mainnet` |
| Payment networks | Circle test networks, Bitcoin Testnet4, isolated forks and fixtures | The 10 managed Circle mainnets and Bitcoin mainnet through BitGo |
| Assets and costs | Exact test currencies, simulated listings and prices, test gas | Verified listed currencies, actual gas and billing per network |
| Wallet and chain providers | Circle testnet, BitGo test environment with isolated Express, fixtures and chain readers | Circle and BitGo production accounts, private BitGo Express signer and approved read-only chain access |
| Pricing and exchange | Fixtures, explicitly labeled read-only market probes, isolated local execution | Approved live sources, execution by treasury only |
| Storage and authority | Local PostgreSQL, test keys, test wallets and webhook endpoints | Separate PostgreSQL, keys, credentials, endpoints, operating funds and treasury |

Supply `DATABASE_URL`, the network and provider registry, secret references such as `CIRCLE_API_KEY`, isolated BitGo signing configuration and independent adapter settings at startup. Check the deployment, database identity, network registry, RPC chain ID or genesis, provider account, issuer contract, decimals, policy versions and destination ownership against the configured environment. Fail startup or keep the affected route disabled on mismatch. Never infer a mainnet contract from testnet. Production rejects test assets, fixture prices and simulated payment or market evidence. A reviewed fork test can establish technical behavior only. Test activity cannot enter production progress, reputation, reports or inventory.

Development cannot sign or broadcast on public mainnet. An isolated fork may read mainnet state with a read-only upstream and local accounts. Restrict writes to its local RPC and isolate its database. Forked addresses have simulated balances after the snapshot. Circle does not observe local mutations or emit public callbacks for them. Development may read real listing and exchange data in a separate namespace. Any simulated relationship between those prices and test tokens must be explicit. Never import a production key or send a replayable transaction to a public endpoint.

Provider names, endpoints, limits and prices below are integration targets or planning inputs. Verify them for the actual account and environment before activation. Keep plan limits, fee rates and spending caps in configuration. All economic numbers in worked examples are illustrative unless specified as protocol amounts or initial policy settings.

### Fly deployment

For a development or Testnet4 prototype, run two containers on one Fly Machine with a separate persistent PostgreSQL service. Share the Machine network. Publish only the Go listener on `0.0.0.0:8080` through HTTPS. Bind the official BitGo Express image to loopback. Resolve and pin tested image digests, check the Express CLI and use a Compose-capable Fly CLI (planning minimum v0.3.152). One supervised image containing Go, Node and Express is also workable for local testing. Two images allow independent upgrades.

Example Compose input for the test environment, with the image supplied by the release job.

```yaml
services:
  platform:
    build: .
    ports: ["8080:8080"]
    environment:
      BITGO_EXPRESS_URL: http://127.0.0.1:3080
  bitgo-express:
    image: ${BITGO_EXPRESS_IMAGE}
    command: ["--bind", "127.0.0.1", "--env", "test"]
```

Corresponding Fly settings for a single test Machine (`fly deploy --ha=false`). Treat region and sizing as load test inputs.

```toml
primary_region = "sjc"
kill_signal = "SIGTERM"
kill_timeout = 30
[build.compose]
[http_service]
internal_port = 8080
force_https = true
auto_stop_machines = "off"
auto_start_machines = true
[[vm]]
size = "shared-cpu-1x"
memory = "1gb"
```

Keep round, discovery, payment, reconciliation and monitoring workers running independently of HTTP demand. Test cold starts, Express restarts, lease takeover and recovery with PostgreSQL intact. A single Machine has downtime on failure. Check dependency readiness before claiming affected jobs and keep scanning when signing is unavailable.

Forward `SIGTERM` and `SIGINT` to the Go process. Give its [shared HTTP and worker drain](SHUTDOWN.md) less time than the platform allows. The example reserves 30 seconds for a 25-second drain. Prepare for earlier termination at every [external operation boundary](CRASH_RECOVERY.md).

**Production isolation.** Assume every container on a Machine and every Machine in an app can see that app's Fly Secrets. Before real Bitcoin deposits, place the typed Bitcoin signer and loopback Express in their own private Fly app with independently managed credentials. Allow only authenticated private calls, restrict egress and allocate static outbound IPs per region for BitGo token allowlisting. Test failover against the allowlist. Separate the judge signer, inference workers, API, wallet signers and treasury by secret scope. The judge signer alone receives its seed encryption keys. Never share a signing secret through the public app or bake it into an image. Keep databases, backups, apps and provider accounts separate by environment.

### Configuration checklist

Keep these decisions explicit for each deployment. An example cost or deadline in this document is not evidence of live capacity. Record the effective configuration version with each admission and retain access to earlier versions.

| Scope | Configure and verify before enabling it |
| --- | --- |
| Deployment | Database and environment identity, signing deployment, enabled verifiers, canonical encodings, time source, API and webhook credentials, role grants and redaction |
| Round processing | Due-round poll interval and batch size, review intervals, reconciliation leases, provider budgets, [expense retry interval, timeout and maximum exponent](#finalization-work), backlog and age alerts |
| Notifications | HTTPS callback origins per environment, provider account and subscription IDs, allowed topics, key references, supported networks and assets, request bounds, inbox leases, retry delays, replay intervals, source partitions, lag alarms and retention |
| Network and asset | Chain or genesis ID, finality and collection window, independently checked RPC history, issuer and address, decimals, token program where needed, output limits, USDC reference, valuation mode and local treasury destination |
| Payment route | Execution mode (`managed` at launch), provider account, wallet type, token mapping, priority, settlement method, payout batching, sponsorship policy, direct funding source or Bitcoin deduction policy, limit scopes, first-use and refund estimates, maximum operation cost and recovery procedure |
| Bitcoin | BitGo enterprise and coin, private Express endpoint, signing and recovery references, permitted scripts, depth, block window, satoshi limits, award and refund miner fee caps, batching capability and outpoint reservations |
| Market policy | Listing policy, mapping revision, permitted price sources, freshness and peg limits, effective floor, recoverability and slippage, cost margin, assessment expiry, provider budgets and account reset times |
| Agreement | Template version, judge criteria, dispute and refund terms, partial project funding, timers, judge subscription offers by exact asset |
| Treasury | Wallet authority, signer restrictions, allowed assets, spenders and execution targets, minimum batch value, age and exposure limits, trade cap, net proceeds test and release controls |

Use configuration for secrets and operational limits. Use immutable or versioned registry records for identities and agreement choices. Store a reference to a retained, non-secret configuration snapshot in `route_policies.config_ref`. A missing required value closes that route to new work. Restore the original configuration to recover existing obligations.

### Network coverage

The launch manifest covers **11 networks**. The nine EVM networks and Solana use Circle Wallets for developer-controlled accounts. Bitcoin uses BitGo self-custody multisignature wallets. For transfers, the service records a durable operation ID, wallet, currency, destination and amount. The provider handles broadcast and reports status. The service checks actual effects, reconciles balances, scans deposits and verifies finality. Contributors and other payers submit their own deposits.

Check each provider's capabilities and account terms at release. Require a tested account, a verified fee policy, balance and transfer history, a complete round and both refund paths on the corresponding test network, plus read-only production checks. Independently verify issuer deployments by chain and contract or mint before choosing a USDC reference. A token listing or a shared EVM address cannot activate another network.

| Network | Production code | Development code | Native fees | Launch execution |
| --- | --- | --- | --- | --- |
| Ethereum | `ETH` | `ETH-SEPOLIA` | ETH | Managed EVM (`eip155:1`) |
| Polygon PoS | `MATIC` | `MATIC-AMOY` | POL | Managed EVM (`eip155:137`) |
| Base | `BASE` | `BASE-SEPOLIA` | ETH | Managed EVM (`eip155:8453`) |
| Avalanche C-Chain | `AVAX` | `AVAX-FUJI` | AVAX | Managed EVM (`eip155:43114`) |
| Optimism | `OP` | `OP-SEPOLIA` | ETH | Managed EVM (`eip155:10`) |
| Monad | `MONAD` | `MONAD-TESTNET` | MON | Managed EVM (`eip155:143`) |
| Unichain | `UNI` | `UNI-SEPOLIA` | ETH | Managed EVM (`eip155:130`) |
| Arbitrum One | `ARB` | `ARB-SEPOLIA` | ETH | Managed EVM (`eip155:42161`) |
| Arc | `ARC` | `ARC-TESTNET` | USDC | Managed EVM (`eip155:5042`), one underlying USDC balance |
| Solana | `SOL` | `SOL-DEVNET` | SOL | Managed transfers, externally owned account (EOA) |
| Bitcoin | `btc` | `tbtc4` (Testnet4) | BTC | BitGo Express signs locally, BitGo co-signs and broadcasts |

**Aptos is excluded** because the 0x Swap API does not support swaps on Aptos, even though Circle Wallets supports transfers there.

**Circle routes.** On the nine named EVM chains support both sponsored SCAs and directly funded EOAs. Use an EOA for native transfers when the verifier requires a top-level movement. Solana uses its own account and token rules. Check each operation against the Gas Station matrix. Validated direct funding remains available as a distinct route. Never assume sponsorship follows from wallet support.

**Exchange coverage.** The nine named EVM networks are candidates for Circle Wallets, Gas Station, 0x Swap and 0x Gasless together. Test the intersection for the actual asset, account, operation, plan and environment. Treat transfer sponsorship, contract execution sponsorship, typed signing and trade acceptance as separate capabilities. Solana has a separate 0x Solana Swap integration with a designated fee payer for sponsored swaps. It cannot use EVM Gasless. BTC uses benchmark valuation and retains BTC. NEAR needs another exchange integration.

Generic EVM candidates for later evaluation include Berachain (80094), BNB Smart Chain (56), Elysium (99901), HyperEVM (999), Ink (57073), Linea (59144), Mantle (5000), Plasma (9745), Robinhood (4663), Scroll (534352), Sonic (146), Tempo (4217), World Chain (480) and X Layer (196). Check both swap APIs independently, especially Linea where the planning matrix covers Swap only. Exchange coverage grants no wallet or broadcast capability.

**Deployment checks.** Require `execution_mode = managed` on each enabled provider mapping and `allow_application_broadcasts = false` in the [execution policy](#network-and-provider-registry). Verify each chain fingerprint, environment, provider code and account type against the manifest. Reject signing-only codes labeled as managed. Launch needs provider submission APIs and read-only chain access. Bitcoin additionally needs private signing infrastructure. Only the providers broadcast to the public networks.

### Bitcoin through BitGo

Use the `bitgo` adapter behind [the same provider interface](#network-and-provider-adapters). Pin the following settings per environment. They describe the initial route, with future providers selectable through the registry.

| Setting | Development | Production |
| --- | --- | --- |
| Network and BitGo coin | `bitcoin:testnet4`, `tbtc4` | `bitcoin:mainnet`, `btc` |
| Provider environment | BitGo Test with dedicated test enterprise, tokens and keys | BitGo production with separate enterprise, credentials and keys |
| Native asset | Test BTC, simulated listing and prices | BTC, verified native CoinGecko ID `bitcoin` |
| Amounts and evidence | Satoshis, 8 decimals, `btc_output` | Same units, independent mainnet evidence |
| Route | `hot_multisig_2_of_3`, `managed`, `deduct`, `consolidate` | Same settings after [release checks](#release-gates) |
| Treasury | Test BTC target and test USDC benchmark | BTC target and verified USDC valuation benchmark |

**Signing boundary.** Run BitGo Express behind the isolated signing service. A local development instance can listen on `127.0.0.1:3080`. In production run the signer and Express privately with authenticated service access, restricted egress and no public listener. Pin the Express version. Expose only typed wallet and payment operations to Go. Verify the caller, environment, enterprise, wallet, round state, lease generation and approved spend before invoking Express. Keep withdrawal credentials and passphrases out of API workers, database rows, logs and traces.

**Custody.** Use a separate on-chain 2-of-3 key set for each wallet. The service controls the user key. Hold its encrypted material and unlocking secrets in restricted signing infrastructure. Keep the independent backup key and verified recovery package offline under separate control. BitGo holds the third key. Normal spending uses the user and BitGo keys. Verify recovery using the user and backup keys on isolated test funds. Treat emergency recovery as a separately authorized incident with a full balance and outpoint reconciliation. An outage never triggers automatic alternate signing or a second spend.

**Provisioning.** Follow the wallet generation and address registration workflows once per seat. These paths use the environment's coin code.

1. Commit the two wallet UUIDs, provisioning jobs and address operations under the round lock. For each job use its own stable wallet label derived from the deployment and wallet UUID. Invoke `POST /api/v2/{coin}/wallet/generate` through Express with the enterprise, `type=hot`, `multisigType=onchain` and secrets supplied by the signer. Never share a wallet or key set between seats or rounds.
2. Secure the generation response before acknowledging success. Verify independent recovery material and save the BitGo wallet ID in `wallet_provisioning.provider_ref` with [opaque key references](#wallets-and-provisioning). Use a separate secure record per wallet. Do not expose recovery material in the application API.
3. Request a registered address with `POST /api/v2/{coin}/wallet/{walletId}/address`. Verify network, script type, derivation and wallet ownership. Store the derivation reference, canonical address and verified script evidence. Check both provider IDs and receiving scripts are distinct. Require a working contiguous scan, [fee and output checks](#bitcoin-miner-fees) and both complete wallets before authorizing payment.
4. Treat generation and address timeouts as unknown outcomes. Reconcile the original operation with the enterprise wallet list, key records, registered addresses and derivation metadata. A descriptive label is only a lookup aid. If identity or recovery is uncertain, hold the job, expose no funding instructions and reconcile any orphaned wallets. Keep monitoring a partially provisioned pair after cancellation.

Contributors or third parties can pay from existing Bitcoin wallets without a BitGo account. Both contributors sign the [same common terms](#bitcoin-example), including the funding scripts' canonical addresses, award and refund addresses, height range, confirmations, settlement method, fee deductions, limits and refund batching permission. Never use the BIP-322 identity or a transaction input as an implicit refund address.

### Signing-only networks

The following Circle integrations are reserved for [later activation](#enabling-a-signing-only-network). Their signing APIs return signed transactions. The service would have to broadcast them, monitor their status, query balances and recover uncertain submissions.

| Future integration | Production code | Development code | Required extension |
| --- | --- | --- | --- |
| NEAR | `NEAR` | `NEAR-TESTNET` | NEAR account and access key setup, direct fees, receipt tracking and NEP-141 support |
| Other EVM chains | `EVM` | `EVM-TESTNET` | EOA signing, direct gas, per-chain nonce handling and transaction submission |

At launch leave these networks and provider mappings absent or disabled. Do not provision wallets, issue deposit instructions, reserve gas, run live price or exchange jobs, or open subscriptions for them. The schema retains the adapter definitions and [broadcast journal](#broadcast-attempts) for future use. They require no running worker or credentials. Adding a new managed Circle network uses the [normal registration process](#adding-networks-and-currencies) independently of this extension.

### Adding networks and currencies

The data model separates four questions. Keep these states visible independently in discovery and operations. A failure in one currency must not hide an otherwise supported network.

| Question | Authority | Effect |
| --- | --- | --- |
| Can we operate this network? | Family adapter, verified chain identity and complete provider route | Enables currency discovery and network operations |
| Which currency is this? | Network and canonical native or issued asset identifier | Establishes precision, evidence and transfer rules |
| May this currency enter new agreements? | Active listing policy and technical verification on a particular route | Excludes uncertain, delisted and unsupported assets at launch |
| Can we accept this amount now? | Current per-share economics, compatible destinations and capacity | Controls the [entry gate](#when-eligibility-changes) through collection opening |

Use these extension points for **any network and any fungible currency**. The initial inventory comes from the active catalog, verified network mappings, provider discovery and signed requests. Circle token IDs are provider metadata. Seed discovery with native assets including BTC, issuer-confirmed USDC where available, and EURC on Ethereum, Avalanche, Base and Solana where verified. Apply the same process to all other listed currencies. Reconcile each complete catalog refresh against the network registry, queue new matches and continue accepting signed discovery requests. Prioritize active demand without excluding currencies by symbol or provider token list. A currency must permit equal fungible shares and exact disbursement. Unique collectibles do not satisfy that contract.

1. **Another chain in an existing family.** Register its canonical network ID, environment, adapter and endpoints, wallet code and execution mode, finality settings, native fee currency, pricing mapping, treasury target and budget. Validate it with that family's conformance suite. No matchmaking change is needed.
2. **Another currency using a known standard.** Resolve its exact on-chain identity, verify the listing, discover or configure provider metadata, verify transfers, review risk and publish eligible amounts. The same path handles a newly listed token without a symbol switch, migration or redeployment. Keep unavailable assets in the registry for observation and history.
3. **Another standard or network family.** Register its [family and standard](#network-and-provider-registry) and provide the code for canonical identifiers, provisioning, transfer construction, fees, chain observation, finality, replay-safe reconciliation and settlement verification. Register a market source, supported exchange and treasury execution as applicable. Reuse existing time or position windows and settlement methods where they fit. New payment semantics require explicit versioning and tests. Never silently default to EVM behavior.
4. **An unlisted currency later.** Enable the [separate listing policy](#listing-and-price-identity) with a verified alternative reference. No changes to identity, rounds, signatures or settlement arithmetic are required.

Bitcoin is the launch implementation of the UTXO model. New networks can reuse its outpoint and confirmation rules when they have the same semantics. Networks sharing a symbol or issuer still own separate balances.

### Identifiers and seeds

| Identifier | Scope and use |
| --- | --- |
| `networks.id`, `assets.id` | Internal UUIDs used in foreign keys, caches and work. One asset identifies one network. |
| `networks.identifier` | Stable application spelling in APIs and signed messages, such as `bitcoin:mainnet` or `solana:mainnet`. |
| `networks.caip2` | Interoperability key `namespace:reference`. Examples are `eip155:8453`, `bip122:000000000019d6689c085ae165831e93` and `solana:5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp`. |
| `assets.caip19` | Network CAIP-2 plus `/asset_namespace:asset_reference`. Examples are `eip155:1/slip44:60` for ETH and `eip155:8453/erc20:0x833589fcd6edb6e08f4c7c32d4f71b54bda02913` for Base USDC in normalized storage form. |
| Provider or market identifiers | Circle chain code and optional token UUID, BitGo coin, CoinGecko platform and coin ID, GeckoTerminal network code. Resolve through verified mappings only. |
| Economic grouping | Use explicit member assets when a proposal treats several representations as one currency. Keep symbols, issuer, bridge, underlying and grouping metadata out of payment identity. |

Pin the canonicalization profile for each family and standard. Parse the namespace, derive the reference from registered chain data and reconstruct the asset ID from the verified locator. Reject discrepancies and aliases. Compare decimal EIP-155 IDs with RPC `eth_chainId` converted from hex, validate EVM addresses then normalize to lowercase, preserve Solana base58 and verify the first 32 characters of `getGenesisHash` for the Solana reference. Verify Bitcoin's genesis hash and its first 32 display hex characters. Pin the full genesis value independently where applicable. Testnets have their own rows. For SPL use the mint, for a native coin its registered native namespace and reference. Validate the namespace rules before adding a new standard.

**Bootstrapping.** Keep a single ordered history of numbered Go migrations in `migrations/`. For example create families, standards and networks, seed networks, create and seed assets, then providers, provider mappings and expected market mappings in dependency order. Execute parameterized SQL under a migration lock. Record the version and checksum once in the same transaction as its changes. Reject edits to applied versions. Use the same sequence and schema in both deployments.

1. Read `APP_ENV`, `NETWORK_ENV` and `DEPLOYMENT_ID` explicitly. Check the allowed pair and deployment against the target database identity before any pending migration. Bind a fresh database once. Refuse a missing, unknown or conflicting identity. Changing an environment variable cannot switch a populated database.
2. Assign each UUID seed a named Go constant at authoring time. For example use distinct constants for Ethereum mainnet, its ETH asset, Sepolia and its ETH asset. Select the correct set in Go. Pass explicit IDs to dependent inserts. Use random UUID defaults for runtime discoveries. Avoid symbol lookups, a second JSON registry and a parallel seed command.
3. Seed all supported networks, native currencies, curated assets such as issuer-confirmed USDC, providers, expected codes and CoinGecko mappings. Keep routes disabled, capabilities unproved and `verified_at` null until verified. Retain reviewed technical artifact references. Do no live API work in migrations. A later numbered migration adds a network or corrects static data without reusing identities.
4. Production workers reconcile mappings, validate technical evidence and observe market and operational conditions. Dynamic tokens use the same database and gates without waiting for a release. Credentials stay in secrets. Fixtures and market observations never become production seed data.

**One address, several interfaces.** Keep native `token_address` null. The exchange placeholder `0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee` belongs only in adapter requests. Map Polygon's POL system interface `0x0000000000000000000000000000000000001010` to native POL. Arc uses the single six-decimal USDC interface `0x3600000000000000000000000000000000000000` for payments and a native gas alias. Apply the [Arc unit conversion](#network-specific-rules). Neither interface creates a second balance. WETH, WAVAX, WPOL, WBTC and wrapped SOL are separately transferable assets and follow token rules.

[Contents](#contents)

## 3. Agreements and identities

### The ruleset selects the asset

Each `asset_id` identifies an immutable network, asset type and canonical currency identifier. The wire field `token_address` holds a contract, mint, issuer-qualified asset key or other adapter-defined locator. Null denotes the canonical native coin. For a network with several native denominations use a separate registered standard with a denomination locator for each additional currency. Namespace compound identifiers to avoid collisions and reject ambiguous aliases. A symbol is a display label. A network has a stable identifier such as `eip155:8453`, an environment and an adapter family. A provider has separate mappings for its chain codes, account types and token IDs. For example, a Polygon PoS payment uses network `eip155:137`, the approved token contract and a base-unit amount. The Circle adapter translates that network to `MATIC`. A second provider can have a different code for the identical asset.

Before a lobby opens, resolve its ruleset. Both seats, deposits, award, maintenance fee, judge fee and refund must use that exact asset. Alice paying USDC on Ethereum and Bob paying USDC on Polygon cannot fund a single round. Even the same address on a second EVM network is a different destination. No bridge, exchange rate or mixed pool is implied by grouping progress.

Use integer base units throughout. Funders cover their own sending fees and deliver the exact share. 1F91D pays wallet setup and provider charges. On account networks it advances gas and pays rent. Apply [signed cost recovery](#transaction-cost-recovery) only to the covered network costs. On Bitcoin the winner and judge receive their full allocations. Pay the platform the remainder of its gross maintenance allocation after both settlement transactions. Return each BTC deposit less only its authorized refund transaction cost. See [Bitcoin miner fees](#bitcoin-miner-fees) for the arithmetic and the two-refund case. Operating reserves never count toward a seat or proposal.

### Standard shares and rulesets

For a share of `S` base units the pool is `2S`. Require `S` divisible by 50, so `k = S / 50` is an integer. The award, gross maintenance and judge allocations are `95k`, `3k` and `2k`. Their sum is exactly `2S`. Use checked integer or arbitrary precision arithmetic through generation, rendering and validation. Record the verified integer limit in `asset_admissions.maximum_units`. Bound the entire pool by that limit and each transfer by the applicable chain, asset, account and provider limits. Check all intermediates before converting to a provider type. Verify precision per currency, including zero-decimal and high-precision tokens. The database stores exact integers independently of the machine word size used by a particular adapter. Never round a payout.

In the `internal/denominations` package enumerate 1, 2 and 5 times powers of ten in the asset's own units, including fractions. The next scale begins at 10. Keep only exactly representable integer base units within network limits, divisible by 50, above or equal to the configured minimum and viable for every output. For six-decimal USDC with a 5 USDC floor, the first choices are `5000000`, `10000000`, `20000000`, `50000000` and `100000000`. A different network can start higher.

Accept an existing eligible `ruleset_id` or an exact `(ruleset_template_id, asset_id, share_units)` request. Apply the same server checks to both paths. For every asset require a fresh pass for this share on at least one enabled route before either creating or reusing a ruleset. Only the service creates rulesets. Insert on demand with `ON CONFLICT DO NOTHING`, then read the unique row in a new statement. A changed floor is applied when opening a lobby. Existing offers keep their amount but must still pass current safety and viability checks at each admission. Issue a new template ID for changed settlement policy or treasury routing, preserving all historical offers.

A template fixes criteria, dispute and refund policy, partial project funding and the split. The judge stays outside the ruleset. When partial project funding is disabled the net award must cover each project's applicable target. A v8 award can fall to zero, so offer it only where partial project funding is accepted. Each seat still owes one full share. The current economic floor applies to admission, including when the offer already exists.

### Proposal progress

A proposal can use independent targets, an optional shared target, or a combination across disjoint sets of assets. The owner signs the exact accepted asset IDs in all cases. A lobby checks for a row in `proposal_targets` matching its exact asset. A group alone never grants admission.

* **Independent target.** Track confirmed awards by `(proposal_id, asset_id)` across revisions. ETH, BTC and two USDC deployments can each have separate goals.
* **Shared target.** An `asset_group` lists approved equivalents with the same environment and decimals. Publish the target once and choose a fixed subset of group members. Sum only confirmed awards for those members. Exclude lookalike tokens, bridged variants without explicit approval, testnet funds from mainnet goals and alternate views of the same balance.

For example, a 1,000 USDC goal may accept four specific Circle-issued tokens. Four wins in separate rounds can complete it.

| Accepted asset | Contribution per seat | Confirmed award |
| --- | ---: | ---: |
| USDC on Ethereum | 500 USDC | 950.00 USDC |
| USDC on Arbitrum | 10 USDC | 19.00 USDC |
| USDC on Polygon | 10 USDC | 19.00 USDC |
| USDC on Solana | 10 USDC | 19.00 USDC |
| **Shared progress** | | **1,007.00 of 1,000.00 USDC** |

Show zeros for accepted assets without awards. Count only verified net units and clamp remaining need at zero. Show the target and remaining amount once for the group. A later registry expansion cannot change an existing proposal. Never combine unrelated goals into one completion percentage.

### Judges and subscriptions

A judge has a stable signing identity and a profile. Only an operator may register an `internal` judge. Internal judges use a service worker, pay no subscription and receive their 2% at the ruleset's platform treasury destination, including the same token account where applicable. External judges run independently, sign their own decisions and choose their payout wallets. Keep both fee records even when their recipients coincide.

An external judge's first subscription request allocates a dedicated collection wallet on the configured subscription asset. A pending `judge_subscriptions` row binds the payment window, exact amount and receiving address. The initial example is 5 USDC for 720 hours on one configured network. Subscription currency is independent of the assets a judge accepts for compensation. [Renewal processing](#subscription-payments) extends prepaid time. Expiration prevents new assignments while preserving existing work, compensation and reputation.

For explicit selection, the caller names a signer. For a trusted list, choose from the eligible intersection. For random selection, sample from eligible judges. Resolve all three modes before publishing the lobby. Show signer, internal or external mode, criteria, selection method and history. Check the joiner's preferences against that identity. Never silently substitute judges. Distinct keys alone cannot prove independent operators. Monitor repeated pairings, cancellations and concentration. Publish aggregate lifetime and rolling 30-day decision counts and gross pool values per asset. These are activity measures. Allow communities to assess trust themselves.

### Internal judge identities and models

Mode describes the operator. An external Ed25519 signer is still external. Each internal judge has a distinct, persistent Ed25519 key pair and decision history across rounds and restarts. Disclose platform operation, the selected model and the platform's 2% fee. The platform pays for inference. A signature establishes key control. It cannot prove which model ran or that two judges are independent.

**Provision and sign.** Require operator authority. Generate the key inside the private judge signing app. Store `ed25519:` and 64 lowercase hexadecimal digits in `judges.signer`. Sign `register_judge` and commit authorization, receipt, judge, encrypted seed and first model revision together. Store only the encrypted 32-byte seed in PostgreSQL. Use Go AES-256-GCM with a fresh unique nonce per encryption under each key. Authenticate a canonical length-delimited encoding of deployment, purpose, judge UUID and signer as additional data. Store nonce, ciphertext and tag together, with a separate key version. Reconstruct the associated data from trusted records. Keep one active encryption key per deployment in Fly Secrets scoped exclusively to the private signing app.

Restrict seed reads and writes to that signer. The API, inference worker and payment services see only key status. Use separate service identities. Allow only a narrow signing request for the assigned live job. Check the judge, round, lease owner, generation, expiry, hold and revocation before decrypting. Fail closed on missing secrets, authentication failure or identity mismatch. Reconstruct with `ed25519.NewKeyFromSeed`, compare the derived public key, sign only the canonical decision and discard plaintext promptly. Log judge ID, round and generation without secret material. The judge key has no spending authority.

**Model selection.** Under the judge lock publish append-only revisions containing an approved provider (`openai` or `anthropic` initially), exact model ID, prompt version and retained template. Prefer versioned model IDs. Keep provider credentials in the inference deployment's secret store. Publish only supported combinations with a trusted adapter. Require an active key, usable configuration and unsuspended available judge for listing. Pin the latest published configuration to the immutable lobby. Resolve it through the round's `lobby_id` on every attempt. Show it before endorsement. Later revisions affect new listings only.

**Rotation and incident response.** Re-encrypt each active seed with a new nonce and key, changing ciphertext and `key_version` together. Retain access to older key versions for controlled migration and restore. This preserves the signing identity. On suspected signing compromise, lock the judge, suspend it and atomically record irreversible key revocation, reason and audit event. Block listing, advancement, claims, signing and acceptance. In separate round-first transactions invalidate leases and hold unsafe operations. Preserve scans, refund deadlines, signed obligations and in-flight reconciliation. Review decisions and payments from the exposure window. Register a replacement key as a new judge for future listings. Never transfer the old reputation or substitute a new signer on an existing round.

### One independent wallet per contributor per round

```text
Round R1     Agreement                 Who can fund it?          Where the funds go
Seat 1       Alice signs for P1        any compatible payer  ──► wallet W1 / address D1
Seat 2       Bob signs for P2          any compatible payer  ──► wallet W2 / address D2
```

Provision two distinct platform wallets, two provider references and two unique receiving addresses, including two distinct BitGo wallets on Bitcoin. Each SPL wallet also has its own mint-specific token account. A new round always gets a fresh pair, even with the same contributors. A provider that can only allocate two addresses in a shared wallet cannot serve this design.

| Question | Answer |
| --- | --- |
| Who participates? | Two distinct signing identities, each bound to a proposal revision and a seat. |
| Who supplies the funds? | A person, exchange, business wallet or sponsor able to deliver the exact amount. The funding wallet can change after authorization. The same payer can fund both seats. |
| What gets credited? | One finalized transfer of the exact asset and share to the unique seat destination in the signed window. No partial sums or overpayment credit. |
| Where does an award go? | The winning seat's explicitly signed award destination. |
| Where does a refund go? | The receiving seat's explicitly signed refund destination, even if another party paid. Disclose applicable deductions and the possibility of permanent skips to both the seat and any sponsor before funding. |

Require valid, network-compatible award and refund destinations for every seat. They may coincide with each other. Reject either collection address as a refund, award or fee destination. Preserve observed sender data as evidence where available. The service never derives a destination or identity from the payer. Paying creates no membership, voting, refund or award rights for the sender. Display this policy with deposit instructions so it can be shared with a sponsor. Two independent commitments do not establish independent funding sources or independent operators.

### Wallet ownership and signed evidence

| Record | What it answers |
| --- | --- |
| `wallets` | Which asset and custody model does this wallet use? |
| `round_wallets` | Which contributor, seat and round own this collection assignment? |
| `wallet_provisioning` | Which provider operation creates this platform wallet? Who has the current lease? |
| `wallet_addresses` | Which address and, if applicable, token account belong to this wallet? |
| `command_receipts` | Was this exact request already handled for this signer and mutation nonce? |
| `authorizations` | Which bytes did the signer approve, for what action and before which deadline? |
| `round_authorizations` | Which two signed commands authorize this round's two payment instructions? |

Each round has two fresh platform wallets. Each belongs to a single seat for the lifetime of the round and can never be reassigned. Each external judge can have a separate platform collection wallet per subscription asset. An external payout wallet is a record of the judge's chosen destination. It has no provisioning job, platform signing key or incoming payment monitor. Route and scan workers use the wallet UUID. A change of provider or judge payout preference cannot redirect a signed round.

```text
rounds ──► round_wallets ────┐
judge_subscription_wallets ──┼──► wallets ──┬──► wallet_addresses
judge_payout_wallets ────────┘              └──► wallet_provisioning (platform only)

command_receipts ──► authorizations ──┬──► proposal_revisions, endorsements
                                      ├──► asset_discoveries, lobby_events, round_events
                                      ├──► payment_instructions, judge_subscription_wallets, judge_subscriptions
                                      ├──► round_authorizations, decisions, round_spending_reports
                                      └──► judges, judge_payout_wallets
```

For example, seat 1 of R1 owes `5000000` base units. Follow `rounds.ruleset_id` to `ruleset_amounts.share_units` for that obligation and `pool_units` for the expected total. Follow `(round_id, seat)` through `round_wallets` and `wallet_addresses` to find the receiving address. The two `round_authorizations` show consent. Only `deposits` linked to finalized transfers show payment.

[Contents](#contents)

## 4. Lifecycle

Alice opens a lobby offering 5 USDC per contributor with Judge J. Bob joins. Alice endorses Bob's research, but Bob leaves before endorsing hers. David takes his seat. Alice reviews David's proposal and signs a new endorsement. David reciprocates.

```text
Lobby L1
  ├── Match M1    Alice + Bob      CANCELLED    Bob left after Alice endorsed
  └── Match M2    Alice + David    MATCHED      Both endorsed
        └── Round R1    Two wallets, two authorizations, two deposits
```

Even if Bob returns instead of David, the second pairing gets a new match ID. Keeping a separate `matches` table lets us show exactly what Alice signed in M1 and why it stopped being usable after a seat changed hands.

| Record | Lifetime | What stays fixed |
| --- | --- | --- |
| Lobby | Zero or more review attempts, at most one successful match | Asset, advertised contribution, judge, criteria and rules |
| Membership | One uninterrupted stay in a seat | Signing identity, proposal and revision. Leaving and rejoining creates a new membership ID |
| Match | One pairing, including failed attempts | Two specific memberships, review deadline and signed endorsements |
| Round | One financial agreement, even if it later fails | Successful match, ruleset, asset, judge, mode and contributors. Freeze both wallets, payment instructions and deadlines before authorization. |

```text
LOBBY         OPEN ── second seat taken ──► REVIEW ── both endorse ──► MATCHED
                ▲                            │                           │
                └──── leave / decline / ─────┘                           │
                      review timeout                       same database commit
                                                                         │
ROUND        PROVISIONING ◄──────────────────────────────────────────────┘
                  ├───────── cancel / failure / timeout ───────────► CANCELLED
                  │ wallets and final terms ready
                  ▼
             AUTHORIZING ─── decline / timeout ───────────────────► CANCELLED
                  │ both sign
                  ▼
             COLLECTING ──── no eligible deposits at cutoff ──────► CANCELLED
                  │     └─── one eligible deposit at cutoff ──────► REFUNDING
                  │ two eligible deposits
                  ▼
               FUNDED ──► JUDGING ── signed decision ─────────────► SETTLING
                  └───────┴── no decision by decide_by ───────────► REFUNDING

             SETTLING or REFUNDING ── all pool steps resolved ──► FINALIZING
                                  costs complete or time expires  ├─► COMPLETED
                                                                  ├─► REFUNDED
                                                                  └─► SETTLED_WITH_SKIPS

FINANCES     finalized = false ─── complete actual costs ────────► finalized = true
             May finish at settlement or later. CANCELLED has no pool to finalize.
```

A lobby is **single-use after a successful match**. `MATCHED` is terminal even if the round is cancelled. Before that point, the lobby can cycle through many reviews. A contributor who creates a lobby gets a seat and no special power to eject a partner, select a winner or redirect a payment.

### What each transition commits

1. **Open a lobby.** Resolve approved terms and an eligible judge. Verify the caller owns the proposal revision and accepts the exact asset. Create the lobby and first membership together. A service-created empty lobby is also valid. An `OPEN` lobby has zero or one current member.
2. **Fill the second seat.** Verify two distinct signing identities and proposals, eligible targets in the advertised asset and a judge distinct from both. Create a `REVIEW` match with two permanent seat references. Publish the exact proposals, terms preview and review deadline to both.
3. **Endorse the other proposal.** Each contributor signs an independent explanation of why the other project deserves the full award. On the second valid endorsement, recheck the advertised judge, [currency ramp](#currency-ramping) and route eligibility. Close the match and lobby as `MATCHED`, end both waiting memberships, reserve the cost budget, create one `PROVISIONING` round and queue one wallet request per seat on that route. All these changes commit together.
4. **Provision.** Recheck economic eligibility. Verify both wallets, receiving destinations and the applicable fee policy. Each seat signs its payment preferences. Resolve award and refund destinations, check recipient compatibility and freeze both instructions, fee destinations, judge, settlement method and deadlines. Enter `AUTHORIZING` only when both wallets and all terms are ready.
5. **Authorize.** Both contributors sign the same common terms with individual identity, seat and nonce. After the second authorization and final economic, capacity and safety checks, record `collect_from` and enter `COLLECTING`. Either seat may be sponsored.
6. **Judge and settle.** A valid deposit on each seat makes the round `FUNDED`. The judge starts `JUDGING` and signs a winner and explanation. Commit the decision, outcome, required submissions and payout instructions together. In `SETTLING` resolve consolidation before pricing the final payout. If a valid decision is missing at the deadline, commit two refunds instead. The winner of a paid award reports spending and results to both contributors.
7. **Finalize.** Enter [`FINALIZING`](#finalizing-a-round) once every pool payment is verified or permanently skipped. Close the round when execution costs are complete or the expense deadline passes. Keep collecting missing evidence after closure.

A contributor may use a proposal in multiple rounds, including rounds on different networks. Publishing revision 4 leaves a match reviewing revision 3 untouched. To change the entry, leave and rejoin with the new revision. Each agent must budget for every outstanding authorization across its own rounds.

### Round transitions and deadlines

After promotion, [`AdvanceRound()`](#centralized-round-progression) applies these rules to locked records. The event that wakes the service can be a signed command, a verified observation or a scheduled check. If no condition is satisfied, retain the state and [schedule its next check](#scheduling-round-checks). Use the database clock after acquiring locks. Acceptance must be strictly before a signed cutoff. At equality the timeout applies.

| Current state | Verified condition | Next state and effects |
| --- | --- | --- |
| `PROVISIONING` | Two distinct registered wallets, both signed preferences, resolved instructions, fresh checks and frozen terms before `provision_by` | `AUTHORIZING`. Publish the common text. |
| `PROVISIONING` | Valid cancellation, permanent provisioning failure or expired deadline | `CANCELLED`. Stop unsent work and reconcile late wallet results. |
| `AUTHORIZING` | Two valid signatures over the same terms and the final admission, window and safety checks pass in time | `COLLECTING`. Commit `collect_from` and the assessment before issuing instructions. |
| `AUTHORIZING` | Decline, withdrawal, expired deadline or unusable signed window | `CANCELLED`. Keep the original seat and return authority. |
| `COLLECTING` | A qualifying finalized deposit for each seat | `FUNDED`. Set `funded_at` and enqueue internal judging where applicable. Evaluate an already expired decision deadline immediately. |
| `COLLECTING` | Cutoff reached, both wallet histories cover the full window and no seat qualifies | `CANCELLED`. Preserve all independent returns. |
| `COLLECTING` | Same cutoff and coverage, exactly one seat qualifies | `REFUNDING`. Commit the one-seat refund plan. |
| `FUNDED` | Authorized judge claim or live internal claim before `decide_by` | `JUDGING`. Record the claim and fence internal work by generation. |
| `FUNDED` or `JUDGING` | `decide_by` reached without an accepted decision | `REFUNDING`. Fence judging work and commit both refunds even if a hold prevents dispatch. |
| `JUDGING` | Valid, timely decision from the assigned judge | `SETTLING`. Commit the exclusive award outcome, submissions and three gross payouts with the decision. |
| `SETTLING` or `REFUNDING` | All required pool submissions resolved, including consolidation if required, with corresponding confirmed or skipped payouts | `FINALIZING`. Attempt financial finalization immediately. |
| `FINALIZING` | All required expenses verified or the expense deadline reached | `COMPLETED` for an award or `REFUNDED` for a refund. Any permanent pool skip takes precedence and yields `SETTLED_WITH_SKIPS`. |
| Any terminal state | Any event | No outgoing transition. Reconcile outstanding expenses and independent liabilities according to their own rules. |

A missing deposit row proves little during a scan gap. Use `deposits`, both `scan_checkpoints` and the [canonical window](#collection-windows-and-finality). If fewer than two deposits qualify and coverage is incomplete, stay in `COLLECTING` and queue the missing range. Never extend the window. An early deposit cannot open collection. A payment notification cannot stand in for a judge's decision.

### Finalizing a round

**Chain finality** establishes that a transfer happened. **Settlement** records the disposition of the pool. **Financial finalization** establishes the actual execution cost of that disposition. The `finalized` flag describes the last of these. Provider invoice reconciliation, treasury sales, reports and separate returns can continue independently.

Under the round lock, check the immutable outcome and every expected pool instruction. Each must be independently verified with all required outputs, or permanently skipped under the signed rule. A pending approval, uncertain broadcast, held payment, failed attempt or missing output keeps the round in `SETTLING` or `REFUNDING`. No timer can verify a transfer, erase an obligation or authorize a skip. Once resolved, show the transfers immediately and enter `FINALIZING`. Further work on this pool can only collect or validate financial evidence.

Record `state_entered_at` on insertion and on every change of state. Its value on entry to `FINALIZING` starts a configurable timeout of **86,400 elapsed seconds by default**. Retries, leases, holds, restarts, reports and duplicate notifications leave this clock alone. The signed fee waits for payout and refund execution have their own start times and consequences. The expense timeout begins only after execution is resolved.

Use the same database-only `AttemptFinalization()` within `AdvanceRound()` on entry, on scheduled checks and whenever verified evidence changes. Check [actual expense coverage](#cached-pool-cost) first, including at the deadline.

| Condition under lock | Commit |
| --- | --- |
| Complete actual costs in `FINALIZING` | Enter the outcome's terminal state, set `finished_at`, `finalized = true` and the exact cache together. Clear both schedules. |
| Incomplete before the deadline | Keep `FINALIZING`, `finalized = false`, null `finished_at` and null cache. Retain the active slot. Schedule [fixed-interval reconciliation](#finalization-work) and a local deadline check. |
| Incomplete at or after the deadline | Enter the **same** terminal state and set `finished_at`. Leave `finalized = false` and the cache null. Schedule slower expense checks. |
| Unfinalized terminal settlement receives partial evidence | Save it and keep the remaining work scheduled. Do not change the outcome or either settlement timestamp. |
| Unfinalized terminal settlement passes all checks | Set `finalized = true` and the complete actual cache atomically. Clear both schedules. Preserve `state`, `state_entered_at` and `finished_at`. |
| Already finalized | Ignore duplicates. An audited correction may recompute a complete actual cost. Never clear `finalized` or remove coverage. |
| `CANCELLED` | No pool expense work. Leave `finalized = false` and the cache null permanently. |

If all costs are available at the last payment, perform both guarded state updates in one transaction. Include both transitions in one versioned round event. Otherwise record entry and closure separately. At closure release the **round slot** once and retire the wallets. Release only the reconciled unused portion of [operating reservations](#reserve-before-spending). Keep enough reserved for unknown charges, independent obligations and uncertain provider effects. A late financial completion records its own version and event and runs [qualification checks](#currency-ramping) once. It cannot reopen a wallet, release another slot, alter proposal progress or trigger another payment. An explicit review hold blocks automatic closure and further expense claims. On release, immediately check all evidence against the original deadline. Missing cost data alone is routine retryable work.

### Settling with skips

A round exits `FINALIZING` as **`SETTLED_WITH_SKIPS`** (SQL `settled_with_skips`) when **at least one required pool step was permanently skipped**, whether costs are complete or the expense timeout has elapsed. The [signed v8 cost rule](#transaction-cost-recovery) permits a permanent skip at or after the fee deadline when the deduction would leave no positive amount to send. A temporary fee spike, failed attempt, hold or uncertain broadcast leaves the round active.

| State before finalization | Required pool steps | All paid | One or more permanent skips |
| --- | --- | --- | --- |
| `SETTLING` | Consolidation when required, then the award, maintenance and judge payouts | `COMPLETED` | `SETTLED_WITH_SKIPS` |
| `REFUNDING` | One direct refund for each credited seat | `REFUNDED` | `SETTLED_WITH_SKIPS` |

If consolidation succeeds and the payout is permanently skipped, enter `FINALIZING` and check the consolidation expense. If consolidation is skipped first, stay in `SETTLING` and price the payout from wallet A alone. Check the payout expense if it executes. If both steps are skipped, finalize immediately at zero cost. Similarly, if one of two refunds is skipped, stay in `REFUNDING` until the other is confirmed or permanently skipped. A deduction that still results in a confirmed transfer counts as paid.

Only [pool submissions](#guard-the-financial-transitions) with `exception_transfer_id IS NULL` determine the terminal state. A skipped return of an early, duplicate or late deposit never changes it. Preserve actual expenses, retained balances and verified award progress. [Gas history](#comparable-gas-history) can use measured work from partially executed rounds after financial finalization. [Currency ramping](#currency-ramping) counts them only when the complete actual pool cost is positive.

### Currency ramping

Allow **one active round at a time** for a new asset while the platform learns its transaction costs. Seeded and discovered assets default to `ramping_enabled = true` and `ramping_max_n = 5`. All denominations, judges and payment routes for one `assets.id` share the limit. USDC on Base and USDC on Ethereum ramp independently.

Let `c` be the lifetime count of qualifying rounds for this asset and `n` its `ramping_max_n`. **Count each qualifying round once**, even when several transactions or retries incurred charges.

| Round condition | Occupies a slot | Adds one to `c` | Eligible for comparable gas history |
| --- | --- | --- | --- |
| Active before `FINALIZING`, including held rounds | Yes | No | No |
| `FINALIZING` | Yes | No | No |
| `COMPLETED` or `REFUNDED` with `finalized = true` | No | Yes | Yes |
| Finalized `SETTLED_WITH_SKIPS` with positive [actual cost](#cached-pool-cost) | No | Yes | Yes, subject to usage evidence |
| Finalized `SETTLED_WITH_SKIPS` with zero actual cost | No | No | No |
| Any terminal settlement with `finalized = false` | No | No | No |
| `CANCELLED` | No | No | No |

A paid consolidation followed by a skipped payout qualifies once the complete cost is positive. The same rule applies when only the payout ran or one of two refunds ran. An all-skipped round finalizes at zero. Estimates, incomplete actuals and charges for exceptional returns cannot advance the ramp.

For example, the first round on an asset holds its only slot through `FINALIZING`. If expense evidence is still missing after 24 hours, closure frees that slot. A new round can start at the same limit of one, subject to normal admission. When either round first qualifies, the limit rises to two, subject to [first-round reassessment](#transaction-cost-recovery). Repeated timeouts can accumulate exposure even at a limit of one. Monitor the count, age and value of missing charges by asset and provider and review suspension of new admissions if the problem persists.

For positive `c`, `2^(log₂(c) + 1) = 2c` exactly. Use integer arithmetic. With ramping enabled, the cap is one at zero, then twice the qualifying count until `c >= 2^(n + 1)`, when the cap disappears. Disabling ramping removes the cap immediately, including at zero.

| Qualifying rounds | 0 | 1 | 2 | 3 | 4 | 16 | 32 | 63 | 64 and above |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Maximum active with `n = 5` | 1 | 2 | 4 | 6 | 8 | 32 | 64 | 126 | Unlimited |

Count a round as active from insertion in `PROVISIONING` until it reaches a terminal state. Holds, `REFUNDING` and `FINALIZING` still occupy capacity. All four terminal states release a slot immediately. Recompute `c` at admission so expense corrections take effect without reopening the round. The ramp uses the full asset history across routes. The [gas service's](#comparable-gas-history) sample limit, coverage checks and 2× cost multiplier apply only to estimates.

Check capacity only when the second endorsement would create a round. Lobbies and reviews reserve nothing. A full asset leaves the first endorsement and review deadline intact. Keep the ramp out of cached assessments and `admissible_routes` so a round occupying the last slot can still open collection, settle or refund. Normal eligibility, budget and provider checks apply even with unlimited capacity.

Operators can [change either setting](#currency-ramp-enforcement) without replacing a policy or resetting history. Re-enabling counts all qualifying rounds, including those that qualified while disabled. If a setting change or expense correction leaves occupancy at or above the cap, let existing rounds proceed and wait for capacity before admitting another.

### Departures and timeouts

A **leave** ends a particular lobby membership. A **decline** during review means “leave this pairing and give up my seat.” After matching, a contributor can **cancel the entire round** until collection opens. There is never a replacement seat in a round.

| Current state | Request or timeout | Committed result |
| --- | --- | --- |
| `OPEN` | Leave | End only that membership. The empty lobby remains discoverable until expiry. |
| `REVIEW` | Leave or decline | End the departing membership, mark that match `CANCELLED` and reopen with the other member in their original seat. All endorsements for that match become historical. |
| `REVIEW` | Review deadline | Mark the match `EXPIRED`. Release each member who did not endorse. An endorser may keep their seat. Reopen with zero or one member. |
| `OPEN` or `REVIEW` | Lobby lifetime expires | Expire any active match, release all seats and mark the lobby `EXPIRED`. A review cannot extend the lobby lifetime. |
| `MATCHED` | Old leave, decline or join | Return `409 LOBBY_MATCHED`. Participants can follow the round link. Never translate a stale leave into a round cancellation. |
| `PROVISIONING` | Either contributor cancels, provisioning fails or its deadline passes | Cancel the round. Stop unsent provisioning. Preserve refund work, reconcile dispatched requests and retire both wallets, including late results. |
| `AUTHORIZING` | Either contributor declines, withdraws a first signature or misses the deadline | Cancel the entire round. Keep signatures as evidence. Retire both wallets and addresses. |
| `COLLECTING` | Leave or cancel | Return `409 COLLECTION_OPEN`. A payment could already be in flight. Apply the signed deadline and refund policy. |
| `FUNDED` or `JUDGING` | No decision accepted before `decide_by` | Record the refund outcome, fence internal work and return both shares directly. No judge or platform fee. |
| `FUNDED` through settlement, or `REFUNDING` | Disconnect or leave | No membership changes. Finish the recorded financial obligation or pause for reconciliation. |
| `FINALIZING` | Disconnect or restart | Keep the settled transfers visible. Resume expense checks from the round without reissuing payments. At the expense deadline close even if the costs are incomplete. |
| Terminal round | Retry, reconnect or late transfer | Return the recorded result for a duplicate command. Queue late receipts for return, with reconciliation for missing authority or uncertain evidence. Keep the lobby and round closed. |

**A disconnect preserves the seat until the applicable deadline.** An agent can reconnect to any API replica and read durable state. Heartbeats can drive a presence indicator only. A worker checks timeouts even when no client is connected. Record the actor, reason and timestamp of each departure or cancellation. If the review deadline and lobby expiry coincide, lobby expiry takes precedence.

Example timers are 24 hours for the lobby, five minutes for review and a configurable provisioning window that includes both address submissions. Use the earlier of the review and lobby cutoffs. When instructions are ready at `T`, freeze `authorize_by = T + 5 minutes`. An example managed EVM round uses `fund_by = authorize_by + 15 minutes` and `decide_by = fund_by + 24 hours`. For Bitcoin or Solana, sign a future block-height or slot range respectively and a UTC judging deadline allowing for finality delays. The [collection rules](#collection-windows-and-finality) define the boundary cases.

### When eligibility changes

Economic availability is a read-time decision. Keep the ordinary lifecycle states and immutable amounts. No mass rewrite of lobbies or new `DISABLED` phase is needed.

| Point | If a denomination loses eligibility |
| --- | --- |
| Discovery, existing ruleset lookup, `OPEN` | Filter it from available choices, even in quick play. Existing members can read the state and leave. Prevent new lobbies and joins. Show it again if eligibility recovers before expiry. |
| `REVIEW` | Preserve the pairing and first endorsement. Refuse promotion while unavailable. The second endorsement and promotion share one transaction. Timers and departures remain active. |
| `MATCHED` | Keep the lobby terminal. The round owns further work. |
| `PROVISIONING` | Reconcile any external work already started. Block advancement until the pinned route and exact share qualify again. Respect cancellation and timeout. |
| `AUTHORIZING` | Recheck at the point that would open collection. Roll back an unsuccessful final authorization. Keep any prior accepted signature and its deadline. Permit another attempt within the same window. |
| `COLLECTING` and later | Ignore prices, listing changes, quota exhaustion and liquidity for all existing obligations. Keep scanning, judging, settling, refunding and finalizing. A technical or custody problem can still require a hold. |
| Terminal settlement | Reconcile earned fees, missing costs and any treasury conversions independently. A delisting does not prevent a verified historical valuation. |

For example, a 100 XYZ share at 0.12 USDC per XYZ clears a 5 USDC floor. At 0.04 it fails. A 12-hour-old lobby cannot accept a new partner on the earlier evidence. If collection already opened, pay 190, 6 and 4 XYZ exactly. The platform absorbs any shortfall. A price move alone never sets `hold_reason`.

[Contents](#contents)

## 5. Asset verification

### Discovery and approval

1. Accept a signed network and canonical currency locator, including null for native discovery. Deduplicate by network and normalized locator. A discovery request can register a candidate even when listing policy prevents its use. Track `DISCOVERED → VALIDATING → ELIGIBLE`, `REVIEW_REQUIRED` or `REJECTED`. A previously admitted asset can become `SUSPENDED`. Record typed failures and distinguish retryable outages.
2. Establish identity and [listing](#listing-and-price-identity). For an established asset require explicit approval. A newly discovered asset with a recognized, reviewed implementation can qualify automatically. An unknown proxy, unfamiliar implementation or unverifiable behavior requires operator review. Retain the approver, code and policy version. Manual review grants no exemption from payment tests, listing policy, cost coverage or liquidity checks.
3. Establish long-lived technical compatibility for each provider mapping and its supported amounts under the applicable verification mode. Dispatch by registered family and standard. Exercise the actual token implementation when applicable. Test actual destinations again when known.
4. Obtain short-lived [economic evidence](#6-pricing-and-admission) separately. Activate a new market only when at least one share meets both requirements on the same route. Subsequent quote expiry can make every amount temporarily unavailable without invalidating the technical simulation.

The first signed `discover_asset` request creates a discovery keyed by network and canonical locator, which for ERC-20 is the contract. Concurrent requests reuse it. Preserve each accepted mutation and receipt while keeping the original initiating authorization on the discovery. Record pre-registration failures and manual review reasons on `asset_discoveries`. Create disabled asset and provider mappings once their identifiers and precision are verified. Workers can evaluate a candidate while it is disabled. Issue live instructions only for approved mappings. Keep untrusted token metadata separate from canonical registry fields until verification succeeds.

Catalog and provider workers can seed disabled assets directly from verified identity data. Record the source and review evidence without inventing a requester. Link later signed discoveries to the same asset by its canonical key. Resolve equivalent provider aliases before insertion. For example, an Arc native USDC lookup returns the single [canonical USDC asset](#network-specific-rules).

A user supplies only `network` and `token_address` in addition to the signed envelope. Resolve precision and metadata from the chain. Map a token by verified platform and normalized address using the complete catalog or `GET /coins/{platform}/contract/{address}` for targeted checks. For Base USDC the application identifier is `eip155:8453`, Circle chain `BASE`, platform `base` and expected coin ID `usd-coin`. Verify these independently.

Circle accepts a token ID or, on compatible operations, a blockchain and token address. Prove every required operation works with the selected form, including estimation and recovery. Keep a route disabled if an essential operation needs an unavailable UUID. On a balance or transaction response, verify chain, canonical address and precision before attaching a missing ID once under lock. Restrict that update to the verification role and audit the evidence. Treat a conflicting ID as a suspension and investigation. An ID assignment alone cannot authorize a route.

Use the same pipeline for issuer-native stablecoins, governance tokens, wrapped and bridged assets on each chain. A successful transfer cannot prove reserves, custody, peg or bridge solvency. Monitor those risks separately. Reject behavior incompatible with exact settlement. ERC-721, ERC-1155 and proprietary formats without a tested fungible adapter have no initial route.

### Verification across standards

Set `verification_mode` to `network` for protocol-native BTC, ETH, AVAX, POL, SOL and similar coins, and `asset` for contracts and mints, including issued stablecoins and Arc's ERC-20 payment path. A network-mode pass records the applicable approved network and provider integration evidence against the native mapping. Inherit that evidence for the amounts within its tested bounds without repeating contract simulations. Compute the supported standard shares from exact arithmetic and verified route limits. Check amount-specific fees, dust, caps, destination compatibility and economics every time. Asset mode requires a separate technical run for the exact implementation and tested shares.

Bind evidence to chain, snapshot, account type, execution mode, standard, provider mapping, settlement settings and technical version. Exercise both winners, each single refund, a two-seat timeout return, early and late receipts, delayed settlement, empty and funded destinations, both fee transfers and uncertain submission recovery. Verify amounts, restrictions, setup, rent, fees and residuals. Repeat affected tests on expiry or integration change. A network pass cannot authorize a token or another provider.

| Currency | Identity and behavior to verify |
| --- | --- |
| Native | Chain identity, fee units, exact outputs under the network's fee policy and one economic balance per asset |
| Bitcoin | Two BitGo wallet IDs, independent recovery, verified scripts, exact satoshis, output selection, confirmation depth, miner fee deductions, no change, a refund from either seat and three distinct role outputs |
| ERC-20 | Contract, deployed implementation, transfer semantics and logs as below |
| SPL | Mint, token program, owners, associated token accounts and any extensions affecting transfers |
| NEAR fungible token (future) | Issuing account, deployed code, storage registration and finalized receipt-level effects |
| Additional standard | A registered adapter with deterministic parsing, output, refund, finality and retry fixtures |

For non-EVM families use their native test environment, deterministic chain fixtures and controlled integration transactions. Exercise changes to programs, metadata and administrative restrictions as well as provider outages. A listing or a positive wallet balance cannot substitute for technical evidence.

### Automated ERC-20 verification

Run the pipeline asynchronously in `internal/verification/`. The service coordinates contract, provider, simulation, settlement, pricing, liquidity, eligibility and monitoring modules. Reuse the production network adapters, denomination generator and payout arithmetic. API handlers consult [stored verification results](#verification-evidence-and-eligible-routes) under lock. Keep RPC calls, simulation and price queries outside matchmaking transactions.

| Stage | Required observations and decision |
| --- | --- |
| Contract | Pin chain ID and finalized block number and hash. Check `eth_getCode`, `name`, `symbol`, `decimals`, `totalSupply` and `balanceOf`. Require reliable precision even if optional in ERC-20. Bound untrusted metadata. Record bytecode hash, source match where available, upgradeability, implementation address and hash. Inspect recognized ERC-1967 slots with `eth_getStorageAt`. Escalate unknown proxies and unexpected changes. |
| Provider | Check the exact provider account, network and token mapping. Exercise two independent wallets, address creation, balance reads, inbound and outbound webhook coverage, replay without callbacks, sends, broadcasting, confirmation, fee estimates and recovery after ambiguous results. Require independent evidence of actual capabilities beyond a successful estimate. |
| Transfers | On a pinned fork execute the deployed code for each candidate share. Check success and supported return data, sender debit, recipient credit, contract and fields of each `Transfer` log, and gas bounds. Compare integer balance deltas. Reject a 100-unit send that credits 98, missing or misleading events, rebasing, pauses, blacklists or limits that break settlement. |
| Settlement | Simulate the full two-wallet lifecycle described below with the route's account types. Test both winners, a sole deposit on either seat, distinct and shared fee recipients and delayed execution after advancing time and blocks. Reconcile every output and residual balance. |
| Economics | Apply [the two independent amount checks](#evaluate-one-share-on-one-route) to the actual settlement route. Look for unreliable price history, low depth, limited volume and inconsistent proceeds. Neither a reported valuation nor a future batch is sufficient. |
| Decision | Persist each stage's evidence, reason codes and passed and rejected base-unit amounts. Explicitly approve established assets and monitor them. Permit automatic admission only for recognized, reviewed implementations under the active policy. Unknown, complex or unverifiable implementations require operator review even after successful simulation. |

### Reproducible simulation

Use Anvil initially. For a production asset pin a mainnet RPC snapshot for the actual network and contract, verify its block hash, and run isolated local transactions with simulated gas and token balances. Provision test balances from fork state or documented fixtures for a known implementation. Record the engine version, configuration, accounts, overrides and assumptions. Reset between scenarios. Keep mainnet signing credentials and broadcast access out of the simulator. No testnet equivalent of the token is required. Geth `eth_simulateV1` is an alternative for supported networks when the sequence fits one simulation request.

Run verification locally, in CI or on isolated workers. Start with `max_concurrent_workers = 2`, `anvil_binary = "anvil"` and `verification_timeout = "5m"`. Limit simultaneous forks across the worker pool. No idle per-network process is required.

1. Claim a pending run with a lease. Resolve the configured read-only upstream for this network, verify identity, select a finalized block and record its number and hash. Ensure the RPC can serve historical state.
2. Start one private child per concurrent job, for example `anvil --host 127.0.0.1 --port "$PORT" --fork-url "$RPC_URL" --fork-block-number "$HEIGHT"`. Allocate an isolated port and data directory. Protect upstream credentials. Verify readiness, chain and block hash again. Fail closed on unsupported chain features.
3. Snapshot clean state and restore between each share, outcome and recipient balance pattern. Measure token calls and the complete wallet path where supported. Store gas used separately from the fork's gas price. Independently account for missing deployment, bundler, verification and paymaster work.
4. Persist an authenticated artifact with input identities, technical version, engine and adapter versions, fork hash, fixtures, calls, expected and observed effects, gas profile, limitations, timestamps and expiry. Terminate the child on success, failure, timeout or cancellation. Reject partial runs. A lease takeover discards stale publications.
5. Import reviewed results through the same verification writer as dynamic jobs. Check provenance, exact mapping, current code and implementation, expiry and version. Combine with provider testnet evidence and read-only production validation. A fork cannot prove provisioning or production billing. Keep Anvil off the public API fleet. Reuse current evidence between rounds and economic changes.

For 100 XYZ per seat, verify both deposits, a 100 XYZ consolidation, a 190 XYZ award, 6 XYZ maintenance and 4 XYZ judge compensation. The two wallets end with zero round principal. A 150 XYZ transfer limit blocks the award even when both deposits succeed. Test 50 XYZ independently. For one deposit refund 100 XYZ to that seat's signed refund destination with zero fees. For two deposits and no timely decision, simulate two direct 100 XYZ refunds with no consolidation. Verify unrelated excess transfers are still returnable.

A source match establishes code identity. Token logic can depend on particular addresses, oracle state, issuer signatures, allowlists or block height. Forks exercise on-chain behavior at the pinned state. They cannot guarantee future administrator decisions, off-chain approvals, honest metadata or production provider behavior. Use fixtures for races, separate public testnet configurations for provider provisioning, broadcasting and monitoring, and controlled production validation where warranted. Keep untested routes disabled.

### Monitoring and suspension

| When | Work |
| --- | --- |
| Each finalized block or change notification | Detect reorganization, code, proxy, implementation and restriction changes. Invalidate affected approvals immediately. |
| Every six hours | Reconcile active listings and invalidate changed mappings. |
| Hourly | Batch reference prices. Refresh liquidity on demand and invalidate affected decisions on material changes. |
| Daily for active assets and after material changes | Repeat applicable token scenarios and gas measurements. Revalidate network evidence on expiry or integration change. Retain earlier results for audit. |
| Before offering, joining and promoting | Recheck policy, freshness, approved denomination and route. Recheck provider availability before provisioning. |
| Before opening collection | Recheck verification and quote freshness for the pinned route and share. Test actual receiving, consolidation, award, refund and fee destinations, account setup and execution budget. Bind results to the exact frozen terms. |
| Every real deposit, consolidation and payout | Independently verify the finalized movement, including exact token deltas and logs. |

Publish the intersection of generated amounts, exact transfer and settlement passes, and economic approvals for each route. An empty intersection cannot pass. The denominations endpoint presents the union of those sets across eligible routes, subject to the current floor. Route selection still requires one route covering the whole agreement. Mark a discovery eligible only after activating a verified mapping and its admission in the same transaction. Expose a sanitized status and rejection category for polling.

A failed route or amount loses only its own eligibility where isolation is justified. A contract-wide failure suspends the asset, blocks discovery of new offers, ruleset creation and admission, and identifies affected rounds for review. Keep their pinned mappings and signed obligations. Hold unsafe operations, keep scanning and reconcile in-flight funds. Reopen only after successful reevaluation and any required manual approval. A price change alone never rewrites an accepted contribution.

### Independent policy versions

`asset_admissions` owns two monotonic counters starting at 1. Compare each to its own evidence. A route policy ID selects an immutable set of economic and execution settings. The technical pass supplies the compatible execution evidence.

| Change | Increment | Rebuild |
| --- | --- | --- |
| Contract implementation, transfer tests, verification mode, wallet compatibility | `technical_policy_version` | Reverify affected mappings and reassess against the new technical ID. |
| Floor, recoverability, required margin, slippage, market risk limits | `economic_policy_version` | Replace route policies and reassess shares. Keep compatible technical passes and gas history. |
| Settlement method, payout batching or changes to how the wallet executes and incurs costs | Both | Test the new path and replace the economic assumptions. |

For an existing deployment moving from 9,900 to the launch default of 8,000 bps, lock admissions in asset UUID order and lock each affected policy set in a single migration transaction. Copy each affected policy with a fresh ID and configuration reference, the new threshold and the asset's next economic version. Preserve unrelated settings. Insert disabled. Disable predecessors, advance each affected admission once and commit. Keep historical rows. Recompute outside locks, then serialize activation and publication of the first passes together. A failed check leaves the replacement unavailable. Economic changes alone never enqueue contract tests.

Workers compare both versions and the exact evidence IDs again at publication. A stale result cannot reinstate a pass. Changes to the execution profile also invalidate technical results even when made through economic configuration. A pre-collection round pinned to a retired policy cannot switch routes or open. Let it cancel or expire and resolve any receipts. A collecting round keeps its signed obligations.

[Contents](#contents)

## 6. Pricing and admission

### Listing and price identity

At launch require a verified match in the active CoinGecko catalog for the exact currency. Apply this to native and issued assets across every family. Keep metadata outside payment routing. A ticker, shared coin ID, token list or provider wallet balance cannot establish identity or local liquidity.

1. At network registration seed and verify the platform ID and native coin ID against `GET /asset_platforms`. Compare EVM `chain_identifier` with the verified EIP-155 chain ID in CAIP-2. Configure all mappings explicitly, verify non-EVM genesis values and validate the distinct GeckoTerminal network code used in on-chain URLs. Base maps to `base` and its native ETH can share `ethereum` with other ETH deployments.
2. Refresh the complete active catalog via `GET /coins/list?include_platform=true` every six hours. Resolve tokens by verified platform and canonical contract, mint or issuing account. Use the verified native coin ID for native currency, including shared native prices on multiple EVM chains. Normalize EVM addresses after validation. Preserve case on Solana. Multiple assets may map to `usd-coin`. Store one result per internal asset. A known mapping changing unexpectedly invalidates dependent evidence and requires re-verification.
3. `listed` requires a verified match. `unlisted` requires confirmed absence from a complete catalog with a targeted lookup if necessary. `unknown` covers ambiguity, errors and incomplete data. Defer unknowns. At launch decline new agreements in unlisted or delisted currencies. Continue tracking them for future changes. A failed fetch cannot renew the previous snapshot.
4. Keep `allow_unlisted_assets = false` initially. For future unlisted tokens require approved market evidence beyond a local spot price. Check depth in the relevant pair and across independent pools, age, volume, trade count and recency, historical stability and time-weighted prices over multiple horizons. Require a vetted alternative corroboration policy. Local prices and executable liquidity can come from the same manipulated pool. Enabling a flag alone cannot grant a pass. Isolated test fixtures supply simulated listings.

Check the listing before accepting a new proposal target, offering judge compensation or a subscription, publishing denominations or lobbies, admitting a join, promoting a match and opening collection. Preserve previously signed targets and existing payment windows. A delisting blocks new obligations without changing a funded round, canceling a pending invoice or erasing a price history. A manual approval cannot bypass listing policy. Operational records may identify a fee asset, an unexpected transfer or a historical currency without authorizing it for contributions.

The listing worker records the catalog result even for an unlisted asset. Keep the platform or coin ID null when none exists. For an unsupported platform distinguish confirmed catalog absence from an incomplete lookup. The pricing worker selects a separate reference provider by policy. With the launch setting, `listed` and a current mapping are required. A future opt-in can additionally admit an `unlisted` token with an approved source and independent evidence. Observational price collection can continue even while admission is disabled. `unknown` always defers. On any change of policy, mapping, listing status or selected price source, advance the affected version, invalidate prior passes and rerun the checks. Roll back by disabling the option and blocking further admissions, while retaining evidence and settlement access.

### Services and workers

Use independent Go packages with repository and adapter interfaces. Keep caches in process. PostgreSQL stores durable observations, jobs, assessments and charges. Only `admission` decides eligibility. No request handler polls CoinGecko. No price or liquidity dependency may block an existing payout or refund.

| Service and method | Local key in one deployment | Initial local TTL | Miss or expiry |
| --- | --- | --- | --- |
| `price.GetPrice(assetID)` | `asset_id` | 5 minutes | Read the current primary and any required corroboration from PostgreSQL. Queue a deduplicated request and return pending if unavailable. |
| `liquidity.GetPrice(sell, buy, units)` | `(sell_asset_id, buy_asset_id, sell_units)` | 15 minutes | Fetch indicative expected and minimum proceeds for exactly those integer input units. |
| `gas.GetGas(assetID)` | `asset_id` with execution settings in the value | 15 minutes | Resolve the applicable route and load [comparable history](#comparable-gas-history) from PostgreSQL. Return sample quality and fallback estimate separately. |

Use bounded caches, per-key `singleflight` and cancellation-aware timeouts. Check expiry, source version and relevant configuration before use and again on publication. A local read never advances source time. Coalesce identical requests within each replica and deduplicate durable work across replicas. Fixed provider, account and request settings define a cache namespace. If several configurations are live, partition the value or extend the key. Keep negative results short-lived with explicit reasons. A timeout is missing evidence. Never cache an executable order as an indicative price.

Use two worker strategies. A renewable singleton lease per deployment and job name coordinates price polling and catalog reconciliation. Under a row lock use the database clock, claim an absent or expired lease, increment its generation and store an instance UUID and expiry. Renew only on matching owner, generation and live lease. Recheck these before publishing or advancing a cursor. Key scheduled work by interval and scope, persist request reservations and resume unfinished batches after takeover. For concurrent webhook, wallet, verification, scan, judgment, payout, refund and reconciliation jobs use `FOR UPDATE SKIP LOCKED`, individual leases and the [recovery protocol](#durable-provider-operations). Commit claims before network calls. Reconcile unknown effects even if the lease has expired. The [round worker](#scheduling-round-checks) uses only the local database transaction and needs no external-operation lease.

### Reference price schedule

One scheduled Go worker owns price traffic across all replicas sharing an allowance. Include pending admissions, active assets and rounds, treasury and cost references, and assets requested since the previous run. Enqueue a missing or expired asset once for the next hourly poll. User retries and failed recoverability checks never trigger additional reference price requests. A refresh never fans out into a sweep of exchange requests.

| Request | Batch key and interpretation |
| --- | --- |
| `GET /simple/price?ids=…&vs_currencies=usd&include_last_updated_at=true` | CoinGecko Simple. Primary for native assets. Include verified listed token coin IDs for global corroboration. Deduplicate all IDs together across networks, up to 515 per request. |
| `GET /onchain/simple/networks/{network}/token_price/{addresses}` | GeckoTerminal through the on-chain API. Primary for every token contract or mint. Batch by verified on-chain network code, up to 30 canonical addresses initially. Raise to 100 only on a validated plan. |
| Exact swap price or quote | On demand only. Use the specific network, sell and buy assets, input and execution context. |

For example map catalog platform `ethereum` to the separately verified on-chain code `eth`. Read `token_prices` by canonical address. Where supported request `include_24hr_vol=true` and `include_total_reserve_in_usd=true`. Capture `h24_volume_usd`, `h24_price_change_percentage`, `total_reserve_in_usd` and `last_trade_timestamp` for local risk and freshness checks. A missing pool or missing entry leaves that asset unpriced. The metadata cannot establish proceeds at the proposed share size.

CoinGecko's contract-address Simple Token Price returns a global aggregate. Omit that endpoint from routine polling. Five verified USDC deployments can use one `usd-coin` entry in the shared Simple call while retaining five distinct local observations. Store the source, asset, mapping version, USD per whole unit, observation time, fetch time, expiry and raw evidence reference separately for each role. Use the verified local token price for valuation, including Arc's payment representation. No native placeholder goes to the token endpoint.

Set `global_price_corroboration` to `listed` at launch. Require a fresh global observation for every listed token. In `off` fetch global prices only for natives. In `required` every admitted asset needs an approved global reference, so exclude unlisted tokens lacking one. Native Simple serves as its own primary. In every mode enforce listing policy independently. Require an explicit maximum divergence before enabling corroborated tokens. Compare exact decimals using

```text
abs(local_usd - global_usd) × 10000 <= global_usd × max_divergence_bps
```

Defer on missing or stale required data. Block and alert on excess divergence even if the swap agrees with the local pool. A local price of 0.80 against 1.00 globally differs by 2,000 bps. This check is independent of recoverability, peg limits and slippage. Inspect market disruptions and bridge backing. Sources may overlap.

Parse decimal strings exactly. Require positive finite values, explicit source skew limits, a plausible source timestamp and a fresh USDC/USD price within configured peg bounds even for USDC itself. Request trade timestamps or obtain verified market freshness evidence when the on-chain response lacks an update time. Never substitute fetch time for missing source time. Sparse responses cannot renew missing entries. The local price cache expires at the earlier of five minutes after loading or its underlying validity deadline. The worker polls hourly. Allow a maximum source age of 75 minutes to tolerate delayed runs. A stricter 60-minute profile requires refreshing before expiry. Check both clocks independently.

```toml
[pricing]
native_provider = "coingecko"
token_provider = "geckoterminal"
global_price_corroboration = "listed"
# Required for corroboration. Set max_divergence_bps to the reviewed limit.
coin_id_batch_size = 515
token_address_batch_size = 30
reference_price_refresh_interval = "1h"
reference_price_ttl = "75m"
cache_ttl = "5m"
listing_catalog_ttl = "6h"
allow_unlisted_assets = false
max_regular_price_requests_per_hour = 11
minimum_recoverability_bps = 8000
global_minimum_usdc = "5"

[liquidity]
cache_ttl = "15m"
[exchange]
slippage_bps = 100
[gas]
cache_ttl = "15m"
sample_rounds = 100
fee_refresh_interval = "1m"
```

Skip empty batches and split earlier at URL limits. Budget `sum(ceil(addresses_on_network / token_address_batch_size)) + ceil(distinct_coin_ids / coin_id_batch_size)` regular calls, counting native and listed IDs together. Ten token networks with at most 30 addresses each and one shared global batch take 11 requests per hour or 7,920 per 30 days before catalog calls. Count retries, lookups and splits separately. Size the allowance to actual demand. Reserve shared credits for catalog and hourly price requests and serve queued batches fairly across networks. Use a cross-process limiter independent of reporting counters.

### Pricing and exchange interfaces

```go
type PricingProvider interface {
    GetPrices(context.Context, []Asset) ([]Price, error)
}

type ExchangeProvider interface {
    GetPrice(context.Context, SwapRequest) (PriceEstimate, error)
    GetQuote(context.Context, SwapRequest) (Quote, error)
}

type Admission interface {
    GetEligibleDenominations(context.Context, AssetID) ([]Amount, error)
    Assess(context.Context, Candidate) (Assessment, error) // prepare outside locks
    RequireCurrent(context.Context, Tx, Candidate, Time) (AssessmentID, error)
}
```

These are interface sketches. Define `Candidate` by deployment, network, exact asset and share, provider mapping, account and funding mode, settlement method, treasury policy and both policy versions. Include actual terms and recipient preflight at the final check. The matcher consumes a decision and reason, with no exchange-specific arithmetic. A provider adapter returns expected and minimum outputs, input, fee breakdown, route, liquidity and simulation status, expiry, identity and reference to the original response. It never receives the round signing key.

On supported EVM networks use 0x Swap API AllowanceHolder as the first REST adapter. Use `GET /swap/allowance-holder/price` for contribution liquidity and preliminary fee screening. Use `GET /swap/allowance-holder/quote` for the final exact maintenance-fee conversion check and, separately, before treasury execution. Validate chain, sell and buy addresses, sell amount, taker, recipient, allowance requirements, fees and deadline. Require `liquidityAvailable`, positive `minBuyAmount` and consistent `buyAmount`. Inspect `route.fills` and reject incomplete simulation, unsupported execution or unreliable evidence. Preserve issues and the original provider reference. An empty treasury during admission does not authorize ignoring an unresolved balance or allowance issue. Use a tested quote flow suitable for pre-trade checks or keep that route closed.

Admission obtains evidence only. Never approve, sign or broadcast a swap from matchmaking. Cache common requests, limit firm quote volume and confirm permission for quote-only evaluation with the provider. A quote for assessment can never be replayed for spending. A compatible Uniswap adapter could replace 0x. Circle wallet management, same-chain exchange routing and cross-chain transfers are distinct responsibilities. No bridge or TypeScript SDK is required for the initial Go path.

### Slippage and recoverability

**Launch with 80% recoverability and 1% swap slippage.** One basis point is 0.01%. Seed each route's `route_policies.recoverability_bps` from `pricing.minimum_recoverability_bps` (8,000 bps by default). Use the stored route value for both the contribution and maintenance fee. Each minimum output must independently reach at least 80% of its reference value. This admission check leaves the signed award, fee split and refunds unchanged.

Store `exchange.slippage_bps` (100 bps by default) as a separate global execution tolerance and snapshot it in the immutable configuration. Slippage is measured against expected swap proceeds. Never send the recovery floor as a swap tolerance or derive one from the other.

For the EVM AllowanceHolder adapter send `chainId`, `sellToken`, `buyToken`, `sellAmount` and the shared tolerance. Encode the latter as `slippagePpm = slippage_bps × 100` (10,000 ppm for 100 bps). Use `slippageBps` only for a pinned adapter contract that explicitly requires the legacy units. Never supply both. Apply the same tolerance to contribution and maintenance `/price`, executable maintenance `/quote` and fresh treasury quotes. Verify equivalent protection in other adapters. Invalidate affected liquidity entries, quotes and assessments when the setting changes.

Omit taker, recipient, affiliate fee fields, source filters and gas overrides for the fixed indicative request. Include provider fees in net proceeds. A firm request binds the actual treasury taker, authorized recipient (default to that wallet), required origin for contract wallets and the selected execution path. Validate response fields and simulation for that context. The simple liquidity cache holds only indicative responses. Context-specific evidence retains the full request fingerprint.

For a reference of 100 USDC, an expected 81 with a protected minimum of 80.19 clears the launch ratio. An expected 80 with a minimum of 79.20 fails. A minimum of exactly 80 passes. Use the returned minimum once, with no second deduction for slippage. A revert can still incur costs. Reconcile it before requoting. The policy accepts up to a 20% discount to the reference, which can arise from poor liquidity even with stable prices. All absolute floors, price corroboration and cost tests still apply.

### Evaluate one share on one route

Generate standard shares first. Apply a global floor of **5 USDC per seat** initially, raised by network policy and observed costs. A 10 USDC floor in examples is a stricter configuration. `minimum_units` is a technical or explicitly configured lower bound in the asset's base units. It does not substitute for current market evidence.

Use exact decimal or rational arithmetic and compare by cross multiplication. For input asset `A` with `dA` decimals and output `B` with `dB`, let `P(A)` and `P(B)` be current USD prices per whole unit. Let `S` be one seat in input base units, `U` the approved USDC reference asset, and `T` the configured local fee conversion target. Default to local Circle-issued USDC for both on every network with a verified deployment. Configure a benchmark explicitly where local USDC is unavailable.

```text
F = 3 × (S / 50)                                 gross maintenance units on both shares
reference(X, A, B) = X × P(A) × 10^dB / (10^dA × P(B))    in B base units
floor = max(global_minimum_usdc, network_minimum_usdc)       in whole USDC
cost_floor_estimate = (round_cost + conversion_cost + margin) / 0.06
recoverable = minimum_output × 10000 >= reference × minimum_recoverability_bps
```

The cost floor estimate uses whole USDC throughout and helps prune candidates. It cannot certify an individual amount. Round required costs up in target base units. Keep full precision through both ratio tests. Never round a failing ratio up or accept a fractional base unit.

| Check | Exact input | Required result |
| --- | --- | --- |
| Reference floor | `S` of `A` | `reference(S,A,U) ≥ floor × 10^dU`. Require current listing, technical approval, prices and peg evidence. |
| Realizable contribution | `S` of `A` into `U` | The conservative minimum in USDC units clears the same floor and the recoverability test. Use the benchmark rule below only on a configured benchmark route. Neither the whole pool nor a unit price can stand in for this sale. |
| Realizable fee | `F` of `A` into `T` | Independently pass recoverability for the gross 3% maintenance fee before costs. Require an executable quote when converting. The judge's 2% is never included. |
| Cost coverage | Minimum fee output in `T` | Subtract conversion costs outside the quote once. The remainder must cover all expected platform costs plus safety margin in `T`. No assumed savings from a future batch. |
| Ability to pay | Actual pinned route | Check funding mode, measured setup, execution limits, refund path, budget reservation and availability. At collection verify the exact wallets and signed destinations. |

**Identity conversions.** When the verified input and required output are the same asset ID, use the exact input as expected and minimum output. Record same-asset evidence. Omit that swap request and its conversion expense. Base USDC skips both calls. The 300,000-unit maintenance fee on a 5,000,000-unit share still has to cover costs. No symbol-based shortcut, including for a bridged or counterfeit USDC.

**Other policies.** With local USDC, direct funding can still target USDC or explicitly select the local native asset to replenish gas. Without approved local USDC, set `valuation_mode = benchmark`. Use a verified USDC price in the same environment for valuation only. Require independent, size-specific market evidence of realizable value for this chain and asset, with minimum net proceeds normalized into USDC base units, a source, observation time and expiry. Apply the same floor and ratio. Never infer liquidity from the benchmark alone or construct a cross-chain swap. Require an exact, executable **local** fee quote into the configured treasury currency unless the fee is already in it. Choose an approved local asset with a tested treasury and funding path. Bitcoin uses this policy with BTC as its target and `funding_mode = deduct`. For BTC obtain an independent market quote for the full share. For example, convert net USD bid proceeds at the current USDC/USD rate. Store source, size, conservative proceeds and expiry. The BTC maintenance leg is an identity conversion. Require the gross fee to cover the [two success transactions](#bitcoin-miner-fees), other platform costs and the safety margin. Changing valuation mode requires a new treasury policy and fresh assessments.

**Worked example.** Two 100 XYZ contributions produce 190 XYZ for the winner, 6 XYZ maintenance and 4 XYZ judge compensation. At 0.12 USDC per XYZ, the share reference is 12 USDC and the fee reference is 0.72 USDC. At 80%, the respective thresholds are 9.60 and 0.576 USDC. Minimum outputs of 11.95 and 0.60 USDC clear both. With 0.02 conversion expense, 0.30 round costs and 0.05 margin, `0.60 − 0.02 ≥ 0.35`. If selling 6 XYZ instead guarantees only 0.57 USDC, the fee still covers costs but fails recoverability. A 60 XYZ batch quote cannot rescue it.

### Cache expiry and reassessment

Store positive and negative results with their reasons. Index durable quote evidence by provider and account, route, network, sell and buy IDs, exact sell units, request type, execution context including taker, slippage and all variable request settings. A change solely to recoverability permits reassessment using the same unexpired proceeds. Coalesce identical concurrent requests. Invalidate on changed code, mapping, eligibility, listing, limits, costs, price version or exchange evidence. Recompute the assessment using still-valid inputs. Refresh only expired inputs. Expiry is exclusive at the earliest deadline of the technical pass, listing, prices, quotes, fee estimate and required operating observations. Never extend a provider deadline. Effective validity can end sooner on an invalidation. Technical passes have their own longer lifetimes.

Check absolute requirements first. Missing liquidity, a failed floor or insufficient fee proceeds always exclude the amount. Flag implausibly high quotes or inconsistent references for review. Then apply the following launch policy to **each** required conversion. The worst result controls.

| Minimum proceeds relative to reference | Action |
| --- | --- |
| At least 80% | Pass the ratio check with current evidence. |
| Below 80% | Reject the amount for this route. |

Reference prices update on the [hourly schedule](#reference-price-schedule). When reassessing an amount, reuse valid evidence and obtain expired exchange quotes on demand. If a required reference price is missing or stale, keep the assessment pending until the scheduled worker supplies it.

The [available list](#browse-join-and-review) is a set, potentially with gaps or an upper bound. Market depth at one size proves nothing about another. Recheck the intersection of generated amounts, technical passes, current economic passes and route availability at discovery, creation or reuse, joining, quick play, promotion, provisioning completion and immediately before opening collection. Capture an assessment ID for every decision. A cached answer is a hint until revalidated under lock.

### From request to decision

```text
prepare(candidate)                            outside the business transaction
  load current policy and technical evidence for this mapping and share
  reject incompatible routes before spending any exchange quota
  if a required listing or price is missing
      enqueue the missing work once, return pending
  return a matching unexpired assessment if all dependencies are unchanged
  check reference floor, then share liquidity, then fee liquidity and costs
  for each leg reuse valid evidence or check the exact input on demand
  publish pass, deferral or rejection only if versions and worker generation still match

admit(candidate)                              inside the transition transaction
  acquire the parent and admission locks in the documented order
  select a current pass for this share on one route
  verify current time, dependencies, limits and transition-specific checks
  record the assessment ID in the new record or event
  commit the whole transition or roll it back
```

Use a bounded refresh queue for active or requested shares. Discovery reads cached results and can enqueue missing work for the requested asset. Do not poll firm quotes for every generated denomination. A hidden lobby can become visible again after a requested assessment succeeds. Economic evidence is reusable across rounds with identical assumptions. At the final gate bind preflight to the specific round and terms. If actual destination costs exceed the assessment's allowance, require a fresh sufficient assessment and resize reservations before opening. A generic pass never overrides a failed preflight.

For a diagnostic trace follow `rounds.collection_assessment_id → denomination_eligibility`. The route policy gives the funding mode and treasury policy. The three primary price IDs identify input, reference and target valuations. Each required global price ID identifies the corresponding corroboration. A null quote on a passed leg requires the [identity or benchmark rule](#evaluate-one-share-on-one-route). The event supplies the terms-specific preflight and capacity evidence. Historical replay uses these IDs, never the current offer list.

[Contents](#contents)

## 7. Funding network costs

### Circle Gas Station

Prefer sponsored execution on tested routes. Keep the network's native fee currency, original settlement asset, reference currency, treasury target and billing currency separate. A sponsored Base round transfers USDC, consumes ETH on chain and leaves a USD bill. Selling to USDC does not settle that invoice.

For sponsored EVM transfers, create two developer-controlled SCAs using `POST /v1/w3s/developer/wallets`. Use the environment-specific chain code, for example `BASE-SEPOLIA` or `BASE`, `accountType=SCA` and independent durable requests. If batching creation is later supported, preserve recovery and unambiguous seat assignment for each wallet. An ordinary externally owned EVM account (EOA) does not qualify for this route. The ERC-4337 path uses a bundler and a paymaster. Verify actual sponsorship for the specific account, policy and operation. Validate Solana EOA sponsorship independently. On a [directly funded](#direct-funding) managed route the platform supplies gas and Circle still submits the transfer. Budget direct funding separately for any future signing-only route.

* Enable and test the per-network sponsorship policy and funded billing method. Verify testnet defaults and mainnet activation separately. Configure daily value, daily operations, blocked addresses and per-operation limits. Use ordinary transfers for consolidation, refunds and individually submitted payouts. Use contract execution for a [Circle payout batch](#circle-payout-batch). Verify sponsorship and limits for both request types. No separate sponsorship call appears in the business flow.
* For individual transfers use `POST /v1/w3s/transactions/transfer/estimateFee` when feasible before commitment and always refresh before `POST /v1/w3s/developer/transactions/transfer`. For a batch, estimate contract execution with the complete call list. Simulate both possible winners before collection. Refresh the estimate for the winning plan after consolidation. Enforce an application cap even on the first outgoing transfer, where the provider cap may not apply. Model deployment on B's consolidation and A's first payout, or on the funded wallet's refund. Measure fresh and subsequent operations separately. Include rollup data costs as applicable.
* Use one fee tier (for example, `data.medium`) from the Circle `estimateFee` response for each estimate.
  * **EVM networks.** Multiply the gas units (`gasLimit`) by the estimated price per unit in gwei. Use `gasPrice` for legacy pricing. For EIP-1559, use `min(maxFee, baseFee + priorityFee)`. On Arbitrum, use zero for the omitted priority fee. Divide the product by `10^9` to get the execution estimate in the native currency. Add any separate `l1Fee` once, already in native units. Do not add `networkFee`.
  * **Non-EVM networks.** For Circle transfers, use the tier’s `networkFee` directly in the [native fee currency](#network-coverage). On Solana, `data.medium.networkFee` is a decimal amount in SOL. Bitcoin follows the separate [BitGo miner fee rules](#bitcoin-miner-fees).
* The provisional $0.05 Base scenario assumes four separate sponsored operations. Measure consolidation and the full three-call batch independently before enabling batching. Never infer a gas discount from the operation count. Account for sponsorship processing (planning rate 5% on network fees), applicable taxes and wallet charges separately. An estimate for an already deployed account cannot establish the cost of a new pair. Keep fiat working capital through billing and a recovery procedure for sponsorship suspension.

### Estimating a round

Expose `FeeEstimator.EstimateTransfer(ctx, request)` and `EstimateRound(ctx, request)` with EVM, Solana and Bitcoin adapters. Return the operation plan, native units, USD valuation and source times, setup and provider costs, confidence, allowances and expiry. Separate gas used (work), gas limit (bound), unit price (market) and actual charge. Keep the asset and network in the evidence even where a cache key only needs the asset ID.

| Stage | Required estimate |
| --- | --- |
| Asset verification | On an EVM fork measure recipient balances of zero and nonzero in the token, fresh and deployed wallets, each call and the actual batch. Include both winners and each refund path. Persist per-operation gas and assumptions in verification results. Recheck active profiles daily and after changes. |
| Discovery and admission | Combine verified profiles and historical measurements with current unit prices, native/USD and the configured risk margin. Recalculate offers when any input changes. |
| Before collection | Simulate the actual addresses and amounts for both winners, each single refund and both refunds. Bind results to the pinned route, terms and a recent block. Use transaction-specific estimates where supported. An unfunded source can make a provider simulation fail. Require an independently validated conservative model or defer. |
| Before dispatch | Reprice remaining operations, then request an exact estimate from the funded wallet for the actual transfer or full call list. Verify safety limits, sponsorship, balances and recipients. Record changed estimates separately from completed expenses. |
| After execution | Match the provider charge and the independent receipt for each operation. Record failures that incur fees. Refresh comparable history and reconcile invoices. |

**EVM.** Poll `GET /v1/w3s/developer/transactions/feeParameters?blockchain=ETH&accountType=SCA` with the actual chain code and account type about once per minute. Share each observation across assets, pending jobs and replicas. For one account type on nine networks this takes nine calls per refresh. Select one consistent `low`, `medium` or `high` tier and use the [fee arithmetic](#circle-gas-station). Cross-check with network RPC such as `eth_feeHistory`. A pinned fork measures work at a known state. It cannot predict congestion. For reserve stress tests price conservative units at the greater of current and recent p95 unit price, plus a duration-dependent allowance. Include separate L1/data fees once, wallet deployment, verification, sponsor processing, taxes and any rent. Confirm the profile covers Circle's complete operation. Plain ERC-20 gas alone is insufficient.

**Solana.** For each message use `simulateTransaction` for compute and effects, `getRecentPrioritizationFees` for the priority input and `getFeeForMessage` for the constructed message fee. Compare with Circle's native SOL estimate. Count base signature fees and priority once. For SPL derive every required ATA, check its program and state and use `getMinimumBalanceForRentExemption` for the actual account length. Budget account creation transactions and rent separately. Require pre-existing recipient accounts where practical. Include each missing platform-funded destination in the applicable branch. Test provider approval for ATA sponsorship separately from transfer sponsorship. Initially assume no recovery of rent. Never repeatedly close sponsored accounts for rent. Independently funded empty accounts require a proven closure, authorization, recovery and late-deposit procedure before recognizing any recovered funds.

**Bitcoin.** Request `GET /api/v2/{coin}/tx/fee` on the correct environment. Normalize rate units, construct and size both settlement steps and each direct refund, and apply [signed caps and dust checks](#bitcoin-miner-fees). Use Bitcoin transaction sizing in place of an EVM gas profile.

### Comparable gas history

For a cache hit require matching `provider_asset_id` (including provider, network and account type), execution profile, funding mode, settlement method and payout batching. Include any material deployment or cost-allocation change. If multiple routes apply, retain separate statistics inside the asset entry. A change only to the floor, recovery threshold or policy ID preserves history. Estimate conversion independently.

1. Require `finalized = true` on `COMPLETED`, `REFUNDED` and [`SETTLED_WITH_SKIPS`](#settling-with-skips) rounds. A skipped settlement also needs positive actual pool cost. Join each round to **its own** policy, including disabled policies. Require compatible execution settings.
2. Read [`cached_pool_cost_usd`](#cached-pool-cost) for the execution cost of each finalized round. This includes charged failures and retries and counts an atomic batch once. Exclude all active rounds and unfinalized terminal settlements before limiting the sample. Apply the same filter to component and percentile statistics. Keep exceptional returns, abandoned setups, operating transfers and conversion overhead separate.
3. On ordinary EVM transactions read `gasUsed × effectiveGasPrice` from `eth_getTransactionReceipt`, plus separately charged data fees. For sponsored SCAs use individual `actualGasUsed` and `actualGasCost` by user operation, as in [expense reconciliation](#expenses-and-reconciliation). Calculate per-operation means, median, p95, maximum and count for gas units and costs independently. Track unit-price history separately. Segment by purpose, share and first use for diagnostics.
4. For a qualifying `SETTLED_WITH_SKIPS` round also require **positive measured pool usage** to extrapolate gas. On Solana use the observed network fee in lamports. If every step was skipped or usage is zero, exclude the round. If usage is unknown, defer it until evidence arrives. Take the latest 100 eligible rounds across all outcomes by default, ordered by `finished_at` and round ID descending. Fall back to simulation and provider estimates when the sample is too small.
5. Multiply each round's actual cost by its outcome multiplier **once**, then take the arithmetic mean with one vote per round. Use **2×** for a qualifying `SETTLED_WITH_SKIPS` round, including one paid refund alongside a skip. This replaces any refund multiplier for that round. Apply the same factor separately to measured gas units when estimating full-round usage. Preserve actual costs and gas units for accounting and diagnostics.

| Ethereum USDC, two fresh sponsored SCAs | Planned gas | Multiplier | Success-equivalent gas |
| --- | ---: | ---: | ---: |
| Consolidation and atomic payout | 800,000 | 1.0 | 800,000 |
| One direct refund | 360,000 | 2.2 | 792,000 |
| Two independent refunds | 720,000 | 1.1 | 792,000 |
| Only consolidation executed | 342,834 | 2.0 | 685,668 |
| Only the atomic payout executed | 402,448–453,736 | 2.0 | 804,896–907,472 |
| One refund executed, the other skipped | 360,000 | 2.0 | 720,000 |

Doubling assumes two similarly priced steps. The table shows how the estimate changes depending on which step ran. Calibrate per route, especially when the payout uses three separate transactions. The consolidation and payout estimates include deployment of B and A respectively. The payout extrapolates a measured two-recipient batch with a simulated third transfer. Each recipient starting with zero USDC added about 17,100 gas in the simulation. Neither the 800,000 estimate nor a historical percentile is a cap. Validate the planning figures on other routes before use. No public transaction analytics service or prefunded wallet for each token is required.

Record actual mean, median, p95, count and oldest/newest completion time by outcome for profitability, reserve calibration and reporting. Track waiting estimates, pending exposure and forced dispatches separately to measure scheduling bias. Compare the last 10, 100 and 1,000 rounds with 30- and 90-day windows. Recheck the active execution settings before publishing a refreshed entry.

### Denomination planning

Keep the initial 5 USDC global minimum. Test 5 per seat for Base, Optimism, Arbitrum, Polygon, Monad, Unichain, Arc and Solana, 5 and 10 for Avalanche, and 20 with bounded delay or 50 for immediate execution on Ethereum. Treat these as candidates for network floors. Measure before activation. A 5 USDC share produces 0.30 USDC gross maintenance on success. Refunds earn zero.

* **Solana illustration.** At $59.30/SOL, two 165-byte ATA deposits of 754,475 lamports cost about $0.08948, four transfers at 38,800 lamports each cost $0.00920, and 5% processing adds $0.00046. With two $0.05 wallet charges about $0.10086 remains before setup transactions, taxes, refunds and overhead. Three additional recipient accounts would consume about $0.134 more. Requery rent and fees for the actual accounts.
* **Avalanche illustration.** At $5.49/AVAX and 800,000 provisional gas, 22.16 and 39.57 nAVAX per unit give about $0.102 and $0.182 with processing. Two $0.05 wallets leave about $0.098 and $0.018 respectively. The short sample and Ethereum-derived gas units require longer chain-specific validation.
* **Ethereum illustration.** A replay with 696 overlapping hourly starts, 800,000 gas, $0.10 of wallet costs and up to 24 hours of waiting still left about **−$0.068** on average at 5 per seat. It priced the whole plan at one hourly price. Validate sequential operations, actual retry cadence and deadline costs before relying on any savings.

For a target margin `m` on maintenance, screen for a whole-USDC share of at least `expected_total_cost / (0.06 × (1 − m))`, with `0 ≤ m < 1`. Include allocated refunds, failed and abandoned work, wallets, platform-paid settlement costs, conversion and overhead once. At $0.50 cost, dollar parity and 50% margin, the threshold is about 16.67 USDC and the next standard share is 20. Apply the full minimum-proceeds test per share. Optionally use different suspend and reactivate thresholds, for example suspend below 40% expected margin and require sustained recovery above 50%. Never use hysteresis to override a hard admission requirement.

### Transaction cost recovery

For new account-network rounds use `excess_4usd_v1` under [version 8 consent](#cost-recovery-consent). The platform covers the first **$4 of estimated network cost per transaction**. A consolidation is one transaction. An atomic three-recipient batch is one more. Separate award, maintenance and judge sends each get their own allowance. Each direct refund gets one, including a separately authorized return. Never apply this rule on top of Bitcoin miner deductions.

**Convert each estimate independently.** Use the pinned route's [fee calculation](#circle-gas-station) at the signed medium tier, including applicable data fees once. Start with the intended transfer or full batch. Re-estimate the resulting positive outputs and require a consistent estimate before committing. If a zero result prevents simulation of net outputs, verify the estimate for the original payable amounts. Conflicting or unreliable estimates require review. Exclude deposits, rent, provider charges, taxes, retries, treasury conversions and later sweeps. Use the promotion assessment's verified USD prices for both the native fee currency and the exact round asset. Store the native observation in assessment evidence and the asset observation in `input_price_id`. Show both values and timestamps before consent. The rate stays fixed so price changes, missing live quotes or a subsequent delisting cannot rewrite the agreement. A different rate requires a new agreement.

```text
estimated_usd = estimated_native_network_fee × signed_native_usd
excess_units  = ceil(max(estimated_usd − 4, 0) × 10^asset_decimals / signed_asset_usd)
```

Use exact decimals and round up only once per transaction to the smallest asset unit. The signed estimate determines recovery. On Ethereum the gas limit bounds execution. The sender pays for gas used, so actual expense can differ from the estimate. Record the difference. Never charge a retry or adjust a participant's allocation after dispatch.

**Refund.** For an individual obligation of `R` units and excess `E`, send `R − E` directly and assign `E` in that wallet to the platform on confirmation. If `E >= R`, permanently skip that refund and assign exactly `R` to the platform. Evaluate the other seat independently. No maintenance or judge fee applies.

**Award.** Denote the original share by `S`. Keep maintenance `M = 3% × 2S` and judge compensation `J = 2% × 2S` fixed whenever the payout executes.

1. Test consolidation against wallet B's qualifying share. If its excess `C >= S`, permanently skip it. Assign B's `S` to the platform, set available principal `A = S` in wallet A and carry zero. Otherwise move all `S` to wallet A. After finality use `A = 2S` and carry `C` into the payout. An uncertain or failed consolidation cannot take the skip path.
2. Estimate the final payout independently against the available principal. Let `P` equal the batch excess, or the sum of three individually computed excesses for separate sends. Freeze all amounts together before any of the three can leave the wallet. The winner receives `A − M − J − carry − P`. Combine `M + carry + P` in the existing treasury transfer and send `J` to the judge. Preserve distinct accounting for maintenance, cost recovery and judge compensation.
3. If the winner would receive zero or less at the final check, permanently skip the entire payout plan. Assign exactly `A` to the platform in wallet A. Nobody receives an outgoing transfer, including the judge. Record no additional maintenance, recovery or judge payment. Never count B's skipped share twice. A positive but technically unspendable output requires review under the normal safety rules.

| Two 5 USDC shares, signed USDC price $1 | Consolidation estimate | Batch estimate | Winner | Treasury transfer | Judge | Assigned in wallets |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| Both within allowance | $4 | $4 | 9.50 | 0.30 | 0.20 | 0 |
| Both exceed allowance | $5 | $6 | 6.50 | 3.30 | 0.20 | 0 |
| Only consolidation skipped | $9 | $5 | 3.50 | 1.30 | 0.20 | 5 in B |
| Only payout skipped | $5 | $12.50 | 0 | 0 | 0 | 10 in A |
| Both skipped at equality | $9 | $8.50 | 0 | 0 | 0 | 5 in each |

**Finality of a skip.** Use the existing [signed wait](#scheduling-payouts-and-refunds) to give prices time to fall. Until the deadline a zero result is provisional. At the deadline or later, require a fresh verifiable estimate on the signed route and independent validation of the calculation by the signer before recording a permanent skip. Honor zero wait. Missing evidence, failed simulation, unavailable sponsorship, insufficient operating funds and unknown broadcasts never establish a skip. Resolve any previous attempt first. A skipped submission has no transaction ID, on-chain execution expense or retry. Its [cost decision](#transaction-cost-decisions) and allocation survive subsequent price changes.

**What $8 covers.** With perfect estimation and full recovery at the signed price, two executed transactions leave at most $8 of estimated network cost with the platform before maintenance. Four separate transactions can leave $16. Two successive one-seat refunds at $4 each consume $8 and advance the ramp by two rounds once both are financially finalized. A third can bring that to $12. Estimates, actual charges, retries and the realizable value of tokens left in a wallet can diverge.

Before expanding after the first [qualifying round](#currency-ramping), invalidate the prior assessments, reconcile charges and recheck each share using the more conservative of the first comparable [normalized cost](#comparable-gas-history) and the current route estimate. Under the asset promotion lock, queue that refresh and pause new promotions in the transaction that first qualifies the round. This can be the terminal transaction, the later transaction that first sets `finalized = true` or a correction from zero to a positive actual cost on a finalized `SETTLED_WITH_SKIPS` round. An expense timeout alone releases capacity without qualifying the round. Invalidate affected gas service entries on late completion or correction, preserving the original `finished_at` ordering. Also reassess on expensive refunds, skips and unexpectedly high charges, even when every step was skipped and there is no gas sample. Never use expected forfeitures to qualify a share. Currency ramping limits concurrency. A lifetime subsidy ceiling would additionally require a cumulative asset budget, enforceable bounds on all spending and reservations before commitment.

### Scheduling payouts and refunds

**Default both payouts and refunds to a maximum of 24 hours on every launch network, including Bitcoin.** This is the longest the platform may wait for lower fees. Submit as soon as the payment is safe and affordable. A provider outage, missing authorization, a hard fee cap or an unconfirmed dependency may still block submission. Confirmation can take longer. Disclose this distinction before consent.

```toml
[payments]
max_payout_delay_seconds = 86400
max_refund_delay_seconds = 86400
```

Resolve each setting independently in the range 0 to 86,400 seconds before preparing the messages. Zero disables waiting for cheaper fees. Include the explicit refund limit in each seat's payment preferences and both limits in the common terms. Verify the signed values even when they equal the defaults. Never fill in a missing signed field or apply a later configuration change to an existing obligation. Poll shared network fees every minute and review deferred work every five minutes or sooner at its deadline.

For example, the judge's decision is accepted at 12:00 UTC on Monday. If fees are affordable at 12:10, begin settlement then. Under the default terms, stop waiting for cheaper fees at 12:00 UTC on Tuesday. If consolidation confirms at 12:05 on Tuesday, submit the remaining payouts as soon as they are safe. The platform cannot start a fresh 24-hour wait for each payment.

1. At outcome readiness freeze the preferred fee budget, timestamp and absolute deadline. All success steps share the original decision time, including payouts blocked on consolidation. Pool refunds share the first time the refund is due and verifiable, using `decide_by` for an undecided fully funded round. For an exceptional return use the original verified receipt time. Missing instructions and retries never restart the clock.
2. Initially prefer spending up to 50% of the maintenance value on the success path. Use its frozen admission valuation. Use independent network-specific refund budgets because returns earn no fee, for example $0.10 on Ethereum or $0.01 on Base per direct return. On Bitcoin use the retained BTC valuation for the preferred USD budget when available. Always enforce the [signed satoshi caps](#bitcoin-miner-fees) in integer satoshis, including after the deadline. Track the remaining plan, including both returns if applicable. Deduct actual costs already incurred, including failed attempts. Keep these preferences separate from reservations, signed caps and hard provider limits.
3. Claim due work, reprice remaining units locally from shared network observations and the retained valuation, then refresh transaction-specific estimates near affordability or the deadline. If a discretionary price input is missing skip price-based delay. Never require live exchange or market prices. If still above budget and before the deadline, store the estimate and reason, increment the deferral count, set `next_check_at = min(now + 5 minutes, fee_deadline_at)`, release the lease and commit. No sleeping worker or open transaction.
4. Execute as soon as affordable or when the deadline arrives regardless of profitability. Apply the [v8 decision](#transaction-cost-recovery) before sending. A permanent skip ends that step. Execution safety, permissions, dependencies, funds, actual fee caps and provider availability can still block payable transfers. Escalate and keep retrying safely if blocked. Never change the outcome, destination or signed amount. Reconcile submitted or uncertain operations before any replacement. Keep the same deadline through restarts, outages and retries.

Stagger estimates and prioritize approaching deadlines. At one check per five minutes, 5,000 waiting operations would require about 16.7 calls per second if each hit an estimator, before multi-call plans. Size limits per endpoint and account, share network prices and reserve capacity for actual submission and reconciliation. Store every deferral observation. Report wait percentiles, estimated and realized cost, forced dispatch rate and unresolved exposure.

### Reserve before spending

Estimate successful-round costs across the entire lifecycle. Include two wallet creations and activity, account setup, scans and reconciliation, gas provision, consolidation, payouts, provider charges and conversion costs. Include platform expenses for refunds, failed attempts, abandoned wallets and infrastructure when setting sustainable minimums. Deduct expenses inside a quote only once. Plan for the gross 3% in the original asset on a paid account-network award. Exclude contingent cost recovery from admission revenue. Keep their gas separate from principal even when they use the same currency. On Bitcoin use the gross 3% for the identity quote and include estimated consolidation and final payout miner fees once in `operating_cost_units`. Exclude refund miner fees from platform costs. Never count unearned fees as cash on hand.

For each spend or volume limit track capacity in its own currency or count. At promotion reserve setup and the maximum across success, either single refund and the two-refund branch. Add independently available capacity for exceptional returns, retries, provider limits and price spikes. Branches are mutually exclusive. Budget refunds without relying on cost recovery or skipped balances. Seed required operating reserves before admitting the first round. For Bitcoin reserve provider and service capacity. Check miner fee feasibility separately against the signed amounts. No BTC operating balance or fee top-up is required for these spends.

```text
payout_cost = cost of the full batch or sum of the three separate payout costs
remaining_required = unavoidable_remaining_setup
                   + max(consolidation + payout_cost, refund_from_A, refund_from_B,
                         refund_from_A + refund_from_B)
                   + exceptional_return_allowance + retry_and_safety_allowance
available = limit − consumed − outstanding_reservations
```

Lock all affected budget rows in stable order, read live reservations in a new statement, test each limit and commit the reservation with the round. Do this across all routes sharing a policy or billing account. Refresh against actual wallets before collection. Grow the reservation atomically or defer. Carry unresolved commitments across period resets. On charge, move the consumed part out of the remaining reservation into actual usage in the same transaction. Retain headroom for unknown results. After cancellation or final settlement release only reconciled unused capacity. Preserve known return obligations and maintain a separate contingency reserve for late receipts on retired wallets. Keep evidence in the round event. Prioritize awards, refunds and reconciliation over new admissions and treasury trades.

Once collection opens, check execution limits using the provider and reserved funding units directly. Never call a market-data provider to decide whether to honor an award or refund. Record USD translations asynchronously if needed. A local reservation cannot guarantee future provider service. If sponsorship disappears, block new admissions, keep scans running, reconcile work already submitted and alert operators. Restore billing or policy capacity before resuming with the original IDs. A separately approved emergency procedure may supply native gas to the same wallet when technically supported and tested. Otherwise hold the unsafe payment. Never silently change the signer, wallet, method or amount.

### Direct funding

For account networks without sponsorship use a tested `direct` route. Configure an isolated platform operating wallet per network and fee asset with its own provisioning job and signer limits. Check its provider mapping, asset, balance, network, spend authority and fee reserve on startup and before collection. ETH held on Ethereum cannot fund Base gas. Replenish from previously earned revenue under separate authority.

Fund the required wallets with measured native gas or rent as needed. Persist each setup, top-up and recovery operation before dispatch with stable ID, amount, network, asset, source, destination, provider reference, round, state and evidence. Link it from `round_events.details`. Use the [same recovery rules](#durable-provider-operations) as payouts. Account for the cost of provisioning itself. Recognize internal transfers before deposit matching, particularly when principal and gas share an asset. Recover or separately account for residual balances on retirement. Never sweep unclassified funds.

With account transfers there are two payer-initiated deposits and four platform transfers on success, before any extra gas provisioning. A Circle payout batch reduces the four platform submissions to two, one consolidation and one batch. Each payout still has its own transfer evidence. One direct refund needs one outgoing transfer. Two need two, with no consolidation or fee payout. Price each exceptional return and retry separately. Bitcoin uses the two-step [consolidation and payout](#bitcoin-settlement) at launch.

### Bitcoin miner fees

The BTC route uses `deduct`. Compute each transaction fee in satoshis as the sum of the verified input values less the sum of **all** outputs. For pool payments use only accepted deposits and the confirmed consolidation output. Return a nonqualifying receipt in a separate spend of that specific outpoint with its own signed preference and cap. No fee top-ups, change, sweeps or extra inputs are needed. Charge only the miner fee of each transaction that settles on the canonical chain. Provider charges, wallet setup, failed builds and the funder's original sending cost are outside these deductions.

| Outcome | How to pay the miner | Example with a 500,000 sat share |
| --- | --- | --- |
| Single refund | Spend the one accepted deposit `S`. Return `S − R` where `R` is the refund transaction fee. The platform and judge receive zero. | With `R = 600` the refund is **499,400**. |
| Two refunds in one transaction | For total fee `B` charge each refund `floor(B / 2)`. If the fee is odd, charge one of them the remaining satoshi. Subtract each charge from its own deposit. | For `B = 901` the charges are 451 and 450. Outputs of **499,549** and **499,550** plus 901 equal 1,000,000. |
| Successful round | Charge both consolidation fee `C` and payout fee `P` to gross maintenance `G = 3% × 2S`. Treasury receives `G − C − P`. Pay the full 95% award and 2% judge allocation. | With `C = 500` and `P = 1,000`, maintenance falls from 30,000 to **28,500**. The winner gets **950,000** and the judge **20,000**. |

**Success in two wallets.** Wallet 2 sends `S − C` to wallet 1. Wallet 1 now spends `2S − C`. In the example this is 999,500 sats. Its three outputs total 998,500 sats, leaving exactly 1,000 for the final transaction. Deduct `C` only once from the original gross maintenance allocation. If a future signed `joint_spend` spends both deposits together, set `C = 0`.

**Record the full expense.** The success example earns 30,000 sats gross. Record **500 + 1,000 = 1,500 sats** of actual execution cost borne by the platform and **28,500 sats** of net revenue. At an illustrative $100,000 per BTC for both operations, their USD expenses are $0.50 and $1.00. The complete `cached_pool_cost_usd` is $1.50. A 600-sat single refund at that price contributes $0.60 to pool execution cost, all borne by the refund recipient. Platform revenue and platform miner expense for that refund are both zero. Record exceptional returns separately from the pool.

Retain BitGo's nullable `feeString` verbatim in the provider evidence whenever supplied. Verify the unit and parse exactly. Compare it to the full transaction fee computed independently from canonical input values minus every output. For a batch, compare before allocation. Missing or null provider data cannot establish zero. A discrepancy requires review. Use the independently verified fee for settlement and require [historical valuation](#expenses-and-reconciliation) for financial completion.

**Batching two refunds.** A two-seat timeout normally creates two separate transactions. Optional cross-round batching pairs two independently due qualified refunds from different rounds. Each wallet contributes exactly its own accepted outpoint. Split equally even if the deposits differ. Choose the first member uniformly at random once when forming the pair and persist the order before signing. The first member bears any odd satoshi. Reuse that order on retries. Allocate the fee once, keep distinct outputs even for the same script and verify that the two charges sum to `B`. Never charge the full batch fee twice.

Use individual refunds by default. Only pair ready refunds on the same network, asset and provider mapping if both agreements permit the linkage and a verified provider profile can authorize both independent wallets in one transaction. Require that each charge fits its own cap and costs no more than the corresponding individual quote. Never wait for a partner or require batching for admission. If pairing is unavailable, plan separate spends before committing any batch. The initial BitGo profile uses single-wallet spends. Batched refunds and joint awards have separate capability checks.

**Limits before collection.** Price the success, single-refund and double-refund paths independently, testing both refund scripts. Include transaction overhead, each input's maximum witness size and all output scripts. For a rate in satoshis per virtual kilobyte use `ceil(rate × estimated_vbytes / 1000)`. Verify provider rate units and limits, relay policy and script-specific dust thresholds. Freeze a combined settlement ceiling `btc_award_cap_sats < G` and a per-refund ceiling `btc_refund_cap_sats < S`. Require positive caps, room for both success steps, and spendable outputs at the caps. Reject infeasible shares before payment. Show the gross amounts, estimates, maximum deductions and minimum receipts before consent.

**Execution.** Refresh the fee rate and size estimate for the selected inputs and outputs before signing. Check `C + P` against the award cap before consolidation using a conservative payout estimate and again using the confirmed `C` before payout. Check each refund allocation independently. Charge only the verified fee within the cap. If fees exceed a cap or an output becomes unspendable, hold the affected work, alert and retry when safe under the same terms. Preserve an already confirmed consolidation. Never drop an output, bill the winner or judge, bill a different refund for a shortfall, or take a second deduction on retry.

[Contents](#contents)

## 8. Signed API

All participant routes below use `/v1`. Public reads are anonymous. Every participant mutation and every restricted read carries one signed command. The separate [provider callbacks](#webhook-delivery) use provider authentication and can only submit observations. They cannot issue participant commands. Keep both platform wallets' private keys out of the API, messages and responses.

The API spells states in uppercase. SQL stores lowercase. IDs like `L1` and `M2` stand for UUIDs. Network identifiers such as `eip155:1` and `bitcoin:mainnet` are stable registry keys. Amounts travel as unsigned base-10 integer strings in the asset's smallest unit. Reject fractions, exponents and out-of-range values before database conversion. Use exact arithmetic in Go.

### One signed command format

A signing identity is a public claim of signing authority. Verify it over the exact command, then check the signer's permission for the named resource, seat and phase. There is no login, session cookie, bearer token, separate HTTP signature or default scheme. A client needs no prior account or platform CLI. Keep provider credentials and wallet access independent from identity.

| Canonical `signing_id` | Initial verifier |
| --- | --- |
| `eip191:0x…` | EIP-191 personal message over the UTF-8 bytes. Compare the recovered externally owned account with the normalized 20-byte address in lowercase hex. Contract-wallet validation via ERC-1271 is outside this version. |
| `ed25519:…` | A 32-byte public key in lowercase hex. Verify the 64-byte signature over the original bytes with Go's Ed25519 library. No blockchain account is needed. |
| `bip322:bc1q…` | BIP-322 simple proofs for native P2WPKH only. Validate the deployment's configured Bitcoin network, address checksum, witness version and program. Render lowercase Bech32. Verify the proof for the exact message and script with a tested library. Reject unsupported proof formats and scripts. |

Validate scheme, encoding, length and network before canonicalization. Reject mixed-case invalid encodings, aliases in signed bytes, unknown schemes and ambiguous proofs. Dispatch to exactly one verifier. An agent can generate Ed25519 keys locally, as can a browser using Web Crypto. An optional identity creation page runs entirely on the client. Never send private keys to the service. A Bitcoin-only contributor can use BIP-322 without obtaining an EVM wallet. Any supported identity can participate in any supported asset. Changing payment destinations in later rounds preserves identity. Different keys or schemes have independent histories. There is no implicit linking, key recovery or reputation transfer.

Use a shared renderer for clients, servers and witnesses. **Version 8** applies to new account-network payment preferences and round authorizations under [cost recovery consent](#cost-recovery-consent). Keep version 7 for other commands, existing v7 rounds and Bitcoin. The HTTP API stays at `/v1`. Keep all earlier bytes, mode labels, renderers and payment rules. Never reinterpret an old signature as consent to a deduction, permanent skip, different refund policy or delay.

In v7, endorsements identify the selected internal judge model when applicable. Each contributor's payment preferences authorize the [return of nonqualifying transfers](#tracking-every-transfer) independently of round authorization. The [common terms](#frozen-round-terms) include the refund policy and the maximum time the service may wait for lower network fees before submitting payouts and refunds. Bitcoin also requires the `btc_net_v1` deduction policy. Reject missing or mismatched fields. Each message starts with the following lines, then the ordered action fields. This example abbreviates the public key and round UUID.

```text
1F91D v7 read_round_terms

deployment=1f91d.com
signer=ed25519:8f3a…
nonce=14299e25-4df5-4471-bc96-9706fbef7496
expires_at=2027-01-15T12:05:00Z
round_id=R1
```

Use UTF-8, LF including a final LF, one blank line after the first line, lowercase UUIDs, decimal integers without leading zeros, UTC seconds ending in `Z` and explicit `null` for absent fields. Use the network adapter's canonical address and currency locator spelling. Encode free text as JSON strings with control characters escaped and ordered lists as compact JSON arrays with fixed field order. Reject duplicate, unknown, omitted or trailing fields. A command binds one deployment, signer, action, subject and all behavior-changing parameters, including path IDs, query filters, pagination and concurrency guards. Pin action-to-route mappings and renderer versions. Freeze signed deadlines at UTC whole-second precision before rendering and persist those same values. Compare live server time without rounding it down. Reconstruct the expected bytes from the request and authoritative records. Require byte equality, a valid signature, timely acceptance and permission. A valid signature alone confers no role. A `read_round_terms` command for R1 cannot authorize R1 or disclose R2. Use one verification entry point with a scheme-specific implementation. Only the action's handler can apply its resource and role checks.

* **Transport.** Use TLS. Send `message` and `signature` in the JSON body for POST, PATCH and PUT. For GET and DELETE send `1F91D-Command` (unpadded base64url of message bytes) and `1F91D-Signature`. Use prefixed hex for EIP-191 signatures and standard base64 for Ed25519 signatures and BIP-322 simple proofs. Redact both fields and headers. Never place proofs in URLs. For every mutation set `Idempotency-Key` to the signed nonce UUID.
* **Restricted reads.** Apply a short lifetime, for example at most 60 seconds from server time. Verify and authorize against one consistent snapshot. Atomically insert `(signer, nonce, expires_at)` into `read_nonces` on the shared primary. After any lock wait recheck expiry. Commit the reservation before releasing data. Reject duplicates and expired requests across replicas. Delete expired rows using the same database clock. Use a fresh nonce on retry, `Cache-Control: private, no-store` and no durable receipt, response or authorization. Read and mutation actions are disjoint.
* **Mutations.** Keep accepted bytes and decoded signatures in `authorizations` and results in `command_receipts`. Reuse the same nonce on an exact retry. See [transaction ordering](#one-command-one-result).
* **Workers.** Timers, provisioning, scans, verification, reconciliation and internal job claims use internal service authority and audited events. Never fabricate a contributor signature. An internal judge still signs its own decision.

### Public status and restricted reads

Public filters select already public rows. They establish no permissions. Publish proposal revisions, goals, aggregate progress, open listings, public judge profiles and statistics, round participants, amounts, state, deadlines, aggregate funded seat count and completed judgments. Use explicit response field lists. Exclude financial addresses and token accounts, individual payment activity, transaction references, raw signatures, full agreements, private history, internal IDs for payment operations and worker data. Public identities and their activity remain linkable. Some signing IDs themselves contain address strings. Never identify those strings as verified funding or payout addresses. Explain that visibility before publication.

For example, poll `GET /v1/rounds/R1` with `If-None-Match` and backoff. Compute the ETag from public fields only. Return `304` when unchanged. Public responses never expand based on who asks.

Include `state_entered_at`, `finished_at` and `finalized` in round status. `finished_at` is null until closure. A terminal settlement with `finalized = false` has a settled outcome and outstanding expense evidence. A cancellation has no pool costs to finalize. Treat a later change of the flag as a new public representation. Keep individual charges, cost estimates, retry schedules, lease tokens and private hold reasons out of the response.

```json
{"round_id":"R1","state":"COLLECTING","asset_id":"U1","share_units":"5000000",
 "participants":["ed25519:8f3a…","bip322:bc1q…"],"judge":"eip191:0x…",
 "funded_seats":1,"fund_by":"2027-01-15T12:25:00Z",
 "state_entered_at":"2027-01-15T12:09:30Z","finished_at":null,"finalized":false}
```

The following GETs require signed commands. Each action signs the named resource ID and any requested filters or cursor. On the public API reserve judge-only reads and management for external judges. Internal jobs use a separate authenticated evidence projection. For `/me` bind the judge ID and resolve it from the verified signer. Keep match details and reports private pending a publication policy.

| GET path | Action | Access |
| --- | --- | --- |
| `/matches/{m}` | `read_match` | Either original member of that pairing, including after departure. No later pairings. |
| `/rounds/{r}/terms` | `read_round_terms` | Both contributors once frozen |
| `/rounds/{r}/deposit-instructions` | `read_deposit_instructions` | Unpaid contributor, own seat during open collection only. Sign the seat and check the window. |
| `/rounds/{r}/evidence` | `read_round_evidence` | Round contributors and assigned external judge, limited to relevant evidence. Exclude unrelated commands and private judge records. |
| `/rounds/{r}/reports` | `read_round_reports` | Both contributors |
| `/me/judge/payout-wallets` | `read_judge_payout_wallets` | That judge only |
| `/me/judge/subscriptions` | `read_judge_subscriptions` | That judge only |
| `/me/judge/subscriptions/{id}` | `read_judge_subscription` | That judge only, with the specific subscription ID |

All other GETs below are public. All POST, PATCH, PUT and DELETE routes require the corresponding [mutation command](#signed-mutation-fields). Apply rate limits for public searches and signature verification. Limit discovery work per signer and contract before scheduling expensive simulations.

### Signed mutation fields

Use the [shared format](#one-signed-command-format) for all 20 mutation actions. A signature authorizes the specified business operation. It grants no token allowance and sends no funds. The create and append proposal routes both use `publish` with the revision identifying creation or append.

| Action | Signed fields after the header |
| --- | --- |
| `publish` | Proposal ID, revision, independent targets sorted by asset ID, shared targets sorted by group ID with amounts and sorted member IDs, title, plan and verification method |
| `discover_asset` | Network and canonical currency locator in `token_address`, explicitly null for the native coin. The adapter resolves and validates the standard. |
| `create_lobby`, `quick_play` | Proposal ID and revision, ruleset ID or template, asset and share, any asset assertion, selection method and exact judge or sorted trusted set. Quick play explicitly permits either joining or hosting. |
| `join_lobby` | Lobby ID, expected version, exact offer and judge, proposal ID and revision |
| `leave_lobby` | Lobby ID, membership ID and expected match ID or null |
| `decline_match` | Match ID, membership ID and reason if supplied |
| `endorse` | Lobby ID, match ID, signing seat, both membership IDs and proposal IDs, revisions and content hashes in seat order, ruleset ID, asset ID, share units, judge signer, mode, internal configuration ID, AI provider, model ID, prompt version, selection method and reason for backing the other project |
| `set_payment_preferences` | Round ID, seat, asset, network, award and refund addresses and token accounts or null, refund policy, maximum refund delay in seconds, finality policy, Bitcoin fee policy, per-transfer deduction cap and minimum depth or explicit nulls, then the v8 consent block when applicable |
| `authorize` | Signing seat followed by the entire common terms text verbatim |
| `cancel_round` | Round ID, seat and reason |
| `start_judging` | Round ID and assigned judge |
| `decide` | Round ID, winning seat, winning proposal ID and revision, reasoning |
| `report` | Round ID, proposal ID, spending and results |
| `register_judge` | Judge ID, signer, mode, name, description, methodology, website or null and availability |
| `update_judge_profile` | Judge ID, prior profile authorization ID and complete replacement profile fields including availability |
| `register_judge_payout` | Judge ID, asset ID, network, previous address null, new address and resolved token account or null |
| `replace_judge_payout` | Judge ID, asset ID, network, previous payout authorization ID, old and new destinations including token accounts |
| `disable_judge_payout` | Judge ID, asset ID, network, current payout authorization ID and destination being disabled |
| `request_judge_subscription` | Judge ID, asset, network, quoted amount, coverage duration, quote expiry and existing collection wallet reference if already assigned |

The signed `read_match` command retrieves the review preview. The signed `read_round_terms` command retrieves the exact common text. Use SHA-256 of the signed publication message as the proposal content hash. Verify award and refund preferences against the correct seat before resolving terms. No contributor supplies a funding-source proof.

### Cost recovery consent

Publish new account-network templates with `refund_policy=excess_4usd_v1`. Show the [calculation and examples](#transaction-cost-recovery) before endorsement and to sponsors before funding. Require the following block in each v8 `set_payment_preferences` and verbatim in the common terms signed by **both** v8 `authorize` commands. Render the actual route, prices, UTC observation times and decimals from the promotion record. Use canonical exact decimals. The example uses a batched USDC payout and illustrative ETH price.

```text
cost_policy=excess_4usd_v1
allowance_usd_per_transaction=4
fee_tier=medium
payout_transactions=batch
asset_decimals=6
asset_usd=1
asset_price_observed_at=2027-01-15T12:00:00Z
native_usd=3000
native_price_observed_at=2027-01-15T12:00:00Z
rounding=ceil_base_unit_per_transaction
skip_at_zero=permanent_platform_assignment
consent=I accept a deduction from my award or refund for each estimated network fee above USD 4. The deduction is the excess converted at the prices above and rounded up to a whole base unit. Each consolidation, payout batch, separate payout transaction and individual refund is priced independently. An estimate can differ from the actual cost. If the consolidation excess equals or exceeds the second share at the final check, the platform permanently keeps that share without sending it and only the first funds the payout. Otherwise its excess is deducted at payout. On a paid award the platform and judge still receive 3% and 2% of the original two shares, even if consolidation is skipped. The platform receives the excess with its fee or keeps it in the refund wallet. If no positive award or refund remains at the final check at or after the signed fee deadline, the entire payout or that refund is permanently skipped. The platform owns the affected balance, even if costs later fall. I may receive nothing.
```

Include this block after the ordered preference fields and at the end of the common text. Use `payout_transactions=separate` for three individually priced sends. Bind the network fee calculation, tier and inclusion of data fees through the immutable policy version. Explicitly disclose the possibility of no judge transfer to the assigned judge before accepting a decision. The preference alone authorizes only a return of that seat's verified nonqualifying receipts under the same rules, including cancellation, early and late deposits. It cannot authorize a pool award. Require both round signatures for pool payments. Reject absent consent, mixed versions, a changed estimate policy, prices, routing or different bytes between seats. The service verifies the entire rendered message. A policy identifier in a database row alone cannot authorize retention.

### Frozen round terms

Freeze the following common fields once per round, using the same rendering rules and order for both contributors. The two `authorize` messages differ only in the personal header and signing seat.

| Group | Included in the message |
| --- | --- |
| Identity | Lobby, match, round and ruleset IDs |
| Asset | Asset ID, stable network identifier, environment, symbol, asset type, token address or null, program where applicable, decimals, finality policy version and required depth if applicable |
| Participants in seat order | Seat, signer, proposal ID, revision, publication hash, endorsement and preference references, unique deposit destination, explicit refund and award destinations. Include each owner and resolved token account when required by the standard, including SPL ATAs. |
| Payment | Contribution per seat, total pool, maintenance and judge basis points, gross allocations, both recipients and resolved token accounts, judge payout authorization ID or null for internal, net award or v8 formula and consent block, who covers network costs and settlement method (`consolidate` from seat 2 to seat 1, or Bitcoin `joint_spend` with both inputs) |
| Bitcoin only | `btc_net_v1`, consolidation and net payment formulas, combined success cap, per-refund cap, batching permission and allocation rule as in the [Bitcoin example](#bitcoin-example) |
| Decision | Judge signing identity, mode, internal configuration ID, AI provider, model ID, prompt version, selection method, template ID, criteria, policy for a missing judge or dispute and whether partial funding is acceptable |
| Time and failure | Authorization and decision deadlines, collection rule, timestamp cutoff or position kind and exclusive-end range under the [network policy](#collection-windows-and-finality), deposit eligibility, exclusive decision cutoff, `return_all_v1` for v7 or `excess_4usd_v1` for v8, maximum payout and refund price delays in seconds measured from original readiness |
| Consent | Explicit permission for the full contribution to fund either proposal, even if the signer's own project receives nothing. Any payer may fund a seat. Only one exact deposit counts. Any refund goes to the signed refund destination. For BTC explicitly consent to the net amount formula |

For external judges render the four internal configuration fields as explicit nulls. For internal judges bind the AI provider and model exactly as published. Exclude wallet provider names, provider wallet and token IDs, API settings, priority and credentials from the agreement. Pin the actual network, underlying token and destinations. Use the match ID and seat as the endorsement reference. Set endorsement expiry to `review_by` and authorization expiry to `authorize_by`. These deadlines govern acceptance of the signatures. An accepted pair remains evidence through payment and settlement. No separate `terms_digest` is needed when the full common text is included. Comparing messages byte for byte requires removing only the personal header and signing seat.

`return_all_v1` authorizes a direct return of each nonqualifying deposit to that seat's signed destination even if collection never opens or the round has ended. It covers early, partial, excess, duplicate and late payments as well as cancellation. It grants no permission to collect or award funds. One eligible seat at cutoff receives its own share back. Two eligible seats without an accepted decision before `decide_by` both receive their shares back. No refund pays a judge or maintenance fee. Bind each contributor's preference before revealing actionable instructions. Match the preference policy, refund delay, finality and Bitcoin allowance to the common text. Disallow batching of exceptional returns. Disclose deadlines and fee deductions to sponsors before payment.

A witness can check both authorization signatures, compare the two copies of the common text and match observed outputs to the signed seat instructions. A signature establishes consent. Wallet control and disbursement need separate evidence. If a material term or address changes, cancel before collection and start again with new IDs and signatures. After collection opens, follow the signed failure policy.

For every mutation render the expected bytes from locked records, including action, deployment, signer, nonce, expiration and the exact subject. Compare the bytes, verify the signature and enforce role and deadline before writing. A foreign key verifies the relationship to a stored signer and action. The service must also verify the message contents. Store the authorization, the business record, event and receipt in the same transaction. Reject reusing a command on a different subject. Recheck access before returning a stored result. Expiry limits acceptance and never erases historical evidence. Only round consent uses `round_authorizations`.

### Browse, join and review

| Method and route | Behavior |
| --- | --- |
| `GET /networks` · `GET /assets?network=eip155:8453` · `GET /rulesets?asset_id=U1` | Discover enabled networks with family and current availability, exact currency locators, standards, precision, listing status and eligible offers. Distinguish supported networks from assets currently open for funding. Never advertise an unlisted currency as eligible at launch. Omit routes and provider credentials. Each ruleset fixes one asset and its settlement policy. |
| `POST /assets/discover` | Supply `network` and `token_address` for any registered standard or null for native currency. Check the [deployment manifest](#network-coverage) before queuing work. Return `422 NETWORK_UNRESOLVED` for an unknown chain or `422 NETWORK_UNAVAILABLE` for a known disabled chain, including signing-only routes at launch. Return `202` and a discovery ID while currency checks run. Include the listing and admission states when available. Repeated requests for the same network and currency share one review. |
| `GET /assets/discoveries/{id}` | Poll public review status. Omit requester details, raw results and provider data. |
| `GET /ruleset-templates` · `GET /assets/{id}/denominations` | List active policy versions and eligible amounts in base units. Generate choices without persisting the cross product. |
| `GET /asset-groups` | Discover approved member IDs, environment and precision for shared goals. Show current availability separately from membership. |
| `POST /proposals` · `POST /proposals/{p}/revisions` | Publish a signed first revision with a client-generated UUID and exact or grouped targets, or append a revision preserving those targets. |
| `GET /proposals?owner=…` · `GET /proposals/{p}/revisions/{n}` | Browse by signing identity or fetch a revision, owner and content hash. |
| `GET /lobbies?state=OPEN&asset=USDC&network=eip155:1` | Browse by symbol and network, exact `asset_id`, `ruleset_id` or `judge`. Paginate by creation time and ID. Show judge, mode, split, occupied seats and proposal summaries. |
| `POST /lobbies` | Resolve the offer and judge, host and join in one transaction. Return `201` with lobby and membership IDs. |
| `POST /lobbies/quick-play` | Join the oldest compatible lobby or create and join one. Return `200` for a join or `201` for creation. |
| `GET /lobbies/{l}` | Public state, version, current seats, active or successful match ID and resulting round link. Exclude departure history. |
| `POST /lobbies/{l}/join` | Take a specific lobby's free seat. Return the match ID if this fills the lobby. |
| `POST /lobbies/{l}/leave` | Supply `membership_id` and `expected_match_id`, explicitly `null` while waiting in `OPEN`. |
| `GET /matches/{m}` | Read the two fixed entries, proposed rules and judge, reasons, status, review cutoff and any resulting round. |
| `POST /matches/{m}/endorse` | Submit a signed reason. The second endorsement returns the new round ID. |
| `POST /matches/{m}/decline` | Give up the caller's membership in this review. Supply the membership ID. |
| `GET /lobbies?participant=…` · `GET /rounds?participant=…` · `GET /rounds?judge=…&state=FUNDED` | Resume public listings or judging work by signing ID. Also support `JUDGING` for work in progress. |

### Judge directory and payments

| Method and route | Behavior |
| --- | --- |
| `POST /judges` · `PATCH /me/judge` | Register an external signer with a client-generated judge UUID or sign a profile change. The server controls mode, suspension and subscription entitlement. |
| `GET /judges?asset_id=U1&mode=external` · `GET /judges/{id}` | Filter discovery by eligibility and mode. Show operator mode, published internal model configuration where applicable, profile, availability, aggregate counts and values by asset, keeping private evidence restricted. |
| `GET /judges/{id}/assets` · `GET /me/judge/payout-wallets` | List supported assets or the authenticated judge's current destinations. |
| `PUT /me/judge/payout-wallets/{asset_id}` · `DELETE /me/judge/payout-wallets/{asset_id}` | Register, replace or disable an external destination using a signed command. Compare the previous assignment under lock. |
| `POST /me/judge/subscriptions` | Request a term at the configured price. Return `202` with a status link while the wallet is provisioning. Once ready, return the pending request ID, asset ID, time or position bounds, required finality, receiving instructions and amount. |
| `GET /me/judge/subscriptions` · `GET /me/judge/subscriptions/{id}` | Read available listed subscription assets, current quotes and expiry, collection wallet readiness, payment history, coverage and verified receiving instructions for an open request. Internal judges are exempt. |

For example, a judge can authorize a new receiving account with `PUT /v1/me/judge/payout-wallets/U1`. Here and below, sample IDs, messages and signatures are abbreviated.

```json
{"address":"0xJudge…","previous_address":null,
 "message":"1F91D v7 register_judge_payout…","signature":"0x…"}
```

Derive the judge from the verified signer. Validate the exact network, asset, address and resolved token account. The judge's signature directs payment even to a custodial address. Resolve, display and sign every payout destination before collection.

### Authorize, fund and settle

| Method and route | Behavior |
| --- | --- |
| `GET /rounds/{r}` | Public status, state entry and closure times, `finalized` flag, deadlines, aggregate funding and completed outcome. |
| `POST /rounds/{r}/payment-preferences` | During `PROVISIONING` sign both award and refund destinations for the caller's seat. Include independent return authority. Accept once with idempotent retries. A cancelled seat missing instructions may submit its first signed preferences for reconciliation only. Verify the original participant and immutable route, publish no payment instructions and never reopen collection. |
| `GET /rounds/{r}/terms` | Read both resolved instructions, immutable asset metadata and exact common message once frozen. |
| `POST /rounds/{r}/authorize` | Submit the caller's exact signed authorization. Return the collection window only when both have signed. |
| `POST /rounds/{r}/cancel` | Cancel during provisioning or authorization. Include the reason. |
| `GET /rounds/{r}/deposit-instructions` | For the unpaid caller while collection is open, return the signed asset, exact amount, seat address, required token accounts and time or position window. |
| `POST /rounds/{r}/start-judging` | Only the assigned external signer can claim through the public route. Internal workers claim through the private service. Include in-progress work on resume. |
| `POST /rounds/{r}/decide` | Assigned external judge only. Require one eligible winning seat, the exact winning proposal revision and an explanation. Reject internal assignments even with a valid signature. |
| `GET /rounds/{r}/evidence` | Download the ruleset and template, proposal revisions, endorsements, referenced signed commands, frozen terms, decision and transfer references available to the caller. Include the requesting contributor’s own exceptional receipts, gross units, status, authorized deductions and confirmed net returns even on a cancelled round. A judge receives only adjudication evidence. Exclude payment instructions, private agreements and signatures containing them from that projection. |
| `POST /rounds/{r}/reports` · `GET /rounds/{r}/reports` | The paid winner publishes signed spending reports. Both contributors can read them in `(published_at, id)` order. |
| `GET /proposals/{p}/progress` | Return one row per accepted asset. Optionally filter by `asset_id`. Group members have `asset_group_id` and null target and remaining amounts. |
| `GET /proposals/{p}/progress?by=group` | Return one row per shared goal from `proposal_group_progress`. Do not add these totals to the per-asset amounts. |

An independent witness can verify a participant's exported evidence offline and compare payments with the chain. Export only the commands relevant to that agreement. Never export a live read credential.

### Admission responses

Return the exact share, asset ID, availability and validity deadline for selectable denominations. An asset's general discovery state does not promise that a particular combination is currently available. Hide unavailable offers from open search. Direct status can show the current availability and a sanitized reason without exposing execution evidence. Keep private instructions behind signed reads.

| Condition | Response and retry |
| --- | --- |
| Pending discovery | `202` and a discovery status link. An accepted request has its own receipt. |
| Missing price, pending quote or no usable provider | Retryable `503 ADMISSION_PENDING` or `503 PAYMENT_ROUTE_UNAVAILABLE` with a permitted refresh link and retry hint. Roll back the attempted transition and receipt. Queue missing reference prices for the next hourly poll. Retry the identical request within its validity period. |
| Active rounds at the [currency ramp](#currency-ramping) limit | Retryable `409 ASSET_ROUND_LIMIT`. Roll back the second endorsement, receipt and all promotion writes. Retry the same signed request with backoff while the command and review remain valid. |
| Known ineligible amount, including a failed recoverability check | `409 DENOMINATION_UNAVAILABLE` for an otherwise valid offer. Read current availability before making a new attempt. A recorded rejection requires a fresh nonce. |
| Malformed amount or unsupported identifier | `422`. An expired normal deadline still closes the relevant phase. Waiting for data never extends it. |

A handler can prepare an assessment before acquiring business locks. If the check under lock has expired, roll back first, schedule or fetch the needed inputs outside the transaction and retry only while the request is valid. Never expose addresses for payment as an instruction before collection.

### Publishing targets

The owner includes the same sorted target list in each signed revision. Here B1 denotes BTC, E1 denotes ETH, U2 denotes USDC on Base and U3 denotes USDC on Ethereum. The abbreviated IDs stand in for the canonical ordered UUIDs.

```http
POST /v1/proposals

{
  "proposal_id":"P1","revision":1,
  "targets":[
    {"asset_id":"B1","target_units":"3000000"},
    {"asset_id":"E1","target_units":"100000000000000000"},
    {"asset_id":"U2","target_units":"50000000"},
    {"asset_id":"U3","target_units":"100000000"}
  ],
  "group_targets":[],
  "title":"Faster search","plan":"Compare two indexes.",
  "verification":"Publish timings.","message":"…","signature":"0x…"
}
```

A different proposal P2 could publish the following target fields for the [shared goal example](#proposal-progress). The service checks the approved group, sorts the UUIDs and rejects duplicate asset IDs across targets. Here U3, U4, U5 and U6 denote Ethereum, Arbitrum, Polygon and Solana USDC respectively.

```json
{
  "targets":[],
  "group_targets":[
    {"asset_group_id":"G1","target_units":"1000000000",
     "asset_ids":["U3","U4","U5","U6"]}
  ]
}
```

After the four awards, `GET /v1/proposals/P2/progress?by=group` returns the following summary.

```json
[{"proposal_id":"P2","asset_group_id":"G1","name":"USDC","decimals":6,
  "target_units":"1000000000","awards_received":4,
  "received_units":"1007000000","remaining_units":"0"}]
```

### From lobby creation to collection

In a separate example Alice hosts a test USDC lobby. Ruleset S1 fixes Base Sepolia USDC, asset U1. David can use the same body shape for quick play with his own proposal. The example uses `U1` for 5 USDC per seat and selects an external judge. Each mutation carries a fresh `Idempotency-Key`. Retrying that mutation reuses its key. If a client supplies an asset assertion that conflicts with the ruleset, reject it with `409 ASSET_MISMATCH`.

```http
POST /v1/lobbies
Idempotency-Key: 33953a19-4816-4b43-8190-87e2e2226661
Content-Type: application/json

{"ruleset_id":"S1","judge":"eip191:0xJudge…","proposal_id":"PA","revision":3,
 "message":"1F91D v7 create_lobby…","signature":"0x…"}
```

```json
{"lobby_id":"L1","asset_id":"U1","judge":"eip191:0xJudge…","judge_mode":"EXTERNAL","state":"OPEN","version":1,"membership_id":"A1","seat":1}
```

Equivalently, a client can ask the service to resolve the offer in the same request. `trusted_judges` and `judge` are mutually exclusive. Use `"judge_selection":"random"` to opt into random selection. Reject unsupported amounts, conflicting selectors and empty intersections. An explicit signer also constrains quick play.

```json
{"ruleset_template_id":"T1","asset_id":"U1","share_units":"5000000",
 "trusted_judges":["eip191:0xJudge…"],"proposal_id":"PA","revision":3,
 "message":"1F91D v7 create_lobby…","signature":"0x…"}
```

Bob joins at version 2. Alice endorses at version 3. Bob leaves at version 4. David discovers L1 and joins the reopened lobby. The server generates a new pairing ID. Headers are omitted below.

```http
POST /v1/lobbies/L1/join

{"proposal_id":"PD","revision":2,"expected_version":4,
 "message":"1F91D v7 join_lobby…","signature":"0x…"}
```

```json
{
  "lobby_id":"L1","state":"REVIEW","version":5,"membership_id":"D1",
  "seat":2,"match_id":"M2","review_by":"2027-01-15T12:05:00Z"
}
```

Alice's client signs a fresh endorsement for M2. David submits the second one. The text and signatures below are abbreviated.

```http
POST /v1/matches/M2/endorse

{"reason":"Faster search helps both projects.","message":"…","signature":"0x…"}
```

```json
{"match_id":"M2","state":"MATCHED","round_id":"R1","round_state":"PROVISIONING"}
```

A new endorsement attempt for M1 receives `409` with `{"code":"MATCH_CLOSED","match_id":"M1"}`. If Alice had wanted to leave M2, her `leave_lobby` command would include `{"membership_id":"A1","expected_match_id":"M2"}` to `POST /v1/lobbies/L1/leave` before David's endorsement committed.

Both contributors submit explicit payment preferences. Alice chooses two destinations. David can use the same address for both. Neither has to name a payer. In both examples below, the signed message also binds the round ID from the path, the signer's seat and the round's asset and network. Resolve these from the round and verify the complete message before saving the preferences.

```http
POST /v1/rounds/R1/payment-preferences

{"award_address":"0xAlice…","refund_address":"0xRefund…",
 "award_token_account":null,"refund_token_account":null,
 "refund_policy":"excess_4usd_v1","max_refund_delay_seconds":86400,
 "finality_policy":"base-sepolia-v1","fee_policy":null,"cost_policy":"excess_4usd_v1",
 "btc_refund_cap_sats":null,"confirmations":null,
 "message":"1F91D v8 set_payment_preferences…","signature":"0x…"}
```

After provisioning, both read `GET /v1/rounds/R1/terms` and independently sign. The first response is `AUTHORIZING` with one signature. The second opens collection if the final gate passes.

```http
POST /v1/rounds/R1/authorize

{"message":"1F91D v8 authorize…","signature":"0x…"}
```

```json
{
  "round_id":"R1","state":"COLLECTING","authorized_seats":[1,2],
  "collect_from":"2027-01-15T12:07:00Z","fund_by":"2027-01-15T12:25:00Z"
}
```

After collection opens both agents compare the current instructions with their saved terms. Alice pays directly and David shares his instructions and refund policy with a sponsor. Either client can recover instructions with a fresh signed read while its seat remains unpaid. Poll the public resource for current state after retries.

Use `401` for missing authentication, `403` for an unauthorized role, `404` for an unknown or hidden resource, `409` for a stale membership, closed phase, full lobby or conflicting retry, and `422` for invalid addresses, signatures or terms. Include a stable error code and permitted refresh link. A caller cannot change a frozen destination or declare a payment final.

### Bitcoin example

In a separate BTC round R2, Alice must provide both destinations. Omission of either fails with `422 DESTINATION_REQUIRED`. Bob submits his own preferences.

```http
POST /v1/rounds/R2/payment-preferences

{"refund_address":"bc1qrefundA…","award_address":"bc1qawardA…",
 "award_token_account":null,"refund_token_account":null,
 "refund_policy":"return_all_v1","max_refund_delay_seconds":86400,
 "finality_policy":"btc-depth-v1","fee_policy":"btc_net_v1",
 "btc_refund_cap_sats":"2000","confirmations":6,
 "message":"1F91D v7 set_payment_preferences…","signature":"0x…"}
```

The following excerpt shows the resolved common terms shared by both signers. The service chooses two deposit addresses, each belonging to a different BitGo wallet. Only the internal records contain the provider and wallet IDs. The network and heights are illustrative.

```json
{
  "round_id":"R2","asset_id":"B1","network":"bitcoin:mainnet",
  "symbol":"BTC","asset_type":"native","decimals":8,"token_address":null,
  "finality_policy":"btc-depth-v1",
  "share_units":"500000","pool_units":"1000000","award_units":"950000",
  "gross_maintenance_fee_units":"30000","fee_recipient":"bc1qplatform…",
  "judge":"eip191:0xJudge…","judge_mode":"EXTERNAL",
  "judge_fee_units":"20000","judge_payout_address":"bc1qjudge…",
  "position_kind":"height","first_position":1000100,"end_position":1000112,"confirmations":6,
  "terms_version":7,"fee_policy":"btc_net_v1",
  "refund_policy":"return_all_v1","max_payout_delay_seconds":86400,"max_refund_delay_seconds":86400,
  "btc_award_cap_sats":"5000","btc_refund_cap_sats":"2000","btc_allow_batch":false,
  "settlement_method":"consolidate","consolidation":{"from_seat":2,"to_seat":1,"gross_units":"500000"},
  "instructions":[
    {"seat":1,"deposit_address":"bc1qX…",
     "refund_address":"bc1qrefundA…","award_address":"bc1qawardA…"},
    {"seat":2,"deposit_address":"bc1qY…",
     "refund_address":"bc1qrefundB…","award_address":"bc1qawardB…"}
  ]
}
```

Render the [BTC fee policy](#bitcoin-miner-fees) in both signers’ common text. Bind the version, gross amounts, settlement method, both absolute caps in satoshis and explicit batching permission. Describe consolidation, the combined deduction from maintenance, each direct refund and, when enabled, the equal split with a randomly assigned odd satoshi. Explain that batching links two refunds publicly. The example guarantees at least 498,000 sats on refund and 25,000 sats to maintenance on success. Show estimates separately and repeat the refund terms with deposit instructions.

For each confirmed payout expose `gross_units`, `deducted_units` and `net_units` from `payout_amounts` with transaction ID and output index. For pending amounts label estimates and leave actual deductions and receipts null. Show both success transaction fees or the total batch fee and this refund's share in the receipt. Keep the other round's private data out of the response.

For the P1 example, `GET /v1/proposals/P1/progress?asset_id=B1` returns just the Bitcoin row.

```json
[{"proposal_id":"P1","asset_id":"B1","symbol":"BTC","network":"bitcoin:mainnet",
  "decimals":8,"target_units":"3000000","awards_received":1,
  "received_units":"950000","remaining_units":"2050000"}]
```

### Solana example

For Solana USDC, Alice signs award and refund owners. The adapter derives the associated token account (ATA) for each owner, mint and token program. Each deposit wallet has a different owner and ATA. Both contributors authorize the resolved destinations. After both signatures Alice's signed `GET /v1/rounds/R3/deposit-instructions` returns her seat's instructions.

```json
{
  "round_id":"R3","seat":1,"asset_id":"U6","network":"solana:mainnet",
  "asset_type":"spl_token","token_address":"EPjFW…","decimals":6,
  "token_program":"Tokenkeg…","amount_units":"5000000",
  "deposit_address":"Seat1Owner…","deposit_token_account":"Seat1ATA…",
  "finality_policy":"sol-finalized-v1","position_kind":"slot",
  "first_position":500000000,"end_position":500002000
}
```

Alice verifies the mint, owner and destination token account before sending. The scanner discovers her transfer from the receiving account's finalized history. She can check `GET /v1/rounds/R3` for aggregate funding without submitting a transaction ID.

[Contents](#contents)

## 9. Transactions and recovery

Use one PostgreSQL writer and the same command handlers for API replicas, scheduled workers and operator actions. Each transition runs in a short transaction at Read Committed. Calls to wallets, judges and blockchain nodes happen outside the transaction.

### Centralized round progression

`AdvanceRound()` is the only application operation that moves an existing round through its lifecycle. The same service runs synchronously in the transaction accepting an API command or verified observation and periodically for due rounds. Promotion creates the initial `PROVISIONING` record and its first check. Lobby and match expiration remain with matchmaking. A webhook receiver only authenticates and persists an inbox item.

```text
signed command       webhook worker       polling or recovery
       └───────────────────┼──────────────────────┘
                           ▼
             lock parent, recheck, save facts       due round
                           └──────────────┬──────────────┘
                                          ▼
                                   AdvanceRound()
                         check rules, transition, schedule
                                          │
                            commit facts, work and event
                                          │
                         specialized workers perform I/O
                                and return observations
```

**Zero external calls.** While holding the round lock, read PostgreSQL, check the database clock and stored evidence, acquire dependent locks in [order](#one-command-one-result), compute local results, persist state and schedule durable work. Never contact a provider, node, exchange, price service, signer or judge, wait for an external result or depend on a process-local cache. A missing prerequisite can create a deduplicated job or block admission. Obtain new evidence outside the transaction, then verify its scope and freshness again under lock. Do not keep a transaction open across a refresh.

Keep the dispatcher in `internal/round/advance.go` and the [exit conditions](#round-transitions-and-deadlines) in one handler per state. Each handler updates the locked round in place. When the state changes, evaluate the new state immediately. A successful change to the financial flag alone ends the loop. Terminal handlers have no outgoing edges. PostgreSQL [transition guards](#guard-the-financial-transitions) independently check the writes.

```go
// The caller owns the transaction and holds the round lock.
// Each step reads fresh facts, writes its effects and refreshes r in place.
func (s *Service) AdvanceRound(ctx context.Context, tx Tx, r *Round) error {
    for {
        before := r.State
        var err error
        switch before {
        case Provisioning:
            err = s.advanceProvisioning(ctx, tx, r)
        case Authorizing:
            err = s.advanceAuthorizing(ctx, tx, r)
        case Collecting:
            err = s.advanceCollecting(ctx, tx, r)
        case Funded:
            err = s.advanceFunded(ctx, tx, r)
        case Judging:
            err = s.advanceJudging(ctx, tx, r)
        case Settling, Refunding:
            err = s.advancePayments(ctx, tx, r)
        case Finalizing, Completed, Refunded, SettledWithSkips:
            if !r.Finalized {
                err = s.AttemptFinalization(ctx, tx, r)
            }
        case Cancelled:
            return nil
        default:
            return ErrUnknownState
        }
        if err != nil {
            return err
        }
        if r.State == before {
            return s.scheduleNextCheck(ctx, tx, r)
        }
    }
}
```

Apply holds and deadlines inside the handlers. Record every state entered, including `COLLECTING → FUNDED → REFUNDING` for two late-verified deposits after `decide_by`. A timeout that closes with missing expenses can reach the terminal handler again in the same call. An unchanged evidence set must leave its first retry intact. Use unique job keys for provisioning, scan ranges, internal assignments and payment steps. Repeated evaluation cannot create another operation, event or version for the same effect. Include all visible changes in one event per committed round version. Internal scheduling writes alone leave the version unchanged.

| Owner | Durable work and external authority |
| --- | --- |
| Round worker | Find due rounds, take the parent lock and call `AdvanceRound()`. The service owns deadlines, selection of the next phase, creation of obligations and retry policy. |
| Provisioning worker | Create wallets and addresses, establish discovery and record verified readiness. |
| Discovery and deposit workers | Scan shared history, verify individual transfers and record classifications, credits and contiguous checkpoints via `ReconcileDeposit()`. |
| Judgment worker | Claim internal jobs, run inference and submit signed decisions through the same acceptance checks as the external path. |
| Payment worker | Estimate, prepare and send authorized outbound operations. Record dispatch, uncertainty or a validated permanent skip. It has no authority to settle from a provider acknowledgment. |
| Reconciliation worker | Use [`ReconcileTransaction()`](#reconciling-outbound-transactions) for both execution checks and missing expenses. It has no authority to submit a payment. |
| Webhook worker | Resolve inbox items, reuse deposit and transaction reconciliation or hand off durable work. A notification is a hint until verified. |

Keep job loops thin in `internal/worker/`. Share verification, receipt classification, settlement calculations and expense handling under `internal/payment/`. All producers can invoke `AdvanceRound()` when they record relevant evidence. Fee polling, return review, listing and admission, subscriptions, invoice matching, treasury reconciliation and conversion retain their own schedules and credentials. These are logical responsibilities that may share a process.

### Scheduling round checks

On startup and at a fixed cadence, for example once per second, read only due rows using `due_rounds`. A bounded pickup looks like this.

```postgresql
SELECT id
FROM rounds
WHERE next_check_at <= statement_timestamp()
ORDER BY next_check_at, id
LIMIT 100
FOR UPDATE SKIP LOCKED;
```

Run progression while holding each selected lock. Keep batches short. For paths taking multiple parent or asset locks, use one round per transaction or acquire the entire set in the [documented order](#one-command-one-result). Re-read dependent rows after locking. Never commit the selection and assume the lock is still held. A crash before commit leaves the original due work discoverable. A command or verified observation can invoke the same logic immediately, including when the next scheduled time is far in the future.

| State | Set `rounds.next_check_at` to |
| --- | --- |
| `PROVISIONING` | `provision_by` or an earlier readiness recheck. |
| `AUTHORIZING` | `authorize_by` or a check for a missed position window. |
| `COLLECTING` | `fund_by` or the next local chain-position evaluation. While waiting for coverage after cutoff, choose a future recheck and wake on checkpoint changes. |
| `FUNDED` or `JUDGING` | `decide_by`. A claim, decision or completed job can wake it sooner. |
| `SETTLING` or `REFUNDING` | Next dependency, fee deadline or bounded progress check. Leave external dispatch and verification on the submission schedule. |
| `FINALIZING` | Earlier of the next expense check and the absolute expense deadline. Never wait for a provider lease to expire to evaluate the deadline. |
| `COMPLETED`, `REFUNDED` or `SETTLED_WITH_SKIPS` with missing expenses | Next [exponential retry](#finalization-work). A partial observation does not postpone it. |
| Finalized or `CANCELLED` | `NULL`. Independent receipt, billing and treasury work keeps its own schedule. |

`rounds.next_check_at` is a local wake-up. `payment_submissions.next_check_at` drives execution and verification of a specific instruction. `rounds.finalize_after` drives external retrieval of missing expenses. Specialized workers use the latter two schedules for remote work. Mirror future expense retries onto the local schedule. If a local check finds retrieval already due, leave it available to reconciliation and advance **only** the local wake-up to a bounded future recheck, capped by any pending deadline. Do the same for a stalled dependency. Avoid a tight loop on a past cutoff. On a hold use a future review time and retain mandatory judging timeout checks. On release immediately re-evaluate the original deadlines. Expired holds or slow providers cannot change a signed window.

For 10,000 idle collections, polling two wallets per minute would cost 20,000 calls per minute. Even 10,000 local evaluations issue zero direct provider calls. Keep [shared history](#shared-transfer-discovery) running for coverage, use notifications for prompt results and target individual external checks to missing evidence.

### One command, one result

1. Bound input sizes and verify the mutation command's encoding, signature, deployment, action, resource, nonce and expiry. Reserve `(actor, nonce)` in `command_receipts` using `INSERT … ON CONFLICT DO NOTHING RETURNING`. Fingerprint the method, route, IDs, parameters, exact body and signed envelope including DELETE headers. On conflict, use a fresh statement to compare fingerprints. Return `409 KEY_REUSED` for any difference. For an exact match recheck current access to the recorded result before replaying its status and body. Expired commands cannot retrieve protected responses. Use a fresh signed read to recover current information. Retain mutation receipts for the life of this prototype.
2. Acquire the parent row lock with `SELECT … FOR UPDATE`. A lobby owns all membership and match changes. A round owns the seat links to signed authorizations, deposits, decisions, payment work and reports. Look up the immutable parent ID first. Read child rows again **after** obtaining the parent lock in a separate statement. A query that locks only existing seat rows cannot protect an empty seat.
3. When several locks are necessary, use ruleset for quick play, then lobby, match, round, judge, asset admission, asset for promotion, template, provider mapping, route and treasury policies, listing and price dependencies, fee budgets, wallet, provisioning job and dependent rows in that order. Sort multiple IDs within a class. A round worker never locks the lobby. Recheck command expiry, exact signed fields, state, role, current membership, target match or frozen terms, and sample `clock_timestamp()` after waiting. Apply timeouts at or beyond the cutoff even if the scheduler is behind.
4. Commit the accepted authorization, business writes, updated parent version, corresponding event, any work requests and completed receipt together. Advance the version once per externally visible change. A terminal rejection can commit only its receipt or an overdue transition and receipt. Roll back on transient failure. Retry the whole command with the same key after deadlock, serialization failure or a lost commit response.

Use `expected_version` for a direct join based on an advertised listing. For review and consent, bind the command to its immutable match or round terms. A partner's first signature increments the stored version while leaving the other partner's prepared signature usable. Return a consistent snapshot from a single read query. Use scoped events for audit and the current resource for recovery.

### Locking the last seat and handling a departure

The direct join and quick-play handlers share a seat allocation routine. Quick play locks the chosen ruleset and looks for the oldest open lobby with that exact ruleset, an acceptable judge, space and no active membership for the caller. Both paths require an enabled network and asset, a verified route for the exact share and an owned proposal explicitly accepting that asset. Recheck availability under lock during promotion. Disabling an asset blocks new admissions and promotions. Keep the adapter available for existing obligations.

After the relevant parent locks, lock the admission, template and selected mapping in consistent order before relying on current verification. Read eligibility again in a new statement. Verification publishers take the same admission lock and never acquire parent locks while holding it. Apply the [economic gate](#evaluate-one-share-on-one-route) to the exact share on each admission. For every new asset commitment lock the execution policy and then the listing policy for shared access, followed by the affected catalog rows in asset ID order. Catalog, pricing and policy writers use the same order and exclusive locks on the rows they change. Recheck listing validity and source after any wait. Snapshot references to remote results before taking locks. After waiting, read the active policy, price IDs, latest assessment and reservation in a fresh statement and compare expiry with the database clock. During a join and promotion recheck asset status, judge status and route viability. Lock the judge before changing any of its wallet associations. Serialize renewals on that judge. Never hold a lock during provider calls or model evaluation. Lock an existing round before taking any of its wallet locks. A wallet worker must discover the parent first and reacquire all locks in this order.

```text
join(lobby, actor, proposal, revision)
  begin with receipt, lock lobby and re-read current memberships
  check OPEN, deadline, expected version if supplied and eligibility including judge preference and distinct signer
  insert a new membership with the lowest vacant seat number
  if both seats are occupied
      create REVIEW match with review_by capped at lobby expiry
      link both current membership IDs to this match and set lobby REVIEW
  link signed command to lobby event and result, commit

leave(lobby, actor, membership_id, expected_match_id)
  begin with receipt, lock lobby and apply any overdue expiry
  require OPEN or REVIEW, actor's exact active membership and expected match
  if reviewing
      lock that match, mark it CANCELLED and record why it ended
  end the caller's membership, set lobby OPEN and preserve the other seat
  link signed command to lobby event and result, commit
```

The quick-play search and join share a transaction and a receipt. If the candidate is full after locking, roll back and repeat the search with the same command key. A decline resolves the lobby from the requested match and uses the same departure routine. Compare nullable match IDs using `IS NOT DISTINCT FROM`.

### Creating a round and opening collection

The [admission procedure](#from-request-to-decision) supplies the observations for these transactions. Each use of “lock” below includes re-reading dependent rows after waiting. The checks that precede `COLLECTING` must finish before the signed deadline. A prepared signature or remote result does not reserve the time at which it arrived.

```text
endorse(match, actor, reason, message, signature)
  begin with receipt
  lock owning lobby, then match
  require lobby REVIEW, match REVIEW, current pair and unexpired review
  verify actor's seat, both frozen revisions, reason and signed message
  insert shared authorization for endorse and link endorsement for (match, seat)
  if both seats endorsed
      verify both endorsements against this pair and deadline
      recheck both exact targets, lock the selected judge and recheck eligibility for this asset
      for internal mode verify the active key and the same supported configuration as both endorsements
      if ineligible, roll back this command and return 409 JUDGE_UNAVAILABLE
      lock the asset admission, then the asset row FOR NO KEY UPDATE
      select a current admissible route for this share, check available budget or roll back with a retryable error
      recheck command, review and lobby deadlines after waiting
      set match and lobby MATCHED, end both memberships as matched
      create PROVISIONING round with pinned route policy, assessment and verification IDs, method, ruleset, asset, judge and mode
          on currency_ramp_limit violation roll back this command and return 409 ASSET_ROUND_LIMIT
      insert budget claims for setup, settlement or refund in this transaction
      for each seat in this match
          create a fresh platform wallet and provisioning job on the pinned route
          reserve its wallet_addresses row and link round_wallets to the seat and signer
      set the first local check no later than provision_by
      record creation in round_events with the final endorsement's authorization
  link signed command to lobby event and result, commit

AdvanceRound → advanceProvisioning(round) on readiness
  under the round lock, require PROVISIONING and time before provision_by
  lock the judge and load the current external payout instruction or the internal treasury
  recheck the pinned internal configuration, key and suspension where applicable
  require the pinned route and share remain admissible and capacity is reserved
  require two successful provisioning jobs with distinct wallets and verified destinations
  verify the route's notification bindings, registration and initial shared coverage for both destinations
  for Bitcoin, verify both recovery records, the signed caps, permitted inputs and spendable net outputs for either outcome
  require both seats' signed preferences, resolved destinations and fresh preflight evidence
  verify the selected chain, token accounts, both fee destinations, judge payout authorization if external, fee budget and refund path
  match both signed refund limits to the proposed terms and verify the configured payout limit
  render common terms with addresses, settlement method, gross 95/3/2 split, signed cost policy, cutoff and both delay limits
  store terms and set AUTHORIZING, schedule authorize_by and return to the caller for event and commit

authorize(round, actor, message, signature)
  verify the envelope and prepare any network observations outside the transaction
  for a position or depth window, read the current chain position
  begin with receipt, lock round, read frozen terms and authorizations
  require AUTHORIZING and time before authorize_by
  verify caller, signature, asset, both payment instructions and exact terms
  for a position or depth window, require a fresh network position below first_position before opening collection
  insert shared authorize record and round_authorizations link for (round, seat)
  persist verified observations and their freshness bounds
  call AdvanceRound in this transaction
  record round event and result, commit

AdvanceRound → advanceAuthorizing(round) on authorization
  if both seats authorized
      join both links to authorizations and verify both messages against the same frozen terms
      lock the judge and recheck suspension and, for internal mode, active key and pinned configuration
      recheck pinned route policy, verification, stored price and quote evidence, destinations and execution budget
      require verified discovery and gap recovery for this route, safe reservations and operations
      recheck authorization deadline and position evidence after waiting for locks
      save the current collection_assessment_id or roll back
      record collect_from, set COLLECTING and schedule the first cutoff check
```

Capture destination checks outside the lock using a snapshot of the proposed terms. Bind the observations to the exact addresses, amounts, route, policy and code hashes. Record the observed block, expiry and simulation references in the round event. Under lock repeat the local comparisons before freezing and again before opening funding. If evidence expired, refresh outside the transaction. If terms changed, discard the snapshot. If conditions are unsafe, keep collection closed and apply the provisioning or authorization deadline.

### Which request wins?

| Concurrent actions | Resolution |
| --- | --- |
| Two players try the last seat | The lobby lock serializes joins. One creates the match. The other sees `409 LOBBY_FULL` or a changed version. Unique active seats backstop the lock. |
| Two quick-play requests find no lobby | Serialize quick play per ruleset with `FOR NO KEY UPDATE` on that ruleset. In a new statement select the oldest eligible open lobby, lock it and recheck eligibility. If a direct join took the seat, search again. Create a lobby if none qualifies. This simple approach trades throughput for predictable pairing. |
| Waiting leave races a join | Check both membership ID and expected match, including `null`. If a review has started, return `409 MATCH_CHANGED` and let the member inspect it. A stale leave can never remove a later membership. |
| Two departures cross | The first ends the match. The second gets the updated lobby on refresh and can leave their surviving seat explicitly. Never silently apply the old request to a new pair. |
| Leave or timeout races the final endorsement | A committed departure closes the match and blocks promotion. A committed promotion leaves a terminal lobby and one round. A later cancellation requires an explicit round request. A late endorsement loses even when the timer worker has not run. |
| Both endorsements arrive together | The second holder sees the first completed insert and promotes exactly once. Failure before commit rolls back the final endorsement and all promotion writes. |
| Two matches compete for one remaining slot | Serialize promotions on the exact asset. The waiter counts again after the lock. A committed insertion occupies the slot. A rollback leaves it free. Recheck deadlines in either case. |
| Old signature arrives after re-pairing | Require the active match ID, memberships and frozen revisions. Even the same two signers need fresh signatures for a new match. |
| Both authorize, or a decline races the second signature | Serialize on the round. Cancellation first prevents collection. Second signature first opens collection and disallows cancellation. Two simultaneous signatures open collection once. |
| Wallet or address callback arrives after cancellation | Reconcile the original operation, retain the mapping and retire every allocated address. Backfill scans, return any receipts and never publish deposit instructions. |
| One seat's allocation times out | Reconcile by its own stable wallet and address operation IDs. Keep the other result. Both wallets must be ready before authorization. |
| Round worker races a notification or replay | Lock the same round. Closing for missing deposits requires both wallet checkpoints through the cutoff. In either order, consider all timely deposits first. |
| Duplicate judgment or competing refund | Accept decisions only in `JUDGING` from the frozen judge before the cutoff. At or after the cutoff `AdvanceRound()` under the round lock commits two refunds if undecided. A committed award excludes refunds of its inputs even after a failed send. |
| A provider accepts a transfer but the worker crashes | Reconcile by the same operation ID and chain evidence. A lease expiring cannot establish whether money moved. |
| Two renewals or duplicate observations | Serialize on the judge. One pending request per judge and asset. Credit each finalized transfer once. |
| Payout replacement races freezing terms | Lock the judge and re-read the assignment. Sign the resolved version or abort before collection. Later profile changes cannot modify frozen terms. |
| Internal worker loses its lease | A new generation may resume the job. A stale generation cannot record a decision or release funds. |

### Selecting and pinning a provider

Use [admissible routes](#market-evidence-and-route-policy) for discovery, admission and final selection. For the second endorsement, run this parameterized query in the promotion transaction after locking the lobby and match. Pass the immutable asset UUID and contribution in base units from the ruleset. This example is a runtime query and is excluded from schema installation.

```postgresql
SELECT provider_asset_id, provider_id, network_id, family, adapter,
       provider_identifier, account_type, provider_token_id, verification_id, execution_mode, execution_profile,
       route_policy_id, assessment_id, assessment_expiry, funding_mode,
       settlement_method, circle_payout_batch, supports_fee_sponsorship, supports_joint_spend, supports_refund_batch
FROM admissible_routes
WHERE asset_id = $1 AND share_units = $2::asset_amount
ORDER BY priority, provider_asset_id;
```

Lower priority numbers win. In order, check each candidate against locally registered adapter capabilities, independent wallets, supported settlement methods, token semantics, fee policy, refunds under the signed terms and finality evidence. Require managed execution at launch. Never fall back to signing-only execution on a provider outage. The view requires wallet creation plus a complete transfer, broadcast, balance, monitoring and recovery path. A managed route uses the provider lifecycle. After [explicit activation](#enabling-a-signing-only-network), an application route combines a verified signer with a tested network adapter. A signer alone cannot qualify. Acceleration, cancellation and typed signing are optional. A new route stays disabled until verified. The view is a shortlist. The service must check the full versioned policy, sponsorship limits, treasury readiness and capacity. Do not perform a remote health check while holding database locks.

Pin the first eligible mapping with its execution mode and network adapter profile, immutable route policy including funding mode, settlement method and payout batching, promotion assessment and current verification ID on the round. The final check may use refreshed evidence under that same pinned policy. A superseded policy blocks advancement before collection. Insert the same mapping for both wallet jobs before any external call. The round trigger rechecks the policy and assessment. The wallet trigger takes shared locks on the underlying route. If a concurrent change invalidates it, roll back and repeat selection in a fresh transaction. With no usable route, keep the review open until its deadline and return retryable `503 PAYMENT_ROUTE_UNAVAILABLE` without committing the second endorsement or a receipt for that transient failure. A priority change can affect the next selection without rerouting the one underway.

**Switching providers.** Suppose Ethereum USDC rounds 501–503 use Circle. Enable and test a second mapping, then change priority or disable the old route for admissions. Round 504 can use Fireblocks. Rounds 501–503 continue to load their original mapping by ID, including both external wallet references, even for refunds, reconciliation and post-retirement monitoring. Bypass the eligibility view for those lookups. Keep the account, credentials and adapter available. If the old provider is unreachable, pause affected work and reconcile. A new provider may lack signing access to an existing wallet. Never switch a pinned wallet or resend an uncertain payment via a fallback.

### Durable provider operations

For each managed Circle transfer, send the submission UUIDv4 as the initial JSON `idempotencyKey` and as `refId`. Commit it with immutable request evidence before calling the provider. If the reply is lost, follow the [Circle lookup and replay procedure](CRASH_RECOVERY.md#circle-transfer-with-a-lost-response). Keep the same key for transport retries. The [managed attempt history](CRASH_RECOVERY.md#storage-gaps) must be supplied before enabling dispatch.

Each platform wallet has one durable request in `wallet_provisioning`. External wallets skip this queue. Each reserved address has a stable operation ID. Serialize address allocation through the wallet job. Each consolidation, award, fee or refund obligation has a durable submission ID, which may cover multiple outputs. For two batched refunds keep both IDs and dispatch once under the shared Bitcoin spend ID. Select due work in parent lock order using `FOR UPDATE SKIP LOCKED`. Check the committed phase and execution authority, increment the work item's generation, set an in-flight lease and commit before any external call. Recheck the generation and operation ID under the same parent and wallet locks when applying the response.

For a provider such as Circle, supply the wallet UUID for wallet creation and, on managed routes, the submission UUID for payment. For Bitcoin, persist the [BitGo wallet and key references](#bitcoin-through-bitgo) before requesting the registered address. Record the address derivation reference when the address is resolved. Record each result under its operation ID and set `provisioned_at` and the wallet job to `succeeded` only after its own receiving address is verified. Verify that each returned address belongs to that same wallet. An ambiguous result or expired lease goes to `unknown`. Reconcile the original operation. When no safe retry exists, hold the affected operation for reconciliation. Never create a replacement wallet, allocate a replacement address or submit another spend merely because an API call timed out.

`ready` means queued for provisioning. `in_flight` means a worker holds a timed lease. `unknown` requires a lookup by operation ID before any retry. Use `succeeded` only after the provider reference and required addresses have been verified. A definitive failure is `failed`. Stop unsent work with `stopped`. Keep `wallets.retired_at` separate from job state. A late callback can establish custody of a retired wallet without reopening it.

### Application broadcasts

**Future extension.** Only implement this workflow when enabling [signing-only networks](#signing-only-networks). At launch use the managed [provider operations](#durable-provider-operations) for consolidations, awards, fees, refunds and operating transfers.

For NEAR and generic EVM, the Circle signing flow returns signed material to the payment worker. The worker owns broadcast. Reconciliation verifies the effects and resolves uncertainty before any retry. Keep custody, broadcast and observation separate in the implementation. Use the same operation IDs and payment state machine for both execution modes.

1. Resolve the pinned wallet, network profile, chain fingerprint and authorized operation from durable records. Require an independently verified RPC connection, archival or indexed scan path, fee estimate, fee funding and current signing authority. For each operation serialize nonce allocation by network and wallet, including the access key on NEAR. Reconcile pending transactions before assigning another nonce.
2. Persist the exact unsigned payload reference, chain, signer, nonce, fees, validity bounds, destination and operation ID. Request a Circle transaction signature only for those bytes. Verify the decoded signed transaction against the committed intent. Store the signed payload in restricted storage and persist its hash and reference **before** any send. Never log replayable material.
3. Broadcast via the configured node. Look up uncertain results using the original hash and network. A retry can rebroadcast identical signed bytes while valid. An expired transaction needs proof that it cannot still settle, reconciliation of the original nonce and effects, and a new audited attempt under the same logical operation. Never blindly sign a replacement. Reject conflicting results and hold for reconciliation.
4. Scan continuous finalized history independently of provider callbacks, check actual balances and movements, and reconcile fees from network receipts. Include setup, approvals and treasury sales using the appropriate signer. The [broadcast journal](#broadcast-attempts) tracks attempts for all these operations. Retain the adapter and credentials for retired routes with outstanding obligations.

### Internal judging worker

1. The second credit on an internal round inserts one `internal_judging_jobs` row in the funding transaction. The primary key is the round. Only internal rounds can own a job.
2. Order due jobs by next attempt and ID. Lock the round with `FOR UPDATE SKIP LOCKED`, then the judge and job. Require a live assignment, supported pinned configuration, active key, unsuspended judge, no hold, no live lease, unfinished work and database time strictly before `decide_by`. In `funded` or `judging` increment generation, bind the lease to the authenticated worker instance, call `AdvanceRound()` with the accepted claim to enter `judging` if needed and commit.
3. Outside locks send the pinned prompt, criteria, exact proposal revisions and permitted evidence to that provider and model. Treat proposal text as untrusted input. Exclude signatures, payment details, private agreements and credentials. Accept only a valid seat and bounded nonempty explanation. Resolve proposal ID and revision from the seat. Ask the private signer to construct and sign the same `decide` command as for an external judge.
4. Authenticate the worker independently of the signature. Enforce caller mode from the stored assignment in shared authorization logic. Reject public claims, decisions and judge-only requests for internal identities and reject worker decisions for external assignments. A caller flag or header cannot grant private authority. Apply receipt ordering, then lock round, judge and job. Recheck assignment, pinned configuration, key, suspension, hold, phase, generation, lease owner, expiry and decision deadline. Commit authorization, decision, exclusive award, payment work, event, receipt and job completion together. Clear owner and lease together.
5. Keep restricted audit evidence with configuration ID, generation, provider request ID and returned model when available. Back off within the signed deadline on transient failure. After uncertainty check receipt and job before repeating inference. Discard stale responses. Never silently switch models. On timeout terminate the job and follow the same [refund rule](#deposit-attribution-and-refunds) as an external judge.

### Subscription collection

The first subscription request creates the dedicated subscription wallet, its provisioning job, address reservation and the judge association together. If the API returns `202`, use signed reads to poll `GET /me/judge/subscriptions`. Replaying the same key returns the original receipt. When the wallet is ready, submit a new command with a fresh key to accept the current price. Existing ready wallets skip provisioning.

Under the judge lock, return any pending request for the same asset with its original terms. Otherwise, validate the [subscription configuration](#subscription-payments) and verified [destination registration](#shared-transfer-discovery) before starting a new payment window with a fixed amount and exclusive cutoff. If a previous window is still reserved, return its next available start time. Process inbound events and shared history matches as they arrive. Check completeness through the finalized cutoff before expiring an unpaid request. Send late payments or unsupported amounts to reconciliation.

[Contents](#contents)

## 10. Deposits and settlement

### Network and provider adapters

The payment service owns payment instructions, evidence, retries and execution accounting. The round service coordinates consent and state, with economic eligibility supplied by pricing. The payment service loads the network adapter by `networks.family` and the provider adapter by the pinned provider's `adapter`. Each request carries its immutable network, asset, route and operation context. The network adapter checks the expected spend inputs for the signed settlement method, including both wallets for a joint spend. Keep signing credentials in an isolated service. A Go implementation can use these two interfaces.

```go
type NetworkAdapter interface {
    ValidateAddress(Asset, string) (Address, error)
    VerifyConsolidation(context.Context, Wallet, Wallet, TransferEvidence, Amount) error
    ResolveInstructions(context.Context, Wallet, Preferences) (Instructions, error)
    VerifyDeposit(context.Context, PaymentInstruction, TransferEvidence) error
    VerifySpend(context.Context, PaymentRequest, TransferEvidence) error
    VerifyPayout(context.Context, Payout, TransferEvidence) error
    IsFinalized(context.Context, TransferEvidence, FinalityPolicy) (bool, error)
}

type ProviderAdapter interface {
    CreateWallet(context.Context, WalletRequest) (Wallet, error)
    CreateReceivingAddress(context.Context, AddressRequest) (Address, error)
    GetBalance(context.Context, Wallet, Asset) (Balance, error)
    EstimateFee(context.Context, PaymentRequest) (FeeEstimate, error)
    ListTransfers(context.Context, TransferRequest) (TransferBatch, error)
    SubmitPayment(context.Context, PaymentRequest) (Operation, error)
    GetOperation(context.Context, OperationRequest) (Operation, error)
}
```

Keep network implementations under `internal/payment/networks/` and provider clients under `internal/payment/providers/`. Use the address returned at wallet creation if available. Otherwise request the wallet's unique address. Reuse its operation ID when reconciling. Provider-specific account setup, including any sponsored ATA creation, is durable work under `wallet_provisioning`. Use a separate deterministic operation ID for each setup action and retain the external reference and result in the operational event history.

The provider adapter handles credentials, external IDs, pagination and managed requests. The BitGo adapter uses Express for wallet creation and the first signature, BitGo for policy enforcement, co-signing, submission and status, and a chain reader for independent verification. For the future [application mode](#application-broadcasts) compose it with a transaction builder, signer, node broadcaster and independent chain reader behind the same `ProviderAdapter` interface. Implement `ListTransfers` and `GetBalance` from the network reader and `GetOperation` from the journal and chain status. Never call a managed transfer endpoint for a signing-only integration. Translate integer units exactly at its boundary. For example, Circle transfers take a decimal string in whole token units. The `9500000`-unit award becomes `"9.5"` for six-decimal USDC. Use the pinned wallet ID and either the configured token ID or the required network and token address. Reject conflicting metadata and conversions that lose precision.

The network adapter validates evidence from the provider or a separate read-only node or indexer. Use an independent reader if the provider lacks raw receipts, inner instructions, observed transfer details, finality or contiguous history. [Webhooks](#webhook-delivery) trigger normal transaction discovery. A replayable network or account feed covers missing activity. Reserve wallet-specific history calls for targeted verification and repair. Provider status and balance changes alone cannot establish a deposit or payout. Preserve the raw references needed for independent verification. Review provider eligibility, custody, recovery, regulatory obligations and the [release gates](#release-gates) before real-value use.

### Webhook delivery

**Use signed webhooks as the primary trigger for incoming and outgoing transaction work.** One HTTPS receiver per provider in each deployment serves all its registered subscriptions. The receiver authenticates and saves evidence. Workers check the provider record and the chain. Only the existing payment, judge subscription and treasury handlers can change financial state. A successful HTTP response means the service has durably accepted responsibility for the notification.

```text
Circle or BitGo ──► authenticate ──► commit notification to PostgreSQL ──► HTTP 200
                                               │
                                       claim with a lease
                                               │
                                               ▼
Periodic account or block replay ──► verify transfer or operation ◄── due operations
                                               │
                                  check finality and signed terms
                                               │
                                  commit evidence and effects once
```

| Public path | Authentication and permitted action |
| --- | --- |
| `HEAD /webhooks/circle` | Circle checks reachability when creating or changing a subscription. Return `200` without side effects. |
| `POST /webhooks/circle` | Verify the Circle Wallets v2 signature and approved subscription. Accept transaction notifications. |
| `POST /webhooks/bitgo` | Verify BitGo's signature and registered scope. Accept configured Bitcoin events. |

Use the environment's public HTTPS host. Keep production and test accounts, hosts, keys, subscriptions, queues and databases separate. Treat each independently scoped provider account as a distinct `providers.id` with the appropriate adapter and a unique name. One provider ID can cover several networks. Maintain the [subscription registry](#webhook-subscriptions-and-inbox) under restricted deployment authority. Verify endpoint, environment, account, topics and returned ID against provider configuration. Reconcile existing registrations before creating or replacing one, including after a lost response. Keep old verified IDs during a planned overlap. Preserve their history after disabling delivery. If one receiver serves multiple accounts, resolve the subscription to exactly one registered provider on that path. Give accounts distinct configured paths where identifiers could collide.

Set body, header, time and concurrency limits at the edge and in Go. Preserve the original payload bytes through proxies. Reject unsupported encodings, duplicate signature headers, ambiguous JSON keys and unexpected methods. Restrict source IPs to the maintained provider ranges for that environment where available, with trusted proxy configuration. Always verify the signature. Use the path and bounded identifiers only to select a known verifier. Never fetch a URL from the message, trust an unverified account selector or expose BitGo Express. Isolate key lookup from signing credentials and rate-limit authentication failures. The receiver can read allowed bindings and call a narrowly authorized inbox insert routine. Run it with a dedicated database role and a pinned schema search path. Revoke public access to the routine and direct table writes from the HTTP role. It cannot edit subscriptions, create wallets, credit accounts, sign or release payments.

### Circle Wallet notifications

Register once per Circle developer account and environment with its server-side bearer credential. Use the actual public endpoint in place of the example. A single `transactions.*` subscription covers both directions. No per-wallet, wallet-set, asset or round registration is required at Circle.

```http
POST https://api.circle.com/v2/notifications/subscriptions
Content-Type: application/json
Authorization: Bearer <environment-api-key>

{"endpoint":"https://api.example.com/webhooks/circle","notificationTypes":["transactions.*"]}
```

Record `data.id` as the subscription reference, confirm `enabled` and expand the wildcard to `transactions.inbound` and `transactions.outbound` in the local topic allowlist. Verify coverage for wallets created **after** registration and each enabled network, native currency, contract and mint. Check token monitoring configuration. Keep uncovered movements discoverable through [shared history](#shared-transfer-discovery). A subscription alone cannot establish support for an asset.

Example of the fields used for a 5 USDC inbound notification on Base, with identifiers abbreviated.

```json
{
  "subscriptionId": "subscription-uuid",
  "notificationId": "event-uuid",
  "notificationType": "transactions.inbound",
  "notification": {
    "id": "transaction-uuid",
    "walletId": "wallet-uuid",
    "blockchain": "BASE",
    "tokenId": "token-uuid",
    "amounts": ["5"],
    "sourceAddress": "0xSender",
    "destinationAddress": "0xSeat",
    "txHash": "0xTransaction",
    "state": "COMPLETE"
  }
}
```

1. Require `X-Circle-Key-Id` and `X-Circle-Signature`. Validate the key ID as a UUID. On a cache miss fetch `GET https://api.circle.com/v2/notifications/publicKey/{keyId}` with the Wallets credential through a restricted client. Match `data.id`, require `ECDSA_SHA_256`, base64-decode `data.publicKey` and parse the DER public key with `x509.ParsePKIXPublicKey`. Require an ECDSA key. Cache by environment, provider and key ID. Coalesce bounded lookups on rotation and never accept an unknown key on error.
2. Base64-decode the signature and call `ecdsa.VerifyASN1` on the SHA-256 digest of the exact body. Decode the verified v2 envelope, match `subscriptionId` and topic, and validate network and account against the deployment. `notificationId` is the stable delivery identity across retries. `notification.id` identifies a transaction that may generate several events.
3. Use `transactions.inbound` for receipts and `transactions.outbound` for operation updates. Resolve missing fields via `GET /v1/w3s/transactions/{id}` on the approved account. Preserve `refId`, `outboundTransactionId`, `txHash` and `userOpHash` where present. Parse decimal amount strings exactly with the verified asset scale. In the example 5 USDC is 5,000,000 base units. Both `CONFIRMED` and `COMPLETE` trigger verification. A late earlier state cannot undo confirmed evidence. Investigate failed and cancelled operations through the original request before any retry.

### BitGo Bitcoin notifications

Use the test API on `app.bitgo-test.com` with `tbtc4` and the production API on `app.bitgo.com` with `btc`, over HTTPS. Use authenticated BitGo requests under the correct account. Separate subscription administration from the receiver and from the Bitcoin signer.

1. Create the signing secret through `POST /api/v2/webhook/secret` with exactly one of `organizationId` or `enterpriseId` for the applicable scope. Retain it in the restricted secret store. Creating another secret rotates the old one. Coordinate rotations across affected hooks and test in-flight deliveries.
2. Prefer one organization `transfer` webhook for incoming and outgoing payments. Registration requires an organization manager with `wallet_manage_all` or `enterprise_manage_all`. Verify the actual organizations, permitted enterprises and coverage of freshly generated wallets on Testnet4. The enterprise webhook endpoint for banking events does not provide this transfer subscription.
3. Register a separate `block` webhook for the coin to wake the Bitcoin history reader. Subscribe to `pendingapproval` for approval changes where applicable. For a wallet-specific integration, `transactionRemoved` can prompt a check for conflicting or removed transfers. Treat stuck transactions as an aged-operation alarm on BTC. BitGo does not document `stuckTx` support for Bitcoin.

Example production request bodies, with an illustrative receiver host.

```http
POST /api/v2/organization/{organizationId}/webhook
Content-Type: application/json

{"type":"transfer","coin":"btc","url":"https://api.example.com/webhooks/bitgo","numConfirmations":0,"listenToFailureStates":true}
```

```http
POST /api/v2/btc/webhooks
Content-Type: application/json

{"type":"block","url":"https://api.example.com/webhooks/bitgo","numConfirmations":1}
```

If organization coverage is unavailable, register `POST /api/v2/{coin}/wallet/{walletId}/webhooks` for each affected wallet at provisioning, using the transfer options above with the coin in the path. Track the returned webhook IDs and budget the extra calls. Reuse that registration throughout the wallet's lifetime. With wallet transfers, `numConfirmations=0` requests first sight and confirmation updates. A positive threshold such as 1, 3 or 6 delays the notification. Keep `listenToFailureStates` enabled to catch failed or removed transfers. A mempool observation is provisional. The signed confirmation depth always controls credit.

Require `X-Signature-SHA256`. Use the scoped webhook secret and a tested HMAC-SHA256 verifier on the original payload with constant-time comparison. Validate the exact key and signature encoding against real test deliveries. The provider verification option is `POST /api/v2/webhook/{webhookId}/verify` with `signature` from the header and `notificationPayload` as the original JSON string. Require `isValid=true` and the expected webhook ID. The remote check requires an enterprise or organization administrator with `user_manage` or `enterprise_manage_all`. Run it in an isolated client and budget the extra call. Never accept unsigned data. Verify each hook type separately. If authenticated block callbacks are unavailable, use the periodic Bitcoin reader.

Match the webhook reference, topic, coin, scope and any wallet, enterprise and organization IDs to the binding. Keep test simulations outside live processing.

In the BitGo adapter distinguish `webhook` (subscription), `wallet` (provider wallet), `transfer` (transfer reference) and `hash` (transaction or block hash). For `notification_id` encode the webhook ID and signed notification `id` or stable signed `idempotencyKey` as a length-delimited pair with a key-type prefix. Verify field availability on actual deliveries. Preserve the `idempotency-key` header for correlation. An unsigned header alone cannot establish uniqueness. If no stable signed delivery ID is available, namespace the verified payload digest by webhook ID. Never deduplicate all updates by transfer ID or transaction hash.

Fetch the transfer using `GET /api/v2/{coin}/wallet/{walletId}/transfer/{transferId}` under the expected account, then independently check transaction outputs and the active chain. A block event schedules catch-up from the saved cursor even if heights arrive out of order.

### Acknowledgment and retries

Circle delivers at least once and can deliver events out of order. Treat both providers as sources of duplicate, delayed, reordered and missing events. **Commit the authenticated notification itself as the work item before sending HTTP `200 OK`.** No volatile queue, transaction lookup, confirmation wait or downstream payment action belongs between commit and acknowledgment.

```text
receive(path, headers, boundedRawBody)
  authenticate with the configured provider, validate binding and parse envelope
  derive provider_id, subscription_ref, notification_id, topic and raw SHA-256
  encrypt original evidence and verified metadata for restricted replay
  begin
    recheck and lock the allowed subscription for shared read
    insert webhook_notifications with state queued
      on conflict (provider_id, notification_id) do nothing returning id
    if no row returned
      read the committed original in a new statement
      if binding, topic or digest differ, record the conflicting evidence for review
  commit
  return 200
```

An identical retry gets `200` even if work is still queued, leased or completed. Never reset its lease or reapply its effects. With different evidence under one ID, retain the original, quarantine the variant durably, alert and reconcile independently. Distinct IDs can refer to the same movement. The [transfer key](#collection-windows-and-finality) and the original operation ID prevent duplicate credits, refunds, expenses or submission. If a provider changes delivery metadata between attempts, resolve the difference against the authenticated resource.

| Failure point | Receiver and recovery behavior |
| --- | --- |
| Invalid signature, malformed or oversized envelope, wrong scope or environment | Reject with the appropriate `4xx`, record a sanitized reason and do no financial work. Treat a temporary verifier failure separately. |
| Verification service unavailable, receiver overloaded, database unavailable, rollback or uncertain commit | Return `503` if possible. A lost connection or reboot can also cause redelivery. Acknowledge only after confirming durable receipt. |
| Commit succeeds but the response is lost | The unique delivery key absorbs retries across replicas. |
| Process dies after acknowledgment | Another worker claims queued work or reclaims an expired lease. No provider retry is needed. |
| Provider is delayed, disabled or stops retrying | Recover in-scope activity from [shared transfer discovery](#shared-transfer-discovery) and check unresolved outbound operations by their original references. |

Circle treats `2xx` as success. A timeout, connection failure or unsuccessful response can trigger another attempt. Assume neither a fixed retry schedule nor unlimited retention. Operators can inspect and resend notifications in Circle Console **Webhook Logs**. BitGo expects `200 OK` and documents up to seven further attempts with delays of 1, 5, 10, 30, 60, 120 and 240 minutes. These are delivery retries. After acknowledgment the inbox worker owns retries.

### Processing notifications

Claim a bounded batch from the [inbox](#webhook-subscriptions-and-inbox) and commit the lease before remote reads. Verify the stored digest, binding and original environment. A subscription replaced after receipt preserves the accepted work. On suspected compromise, hold affected items and recover through independent evidence. Normalize the identifiers needed to locate a transaction, wallet, block or operation. Record what each event triggered. The delivery ID, the provider transaction ID and the canonical movement key have different lifetimes. Use the delivery ID for receiving retries, the transaction ID for provider lookup and the movement key for financial deduplication.

| Notification | Lookup and durable action |
| --- | --- |
| Circle inbound or BitGo receive | Match `(provider_id, provider_ref)` in `wallet_provisioning` using the provider wallet ID. Check the network, exact asset and assigned destination, including token account. For `round` resolve `round_wallets` and the seat. For `subscription` resolve `judge_subscription_wallets` and the applicable invoice. Queue the specific range for verification. |
| Circle outbound or BitGo send, approval or removal | Find the original operation by provider, wallet, transaction or transfer ID and available `refId`. Refresh the pinned operation, including consolidation, award, judge compensation, maintenance, refund, funding or approval. Validate each batch output. An unknown, failed, dropped or replaced send requires [reconciliation](#durable-provider-operations) before considering another spend. |
| Operating wallet, treasury receipt or swap | Match the operating purpose or the separate `treasury_wallets` registry and committed transfer or order. Check both sides of internal transfers. Reconcile fees once. Only confirmed maintenance and its combined recovery from terminal awards enter saleable inventory. |
| Bitcoin block | Schedule bounded replay from the last covered height, including intervening blocks. Recheck depth, block references and reserved outputs. A removed transfer or conflicting block requires [incident handling](#incident-response). |

For an unconfirmed observation, retain the reference and show at most provisional status. Keep the item queued with backoff until verification or durable handoff. A later confirmation can finish the work first. Recheck committed evidence before another remote query. Fetch enough authoritative detail to locate the canonical movement. An inbound webhook can start verification before the next shared range is ready. Complete earlier gaps before credit. When a reference is missing, temporarily unknown during provisioning, ambiguous across registries or inconsistent with a destination, retry lookup or hold for review. Preserve unsupported assets for reconciliation. Never guess from a ticker, amount or sender.

For round evidence call [`AdvanceRound()`](#centralized-round-progression) after saving verified facts. Commit the resulting job or verified transition and the inbox completion together. Follow the [parent lock order](#one-command-one-result), lock the notification last and check lease ownership, generation and expiry again. If the fence fails, roll back all effects. A handoff to `inbound_scan_jobs` is complete when durable work for the same wallet and range exists. For outbound work persist the reconciliation result or an earlier check on the original operation without resetting submission state. For a block hint wake the reader and keep the inbox item due until the shared cursor covers the verified height or the evidence resolves the hint as obsolete. Keep unhandled notifications pending or explicitly held. Never regress state on an older event.

For example, a contributor's Base payment is included at 12:00:15 during a reboot. The signed cutoff is 12:00:30 and the callback arrives at 12:01:15. Verify the canonical block timestamp, finality and other terms. The payment is timely even if the shared reader discovered it first. Credit it once. A payment included exactly at the exclusive cutoff is late even if the sender submitted it earlier.

Consider a 5 USDC deposit included at 12:01 during `AUTHORIZING`. Both signatures and the final admission check commit at 12:03. The notification arrives at 12:04. For this time-based route use the canonical block time. Save the 12:01 movement in `round_receipts`, classify it as early in `transfer_exceptions` and preserve its separate return obligation, pending signed return instructions if necessary. No credit is due. The seat must still fund in-window. Apply signed heights or slots on position-based networks.

### Reconciling outbound transactions

`payment_submissions` holds durable instructions for outgoing operations, including independent returns. `pending_submissions` is a **partial index on that table**. A verified operation remains in the table for audit and leaves the index automatically. A missing expense on that operation can therefore outlive all pending payment work. A permanent skip leaves the index too.

| Work source | Owner and action |
| --- | --- |
| `pending_submissions`, eligible `ready` | Payment worker estimates and executes an authorized dependency-ready instruction or commits a permitted skip. |
| Same index, `submitted`, `unknown` or expired `in_flight` | Reconciliation worker establishes the effect of the original request. Respect live leases. Treat expired in-flight work as uncertain. |
| `due_finalizations` | Same reconciliation worker fills gaps on already resolved pool operations, including charged retries, before and after closure. |
| `due_webhooks`, replay or operator recovery | Route verified hints through the same reconciliation operation immediately. Exclude held work from automatic dispatch and use the original operation identity. |

Use one `ReconcileTransaction()` implementation. Resolve the operation, account, chain and wallet from saved identifiers. Outside locks, retrieve only missing data. For example, one Circle `GET /v1/w3s/transactions/{id}` response may contain both execution status and fee details. Reuse it and check canonical receipts, recipient, exact amount, finality, every batch output and [charge identity](#expenses-and-reconciliation). Check BitGo's verified inputs and outputs independently. Separate proof of execution from proof of its cost. `CollectExpenses()` can share these reads but has no signing or dispatch path.

Reacquire the parent locks, check the claim fence, read current evidence in a fresh statement and merge facts by their stable identities. Commit verified execution and all currently verified fees, then call `AdvanceRound()` **in that same transaction**. If one fact is missing, schedule only its outstanding work. Save costs even when they arrive before execution proof. A cost alone cannot mark a transfer verified. Only proof of ineffectiveness can permit a separately authorized retry. An expense gap never moves a verified instruction back to `ready`.

| Time | Successful batched award |
| --- | --- |
| Before noon | A timely signed decision creates the consolidation and payout instructions. Verification of consolidation unlocks the batch. The round stays `SETTLING`. |
| 12:00:00 | The payment worker submits the batch and schedules verification for 12:01. |
| 12:00:10 | A Circle notification arrives. The HTTP handler authenticates it, commits it and acknowledges delivery. |
| 12:00:11 | The worker verifies all three outputs. With both costs known, `AdvanceRound()` commits `SETTLING → FINALIZING → COMPLETED` and `finalized = true`. |
| 12:01:00 | The verified instruction is absent from `pending_submissions`. There is no remaining charge lookup. |

If the payout cost is missing at 12:00:11, the instruction still leaves the index and the round stays in `FINALIZING` with [expense work](#finalization-work). If no webhook arrives, polling verifies the original send. If the notification arrives during `FINALIZING` or after an unfinalized closure, use any new evidence immediately. After financial completion only a verified correction can change the total. When a webhook and a poll race they may both read the provider, but the second lock holder sees the first commit and applies only missing facts. Never repeat payment, credit, closure, slot release or financial completion. The same rules cover refunds. Keep shared scans running even when every known transaction has a webhook. For independent returns, track missing costs through accounting reconciliation by submission ID. They never put a cancelled or financially finalized round back into the expense queue.

### Network-specific rules

**EVM.** Check the destination assigned to the seat. For a native payment check the successful top-level sender, recipient and value on the intended chain. Exclude native internal transfers in the first implementation. If an SCA path requires internal native movements, disable that asset and account combination until an adapter can verify those effects. For ERC-20 payments, check the successful receipt, emitting token contract, event sender, recipient and base-unit amount. Validate actual token debit and credit with transaction-level state changes or replay. Hold ambiguous movements. Record the observed owner when available. A relayer's transaction sender can differ from the token owner. Select the finality policy per network, including rollup settlement requirements. Treat acceleration and cancellation as unavailable on the initial Arbitrum route. A pending payment remains subject to reconciliation.

**Generic EVM (future).** Use a fresh developer-controlled EOA for each seat. Bind the verified chain ID into every signed transaction. Circle wallet addresses can coincide across EVM chains. Check the chain ID inside the signed payload and again at the RPC endpoint. Partition nonces and balances by chain and address. Use the registered finality policy even when two chains share the same Circle code. Fund gas directly and verify the same ERC-20 or native effects as above.

**NEAR (future).** Use the exact NEAR wallet key and sender account. Provision and fund a distinct implicit account per seat or bind the wallet's public key to its own controlled account. Verify the on-chain access key and permission before accepting funds. Use the account ID as the receiving destination. Check the network, current access-key nonce, recent block hash and transaction encoding. Budget native NEAR separately for account setup, gas, storage and required attached deposits.

For native transfers check the exact amount in yoctoNEAR. For fungible tokens pin the NEP-141 contract account, verify registration and storage for each recipient and validate a direct `ft_transfer` including its attached one yoctoNEAR. Match predecessor, receiver, contract and token balance changes. Classify storage, attached funds, gas refunds and operating transfers separately. Inspect the final execution outcomes of receipts, including any failed or compensating effects. A submitted transaction or an intermediate success cannot establish a deposit. Hold unresolved asynchronous flows and never credit a reversible intermediate transfer.

**Arc.** Register one USDC funding asset through the six-decimal ERC-20 interface. The native gas balance has 18 decimals and represents the same funds. Store its provider alias in the fee configuration. One accounting unit equals `10^12` native units. Reserve gas from separately supplied funds, keep native remainders in fee accounting and never sum these two balance views or credit both representations of one payment. An unsupported native deposit is an exception.

**Solana.** Pin the cluster. Preserve case-sensitive base58 addresses. For SOL, verify a successful direct System Program transfer and actual source. For SPL, validate the mint and token accounts, token program, owner authority and amount. Require direct owner-authorized transfers between canonical ATAs for this initial integration. Verify the actual owners at execution, including the assigned receiving owner. The fee payer can be a different account. A delegated or ambiguous transfer goes to review.

Derive every ATA from the signed owner, mint and token program. Verify both deposit ATAs and the contributors' award and refund ATAs and both fee ATAs. Before authorization, have the provider create and fund missing required destinations if supported, or require the owner to prepare them. Budget SOL for fees and rent or verify sponsorship. Recheck destinations before dispatch. A closed ATA may be recreated only at the same signed address. Hold if that is unsafe. Limit the initial Circle SPL adapter to ATAs. Do not depend on typed signing, arbitrary contract execution, acceleration or cancellation.

**Bitcoin.** Use one independent wallet and verified address per seat. A deposit pays the expected locking script and exact amount. Attribute by receiving script. A transaction can have many input owners. Require explicit award and refund destinations. Confirm a spend by tracing every wallet input, recipient output and miner fee against the [signed deductions](#bitcoin-miner-fees).

For Bitcoin at launch pin `settlement_method = consolidate` before provisioning and keep `supports_joint_spend = false`. Sign the method in the terms. A single wallet with two receiving addresses is ineligible. A future provider profile may enable `joint_spend` after proving it can authorize and reconcile the accepted inputs of **two independent wallets** in one transaction with fees deducted from maintenance. Keep that optimization outside the launch requirements. Never switch methods after consent.

### Collection windows and finality

Both contributors sign a policy version with a stable interpretation for the lifetime of the agreement. The service resolves the version from the ruleset and network before freezing terms, rejects unsupported versions and validates the expected window shape for the family. Keep old policy definitions available for historical rounds. Use canonical transaction IDs and zero-based event positions. Evidence is unique by `(network_id, tx_id, evidence_kind, event_index)` across provider retries, repeated scans and data sources.

| Evidence kind | Transaction ID and event index | Position and required finality |
| --- | --- | --- |
| `native_tx` | EVM transaction hash, index 0 | Block height and approved finality for that chain |
| `erc20_log` | Transaction hash and receipt log index on the canonical chain | Same EVM policy |
| `sol_transfer`, `spl_transfer` | Full base58 first signature encoding 64 bytes, and instruction ordinal | Slot at finalized commitment |
| `near_transfer`, `nep141_transfer` (future) | Original transaction hash and stable movement ordinal within its receipt graph. Retain executing receipt ID and action or event index. | Finalized block of the actual credit and completed receipt outcomes |
| `btc_output` | Bitcoin transaction ID and output index (`vout`) | Active-chain height and signed minimum confirmation depth |

Normalize 32-byte transaction hashes to lowercase prefixed hex, using Bitcoin's display byte order. Retain Solana's full signature and, for the future NEAR adapter, chain-native hashes. For NEAR traverse receipt children in protocol order, then action and event order within each receipt, counting movements before wallet filtering. Keep the same ordinal across providers and restarts. Deduplicate the same logical movement seen in both logs and state changes. Enumerate Solana top-level instructions in order, including each instruction's inner instructions immediately after it in execution order. Count all instructions before filtering and preserve the original outer and inner indexes. Never classify the same movement twice. Reject failed transactions. If necessary evidence is missing, retry the scan or hold.

* **EVM.** Use the canonical block timestamp in `[collect_from, fund_by)`. Advance the scan through a finalized block at or beyond the deadline before closing for underfunding.
* **NEAR (future).** Apply the same time window using the block timestamp of the executing receipt that credits the destination. Cover all applicable shards through the finalized cutoff and resolve pending receipt effects for credits in that interval.
* **Solana and Bitcoin.** Sign a future `[first_position, end_position)` interval in slots or block heights. Only Bitcoin requires `confirmations`. Solana uses slots because block time is an estimate. Before opening collection, obtain a fresh tip outside the round lock and require it to be below the start. Cancel a missed window. Only instruct payment after both signatures and when the next position can qualify. Scan through `end_position - 1` at the required finality. For skipped Solana slots require evidence of the skip against finalized history. An unavailable block is a gap, never proof of a skip. Store the last produced block reference with the covered slot watermark.

### Shared transfer discovery

Use **one replayable history per network and source partition** for active and retired destinations. Webhooks provide low latency. Continuous checkpoints and periodic reconciliation protect against missing events. Do not run a recurring balance or history request for each active round wallet, unpaid subscription or retired address. New blocks and slots, delivered events, matched destinations, registrations, deadlines and actual gaps drive work. An idle address creates no routine API request.

**Choose a complete source.** Prefer account-level history or an indexer that can replay all relevant movements in order. For EVM include successful native sends and token logs. For Solana include owner and token-account destinations and inner instructions. Verify support for each enabled transfer type, pagination, history retention, continuity, finality and reorganization detection. Supplement incomplete provider history with a node or indexer. Process ranges once and join recipients in batches. A time-filtered transaction list alone cannot prove an empty chain range.

For Bitcoin, after a block hint and on the periodic timer query `GET /api/v2/{coin}/transfer?enterpriseId={id}&height={height}` for each missing height and enterprise, using `btc` or `tbtc4`. Follow `nextBatchPrevId` as `prevId` to exhaustion for that height. Match every relevant output, including transactions paying both seats. Independently verify canonical blocks, inputs, scripts, amounts, output indexes and depth. Test indexing delay and completeness. If the enterprise view cannot prove coverage, use the Bitcoin reader to close the range. For 1,000 collecting rounds in one enterprise a quiet block can take one transfer page plus chain checks.

**Register and recover.**

1. When saving a verified platform address, enqueue a registration job in the same transaction, including after late provisioning. Register with filtered sources, confirm coverage and capture a canonical finalized boundary. Backfill from earliest possible use through that boundary and overlap live coverage. If the stream has already advanced, cover any intervening range too. Lock the parent and wallet, then the stream rows in key order. Recheck the cursor and binding. If the stream moved beyond verified coverage, release locks and extend the backfill before retrying. Commit the verified [registration](#transfer-evidence-scan-progress-and-deposits) and initial checkpoint. Record source, wallet, boundary and evidence in `round_events.details` for a seat. Require both registrations before freezing round terms and the invoice wallet before use. Retry idempotently. Keep retired destinations registered.
2. On startup, a periodic timer, an authenticated block notification or a detected gap, resume `inbound_streams` from the saved position under a fenced `singleton_leases` owner per source. Fetch bounded ranges outside locks, verify the canonical predecessor and finish every page including the last position. Stop at the last provably complete boundary on a gap, stale index, skipped page or unavailable block. Backfill from that boundary even if a provider pagination token expires.
3. Batch canonical keys against `wallet_addresses` with `custody = 'platform'`. Match `(network_id, address)` for EVM, SOL owners and decoded Bitcoin scripts. Match `(network_id, token_account)` and verify the owner for SPL. Check the actual asset after destination lookup. Include late or unexpected assets and retired addresses.
4. Lock the lease and cursor, check generation, expiry, source and prior position again. Commit `inbound_scan_jobs` for every matched wallet and range and advance the cursor atomically. Match against registrations visible at commit or cover any registration race with overlapping backfill. A proven empty range advances just the stream. A crash before commit replays the range. Duplicate jobs and repeated movements are harmless.
5. Claim targeted work and verify matches using the same evidence path as webhooks. Persist classifications and any contiguous checkpoint advance before removing the job in the same fenced transaction. Retry incomplete evidence. For a closed wallet verify the matched range directly without traversing years of empty history. A 3 USDC payment to a retired Base address creates a separate return for the original seat. It never reopens the round. Retain the wallet mapping, original signed instructions and ability to return funds.

**Prove coverage at a match or deadline.** A stream cursor records discovery. A wallet checkpoint records completed classification. Load the last contiguous wallet checkpoint before processing a match, closing a window or repairing a gap. Resolve the required canonical boundary using the pinned [finality policy](#collection-windows-and-finality). For an earlier unprocessed range, use the following procedure.

* Reuse shared coverage only if registration was continuous across the gap, every required source reached the boundary, the history is canonical at the required depth and all matches through the boundary are classified. Under the parent and wallet locks, re-read committed cursors and check for any overlapping work including leased jobs, pending evidence and holds. Process matches in chain order. For overlapping jobs, serialize on the wallet, verify through the required boundary and consume only the ranges fully covered by this commit. Recheck lease fences. Order competing jobs by `(first_position, last_position, id)` and let the earliest job verify its prefix without waiting for a later redundant scan. Later work compares against the committed evidence and continues past the proven prefix. Never silently cross an unprocessed match.
* Where those conditions fail, wait for catch-up or perform a bounded independent scan of the missing interval. A complete independent scan can establish the same evidence. Reconcile overlapping jobs idempotently. A missing webhook, zero balance, empty unverified page or elapsed wall clock cannot establish absence.
* Write the wallet checkpoint with canonical position, reference and time where applicable, preserving the proof of coverage. Only advance through a contiguous verified prefix. A match on a retired address cannot jump a gap. If a stored reference no longer belongs to the active chain, hold affected decisions and recover from a proven common ancestor. Never erase a credited movement or repeat a payment on a branch change.

### Deposit attribution and refunds

**Discover deposits.** Process a [verified notification](#processing-notifications) or [shared history match](#shared-transfer-discovery) for the affected wallet. Separately select due collection windows by time or chain position. Reconcile both seats at an underfunded cutoff, including a seat already credited. Keep delayed finality checks scheduled. There is no recurring per-round provider sweep.

**Observe and credit.** For each seat classify the contiguous history in chain position, transaction order and event index order. Lock the round and recheck its state and checkpoint before crediting. Match network, asset, unique destination (including token account), amount and window to the authorized seat. Record the sender where available. Credit the first qualifying movement in canonical order. Never sum partial deposits. Deduplicate repeated observations of the same event, queue distinct extra transfers for return and classify internal transfers, rent and fee funding separately. Call `AdvanceRound()` with the saved facts. On the second credit it sets `funded_at` and enters `FUNDED`. Record evidence, classifications and checkpoint together. A single BTC transaction may pay both seats via two distinct outputs. Never credit an output twice.

**Close collection.** Stop issuing instructions at the signed cutoff. For an underfunded close, require both contiguous wallet checkpoints through the cutoff, including eligible payments finalized later. A gap prevents that close. When the second qualifying transfer is verified, fund the round even if the finality delay has carried it beyond the decision deadline. In that case run timeout handling immediately. Never move the deadline to make a late decision valid.

| Condition | Round outcome | Return obligation |
| --- | --- | --- |
| Cancelled before opening, for any reason | `cancelled`, no qualifying pool | Return every receipt from either wallet, even if neither seat authorized. |
| No credits at collection close | `cancelled` with scan evidence | No pool payments. Return every nonqualifying receipt. |
| Exactly one credit at close | `refund` | Return that credit from its own wallet. |
| Two credits and no timely valid decision, whether judging started or not | `refund` | Return both independently from their original wallets. |
| Timely accepted decision | `award` | Use the two credits only for the signed award and fees. Continue any unrelated returns. |
| Additional receipt at any point, including after closure | No phase or outcome change | One return per distinct nonqualifying transfer. |

**Serialize the decision and timeout.** Lock the same round first. Load its terms, credits, decision and outcome again. Compare the database clock after waiting. Only an unheld `judging` round with an authorized decision accepted strictly before `decide_by` can commit an award. At equality or later, with two credits and no decision, `AdvanceRound()` takes either `funded` or `judging` to `refunding`. A hold cannot extend the decision window. If execution is unsafe, preserve the hold on the refund work. Invalidate any judging job generation and clear the lease under the same lock. A decision received over HTTP or produced by a model before the deadline but accepted late is invalid.

In a single transaction insert one `outcomes` row for the round, one submission per credited wallet and one matching `payouts` instruction per seat for its gross share. Commit those rows and `refunding` together. Do no consolidation. Apply the signed [v8 refund calculation](#transaction-cost-recovery), full v7 account refund or [authorized Bitcoin miner deduction](#bitcoin-miner-fees). Verify each send separately. When all required refunds have confirmed or been permanently skipped, enter [`finalizing`](#finalizing-a-round). Close as `refunded` if all were paid or `settled_with_skips` if any were skipped. Recovery of a committed award always continues the award plan. A late judge or failed payout cannot reverse an outcome.

### Tracking every transfer

Separate round state from custody of each payment. On each distinct finalized external inflow to a round wallet write one `round_receipts` row, linked either to a qualifying `deposits` credit or to `transfer_exceptions`. Record the classification, credit or exception and any proven checkpoint advance atomically under the round and wallet locks. Use the original transfer ID, never an amount, as the deduplication key. Pending evidence remains in the scanner until classified. A repeated log is the same receipt. Two equal payments with different event positions are separate liabilities.

For example, a seat owes 5 USDC. Its wallet receives 2 before collection opens, 5 during collection, another 5 during collection and 3 after settlement. Only the first in-window 5 enters the pool. Track separate returns of 2, 5 and 3 USDC to the seat's signed refund address. The last receipt creates a new return obligation without reopening the round or changing the winner.

1. Early payments, partial payments, the **whole** of each overpayment, extra exact shares and late deposits never enter the pool. Preserve the reason, gross amount, asset and wallet. Never combine fragments or apply a payment to another round. Only the signed disposition can assign units to the platform. Separate internal movements before classification.
2. Resolve the verified seat and original signed `payment_instructions` even when `round_terms` or both authorizations do not exist. Verify asset, transfer, address, network, token account and required finality. A payer, relayer or exchange has no destination authority. If the original seat has not signed, obtain its first authenticated preference under the original round lock. Missing authority, wrong assets, unknown tokens, unsafe destinations, dust or disputed evidence remain pending with an owner, reason and next review. Require explicit compatible signed authority and verified handling for a different asset before any exceptional recovery. Never infer an address or move unsupported funds through the ordinary adapter.
3. For verified same-asset returns create a dedicated `refund` submission keyed by `exception_transfer_id`. The signed preference, receipt and verified seat wallet authorize this operation independently of a pool outcome. Apply its signed return policy to that transfer alone. Pay the resulting amount directly or record a v8 skip. Keep the parent round state unchanged. For BTC deduct only the permitted miner fee from its own outpoint. Reserve principal and expenses separately. Serialize wallet use with settlement and preserve every other obligation. An exceptional return cannot spend a pool input. Use the same durable request, deadline, safe retry and finality rules. Record its separate `returned_transfer_id` only on proof of the actual net movement.
4. Reconcile open liabilities from `round_fund_resolutions` against the affected wallet balances and reserved inputs. Report pending count, age, gross units by asset, missing instructions and holds. Alert on overdue or unmatched amounts. Terminal dispositions are `awarded`, `refunded` with transfer evidence or `assigned_to_platform` with a permanent v8 cost decision. An exception note, wallet retirement or submission acknowledgment never closes a liability. Retain the historical links and indexed destinations without reuse.

### Bitcoin settlement

BitGo uses the signed [Bitcoin terms](#bitcoin-example) and the same states as other routes. Track each unspent output by its network, transaction ID and zero-based output index. Verify the script and amount against the chain, even if a webhook reports success. A transaction paying both seats produces two distinct claims. Recheck the active chain and spent status before signing. On a reorganization or conflicting spend stop advancement, preserve the observed branches and reconcile under a hold.

| Outcome | Required inputs | All allowed outputs |
| --- | --- | --- |
| Both paid, judge decided | Wallet 2 spends its accepted deposit | `S − C` to wallet 1 as `consolidate` |
| After consolidation reaches signed depth | Wallet 1 spends its original deposit and the verified consolidation output | One `award_and_fees` transaction with `95k` to the winner, `3k − C − P` to maintenance and `2k` to the judge |
| One paid at cutoff or two still undecided at the deadline | Each funded wallet spends only its accepted deposit | One distinct output per refund to its signed script for `S` less its allocated miner fee |
| Neither credited | No pool spend | Cancel and release unused capacity |
| Nonqualifying receipt | Reserve only that receipt’s outpoint in a separate spend | One output for that amount less the actual fee within the signed preference cap. Hold unsafe or unauthorized deductions. |

Use the [Bitcoin miner fee formulas](#bitcoin-miner-fees) with `k = S / 50`. Require exact outputs and zero change. The judge's decision determines the award script. Wallet 1 remains the payout source even when seat 2 wins. Never advance to the payout on an unconfirmed or ambiguous consolidation.

1. **Plan.** Lock all affected rounds in ID order, then their submissions and wallets in stable order. Reserve the exact [inputs](#bitcoin-input-reservations). Commit the spend ID, member order, wallet references, chosen rate, fee, caps, scripts and net amounts before signing. For a batch lock both ready refunds and lease them together. The first member drives one provider request. Never dispatch the second independently. Recheck both wallets’ authorization and the provider’s batching capability before dispatch. Use the stricter confirmation depth for the whole batch. Keep a single plan through retries and retain all attempts. Rebuild only after ruling out any prior broadcast or still-executable signature, then repeat every check.
2. **Build and inspect.** For a single wallet request an unsigned transaction via `POST /api/v2/{coin}/wallet/{walletId}/tx/build` with explicit outpoints and already computed outputs. Independently decode it and require `sum(inputs) = sum(authorized net outputs) + miner_fee`. Verify the approved rate, fee, caps and exact per-output allocation. Reject extra inputs, change, automatic fee subtraction, merged outputs and any other discrepancy. A different fee requires recalculation and fresh inspection before signing. Cross-wallet batches require their own verified build and co-signing path.
3. **Authorize and submit.** The isolated signer checks the live lease and committed intent, signs the validated transaction with the wallet's user key through Express and sends the partially signed transaction to BitGo for policy checks, co-signing and broadcast. Use the verified Express signing mode with `POST /api/v2/{coin}/wallet/{walletId}/tx/send`. Verify the wallet and transaction again at that handoff. Store restricted evidence references and provider transfer IDs. Use a stable per-wallet `sequenceId` where the chosen API supports it. Require that approval preserves the inspected transaction. Block any flow that can rebuild it without renewed validation and authorization. Treat pending approval as unresolved. A timeout moves the submission to `unknown`. Reconcile the original request, provider history, all inputs and any matching chain transaction before retrying. Never dispatch a second spend on a timeout.
4. **Confirm.** Decode the actual transaction and verify every input, output, allocation and fee against the plan at the signed confirmation depth. Bind actual output indexes by script and amount, independent of provider ordering. Even when an internal judge and the platform share a script, require distinct outputs. If a provider merges them, exclude that configuration at preflight. In one database transaction record the actual fee once and link the consolidation, all three payouts or all refund outputs to the same chain transaction. For a batch verify both submissions and save both allocations together. Invoke `AdvanceRound()` for each affected round. Enter `FINALIZING` only when all required pool payouts are confirmed. Check the fee allocations and their USD valuations. Close inline if complete. A missing valuation follows the standard expense schedule. An independent return updates its receipt without changing round state.

The provider must demonstrate explicit input control, exact separate outputs and safe recovery on Testnet4, with read-only validation of the production configuration. If any is unavailable, block the affected route. A shared wallet, unsigned deduction or unverified cross-wallet spend is never a fallback.

### Award settlement

**Consolidate for an award.** When the signed method requires consolidation, the decision transaction creates one `consolidate` submission from seat 2 and queues the three logical payouts against seat 1. In `SETTLING` apply the [consolidation test](#transaction-cost-recovery) for v8. On a skip proceed with seat 1 alone. Otherwise move one share on account networks or `S − C` on Bitcoin from wallet 2 into wallet 1, independent of which contributor won. Leave any unexpected balance for reconciliation. Check the actual source wallet, destination, token accounts, asset, exact amount and finality. For BTC verify the spend consumes the accepted deposit outpoint of wallet 2. Save the finalized transfer once as consolidation evidence. Exclude it from deposits, fees, judge statistics and proposal progress. Keep payouts blocked while the result is uncertain. Reconcile the same submission after a crash. A failed consolidation leaves the obligation on hold.

**Pay and confirm.** Verify the seat 1 deposit and final consolidation or documented skip, or both reserved inputs for `joint_spend`. Start from the gross 95/3/2 split. On v8 derive all three outputs from the [frozen cost decision](#transaction-cost-decisions). For a skipped payout send none. Even when an internal judge and maintenance share a treasury address, preserve two distinct fee movements.

| Route | Dispatch and confirmation |
| --- | --- |
| Verified Circle ERC-20 route with `circle_payout_batch` enabled | Send the [three transfers together](#circle-payout-batch) from seat 1. Verify and record them together. |
| Other account routes, including EVM EOAs and Solana | Submit each transfer separately. Reconcile paid and in-flight amounts before each send. Retry only the unresolved operation. A confirmed award counts toward progress while a fee is pending. |
| Bitcoin | Verify the [three distinct outputs](#bitcoin-settlement) in one transaction and record them together. Deduct miner fees solely from maintenance. A joint spend is the only award submission for its round. |

Once consolidation (when required) and all three payouts are resolved, enter [`FINALIZING`](#finalizing-a-round). Close as `COMPLETED` if every step was paid or `SETTLED_WITH_SKIPS` if any step was skipped. A verified award still counts toward proposal progress.

**Pause and retire.** A missed judge deadline triggers the two-seat refund rule. If the chain stalls or evidence conflicts, hold unsafe execution, preserve deadlines and follow the signed dispute policy. Never switch judges or refund a committed award input. Retire both wallets on a terminal round state. Never reuse a retired wallet or address. Keep monitoring, returning nonqualifying receipts and recovering any remaining liabilities.

### Circle payout batch

Use Circle batch operations for the final payout of **one round** on a verified managed EVM route. After consolidation from B to A confirms or is permanently skipped, price A's batch against the available qualifying balance. If payable, A sends the award and both fees in one atomic transaction. If any call reverts, all three transfers roll back. Only A needs batch support. A single-seat refund remains one direct transfer from the funded wallet. A two-seat timeout uses one direct transfer per wallet and no payout batch.

**Select before collection.** Enable `route_policies.circle_payout_batch` only for a tested Circle SCA and ERC-20 contract. Set `circle_payout_batch` to `true` in `asset_verifications.results` only after testing every approved share through the actual batch path. Require failed transfers to revert. An ERC-20 that returns `false` without reverting could leave some recipients unpaid even when the wallet call succeeds. Reject that route. Keep existing policies on separate transfers when upgrading.

**Build from the decision.** Commit one `award_and_fees` submission against wallet A and three `payouts` rows. The isolated signer derives exactly these calls from the frozen recipients and integer amounts. Each tuple names the pinned token contract, sends zero native value and carries ABI-encoded `transfer(address,uint256)` data. The [Base example](#a-round-in-numbers) uses six-decimal USDC.

```text
A.executeBatch([
    (USDC, 0, transfer(winner,      9500000)),
    (USDC, 0, transfer(maintenance,  300000)),
    (USDC, 0, transfer(judge,        200000))
])
```

**Submit once.** Call `POST /v1/w3s/developer/transactions/contractExecution` with A's Circle `walletId`, A's own address as `contractAddress`, `abiFunctionSignature = executeBatch((address,uint256,bytes)[])` and the tuple array as the sole ABI argument. Use the submission UUID as `refId` and the initial `idempotencyKey`. Persist Circle references and the user operation hash when available.

**Reconcile as a unit.** Verify this user operation succeeded within the finalized transaction. Match three distinct [ERC-20 logs](#network-specific-rules) by contract, sender A, recipient and amount. Check the available principal debit and aggregate credits per address. In one database transaction mark the submission verified, link each payout to its own log index under the shared transaction hash, persist available expenses and enter [`FINALIZING`](#finalizing-a-round). Close immediately when all execution costs are available. Count the award once toward progress and each actual gas charge once.

**Recover.** A revert leaves the available funds in A. On an ambiguous response, mark the submission `unknown` and reconcile the [original operation](#durable-provider-operations). Reuse the same idempotency key for retries of that request. Hold conflicting or incomplete evidence. Never repeat consolidation or switch to individual sends. Only after proving the previous attempt cannot pay anyone may the worker record a new attempt and key under the same submission and retry the full batch.

[Contents](#contents)

## 11. Treasury

### Inventory and authority

Record only the confirmed net Bitcoin maintenance output in BTC at the pinned treasury address. Use BTC as the target, retain the original satoshis and value the receipt for reports. Skip exchange orders, bridging and automatic operating-wallet replenishment for BTC.

Use approved Circle-issued USDC as the reference and default local treasury target where available. For networks without a verified local deployment, apply the [benchmark and local target rules](#evaluate-one-share-on-one-route). Make the target configurable per network. Its exact asset ID matters. Expose peg risk, inventory value and costs in reports. Keep balances separate by environment, network, treasury account and token. An intermediate WETH hop can route XYZ to USDC without maintaining an intermediate position. Additional hops can cost more. Neither a pool's existence nor a liquid gas currency proves this sale will work.

Ship the ledger and hourly `internal/treasury` worker at launch. Report confirmed maintenance directly from `payouts`, including target-currency receipts that skip conversion. The signer has access only to allowlisted treasury accounts, approved trades and earned inventory. A provider can manage these accounts separately from single-asset collection wallets. Keep bridging, cash withdrawal, operating reserve replenishment and billing outside this worker.

A reconciler joins `payouts`, `rounds`, `finalized_transfers`, the pinned policy and the receiving treasury account. Insert one receipt for each confirmed `maintenance_fee` from a terminal award, including a paid batch after skipped consolidation. Key it by `payout_id` and split the received units into maintenance and recovery for reporting. Re-scan after crashes. Preserve the actual transfer and receipt time, asset, original units and intended target. Even if a payment confirmed first, wait for terminal settlement before reserving it for sale. A missing execution cost does not change a verified net receipt. Late finalization cannot mint another receipt. Exclude judge fees including internal ones, subscriptions, deposits, gas money, unknown credits and principal. Never infer saleable units from a balance. Identity receipts need no order.

Use `retained_platform_balances` for confirmed refund deductions and permanent assignments still in the source wallets. Each row names one disposition and the exact units assigned. Keep that inventory distinct from maintenance, customer liabilities, unidentified transfers and spendable treasury receipts. Record any later sweep separately under operating authority, with balance reconciliation, an idempotent instruction and verified destination. The assignment itself sends nothing. Do not count a sweep as a second gain.

### Conversion worker

1. **Select.** Group by environment, network, treasury wallet, exact input and target. Skip identical assets. Trigger on configured minimum batch value, maximum holding age or exposure limit. An unusually volatile asset may trigger the same worker sooner. Use oldest eligible units first up to the order cap. If safe execution is unavailable at maximum age, alert. A required immediate sale is incompatible with this policy.
2. **Reserve.** Lock the selected receipts in deterministic order and recalculate the free units after waiting. Subtract all allocations except definitively released orders, including consumed units. Commit a batch and its exact allocations in one transaction. The sum must equal the order input. Verify the actual wallet balance covers this and other obligations outside the locks.
3. **Preflight.** Test an exact batch price, available allowance, gas or sponsorship and available trade capacity. Check route, chain, network-specific token identifiers, taker, spender, recipient, transaction target, calldata, value, expected and minimum proceeds, expiry and costs against the current allowlist and policy. Reject unauthorized calls or transfers. Limit any allowance to the required amount and approved spender. Verify the allowance target separately from the execution target.
4. **Authorize.** Commit one durable operation per approval and swap with provider idempotency key and request evidence. Verify the approval first. Obtain a fresh executable quote after approval, validate it again immediately before signing and require acceptable net output after slippage, gas and all other costs. Do not reuse admission evidence. A failed check defers or splits the batch only after its outstanding spends are reconciled.
5. **Execute and verify.** At launch use a tested managed executor such as Circle contract execution where supported. Verify approval and swap sponsorship separately. Transfer support alone establishes neither. Match final debits, credits, actual costs and recipient to the committed order. Consume allocations only once after finality. Allocate output and costs pro rata by input units. Round down in base units and distribute remaining units in a deterministic order, such as ascending receipt ID. Require the totals to match exactly.

Ten 6 XYZ receipts can form a 60 XYZ order. At $0.05 fixed expense and a 1% fixed-cost ceiling require at least $5 output. Recheck price impact for 60 XYZ and reduce size if needed. The worker may wait out an outage without affecting completed payouts.

Select exchange and execution adapters per chain. Prefer 0x on supported EVM routes. Evaluate the separate 0x Solana Swap adapter, including a designated fee payer, or a verified Jupiter route for Solana. A quote provider may have no execution capability. Verify a live same-network quote, allowances or storage where applicable, authorized treasury account, managed submission, fees and actual output. Managed wallet transfers alone do not establish swap support. If a sale requires application broadcasting, keep that conversion path and the dependent non-target currencies disabled until a managed executor is available or the [future extension](#enabling-a-signing-only-network) is approved. Exact target receipts need no swap. For a later NEAR deployment verify a compatible exchange for NEP-141 independently.

### Treasury swap execution

Choose one authorized execution strategy for each order before requesting signatures. Persist `execution_strategy` on the order and retain the adapter, gas payer, approval path and pricing context with the request. Treat provider support on a chain as a candidate. Prove the full wallet, token and exchange combination.

| Preference on EVM | Prerequisite and funding |
| --- | --- |
| `circle_sponsored` | Standard 0x Swap quote and Circle contract execution from the treasury SCA. Verify Gas Station for the approval and swap separately. |
| `zerox_gasless` | If Circle cannot sponsor swaps, evaluate 0x Gasless for a compatible ERC-20. Circle signs typed data and 0x broadcasts. Gas and trade charges reduce proceeds. |
| `treasury_funded` | Standard Swap with a tested managed treasury wallet paying native fees from a persistent local reserve. Retain this option for unsupported sponsorship or permit paths. |

These alternatives concern earned inventory only. The round continues to pay the original asset. No treasury quote can fund a refund or authorize a principal transfer. If a fallback requires a different wallet, prove ownership of eligible inventory there and use a separately reconciled authorization for any relocation. Never spend the same receipt under two strategies.

**Gasless procedure**

1. Verify typed-data signing and 0x signature acceptance for the exact treasury wallet. Deploy an SCA first where required. Test contract-signature validation end to end. Exclude native ETH and other native sell inputs. A token without permit may still be sold if allowance is sufficient.
2. Use `GET /gasless/price` for indicative evidence and `GET /gasless/quote` for fresh firm evidence. Inspect trade and approval independently. A compatible permit can authorize a limited allowance by signature. Otherwise perform and confirm a separate sponsored or directly funded approval when needed. Reject an unsupported approval path. Keep Gasless evidence separate from AllowanceHolder.
3. Verify chain and typed-data domain, verifying contract, token pair, owner, spender, exact amount, nonce, deadline, beneficiary, fees, slippage protection and minimum net output. Validate every signed authorization against the order. A permit bundled with the trade belongs to the swap operation. Use a separate approval operation for a separately broadcast approval. For example a $100 sale with a hypothetical 0.15% trade fee and $0.02 gas returns $99.83 before other costs. Use the actual response and account terms. Never charge included gas twice.
4. Persist the authorized payload reference and operation ID before asking the private treasury signer to obtain Circle EIP-712 signatures. Keep signatures restricted. Submit through `POST /gasless/submit` and store `tradeHash` as the provider reference. Poll `GET /gasless/status/{tradeHash}`. Match transaction IDs, final debits, net credits and actual costs to the order independently before consuming allocations.
5. On timeout retain the order, signed authorization, allowance exposure and reservations. Reconcile by request, nonce, trade hash when available and chain effects. An expired lease never authorizes a second trade. Before changing strategy prove the previous trade cannot execute, resolve any remaining approvals, then close the old order and reserve anew. If no safe path exists, hold earned inventory and stop new dependent admissions as necessary.

### Conversion recovery

| State or event | Inventory rule and next step |
| --- | --- |
| `reserved` | Units belong to one order. Requote before spending. A worker lease only grants permission to process it. |
| `approving` or `submitting` | Record the exact operation before the external call. Recheck worker generation before applying results. Do not schedule another spend. |
| `unknown` or lease expired | Retain reservations. Look up the same operation and inspect chain evidence. Check any residual allowance. Retry only after proving the original effect and safe next step. |
| `confirmed` | Store actual proceeds and final evidence with allocations. The sale is terminal. |
| `released` | Require evidence of non-spend and reconciliation of any live approvals. Return unspent units to inventory. Never release on timeout alone. |
| Target changes | Version the route. Old receipts and outstanding orders keep their recorded target until a separately audited disposition. |
| Persistent illiquidity or excess inventory | Retain earned tokens. Alert on exposure and age. Stop new admissions for the asset as needed without changing any round. |

[Contents](#contents)

## 12. Operations and reporting

### Count every attempt

Instrument the shared Go HTTP transport below retry and pagination logic for Circle, BitGo, CoinGecko, 0x, RPC and other external providers. Measure internal Express requests separately from its upstream BitGo calls. Reconcile upstream totals with provider counters so a local request and its remote calls are never added to the same quota twice. Capture request start time and classify the result once per actual outbound attempt, including redirects, retries, failed requests, polling and pagination. A cache hit or inbound webhook makes no request. Record cache hits, queue depth and stale or missing prices separately. Tag only by UTC hour, provider, account alias, environment, HTTP method, endpoint template, network or `multi_network` and reason. Exclude secrets, query strings, wallet addresses, signatures and bodies from metric labels.

Use one atomic PostgreSQL UPSERT per attempt via `pgxpool.Pool.Exec` with a short independent context at Read Committed. Execute outside any business transaction so a later rollback or client cancellation cannot erase an attempt. Concurrent writers use the row lock acquired by `ON CONFLICT` and add to current values. No process mutex, read-modify-write loop or explicit lock is needed. Use the following runtime statement with the [usage schema](#usage-and-provider-billing). Bind counts as increments, with exactly one outcome bucket set to 1. Retry count is a subset of attempts.

```postgresql
INSERT INTO api_usage AS u
    (hour, provider, account_alias, environment, method, endpoint, network, reason,
     attempts, successes, rate_limited, other_4xx, server_errors, timeouts,
     transport_errors, other_responses, retries, credits, items_requested, items_returned)
VALUES (date_trunc('hour', $1::timestamptz, 'UTC'), $2,$3,$4,$5,$6,$7,$8,
        1,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19)
ON CONFLICT (hour, provider, account_alias, environment, method, endpoint, network, reason)
DO UPDATE SET
    attempts = u.attempts + 1,
    successes = u.successes + EXCLUDED.successes,
    rate_limited = u.rate_limited + EXCLUDED.rate_limited,
    other_4xx = u.other_4xx + EXCLUDED.other_4xx,
    server_errors = u.server_errors + EXCLUDED.server_errors,
    timeouts = u.timeouts + EXCLUDED.timeouts,
    transport_errors = u.transport_errors + EXCLUDED.transport_errors,
    other_responses = u.other_responses + EXCLUDED.other_responses,
    retries = u.retries + EXCLUDED.retries,
    credits = u.credits + EXCLUDED.credits,
    items_requested = u.items_requested + EXCLUDED.items_requested,
    items_returned = u.items_returned + EXCLUDED.items_returned;
```

Count 2xx, 429, other 4xx, 5xx, timeout, transport failure or other response exactly once. Track live one-minute peaks in the shared limiter. A counter can fail on lock timeout, deadlock, lost connection or process crash. Log gaps, alert and reconcile daily with dashboards. Avoid blindly repeating increments after unknown commits. If exact deduplication becomes necessary introduce durable attempt IDs. Batch writes only if measured contention warrants it. Usage collection failures never reverse financial work.

### Capacity planning

Treat the following plan numbers as planning scenarios. Verify rates, licenses, reset dates and commercial rights before production. Pool limits across workers, credentials and deployments that share a provider subscription. Keep billing facts separate from eligibility policy.

| Provider | Capacity and reconciliation rule |
| --- | --- |
| CoinGecko | Model Demo for noncommercial development with 10,000 credits per month and 100 requests per minute. Count one credit for each HTTP 200 regardless of batch size. Count 4xx and 5xx against rate capacity only. Reserve conservatively for unknown outcomes. Measure items requested and returned separately for catalog jobs and hourly price batches. Obtain commercial rights for the fee-earning service and meet any public attribution requirements. |
| Circle Wallets | Count qualifying addresses once per billing month and account, across creation, receiving, sending or signing. Balance polling adds traffic. Provisioning alone misses wallets active again in another month. Include abandoned, operating, subscription and treasury wallets. As a planning example, two fresh wallets per round exhaust 1,000 included addresses at 500 provisioned rounds, before any other activity. Budget progressive charges and sponsorship separately. |
| BitGo | Budget two wallet generations and two registered addresses per provisioned BTC round, including rounds later cancelled. At 100,000 such rounds that is 200,000 wallets and 200,000 seat addresses before operational overhead. Model 360 requests per minute per authenticated user as a planning default. Measure upstream calls per Express operation, budget scans, signing, approval and status requests, respect `Retry-After` and verify actual account limits. |
| 0x | Start with a shared limiter sized to the approved plan, for example five requests per second across endpoints. Measure price requests, firm quotes, quote-to-trade ratio, throttling and executions. Confirm the admission workload is permitted before enabling it. Use fixtures for high-volume tests. |

In the [sizing example](#reference-price-schedule) ten Circle token calls plus one shared global call hourly and four catalog calls per day yield 268 daily, 8,040 in 30 days or 8,308 in 31. This leaves 1,692 of the example 10,000 development credits in a 31-day month. Each additional batch required every hour adds 744 calls that month. Reserve capacity for lookups, successful retries, other consumers and smaller actual batches. Size production independently of the development allowance. A throttled request followed by an HTTP 200 counts as two attempts, one retry, one 429 and one credit. A single wallet request creating two new addresses counts once for API usage and twice for monthly wallet activity.

Share provider and account limits across all reconciliation replicas and both queues. For example, 1,000 incomplete rounds requiring one lookup per minute would average about 16.7 calls per second before bursts or retries. Coalesce lookups for the same transaction, reuse verified evidence, honor source availability and `Retry-After`, and cap concurrency. Prioritize safe payment execution, unresolved broadcasts, confirmation and time-sensitive coverage over historical expense retrieval. Keep deferred work durable and monitor starvation. A denied budget postpones a call without postponing local deadline processing.

Roll up hourly counters daily. Show month-to-date use, remaining allowance, projected consumption at reset, likely exhaustion date and expected excess cost. Forecast fixed batches plus recent other traffic and newly active addresses per day. At 80% review endpoint use. At 90% or earlier projected exhaustion notify operators, defer optional work and budget overages. On repeated 429s back off with jitter, honor provider retry instructions and protect settlement capacity. Reconcile against dashboard totals using actual account periods. An upgrade requires an explicit decision.

### Webhook operations and recovery

Run receivers, inbox workers, independent history readers and deadline checks continuously across restarts. An in-memory signal can reduce pickup delay. Always look for due work in PostgreSQL on startup and periodically. Do not wait for the next webhook to drain a backlog. Read the latest canonical tip independently even during complete delivery silence.

**Capacity.** At 10,000 collecting rounds, two wallet lookups per round every minute would require 1,200,000 requests per hour. Track remaining demand by new events, registrations, shared pages, gaps, unresolved operations and deadlines. Enforce bounded batches and concurrency per provider account and network across replicas. Reserve capacity for settlement, returns, deadline evidence and replay. Coalesce repeated key requests and range work. Back off on throttling. A backlog cannot relax signature, deadline or finality checks.

* Use the verified account limits. Circle Wallets planning defaults are 20 GETs and 5 POSTs per second, with 10 per second for wallet creation and the transfer and contract execution fee estimates. Measure actual sharing across credentials and routes. Count BitGo verification, lookup and pagination requests against its authenticated user budget.
* Count inbound attempts separately from metered outbound API requests. Record authentication failures, unknown bindings, acknowledgment latency and status, exact duplicates, conflicting deliveries, queue depth and age, reclaimed leases, review backlog, registration gaps, latest verified position versus tip, unresolved sends and overdue cutoffs. Aggregate by deployment, provider, network and bounded reason. Keep addresses, identifiers, raw bodies, secrets and signatures out of labels and general logs.
* Configure replay frequency, maximum source lag, retry bounds, lease length, per-worker batch size, processing timeout and maximum queue age against measured latency, source retention and cutoff requirements. Require positive finite values and enough throughput to recover after a deployment. Measure fetching, checking and finalizing separately. Alert on lost coverage even when no HTTP errors are visible.

**After an outage.** Resume leases, drain the inbox, replay canonical ranges from the last committed cursors with overlap and query outstanding payments and swaps by original references. Prioritize expired collection and invoice windows. Finish both wallet checkpoints before an underfunded close. Reconcile billed charges separately. A manual resend enters the same authenticated path. Never move a cutoff, generate a new spend ID or fast-forward history to reduce lag.

Monitor provider subscription status as well as local delivery failures. BitGo can suspend a hook after 500 consecutive failures or more than 100 consecutive failures in seven days. Ten non-retryable `4xx` responses in an hour can block every hook sharing the URL. Investigate signature configuration, routing and capacity immediately. Restore URL access, replace a suspended hook by deleting and recreating it at BitGo, bind its new ID and verify the subscription. Preserve the old local evidence. Reconcile every affected scope across the gap. For Circle verify the subscription is enabled and inspect delivery attempts in Webhook Logs.

On a compromised verifier, disable the affected binding, rotate credentials, isolate suspect observations and compare them with independent history. Keep safe payments and catch-up running. If the route can no longer prove complete coverage, pause new admissions on it and defer decisions that require the missing evidence. Resume only after validating delivery, clearing gaps and confirming that old and newly assigned wallets are covered.

### Expenses and reconciliation

1. Process [authenticated notifications](#processing-notifications) and targeted checks of unresolved operations through the same reconciliation handler. Fetch missing state by the pinned provider, account, wallet and operation or transfer ID. Confirm effects on chain before finalizing a payout. Persist verified payments immediately. Missing costs start [bounded finalization](#finalizing-a-round) after the last pool resolution. Continue scheduled reconciliation on any unfinalized terminal settlement.
2. Upsert one `transaction_expenses` row per provider account and charged operation, including charged failures, deployments, refunds, top-ups, approvals and swaps. Keep distinct provider IDs for distinct charges on the same submission. Associate payment purpose and round via `payment_submissions` when present. For Circle capture `outboundTransactionId`, `walletId`, `blockchain`, `txHash`, `userOpHash`, native `networkFee`, `networkFeeInUSD`, sponsorship and timestamps. Store the canonical execution ID as `tx_hash` for matching to the verified submission. Check the provider, wallet, network and individual operation before linking the charge. For future application broadcasts use a stable network-qualified movement or transaction charge ID, the journal and verified node receipts. Do not wait for Circle to observe an externally broadcast transaction. Convert units exactly. For Circle reconcile missing data with `GET /v1/w3s/transactions/{id}` and independent receipts. For BitGo retain wallet and provider references, inputs, outputs, `feeString` when available and one actual fee per confirmed transaction in [Bitcoin spend records](#bitcoin-input-reservations). Record a transaction expense for each allocated share of that fee. A single-wallet spend has one allocation. Reconcile separate service charges against invoices.
3. A bundled smart account transaction can contain several user operations. Use `eth_getUserOperationReceipt` where supported for `actualGasUsed`, `actualGasCost`, paymaster and success. Never assign the entire bundle cost to each operation. Record the effective price per gas in native base units and the separately charged data fee, if present. Compare estimates, observed provider fields and invoices. An absent fee remains unknown. Zero requires evidence. Preserve charged failures even if their logical payment eventually succeeds.
4. Record subscriptions, overages, wallet infrastructure, gas sponsorship, exchange and infrastructure bills in `provider_expenses` with period and invoice line references. Use `wallet_provisioning.provisioned_at` for creation statistics and a separate monthly active set for billing. No per-wallet expense table is needed.
5. Reconcile a defined set of charges against the corresponding invoice line. Keep the full billed amount for audit. Book only the difference from matched transaction expenses already counted. Replace an estimate with its reconciled value. Resolve missing components first or retain an incomplete report. Never add the full gas invoice to the very same gas charges. Track payments and opening balances separately when estimating the outstanding bill.

At verification, use the authenticated [webhook evidence](#webhook-subscriptions-and-inbox) first, then the provider lookup and independent receipt. When only a native cost is available, use a verified historical price covering execution and retain its source. Calculate `sponsorship_fee_usd` from the applicable provider terms. Record an explicit zero when sponsorship does not apply. Commit available observations with the verified submission and payout changes. A missing amount remains unknown. Require all charged attempts, including failures associated with the same submission, before setting `finalized = true`. If an executed or potentially charged attempt lacks cost evidence, persist a placeholder with unknown components. Resolve whether a charge exists before removing it from coverage. Keep the attempt history.

For Bitcoin, link each allocation by spend, submission and matching chain transaction. Namespace its charge key by provider account, spend and member ordinal. Store the allocated satoshis in `network_fee_units`, the historical primary BTC price ID covering execution and `network_fee_usd = fee_sats × price_usd × 0.00000001`. Use the same verified transaction time and price for both members of a batch. Record zero sponsorship and no invoice tax on the miner charge. Classify consolidation and payout fees as platform-borne and refunds as recipient-borne. Use `bitcoin_fee_allocations.fee_sats` for cost. The maintenance output's `deduction_sats` includes consolidation again for payout arithmetic. Summing deductions would double-count it. If the value in USD is missing, save the verified transfer and satoshis, leave the USD component unknown and seek historical evidence. No live price is required to pay.

Finalization and later corrections refresh [`rounds.cached_pool_cost_usd`](#cached-pool-cost) atomically. `observed` execution costs suffice. Keep the existing `total_usd` for accounting including attributable tax. Invoice-only taxes and differences are booked through `provider_expenses` once, with zero transaction tax when no tax is allocated to that charge. Pending billing can leave the financial report provisional without delaying finalization.

Model sponsored gas as a postpaid expense. For example, $70 in observed network fees plus 5% gives $73.50 before tax. Against an illustrative $100 threshold that leaves $26.50, assuming no earlier outstanding charges. Check the actual account's limits, payment failures and suspension threshold. Maintain the running estimate and compare with invoices. Do not depend on a real-time provider balance endpoint.

### Provisional pool costs

Preserve the estimate for each distinct execution attempt when preparing it. Use its own immutable estimate, including the applicable sponsorship component, quoted units, valuation and evidence. Reserve a stable attempt ID before dispatch and reuse it on provider retries of the same request. A chargeable replacement has its own ID. A single batch has one estimate, split by member for a shared Bitcoin refund. Never copy a remaining-plan estimate, a fee budget, the signed $4 recovery amount or a later quote to every transaction.

For each executed or charged attempt, prefer its complete observed or reconciled cost. Otherwise substitute that attempt's full estimate once. Do not add a partial actual to its full estimate. For a missing estimate and incomplete actual, show the missing item and leave the total unknown. Exclude unexecuted plans, uncharged attempts, permanent skips and independent returns. Include charged failed attempts. Report coverage counts and identify whether any estimate was used.

| Operation | Estimate | Actual | Best available |
| --- | ---: | ---: | ---: |
| Consolidation | $0.80 | $0.75 | $0.75 |
| Atomic payout | $1.20 | Unknown | $1.20 |
| Pool | $2.00 | Unknown | **$1.95 provisional** |

The [provisional projection](#cached-pool-cost) can be shown while waiting or after timeout. `cached_pool_cost_usd` stays null. When a verified $1.10 payout cost arrives, the complete actual becomes $1.85. Estimates never satisfy the completion guard, advance ramping, enter measured gas history, change signed deductions or authorize a spend.

### Financial reports

Initial deliverables are `daily_financials` and `monthly_financials` in UTC. Use timestamped USD valuations on the actual confirmed `maintenance_fee` output amounts at receipt. Preserve original units, asset and price source. Missing values are incomplete and must be backfilled without holding up settlement. Sum each stream independently before joining. Keep reported subscription income, internal judge compensation, transfers and client principal outside this maintenance-margin measure. Present other revenue separately if included in a wider operating statement.

```text
estimated operating result = receipt-time maintenance value + received cost recovery
                           − transaction expenses outside the net Bitcoin receipt calculation
                           − provider charges net of amounts already counted
operating margin = result / combined receipt value   (undefined at zero revenue)
conversion difference = realized proceeds at sale − receipt basis of units sold
```

Keep two explicit Bitcoin projections. The gross breakdown shows the original maintenance allocation, both platform miner costs, net maintenance and recipient-borne refund fees separately in satoshis and USD. The receipt-basis profit views use only the confirmed **net** maintenance output and exclude miner allocations already borne in the outputs. Use `bitcoin_execution_costs` for the fee breakdown and `payout_amounts` for gross and net maintenance. Reconcile in satoshis first. Show any valuation difference between execution-time fees and receipt-time revenue separately. Never deduct recipient-borne amounts from profit or subtract the pool cache from a net receipt. Include separately billed provider services once.

Report unsold value with its valuation time, realized proceeds and conversion differences separately. Conversion fees inside net proceeds cannot be deducted again. Attribute external trading costs once using allocations. A sale is never a second maintenance fee. Surface missing values, unreconciled estimates, incomplete inventory and late invoice corrections. With $6,000 estimated maintenance revenue and $1,520 costs the estimated result is $4,480 and margin about 74.67%, before any unrecorded costs.

Collect transaction data from day one. Defer a dedicated `round_financials` view until useful. For pricing reviews compare estimated with actual gas, refunds and failed work, median, p95, maximum, conversion shortfalls and margin by network, provider, account type, purpose, asset and share. After sufficient observations a policy proposal might use `2 × p95_cost / 0.06` as a network floor before comparison with live estimates and the global floor. Review changes and publish a new policy version. Never let reporting rewrite an agreement.

### Incident response

| Alarm | Immediate action | Evidence needed to resume |
| --- | --- | --- |
| Expired data, exchange outage or exhausted price quota | Defer affected admissions, back off and keep settlement running | Fresh references and required amount-specific evidence |
| Code change, new restriction or contradictory chain history | Disable affected admissions, keep observing, stop unsafe sends and preserve disputed evidence | Revalidated implementation, continuous canonical history and reconciled wallet balances |
| Billing, budget or sponsorship failure | Suspend new commitments and discretionary trades. Prioritize pending obligations. | Restored policy and limits or authorized tested emergency funding for the same wallets |
| Lost response or worker lease | Keep original IDs and reservations. Query before any retry. | Definitive provider result and verified chain effects or proof of non-execution |
| Delivery outage, disabled hook, verification failures or inbox lag | Follow [webhook recovery](#webhook-operations-and-recovery). Keep shared history running and hold affected cutoffs with unproven coverage. | Verified subscriptions, independently reconciled gaps and healthy worker leases |
| BitGo signing or recovery failure | Pause new Bitcoin admissions and unsafe signatures. Keep shared monitoring running and preserve input reservations. | Confirmed key access, policy status, recovery evidence and reconciled provider and chain histories |
| Bitcoin chain reorganization or spent input conflict | Stop affected spends. Recheck the common ancestor, both seat histories, reserved outpoints, pending transactions and any dependent payout. | Verified canonical outpoints at signed depth and an audited resolution of every affected operation |
| Missing judge or unsafe destination | Commit refunds on decision timeout. Hold unsafe sends, preserve evidence and escalate. | Verified return or recovery of an already committed award |
| Excess treasury exposure | Stop adding risk on the affected route. Retain inventory. | Reconciled holdings, tested liquidity and acceptable limits |
| Missing expenses or usage telemetry | Retry costs before and after timeout. Alert on unfinalized count, share, oldest age, overdue leases, missing components and value by asset and source. Review repeated failures for suspension of new admissions. Flag incomplete reports and recover telemetry separately | Verified charges, dashboard totals and documented corrections |

Provide separate controls for admissions, discretionary swaps and unsafe signing. Keep observation, audit and recovery running when any control is active. Alert on scan lag, cutoff gaps, expiring job leases, pending outcomes, missed decision deadlines, unresolved operations, budget pressure and inventory age. Never release a hold on the basis of an elapsed retry timer.

[Contents](#contents)

## 13. PostgreSQL schema

Run the `sql` blocks below in order in an empty UTF-8 PostgreSQL 15+ database. This standalone schema targets a fresh database. See [migration and activation](#migration-and-activation) for the order of changes to an existing installation. Only the `sql` fences contain installation statements. The migration runner owns the database binding and migration history tables. The standalone install creates those tables empty and leaves all networks inactive. Parameterized `postgresql` examples run separately. The service validates commands, verification results, address formats, provider operations and chain evidence. Restrict database writes to those handlers. The constraints and triggers below provide additional enforcement.

**Cached columns.** Prefix values copied or aggregated from other rows to speed up reads with `cached_`. Document the source records, refresh events and rebuild procedure for each one, as for [`rounds.cached_pool_cost_usd`](#cached-pool-cost). Keep ordinary names for columns PostgreSQL generates from the same row, such as `transaction_expenses.total_usd`.

| Schema area | Main relationships |
| --- | --- |
| [Network and provider registry](#network-and-provider-registry) | Networks → assets and eligible wallet routes |
| [Assets and identities](#assets-and-identities) | Exact or grouped proposal targets → eligible assets → lobbies |
| [Signed commands](#signed-commands) | Receipts → immutable evidence → business records |
| [Technical evidence](#verification-evidence-and-eligible-routes) | Asset and provider mapping → time-limited verification → permitted shares |
| [Market evidence](#market-evidence-and-route-policy) | Listing, price, route policy, two conversion legs and exact eligibility decision |
| [Rulesets](#templates-and-rulesets) | Admission policy + template + amount → immutable offer |
| [Wallets](#wallets-and-provisioning) | Wallet → provisioning job when platform-controlled → one address |
| [Judges](#judge-registry-and-wallet-associations) | Judge, mode, keys, model history, subscriptions, payout instructions and eligibility |
| [Pairing](#lobbies-membership-history-and-matches) | Lobby memberships → match seats → endorsements |
| [Provisioning](#rounds-wallets-and-authorizations) | Round → two seat wallets → seat instructions → signed terms |
| [Currency ramping](#currency-ramp-enforcement) | Per-asset settings and round history → capacity at promotion |
| [Capacity](#operating-capacity-and-reservations) | Shared limits, outstanding claims and direct funding |
| [Webhooks](#webhook-subscriptions-and-inbox) | Approved account bindings → authenticated notifications, expiring leases and conflict evidence |
| [Evidence](#transfer-evidence-scan-progress-and-deposits) | Asset-specific transfers → receipts, deposits and independent returns |
| [Subscription payments](#subscription-payments) | Dedicated receiving wallet → pending request → paid period |
| [Settlement](#decisions-exclusive-outcomes-and-payments) | Judge decision or refund → outcome → submissions, fee observations and payouts |
| [Transaction cost decisions](#transaction-cost-decisions) | Signed rates and per-transaction estimates → net transfers or permanent platform assignments |
| [Bitcoin inputs](#bitcoin-input-reservations) | Exclusive outpoint reservations, shared refund plans, transaction fees and deductions |
| [Payment checks](#submission-and-payout-checks) | Committed outcome, source wallets, verified spends and individual recipient amounts |
| [Broadcast journal](#broadcast-attempts) | Future application execution only. Empty at launch. |
| [Treasury](#treasury-inventory-and-conversion-orders) | Confirmed maintenance → receipts → allocations → conversion results |
| [Progress](#reports-progress-and-audit-trail) | Confirmed awards grouped by proposal and asset, signed spending reports and versioned events |
| [Billing](#usage-and-provider-billing) · [Financial reports](#daily-and-monthly-reporting-views) | Metered attempts, charges, reconciled invoice adjustments and fee valuations |
| [Cached pool cost](#cached-pool-cost) | Verified pool submissions and actual charges → execution cost for ramping and gas history |
| [Finalization work](#finalization-work) | Fixed checks → closure on completion or timeout → exponential checks for incomplete settlements |
| [Transitions](#guard-the-financial-transitions) | Cross-table checks before the round changes state |

### Access patterns and indexes

Use the following filters and ordering for common reads. Include the state predicate when using a partial index.

| Access pattern | Query and index |
| --- | --- |
| Browse open lobbies or use quick play | Filter `state = 'open'` by ruleset, asset or judge. Require a current matching route via `EXISTS` so multiple routes never duplicate a lobby. Paginate by `(created_at, id)`. The matching indexes are `open_lobbies`, `open_lobbies_by_asset` and `open_lobbies_by_judge`. |
| Browse proposals and memberships | Use `proposals_by_owner` for newest first and `my_memberships` for current seats. Filter out ended memberships on public queries. |
| Verify an offer | Read the last completed result for each candidate route via `latest_verification`. Compare active policy, expiry and exact units in `admissible_routes`. Use `latest_eligibility` and `price_history`. |
| Resume a contributor's rounds | Filter `match_participants` by `identity_id` and join `rounds` on `match_id`. The unique key `(identity_id, match_id)` supports this lookup. The primary key `(match_id, seat)` supports reading both seats. |
| Admit another round | Count entries for the asset in `ramp_qualifying_rounds` up to the release threshold. Check `active_rounds_by_asset` only while capped. |
| Progress a round | Claim `due_rounds` by `(next_check_at, id)` for local evaluation. Use the same locked service on incoming evidence. |
| Execute or verify an instruction | Use `pending_submissions` by `(next_check_at, round_id)` with the indexed state predicate. Dispatch ready work and reconcile uncertain or outstanding attempts. |
| Retrieve missing expenses | Claim `due_finalizations` in `(finalize_after, id)` order for unheld, unfinalized `finalizing` or settled rounds. |
| Refresh gas history | Scan `recent_cost_samples` newest first. Check route compatibility and charges by submission, including measured usage for rounds with skips, before counting each sample. |
| Claim callback work | Resolve `webhook_subscriptions` by provider and returned ID. Use `due_webhooks` for claims and expired leases, `held_webhooks` for review. Match the provider wallet reference through the two scoped unique keys on provisioning and treasury. |
| Discover payments | Read new ranges from `inbound_streams`, match via `unique_collection_address` and `unique_collection_account`, and claim `due_inbound_scans`. Use the registration and scan job keys to check individual wallets. Look up outstanding receipts and due return reviews independently. |
| Close collections | Select only `collecting` rounds due by `funding_cutoff` or `position_cutoff` for the relevant network and policy. Revisit gaps with backoff. Use `collecting_rounds` for local diagnostics or bounded recovery. Never translate the active list into a recurring wallet API sweep. |
| Find judging work | Use `rounds_by_judge` for public history, `judge_queue` for a signer's funded and in-progress rounds. Use `internal_judging_queue` for unfinished jobs ordered by `(next_attempt_at, round_id)` and recheck leases under lock. |
| Read subscriptions or check a renewal | Use `subscriptions_by_judge` for history ordered by newest first. Restrict the overlap check to the same judge and wallet. Use `pending_invoice_wallet` for inbound matches and `subscriptions_to_scan` or `subscription_position_cutoff` for due deadlines. |
| Read spending reports and audit history | Use `reports_by_round` for one round in `(published_at, id)` order. The event tables use their primary keys to read versions for a lobby or round. |

Use `treasury_fifo` and `allocated_receipts` to select available units. Poll `due_conversions` for nonterminal orders. Resolve provider charges by account and transaction ID before using `invoice_matches`. Test the [daily and monthly views](#daily-and-monthly-reporting-views) with both missing and reconciled values.

Compute proposal progress and judge statistics from their views initially. Measure the cost of history aggregation under realistic workloads before introducing daily aggregates or materialized views.

### Network and provider registry

Use UUIDs for joins. Select timing (`time`, `position` or `depth`) and spending (`account` or `utxo`) from the immutable family definition. Account chains keep a distinct transfer for each role, including when a [Circle payout batch](#circle-payout-batch) groups them in one transaction. A UTXO chain uses outpoints and can batch final outputs, with joint spending available only through a verified capable route. Adapters supply the chain-specific proof. Introduce a new versioned strategy for a chain that cannot use these semantics.

Follow the [seed and identity rules](#identifiers-and-seeds). Expose the immutable `networks.identifier` in messages and APIs. Each testnet has its own identifier, network row, tokens and provider mappings. Keys such as `solana:mainnet` and `bitcoin:mainnet` are internal identifiers. Pin the actual chain ID or genesis fingerprint in the adapter settings and check it on every connection. The family is repeated only where composite keys let PostgreSQL check network-specific invariants. The application validates registered chain IDs, canonical addresses, decimals and supported program versions before activation.

```sql
CREATE DOMAIN signing_id AS text CHECK (VALUE ~ '^(eip191|ed25519|bip322):[^[:space:]]+$');
CREATE DOMAIN payment_address AS text CHECK (VALUE ~ '^[^[:space:]]+$');
CREATE DOMAIN asset_amount AS numeric
    CHECK (VALUE >= 0 AND VALUE < 'Infinity'::numeric AND scale(VALUE) = 0);
CREATE DOMAIN hash32 AS text
    CHECK (VALUE ~ '^0x[0-9a-f]{64}$');
CREATE DOMAIN seat_no AS smallint CHECK (VALUE IN (1, 2));
CREATE DOMAIN signed_text AS text CHECK (btrim(VALUE) <> '');
CREATE DOMAIN signed_bytes AS bytea CHECK (octet_length(VALUE) > 0);

-- Hashes of service messages remain hash32. External identifiers are network-specific.
CREATE DOMAIN chain_ref AS text CHECK (length(VALUE) <= 256 AND VALUE ~ '^[^[:space:]]+$');

CREATE TABLE deployment_identity (
    singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
    deployment_id signed_text NOT NULL,
    app_env text NOT NULL,
    network_env text NOT NULL,
    CHECK ((app_env, network_env) IN (('development','testnet'),('production','mainnet')))
);
CREATE TABLE schema_migrations (
    version bigint PRIMARY KEY CHECK (version > 0),
    name signed_text NOT NULL UNIQUE,
    checksum hash32 NOT NULL,
    applied_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

-- Definitions do not activate networks. Bitcoin is required at launch. NEAR is deferred.
CREATE TABLE network_families (
    family signed_text PRIMARY KEY,
    window_kind text NOT NULL CHECK (window_kind IN ('time','position','depth')),
    spend_model text NOT NULL DEFAULT 'account' CHECK (spend_model IN ('account','utxo')),
    CHECK (spend_model <> 'utxo' OR window_kind = 'depth')
);
INSERT INTO network_families VALUES
    ('evm','time','account'), ('solana','position','account'),
    ('near','time','account'), ('bitcoin','depth','utxo');

CREATE TABLE asset_standards (
    family text NOT NULL REFERENCES network_families,
    asset_type signed_text NOT NULL,
    evidence_kind signed_text NOT NULL,
    token_accounts boolean NOT NULL DEFAULT false,
    PRIMARY KEY (family, asset_type),
    UNIQUE (family, asset_type, evidence_kind)
);
INSERT INTO asset_standards VALUES
    ('evm','native','native_tx',false), ('evm','erc20','erc20_log',false),
    ('solana','native','sol_transfer',false), ('solana','spl_token','spl_transfer',true),
    ('near','native','near_transfer',false), ('near','nep141','nep141_transfer',false),
    ('bitcoin','native','btc_output',false);

CREATE TABLE networks (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    identifier     text NOT NULL UNIQUE CHECK (identifier ~ '^[a-z0-9_-]+:[^[:space:]]+$'),
    caip2          text NOT NULL UNIQUE CHECK (caip2 ~ '^[a-z0-9-]{3,8}:[A-Za-z0-9_-]{1,32}$'),
    name           text NOT NULL CHECK (btrim(name) <> ''),
    family         text NOT NULL REFERENCES network_families,
    environment    text NOT NULL CHECK (environment IN ('mainnet','testnet')),
    native_symbol  text NOT NULL CHECK (btrim(native_symbol) <> ''),
    enabled        boolean NOT NULL DEFAULT false,
    UNIQUE (id, family)
);

CREATE TABLE assets (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    network_id     uuid NOT NULL,
    family         text NOT NULL,
    symbol         text NOT NULL CHECK (btrim(symbol) <> ''),
    name           text NOT NULL CHECK (btrim(name) <> ''),
    asset_type     text NOT NULL,
    token_address  payment_address,
    caip19         text NOT NULL UNIQUE CHECK (caip19 ~ '^[^/[:space:]]+/[a-z0-9-]{3,8}:[^/[:space:]]+$'),
    decimals       smallint NOT NULL CHECK (decimals >= 0),
    enabled        boolean NOT NULL DEFAULT false,
    ramping_enabled boolean NOT NULL DEFAULT true,
    ramping_max_n  smallint NOT NULL DEFAULT 5 CHECK (ramping_max_n BETWEEN 0 AND 61),
    -- Filled and checked against the standard by the insert trigger.
    evidence_kind  text NOT NULL,
    token_accounts boolean NOT NULL,
    locator text GENERATED ALWAYS AS
        (CASE WHEN token_address IS NULL THEN 'native' ELSE 'issued:' || token_address END) STORED,
    FOREIGN KEY (network_id, family) REFERENCES networks (id, family),
    FOREIGN KEY (family, asset_type, evidence_kind)
        REFERENCES asset_standards (family, asset_type, evidence_kind),
    CHECK ((asset_type = 'native') = (token_address IS NULL)),
    CHECK (family <> 'bitcoin' OR asset_type <> 'native' OR (symbol = 'BTC' AND decimals = 8)),
    UNIQUE (id, network_id, locator),
    UNIQUE (network_id, locator),
    UNIQUE (id, network_id),
    UNIQUE (id, network_id, evidence_kind)
);

CREATE FUNCTION bind_standard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    spec asset_standards%ROWTYPE;
BEGIN
    SELECT * INTO STRICT spec FROM asset_standards
        WHERE family = NEW.family AND asset_type = NEW.asset_type;
    IF NOT EXISTS (SELECT 1 FROM networks n WHERE n.id = NEW.network_id
                   AND n.caip2 = split_part(NEW.caip19, '/', 1)) THEN
        RAISE EXCEPTION 'asset CAIP chain mismatch';
    END IF;
    IF (NEW.evidence_kind IS NOT NULL AND NEW.evidence_kind <> spec.evidence_kind)
       OR (NEW.token_accounts IS NOT NULL AND NEW.token_accounts <> spec.token_accounts) THEN
        RAISE EXCEPTION 'asset standard mismatch';
    END IF;
    NEW.evidence_kind := spec.evidence_kind;
    NEW.token_accounts := spec.token_accounts;
    RETURN NEW;
END $$;
CREATE TRIGGER registered_standard BEFORE INSERT ON assets
    FOR EACH ROW EXECUTE FUNCTION bind_standard();

CREATE TABLE providers (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name           text NOT NULL UNIQUE CHECK (btrim(name) <> ''),
    adapter        text NOT NULL CHECK (btrim(adapter) <> ''),
    enabled        boolean NOT NULL DEFAULT false
);

-- One deployment per database. Only a later release may opt in.
CREATE TABLE execution_policy (
    singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
    allow_application_broadcasts boolean NOT NULL DEFAULT false
);
INSERT INTO execution_policy DEFAULT VALUES;

CREATE TABLE provider_networks (
    id                       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    provider_id              uuid NOT NULL REFERENCES providers,
    network_id               uuid NOT NULL REFERENCES networks,
    provider_identifier      text NOT NULL CHECK (btrim(provider_identifier) <> ''),
    account_type             text NOT NULL CHECK (btrim(account_type) <> ''),
    execution_mode           text NOT NULL DEFAULT 'managed'
                             CHECK (execution_mode IN ('managed','application')),
    supports_tx_signing      boolean NOT NULL DEFAULT false,
    execution_profile        signed_text,
    application_verified     boolean NOT NULL DEFAULT false,
    supports_wallet_creation boolean NOT NULL DEFAULT false,
    supports_transfers       boolean NOT NULL DEFAULT false,
    supports_broadcasting    boolean NOT NULL DEFAULT false,
    supports_monitoring      boolean NOT NULL DEFAULT false,
    supports_balance_queries boolean NOT NULL DEFAULT false,
    supports_acceleration    boolean NOT NULL DEFAULT false,
    supports_cancellation    boolean NOT NULL DEFAULT false,
    supports_typed_signing   boolean NOT NULL DEFAULT false,
    supports_fee_sponsorship boolean NOT NULL DEFAULT false,
    supports_joint_spend     boolean NOT NULL DEFAULT false,
    supports_refund_batch    boolean NOT NULL DEFAULT false,
    enabled                  boolean NOT NULL DEFAULT false,
    CHECK (execution_mode <> 'application' OR execution_profile IS NOT NULL),
    UNIQUE NULLS NOT DISTINCT (provider_id, network_id, account_type, execution_mode, execution_profile),
    UNIQUE (id, network_id)
);

CREATE TABLE provider_assets (
    id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    provider_network_id  uuid NOT NULL,
    network_id           uuid NOT NULL,
    asset_id             uuid NOT NULL,
    provider_token_id    signed_text,
    token_id_evidence    signed_text,
    CHECK ((provider_token_id IS NULL) = (token_id_evidence IS NULL)),
    supports_deposits    boolean NOT NULL DEFAULT false,
    supports_withdrawals boolean NOT NULL DEFAULT false,
    priority             integer NOT NULL DEFAULT 100 CHECK (priority >= 0),
    enabled              boolean NOT NULL DEFAULT false,
    FOREIGN KEY (provider_network_id, network_id)
        REFERENCES provider_networks (id, network_id),
    FOREIGN KEY (asset_id, network_id) REFERENCES assets (id, network_id),
    UNIQUE (provider_network_id, asset_id),
    UNIQUE (provider_network_id, provider_token_id),
    UNIQUE (id, asset_id)
);

CREATE INDEX route_priority ON provider_assets (asset_id, priority, id) WHERE enabled;

CREATE VIEW eligible_payment_routes AS
SELECT pa.id AS provider_asset_id, a.id AS asset_id, n.id AS network_id, n.family,
       nf.spend_model, p.id AS provider_id, p.adapter, pn.provider_identifier, pn.account_type,
       pn.execution_mode, pn.execution_profile, pn.supports_fee_sponsorship, pn.supports_joint_spend,
       pn.supports_refund_batch,
       pa.provider_token_id, pa.priority
FROM provider_assets pa
JOIN provider_networks pn ON pn.id = pa.provider_network_id
JOIN providers p ON p.id = pn.provider_id
JOIN assets a ON a.id = pa.asset_id
JOIN networks n ON n.id = a.network_id
JOIN network_families nf ON nf.family = n.family
WHERE n.enabled AND a.enabled AND p.enabled AND pn.enabled AND pa.enabled
  AND pn.supports_wallet_creation
  AND (p.adapter <> 'bitgo' OR (
       n.family = 'bitcoin' AND a.asset_type = 'native'
       AND pn.account_type = 'hot_multisig_2_of_3' AND pn.execution_mode = 'managed'
       AND NOT pn.supports_fee_sponsorship AND NOT pn.supports_joint_spend
       AND ((n.environment = 'mainnet' AND n.identifier = 'bitcoin:mainnet'
             AND pn.provider_identifier = 'btc')
         OR (n.environment = 'testnet' AND n.identifier = 'bitcoin:testnet4'
             AND pn.provider_identifier = 'tbtc4'))))
  AND ((pn.execution_mode = 'managed' AND pn.supports_transfers
        AND pn.supports_broadcasting AND pn.supports_monitoring AND pn.supports_balance_queries)
       OR (pn.execution_mode = 'application'
           AND EXISTS (SELECT 1 FROM execution_policy WHERE allow_application_broadcasts)
           AND pn.supports_tx_signing
           AND pn.execution_profile IS NOT NULL AND pn.application_verified))
  AND pa.supports_deposits AND pa.supports_withdrawals;

-- A configuration change cannot silently remap a previously provisioned wallet.
CREATE FUNCTION guard_registry_identity() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF (to_jsonb(OLD) - TG_ARGV) IS DISTINCT FROM (to_jsonb(NEW) - TG_ARGV) THEN
        RAISE EXCEPTION 'immutable registry identity in %', TG_TABLE_NAME;
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER fixed_network BEFORE UPDATE ON networks
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity('enabled');
CREATE TRIGGER fixed_asset BEFORE UPDATE ON assets
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity('enabled','locator','ramping_enabled','ramping_max_n');
CREATE TRIGGER fixed_provider BEFORE UPDATE ON providers
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity('enabled');
CREATE TRIGGER fixed_provider_network BEFORE UPDATE ON provider_networks
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity(
        'enabled','supports_tx_signing','application_verified','supports_wallet_creation','supports_transfers','supports_broadcasting',
        'supports_monitoring','supports_balance_queries','supports_acceleration',
        'supports_cancellation','supports_typed_signing',
        'supports_fee_sponsorship','supports_joint_spend','supports_refund_batch');
CREATE TRIGGER fixed_provider_asset BEFORE UPDATE ON provider_assets
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity(
        'provider_token_id','token_id_evidence','enabled','priority','supports_deposits','supports_withdrawals');
CREATE TRIGGER keep_verified_token BEFORE UPDATE ON provider_assets
    FOR EACH ROW WHEN (OLD.provider_token_id IS NOT NULL AND
      (OLD.provider_token_id, OLD.token_id_evidence) IS DISTINCT FROM
      (NEW.provider_token_id, NEW.token_id_evidence))
    EXECUTE FUNCTION guard_registry_identity('enabled','priority','supports_deposits','supports_withdrawals');
```

A provider row names one operational account namespace. Map it to credentials in the isolated signing service. Different accounts can use the same adapter. Preserve registry rows for audit. Changes to capabilities, priority and admission flags affect route selection only. Use a new mapping for a different external token or account identity. `locator` is a generated key for native and issued assets. A registry insert resolves the required evidence kind and token-account convention from the standard. Retain immutable definitions. A new standard requires an installed adapter and conformance tests before activation.

Use `providers.adapter = bitgo` for the launch Bitcoin adapter. Its account type is an internal label for the tested on-chain multisignature profile. The registry validates the environment, native asset, account type and managed submission for this profile. Set transfer, monitoring, balance and broadcast capabilities only after verifying the full Express and BitGo workflow. Keep sponsorship, joint spend, refund batching and standalone transaction signing disabled at launch. Enable `supports_refund_batch` only after testing the complete two-wallet refund workflow independently of `supports_joint_spend`. Provider-managed broadcasting includes BitGo co-signing a locally authorized transaction. Future profiles can have different capability checks.

**Launch policy.** Only the deployment operator can change `execution_policy`. Keep the singleton at its default in both environments. A missing row or a false value excludes all `application` routes from `eligible_payment_routes`, even with a verified profile. The managed branch still requires provider transfers, broadcasting, monitoring and balances. Derive those flags from verified provider capabilities. Reject any mismatch with the network's provider code and account type before enabling a mapping.

This gate applies to new work, including wallet provisioning, proposal targets, subscriptions, offer selection and opening collection. Apply it to operating and treasury dispatch for new operations too. When disabling a route, retain the pinned execution profile for existing obligations, including refunds, recovery and reconciliation. A change in admission policy cannot reroute or cancel a committed transfer.

`execution_profile` identifies a versioned configuration for the chain builder, broadcaster, balance reader, transaction lookup, continuous scanner, fee source and finality checks. Set `application_verified` only after testing the entire profile, including uncertain results. For the Circle adapter require application mode on NEAR and Other EVM, and require EOA on generic EVM. Do not set provider capability flags for work done by the application. The asset-level deposit and withdrawal flags attest to the composite route. Revoke the profile on a capability failure and create a new mapping for a changed identity. The old profile remains addressable by the pinned mapping.

### Assets and identities

A signing identity names a verifier and key. A payment address belongs to one network. Verify the signature format and length for the selected scheme. Use integer strings and exact arithmetic. Validate input length and chain-specific ranges before parsing. The numeric domain rejects fractional and nonfinite values without first rounding to a fixed scale.

```sql
CREATE TABLE asset_groups (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name           text NOT NULL UNIQUE,
    environment    text NOT NULL CHECK (environment IN ('mainnet','testnet')),
    decimals       smallint NOT NULL CHECK (decimals >= 0)
);

CREATE TABLE asset_group_members (
    asset_group_id uuid NOT NULL REFERENCES asset_groups,
    asset_id       uuid NOT NULL REFERENCES assets,
    PRIMARY KEY (asset_group_id, asset_id)
);

CREATE FUNCTION check_group_member() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM assets a JOIN networks n ON n.id = a.network_id
        JOIN asset_groups g ON g.id = NEW.asset_group_id
        WHERE a.id = NEW.asset_id AND g.decimals = a.decimals
          AND g.environment = n.environment
    ) THEN
        RAISE EXCEPTION 'asset group requires matching units and environment';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER valid_group_member BEFORE INSERT OR UPDATE ON asset_group_members
    FOR EACH ROW EXECUTE FUNCTION check_group_member();

CREATE TABLE command_receipts (
    actor          signing_id NOT NULL,
    nonce          uuid NOT NULL,
    request_hash   hash32 NOT NULL,
    status_code    integer CHECK (status_code BETWEEN 200 AND 499),
    response       jsonb,
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (actor, nonce),
    CHECK ((status_code IS NULL) = (response IS NULL))
);
```

### Signed commands

`command_receipts` deduplicates mutations. Store exactly one permanent `authorizations` row per accepted mutation. Link it to the business record or event with a composite foreign key checking signer and action. The service verifies the payload and role. Preserve history after expiry or replacement. Public reads leave no authentication records. Restricted reads use only this short-lived nonce set.

```sql
CREATE TABLE read_nonces (
    signer         signing_id NOT NULL,
    nonce          uuid NOT NULL,
    expires_at     timestamptz NOT NULL,
    PRIMARY KEY (signer, nonce)
);
CREATE INDEX expired_read_nonces ON read_nonces (expires_at);

CREATE FUNCTION reject_history_edit() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'append-only table: %', TG_TABLE_NAME;
END $$;

CREATE TABLE authorizations (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    signer         signing_id NOT NULL,
    action         text NOT NULL CHECK (action IN
                   ('publish','endorse','authorize','decide','report',
                    'discover_asset','create_lobby','quick_play','join_lobby','leave_lobby',
                    'decline_match','set_payment_preferences','cancel_round','start_judging',
                    'request_judge_subscription',
                    'register_judge','update_judge_profile','register_judge_payout',
                    'replace_judge_payout','disable_judge_payout')),
    nonce          uuid NOT NULL,
    message        signed_text NOT NULL,
    signature      signed_bytes NOT NULL,
    expires_at     timestamptz NOT NULL,
    accepted_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (signer, nonce),
    UNIQUE (id, signer, action),
    FOREIGN KEY (signer, nonce) REFERENCES command_receipts (actor, nonce),
    CHECK (accepted_at < expires_at)
);

CREATE TRIGGER immutable_authorization BEFORE UPDATE OR DELETE ON authorizations
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

CREATE TABLE proposals (
    id             uuid PRIMARY KEY,
    owner          signing_id NOT NULL,
    -- Published targets and the exact eligible asset list are immutable.
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (id, owner)
);
CREATE INDEX proposals_by_owner ON proposals (owner, created_at DESC, id);

CREATE TABLE proposal_group_targets (
    proposal_id    uuid NOT NULL REFERENCES proposals,
    asset_group_id uuid NOT NULL REFERENCES asset_groups,
    target_units   asset_amount NOT NULL CHECK (target_units > 0),
    PRIMARY KEY (proposal_id, asset_group_id)
);

-- One row per eligible asset, even when several share a goal.
CREATE TABLE proposal_targets (
    proposal_id    uuid NOT NULL REFERENCES proposals,
    asset_id       uuid NOT NULL REFERENCES assets,
    target_units   asset_amount CHECK (target_units > 0),
    asset_group_id uuid,
    PRIMARY KEY (proposal_id, asset_id),
    CHECK ((target_units IS NULL) = (asset_group_id IS NOT NULL)),
    FOREIGN KEY (proposal_id, asset_group_id)
        REFERENCES proposal_group_targets (proposal_id, asset_group_id),
    FOREIGN KEY (asset_group_id, asset_id)
        REFERENCES asset_group_members (asset_group_id, asset_id)
);

CREATE TABLE proposal_revisions (
    proposal_id    uuid NOT NULL,
    revision       integer NOT NULL CHECK (revision > 0),
    title          text NOT NULL CHECK (btrim(title) <> ''),
    plan           text NOT NULL CHECK (btrim(plan) <> ''),
    verification   text NOT NULL CHECK (btrim(verification) <> ''),
    content_hash   hash32 NOT NULL,
    signer         signing_id NOT NULL,
    authorization_id uuid NOT NULL UNIQUE,
    action         text GENERATED ALWAYS AS ('publish'::text) STORED,
    published_at   timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (proposal_id, revision),

    FOREIGN KEY (proposal_id, signer) REFERENCES proposals (id, owner),
    FOREIGN KEY (authorization_id, signer, action)
        REFERENCES authorizations (id, signer, action)
);
```

### Verification evidence and eligible routes

Track discovery by network and canonical currency locator, including requests that fail before an asset UUID exists. The service verifies candidate metadata and links the admitted registry entry in one transaction. Native assets can be seeded directly. `asset_admissions.eligible` controls new business for each exact asset. Update it and the corresponding discovery state atomically on approval, suspension or reinstatement. The registry enable flags and provider capabilities still apply. `asset_admissions.policy = 'manual'` requires explicit operator review of the asset. Both policy values require the same market evidence at launch.

```sql
CREATE TABLE asset_discoveries (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    network_id     uuid NOT NULL REFERENCES networks,
    token_address  payment_address,
    locator text GENERATED ALWAYS AS
        (CASE WHEN token_address IS NULL THEN 'native' ELSE 'issued:' || token_address END) STORED,
    requester      signing_id NOT NULL,
    authorization_id uuid NOT NULL UNIQUE,
    action         text GENERATED ALWAYS AS ('discover_asset'::text) STORED,
    FOREIGN KEY (authorization_id, requester, action)
        REFERENCES authorizations (id, signer, action),
    state          text NOT NULL DEFAULT 'discovered'
                   CHECK (state IN ('discovered','validating','review_required','rejected','eligible','suspended')),
    asset_id       uuid,
    review_notes   text,
    UNIQUE (network_id, locator),
    FOREIGN KEY (asset_id, network_id, locator)
        REFERENCES assets (id, network_id, locator),
    CHECK (state NOT IN ('eligible','suspended') OR asset_id IS NOT NULL)
);
CREATE TRIGGER fixed_discovery BEFORE UPDATE ON asset_discoveries
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity('action','locator','state','review_notes','asset_id');

CREATE TABLE asset_admissions (
    asset_id       uuid PRIMARY KEY REFERENCES assets,
    policy         text NOT NULL CHECK (policy IN ('market','manual')),
    verification_mode text NOT NULL CHECK (verification_mode IN ('network','asset')),
    technical_policy_version integer NOT NULL DEFAULT 1 CHECK (technical_policy_version > 0),
    economic_policy_version integer NOT NULL DEFAULT 1 CHECK (economic_policy_version > 0),
    minimum_units  asset_amount NOT NULL CHECK (minimum_units > 0),
    maximum_units  asset_amount NOT NULL CHECK (maximum_units >= minimum_units),
    fee_recipient  payment_address NOT NULL,
    reviewed_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    eligible       boolean NOT NULL DEFAULT false
);
CREATE TRIGGER monotone_versions BEFORE UPDATE ON asset_admissions
    FOR EACH ROW WHEN (NEW.technical_policy_version < OLD.technical_policy_version
        OR NEW.economic_policy_version < OLD.economic_policy_version
        OR (OLD.verification_mode <> NEW.verification_mode
            AND NEW.technical_policy_version = OLD.technical_policy_version))
    EXECUTE FUNCTION reject_history_edit();

CREATE TABLE asset_verifications (
    id                     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    run_number             bigint GENERATED ALWAYS AS IDENTITY UNIQUE,
    asset_id               uuid NOT NULL REFERENCES asset_admissions,
    provider_asset_id      uuid NOT NULL,
    technical_policy_version integer NOT NULL CHECK (technical_policy_version > 0),
    verification_mode      text NOT NULL CHECK (verification_mode IN ('network','asset')),
    network_evidence_ref   signed_text,
    CHECK ((verification_mode = 'network') = (network_evidence_ref IS NOT NULL)),
    block_number           asset_amount NOT NULL,
    block_hash             chain_ref NOT NULL,
    contract_code_hash     hash32,
    implementation_hash    hash32,
    tier                   text NOT NULL CHECK (tier IN ('established','reviewed','unfamiliar')),
    status                 text NOT NULL DEFAULT 'pending'
                           CHECK (status IN ('pending','passed','failed','review_required')),
    approved_by            text CHECK (btrim(approved_by) <> ''),
    eligible_denominations asset_amount[] NOT NULL DEFAULT '{}',
    results                jsonb NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(results) = 'object'),
    created_at             timestamptz NOT NULL DEFAULT clock_timestamp(),
    verified_at            timestamptz,
    expires_at             timestamptz,
    FOREIGN KEY (provider_asset_id, asset_id) REFERENCES provider_assets (id, asset_id),
    UNIQUE (id, provider_asset_id),
    CHECK ((status = 'pending') = (verified_at IS NULL)),
    CHECK (verified_at >= created_at),
    CHECK (status = 'pending' OR results <> '{}'::jsonb),
    CHECK (status <> 'passed' OR tier = 'reviewed' OR approved_by IS NOT NULL),
    CHECK ((status = 'passed') = (expires_at IS NOT NULL)),
    CHECK (expires_at > verified_at),
    CHECK ((status = 'passed') = (cardinality(eligible_denominations) > 0)),
    CHECK (coalesce(array_ndims(eligible_denominations), 1) = 1
       AND array_position(eligible_denominations, NULL) IS NULL
       AND 0 < ALL(eligible_denominations))
);

CREATE UNIQUE INDEX one_active_verification ON asset_verifications (provider_asset_id)
    WHERE status = 'pending';
CREATE INDEX latest_verification ON asset_verifications (provider_asset_id, run_number DESC)
    WHERE status <> 'pending';

CREATE FUNCTION start_verification() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.status <> 'pending' OR NOT EXISTS (
        SELECT 1 FROM assets a JOIN asset_admissions adm ON adm.asset_id = a.id
        WHERE a.id = NEW.asset_id
          AND (a.asset_type <> 'erc20' OR (NEW.contract_code_hash IS NOT NULL
               AND NEW.block_hash ~ '^0x[0-9a-f]{64}$'))
          AND adm.technical_policy_version = NEW.technical_policy_version
          AND adm.verification_mode = NEW.verification_mode
          AND (NEW.verification_mode = 'asset' OR a.asset_type = 'native')
    ) THEN RAISE EXCEPTION 'start a pending asset verification under current policy'; END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER pending_verification BEFORE INSERT ON asset_verifications
    FOR EACH ROW EXECUTE FUNCTION start_verification();

CREATE FUNCTION finish_verification() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.status <> 'pending' OR NEW.status = 'pending' THEN
        RAISE EXCEPTION 'verification can finish only once';
    END IF;
    IF NEW.status = 'passed' AND NOT EXISTS (
        SELECT 1 FROM asset_admissions adm WHERE adm.asset_id = NEW.asset_id
          AND adm.verification_mode = NEW.verification_mode
          AND adm.technical_policy_version = NEW.technical_policy_version
    ) THEN RAISE EXCEPTION 'superseded verification policy'; END IF;
    IF NEW.status = 'passed' AND NEW.approved_by IS NULL AND EXISTS (
        SELECT 1 FROM asset_admissions a WHERE a.asset_id = NEW.asset_id AND a.policy = 'manual'
    ) THEN RAISE EXCEPTION 'operator review required'; END IF;
    IF NEW.status = 'passed' AND
       (NEW.verified_at > clock_timestamp() OR NEW.expires_at <= clock_timestamp()
        OR NOT isfinite(NEW.expires_at) OR EXISTS (
           SELECT 1 FROM unnest(NEW.eligible_denominations) AS d(amount)
           WHERE amount % 50 <> 0 OR amount::text !~ '^[125]0*$'
              OR amount * 2 > (SELECT maximum_units FROM asset_admissions WHERE asset_id = NEW.asset_id)
       )) THEN RAISE EXCEPTION 'invalid technical approval'; END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER fixed_verification BEFORE UPDATE ON asset_verifications
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity(
        'status','results','eligible_denominations','approved_by','verified_at','expires_at');
CREATE TRIGGER finish_once BEFORE UPDATE ON asset_verifications
    FOR EACH ROW EXECUTE FUNCTION finish_verification();
CREATE TRIGGER retain_verification BEFORE DELETE ON asset_verifications
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

CREATE VIEW verified_payment_routes AS
SELECT e.*, v.id AS verification_id, v.eligible_denominations, v.technical_policy_version, v.verification_mode
FROM eligible_payment_routes e
JOIN asset_admissions adm ON adm.asset_id = e.asset_id AND adm.eligible
JOIN LATERAL (
    SELECT x.* FROM asset_verifications x
    WHERE x.provider_asset_id = e.provider_asset_id AND x.status <> 'pending'
    ORDER BY x.run_number DESC LIMIT 1
) v ON true
WHERE (v.status = 'passed' AND v.technical_policy_version = adm.technical_policy_version
       AND v.verification_mode = adm.verification_mode
       AND v.verified_at <= statement_timestamp() AND v.expires_at > statement_timestamp());
```

A pass here attests to the technical checks for a mapping and its supported shares. For network mode retain the approved integration artifact in `network_evidence_ref`, derive the share set from certified limits and cap expiry by that artifact. Invalidate the mapping immediately when its parent evidence is revoked. Store the pinned fork, engine, implementation and proxy observations, provider test references, balance and log comparisons, both award paths, refunds, delayed execution and per-amount reason codes in `results`. A pass without `approved_by` is automatic and restricted to a reviewed implementation. A human approval identifies the operator, policy and reviewed hashes. It does not waive economic evidence.

Only verification workers publish results. Serialize creation and completion on the admission row. Reserve one pending run per mapping, then release locks during probes. On completion compare the policy, snapshot and observed implementation under the same lock. On invalidation fail any obsolete pending run and disable the affected route. Advance the technical version for material changes to execution or verification. Reject stale completions. Record an outage before a snapshot exists on the discovery or monitoring record. Every asset requires a current technical ID. Store the snapshot height, slot or ledger version in `block_number` and the canonical chain reference in `block_hash`. Require a code hash for ERC-20. Record equivalent program or issuer evidence for other standards. Native currency needs no fictitious contract.

`verified_payment_routes` reads the newest completed run **before** filtering. A pending refresh can coexist with a current pass. A later failure, review, expiry or policy change never falls back to a prior success. This view suffices for checking technical capabilities. Use `admissible_routes` below for round entry.

[Schema index](#13-postgresql-schema) · [Contents](#contents)

### Market evidence and route policy

Separate price history from the current catalog. Use one mapping version per asset and advance it on a remap or invalidation. A routine successful refresh of an unchanged listing may leave that version intact. `asset_prices` contains immutable observations. Insert a new observation only when the provider timestamp or verified source changes. Do not extend the TTL on a duplicate. Set `expires_at` to the earlier of the provider deadline and the allowed source age. Local cache lifetimes only shorten reuse in memory. Never activate from a fixture in production.

```sql
CREATE DOMAIN exact_value AS numeric CHECK (VALUE > '-Infinity'::numeric AND VALUE < 'Infinity'::numeric);

CREATE TABLE coingecko_networks (
    network_id uuid PRIMARY KEY REFERENCES networks,
    platform_id text UNIQUE,
    native_coin_id text,
    onchain_network text UNIQUE,
    verified_at timestamptz
);
CREATE TABLE coingecko_assets (
    asset_id uuid PRIMARY KEY REFERENCES assets,
    coin_id text,
    listing_status text NOT NULL CHECK (listing_status IN ('listed','unlisted','unknown')),
    mapping_version integer NOT NULL CHECK (mapping_version > 0),
    checked_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL CHECK (expires_at > checked_at),
    CHECK (listing_status <> 'listed' OR nullif(btrim(coin_id),'') IS NOT NULL)
);
CREATE INDEX coingecko_coin ON coingecko_assets (coin_id);

CREATE TABLE asset_prices (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    asset_id uuid NOT NULL REFERENCES assets,
    mapping_version integer NOT NULL CHECK (mapping_version > 0),
    source signed_text NOT NULL,
    price_role text NOT NULL CHECK (price_role IN ('primary','global')),
    evidence_ref signed_text NOT NULL,
    price_usd exact_value NOT NULL CHECK (price_usd > 0),
    observed_at timestamptz NOT NULL,
    fetched_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL,
    CHECK (observed_at <= fetched_at AND observed_at < expires_at AND isfinite(expires_at)),
    UNIQUE (asset_id, mapping_version, price_role, source, observed_at)
);
CREATE INDEX price_history ON asset_prices (asset_id, mapping_version, price_role, observed_at DESC, id DESC);

CREATE TABLE pricing_queue (
    asset_id uuid PRIMARY KEY REFERENCES assets,
    queued_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    next_attempt_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    generation bigint NOT NULL DEFAULT 0,
    lease_until timestamptz
);
CREATE INDEX pending_prices ON pricing_queue (next_attempt_at, queued_at, asset_id);
CREATE TABLE singleton_leases (
    job_name signed_text PRIMARY KEY,
    lease_owner uuid NOT NULL,
    generation bigint NOT NULL CHECK (generation > 0),
    lease_until timestamptz NOT NULL CHECK (isfinite(lease_until))
);
CREATE TABLE poll_batches (
    job_name signed_text NOT NULL REFERENCES singleton_leases,
    scheduled_for timestamptz NOT NULL,
    batch_key signed_text NOT NULL,
    generation bigint NOT NULL CHECK (generation > 0),
    state text NOT NULL CHECK (state IN ('queued','reserved','unknown','done','failed')),
    request_ref signed_text,
    PRIMARY KEY (job_name, scheduled_for, batch_key)
);

-- One deployment per database. A missing policy yields no eligible assets.
CREATE TABLE listing_policy (
    singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
    allow_unlisted_assets boolean NOT NULL DEFAULT false,
    global_price_corroboration text NOT NULL DEFAULT 'listed'
        CHECK (global_price_corroboration IN ('off','listed','required')),
    max_divergence_bps integer CHECK (max_divergence_bps BETWEEN 0 AND 10000)
);
INSERT INTO listing_policy DEFAULT VALUES;

CREATE TABLE alternative_price_sources (
    asset_id uuid NOT NULL REFERENCES assets,
    mapping_version integer NOT NULL CHECK (mapping_version > 0),
    source signed_text NOT NULL,
    evidence_ref signed_text NOT NULL,
    approved_until timestamptz NOT NULL CHECK (isfinite(approved_until)),
    PRIMARY KEY (asset_id, mapping_version)
);

CREATE VIEW allowed_listings AS
SELECT c.asset_id, c.mapping_version,
       CASE WHEN a.asset_type = 'native' THEN 'coingecko'
            ELSE 'geckoterminal' END AS required_source,
       (a.asset_type <> 'native' AND (l.global_price_corroboration = 'required'
         OR (c.listing_status = 'listed' AND l.global_price_corroboration = 'listed'))) AS needs_global,
       l.max_divergence_bps,
       CASE WHEN c.listing_status = 'unlisted' THEN least(alt.approved_until, c.expires_at)
            ELSE c.expires_at END AS valid_until
FROM coingecko_assets c CROSS JOIN listing_policy l
JOIN assets a ON a.id = c.asset_id
JOIN coingecko_networks cn ON cn.network_id = a.network_id AND cn.verified_at IS NOT NULL
LEFT JOIN alternative_price_sources alt
  ON alt.asset_id = c.asset_id AND alt.mapping_version = c.mapping_version
WHERE c.checked_at <= statement_timestamp() AND c.expires_at > statement_timestamp()
  AND ((a.asset_type = 'native' AND c.coin_id = cn.native_coin_id)
    OR (a.asset_type <> 'native' AND cn.onchain_network IS NOT NULL))
  AND (l.global_price_corroboration <> 'required' OR c.listing_status = 'listed')
  AND (c.listing_status = 'listed'
    OR (l.allow_unlisted_assets AND c.listing_status = 'unlisted'
        AND alt.source = 'geckoterminal' AND alt.approved_until > statement_timestamp()));

CREATE FUNCTION require_allowed_target() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM allowed_listings l
                   JOIN eligible_payment_routes e ON e.asset_id = l.asset_id
                   WHERE l.asset_id = NEW.asset_id) THEN
        RAISE EXCEPTION 'currency is unavailable for new targets';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER listed_target BEFORE INSERT ON proposal_targets
    FOR EACH ROW EXECUTE FUNCTION require_allowed_target();

CREATE VIEW current_prices AS
SELECT p.*, g.id AS global_price_id,
       greatest(p.fetched_at, g.fetched_at) AS evidence_from,
       least(p.expires_at, g.expires_at, c.valid_until) AS valid_until
FROM allowed_listings c
JOIN LATERAL (
    SELECT x.* FROM asset_prices x
    WHERE x.asset_id = c.asset_id AND x.mapping_version = c.mapping_version
      AND x.price_role = 'primary' AND x.source = c.required_source
    ORDER BY x.observed_at DESC, x.id DESC LIMIT 1
) p ON true
LEFT JOIN LATERAL (
    SELECT x.* FROM asset_prices x
    WHERE x.asset_id = c.asset_id AND x.mapping_version = c.mapping_version
      AND x.price_role = 'global' AND x.source = 'coingecko'
    ORDER BY x.observed_at DESC, x.id DESC LIMIT 1
) g ON c.needs_global
WHERE p.fetched_at <= statement_timestamp()
  AND least(p.expires_at, g.expires_at, c.valid_until) > statement_timestamp()
  AND (NOT c.needs_global OR (g.id IS NOT NULL AND g.fetched_at <= statement_timestamp()
       AND abs(p.price_usd - g.price_usd) * 10000 <= g.price_usd * c.max_divergence_bps));

CREATE TABLE treasury_policies (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    network_id uuid NOT NULL REFERENCES networks,
    reference_asset_id uuid NOT NULL REFERENCES assets,
    valuation_mode text NOT NULL DEFAULT 'local' CHECK (valuation_mode IN ('local','benchmark')),
    target_asset_id uuid NOT NULL,
    enabled boolean NOT NULL DEFAULT false,
    FOREIGN KEY (target_asset_id, network_id) REFERENCES assets (id, network_id),
    UNIQUE (id, network_id)
);
CREATE UNIQUE INDEX active_treasury ON treasury_policies (network_id) WHERE enabled;
CREATE TRIGGER fixed_treasury BEFORE UPDATE ON treasury_policies
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity('enabled');

CREATE TABLE route_policies (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    provider_asset_id uuid NOT NULL,
    asset_id uuid NOT NULL,
    network_id uuid NOT NULL,
    treasury_policy_id uuid NOT NULL,
    economic_policy_version integer NOT NULL CHECK (economic_policy_version > 0),
    funding_mode text NOT NULL CHECK (funding_mode IN ('sponsored','direct','deduct')),
    settlement_method text NOT NULL CHECK (settlement_method IN ('consolidate','joint_spend')),
    circle_payout_batch boolean NOT NULL DEFAULT false,
    floor_usdc exact_value NOT NULL CHECK (floor_usdc > 0),
    recoverability_bps integer NOT NULL CHECK (recoverability_bps BETWEEN 1 AND 10000),
    exchange_slippage_bps integer NOT NULL CHECK (exchange_slippage_bps BETWEEN 0 AND 9999),
    config_ref signed_text NOT NULL,
    enabled boolean NOT NULL DEFAULT false,
    FOREIGN KEY (provider_asset_id, asset_id) REFERENCES provider_assets (id, asset_id),
    FOREIGN KEY (asset_id, network_id) REFERENCES assets (id, network_id),
    FOREIGN KEY (treasury_policy_id, network_id) REFERENCES treasury_policies (id, network_id),
    UNIQUE (id, provider_asset_id, settlement_method)
);
CREATE UNIQUE INDEX selected_policy ON route_policies (provider_asset_id) WHERE enabled;
CREATE TRIGGER fixed_policy BEFORE UPDATE ON route_policies
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity('enabled');

CREATE TABLE exchange_quotes (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    network_id uuid NOT NULL,
    sell_asset_id uuid NOT NULL,
    buy_asset_id uuid NOT NULL,
    sell_units asset_amount NOT NULL CHECK (sell_units > 0),
    expected_units asset_amount NOT NULL,
    min_units asset_amount NOT NULL CHECK (min_units > 0 AND min_units <= expected_units),
    provider signed_text NOT NULL,
    quote_ref signed_text NOT NULL,
    evidence_ref signed_text NOT NULL,
    request_kind text NOT NULL CHECK (request_kind IN ('price','quote')),
    context_hash hash32 NOT NULL,
    exchange_slippage_bps integer NOT NULL CHECK (exchange_slippage_bps BETWEEN 0 AND 9999),
    liquidity_available boolean NOT NULL,
    simulation_complete boolean NOT NULL,
    quoted_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL CHECK (expires_at > quoted_at AND isfinite(expires_at)),
    CHECK (sell_asset_id <> buy_asset_id),
    FOREIGN KEY (sell_asset_id, network_id) REFERENCES assets (id, network_id),
    FOREIGN KEY (buy_asset_id, network_id) REFERENCES assets (id, network_id)
);
CREATE INDEX quote_cache ON exchange_quotes (context_hash, quoted_at DESC);

CREATE TABLE denomination_eligibility (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    route_policy_id uuid NOT NULL REFERENCES route_policies,
    share_units asset_amount NOT NULL CHECK (share_units >= 50 AND share_units % 50 = 0
        AND share_units::text ~ '^[125]0*$'),
    verification_id uuid REFERENCES asset_verifications,
    input_price_id bigint REFERENCES asset_prices,
    reference_price_id bigint REFERENCES asset_prices,
    target_price_id bigint REFERENCES asset_prices,
    input_global_price_id bigint REFERENCES asset_prices,
    reference_global_price_id bigint REFERENCES asset_prices,
    target_global_price_id bigint REFERENCES asset_prices,
    share_quote_id uuid REFERENCES exchange_quotes,
    fee_quote_id uuid REFERENCES exchange_quotes,
    fee_units asset_amount GENERATED ALWAYS AS (div(share_units, 50) * 3) STORED,
    share_min_units asset_amount,
    fee_min_units asset_amount,
    conversion_cost_units asset_amount,
    operating_cost_units asset_amount,
    safety_margin_units asset_amount,
    decision text NOT NULL CHECK (decision IN ('pass','defer','reject')),
    reason signed_text NOT NULL,
    evidence jsonb NOT NULL CHECK (jsonb_typeof(evidence) = 'object' AND evidence <> '{}'),
    evaluated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    expires_at timestamptz NOT NULL CHECK (isfinite(expires_at) AND expires_at > evaluated_at),
    CHECK (decision <> 'pass' OR (
        verification_id IS NOT NULL AND input_price_id IS NOT NULL AND reference_price_id IS NOT NULL AND target_price_id IS NOT NULL
        AND share_min_units IS NOT NULL AND share_min_units > 0
        AND fee_min_units IS NOT NULL AND fee_min_units > 0
        AND conversion_cost_units IS NOT NULL AND operating_cost_units IS NOT NULL
        AND safety_margin_units IS NOT NULL
        AND fee_min_units >= conversion_cost_units + operating_cost_units + safety_margin_units))
);
CREATE INDEX latest_eligibility ON denomination_eligibility (route_policy_id, share_units, id DESC);
```

`floor_usdc` is the effective whole-USDC threshold and all three cost columns are in **target base units**. The worker validates the approved target, issuer, deployment, actual provider, account, taker, slippage, peg, cost components, rounding, execution capacity, quote context and underlying evidence before it can publish. Retain expected proceeds, rational valuations and ratios, original response references, rejection details, configuration and time limits in `evidence`. Store failures without a usable quote as negative assessments. SQL guards enforce the following additional relationships.

```sql
CREATE FUNCTION valid_leg(qid uuid, src uuid, dst uuid, amount_in numeric,
                          minimum_out numeric, firm boolean, at_time timestamptz,
                          until_time timestamptz, slippage integer) RETURNS boolean LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN src = dst THEN qid IS NULL AND amount_in = minimum_out
    ELSE EXISTS (
        SELECT 1 FROM exchange_quotes q
        WHERE q.id = qid AND q.sell_asset_id = src AND q.buy_asset_id = dst
          AND q.sell_units = amount_in AND q.min_units = minimum_out
          AND q.exchange_slippage_bps = slippage
          AND (NOT firm OR q.request_kind = 'quote')
          AND q.liquidity_available AND q.simulation_complete
          AND q.quoted_at <= at_time AND q.expires_at >= until_time
    ) END
$$;

CREATE VIEW priced_routes AS
SELECT v.*, rp.id AS route_policy_id, rp.funding_mode, rp.settlement_method, rp.circle_payout_batch,
       rp.floor_usdc, rp.recoverability_bps, tp.reference_asset_id, tp.target_asset_id, tp.valuation_mode,
       rp.economic_policy_version, rp.exchange_slippage_bps,
       a.decimals AS input_decimals, u.decimals AS reference_decimals,
       b.decimals AS target_decimals, adm.minimum_units, adm.maximum_units, adm.fee_recipient,
       pa.id AS input_price_id, pu.id AS reference_price_id, pb.id AS target_price_id,
       pa.global_price_id AS input_global_price_id, pu.global_price_id AS reference_global_price_id,
       pb.global_price_id AS target_global_price_id,
       pa.price_usd AS input_usd, pu.price_usd AS reference_usd, pb.price_usd AS target_usd,
       greatest(pa.evidence_from, pu.evidence_from, pb.evidence_from) AS prices_from,
       least(pa.valid_until, pu.valid_until, pb.valid_until, av.expires_at) AS valid_until
FROM verified_payment_routes v
JOIN asset_admissions adm ON adm.asset_id = v.asset_id
JOIN route_policies rp ON rp.provider_asset_id = v.provider_asset_id AND rp.enabled
    AND rp.economic_policy_version = adm.economic_policy_version
JOIN treasury_policies tp ON tp.id = rp.treasury_policy_id AND tp.enabled
JOIN assets a ON a.id = v.asset_id
JOIN assets u ON u.id = tp.reference_asset_id AND u.enabled
JOIN networks local_net ON local_net.id = v.network_id
JOIN networks ref_net ON ref_net.id = u.network_id AND ref_net.environment = local_net.environment
JOIN assets b ON b.id = tp.target_asset_id AND b.enabled
JOIN current_prices pa ON pa.asset_id = a.id
JOIN current_prices pu ON pu.asset_id = u.id
JOIN current_prices pb ON pb.asset_id = b.id
JOIN asset_verifications av ON av.id = v.verification_id
WHERE (rp.funding_mode IN ('direct','deduct') OR v.supports_fee_sponsorship)
  AND (NOT rp.circle_payout_batch OR (
       v.adapter = 'circle' AND v.execution_mode = 'managed' AND v.account_type = 'SCA'
       AND v.family = 'evm' AND a.asset_type = 'erc20'
       AND av.results @> '{"circle_payout_batch": true}'::jsonb))
  AND ((v.family = 'bitcoin') = (rp.funding_mode = 'deduct'))
  AND (rp.settlement_method = 'consolidate' OR (v.spend_model = 'utxo' AND v.supports_joint_spend))
  AND (v.execution_mode = 'managed' OR rp.funding_mode = 'direct')
  AND (v.adapter <> 'bitgo' OR (tp.valuation_mode = 'benchmark' AND b.id = a.id
       AND rp.settlement_method = 'consolidate' AND rp.funding_mode = 'deduct'))
  AND ((tp.valuation_mode = 'local' AND u.network_id = v.network_id
        AND (b.id = u.id OR (rp.funding_mode = 'direct' AND b.asset_type = 'native')))
       OR (tp.valuation_mode = 'benchmark' AND rp.funding_mode IN ('direct','deduct')
           AND b.network_id = v.network_id));

CREATE FUNCTION check_assessment() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    r priced_routes%ROWTYPE;
    base numeric;
    uscale numeric;
    tscale numeric;
    fee numeric := div(NEW.share_units, 50) * 3;
BEGIN
    IF NEW.decision <> 'pass' THEN RETURN NEW; END IF;
    SELECT * INTO STRICT r FROM priced_routes WHERE route_policy_id = NEW.route_policy_id;
    base := power(10::numeric, r.input_decimals);
    uscale := power(10::numeric, r.reference_decimals);
    tscale := power(10::numeric, r.target_decimals);
    IF (NEW.verification_id IS NOT DISTINCT FROM r.verification_id
        AND NEW.share_units = ANY(r.eligible_denominations)
        AND NEW.share_units >= r.minimum_units AND NEW.share_units * 2 <= r.maximum_units
        AND NEW.input_price_id = r.input_price_id AND NEW.reference_price_id = r.reference_price_id
        AND NEW.target_price_id = r.target_price_id
        AND NEW.input_global_price_id IS NOT DISTINCT FROM r.input_global_price_id
        AND NEW.reference_global_price_id IS NOT DISTINCT FROM r.reference_global_price_id
        AND NEW.target_global_price_id IS NOT DISTINCT FROM r.target_global_price_id
        AND NEW.evaluated_at BETWEEN r.prices_from AND clock_timestamp()
        AND NEW.expires_at > clock_timestamp() AND NEW.expires_at <= r.valid_until
        AND NEW.share_units * r.input_usd >= r.floor_usdc * base * r.reference_usd
        AND NEW.share_min_units >= r.floor_usdc * uscale
        AND NEW.share_min_units * 10000 * base * r.reference_usd >=
            NEW.share_units * r.input_usd * uscale * r.recoverability_bps
        AND NEW.fee_min_units * 10000 * base * r.target_usd >=
            fee * r.input_usd * tscale * r.recoverability_bps
        AND (CASE WHEN r.valuation_mode = 'benchmark' THEN
                NEW.share_quote_id IS NULL AND nullif(NEW.evidence->>'market_ref','') IS NOT NULL
                AND (NEW.evidence->>'market_expires_at')::timestamptz >= NEW.expires_at
             ELSE valid_leg(NEW.share_quote_id, r.asset_id, r.reference_asset_id, NEW.share_units,
                            NEW.share_min_units, false, NEW.evaluated_at, NEW.expires_at, r.exchange_slippage_bps) END)
        AND valid_leg(NEW.fee_quote_id, r.asset_id, r.target_asset_id, fee, NEW.fee_min_units,
                      true, NEW.evaluated_at, NEW.expires_at, r.exchange_slippage_bps)
        AND (r.asset_id <> r.target_asset_id OR NEW.conversion_cost_units = 0)
    ) IS NOT TRUE THEN RAISE EXCEPTION 'invalid assessment or economic evidence'; END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER valid_assessment BEFORE INSERT ON denomination_eligibility
    FOR EACH ROW EXECUTE FUNCTION check_assessment();

CREATE VIEW admissible_routes AS
SELECT r.*, d.id AS assessment_id, d.share_units, d.expires_at AS assessment_expiry
FROM priced_routes r
JOIN denomination_eligibility d ON d.route_policy_id = r.route_policy_id
WHERE d.decision = 'pass' AND d.verification_id IS NOT DISTINCT FROM r.verification_id
  AND d.input_price_id = r.input_price_id AND d.reference_price_id = r.reference_price_id
  AND d.target_price_id = r.target_price_id AND d.share_units >= r.minimum_units
  AND d.input_global_price_id IS NOT DISTINCT FROM r.input_global_price_id
  AND d.reference_global_price_id IS NOT DISTINCT FROM r.reference_global_price_id
  AND d.target_global_price_id IS NOT DISTINCT FROM r.target_global_price_id
  AND d.share_units * 2 <= r.maximum_units
  AND d.evaluated_at <= statement_timestamp()
  AND least(d.expires_at, r.valid_until) > statement_timestamp()
  AND NOT EXISTS (SELECT 1 FROM denomination_eligibility newer
                  WHERE newer.route_policy_id = d.route_policy_id
                    AND newer.share_units = d.share_units AND newer.id > d.id);
```

The last completed assessment wins for each policy and share, including a rejection or deferral. Publish under the admission lock after comparing versions and rechecking the work generation. An older worker cannot publish late. A new price invalidates the decision even if a quote can be reused. Query by exact share and asset, then check budget and current execution evidence. Validate timestamps **again** after any lock waits. Pin the selected route policy and do not switch its funding mode to recover an expired assessment. Historical lookups bypass these current views.

Verify `reference_asset_id` against the issuer's USDC deployment. In benchmark mode the worker must validate the market source, chain, exact asset and trade size, conservative proceeds, observation time and validity before recording `market_ref` and `market_expires_at`. This evidence values a share without moving it. The fee leg remains local. Lock policy changes and dependencies in the same order as admissions. Set `enabled` only after deployment checks. Invalidate an affected policy and issue a new version for changed terms.

Only the deployment operator can change `listing_policy` and approve new alternative source versions. Keep `allow_unlisted_assets = false` at launch. The singleton starts with an unset divergence limit, which blocks corroborated prices until configured. Under the admission locks version the affected economic policies on any mode or threshold change. Revoke stale network mappings by clearing verification and advancing affected asset mapping versions. Future unlisted approval requires a validated local source plus additional independent checks. The initial required-global mode excludes unlisted assets. Only the catalog worker writes the verified mapping and only the pricing worker can publish observations from the selected source. Check `allowed_listings` for each new target or payment offer, even if no price is needed. Use `current_prices` wherever monetary valuation is required. Neither view is consulted when fulfilling an existing obligation.

### Templates and rulesets

Keep immutable offer identities independent of changing verification results. Record technical and economic evidence in `lobbies.verification_id` and `lobbies.assessment_id`, then `rounds.verification_id` and `rounds.promotion_assessment_id`. Record joins in event details. The final check sets `rounds.collection_assessment_id` and preserves the earlier references. A later valid assessment can support the same offer without rewriting earlier references.

```sql

CREATE TABLE ruleset_templates (
    id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name                text NOT NULL,
    version             integer NOT NULL CHECK (version > 0),
    maintenance_fee_bps integer NOT NULL DEFAULT 300 CHECK (maintenance_fee_bps = 300),
    judge_fee_bps       integer NOT NULL DEFAULT 200 CHECK (judge_fee_bps = 200),
    criteria            text NOT NULL CHECK (btrim(criteria) <> ''),
    dispute_policy      text NOT NULL CHECK (btrim(dispute_policy) <> ''),
    refund_policy       text NOT NULL CHECK (btrim(refund_policy) <> ''),
    partial_funding     boolean NOT NULL,
    CHECK (refund_policy <> 'excess_4usd_v1' OR partial_funding),
    enabled             boolean NOT NULL DEFAULT false,
    UNIQUE (name, version)
);

CREATE TRIGGER fixed_template BEFORE UPDATE ON ruleset_templates
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity('enabled');

CREATE TABLE rulesets (
    id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    ruleset_template_id uuid NOT NULL REFERENCES ruleset_templates,
    asset_id            uuid NOT NULL REFERENCES asset_admissions,
    share_units         asset_amount NOT NULL CHECK
                        (share_units >= 50 AND share_units % 50 = 0
                         AND share_units::text ~ '^[125]0*$'),
    fee_recipient       payment_address NOT NULL,
    UNIQUE (ruleset_template_id, asset_id, share_units),
    UNIQUE (id, asset_id)
);

CREATE TRIGGER immutable_ruleset BEFORE UPDATE OR DELETE ON rulesets
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

CREATE FUNCTION check_new_ruleset() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM admissible_routes e
        JOIN asset_admissions a ON a.asset_id = e.asset_id
        JOIN ruleset_templates t ON t.id = NEW.ruleset_template_id AND t.enabled
        WHERE e.asset_id = NEW.asset_id AND NEW.share_units >= a.minimum_units
          AND NEW.fee_recipient = a.fee_recipient
          AND e.share_units = NEW.share_units
    ) THEN RAISE EXCEPTION 'no verified route for new offer'; END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER valid_new_ruleset BEFORE INSERT ON rulesets
    FOR EACH ROW EXECUTE FUNCTION check_new_ruleset();

CREATE VIEW ruleset_amounts AS
SELECT s.*, t.maintenance_fee_bps, t.judge_fee_bps,
       2 * s.share_units AS pool_units,
       div(s.share_units, 50) * 95 AS award_units,
       div(s.share_units, 50) * 3 AS maintenance_fee_units,
       div(s.share_units, 50) * 2 AS judge_fee_units
FROM rulesets s JOIN ruleset_templates t ON t.id = s.ruleset_template_id;
```

Canonicalize token addresses before enforcing uniqueness. Approve issuer, network and unit equivalence before adding group members. Grant insert and read access only to group definitions, memberships and targets. A group target must name at least one accepted member in the signed publication. Insert that explicit subset into `proposal_targets`. Subsequent registry additions cannot expand a proposal. Keep targets immutable across revisions. In one transaction create the proposal, its nonempty target set and the first signed revision. Each accepted command reserves and completes its receipt in one transaction. An unfinished receipt must never commit.

Keep eligibility checks separate from historical amounts. Only admit a new lobby under an enabled template, approved asset and permitted denomination, with the treasury snapshot matching the current admission. Check route and fee viability before publishing the lobby. A second request for the same combination reuses the existing UUID. If partial funding is disabled, the net award must cover each project's applicable target. Resolve it with `coalesce(proposal_targets.target_units, proposal_group_targets.target_units)`. The two equal shares make all three gross allocations exact multiples of one base unit. On BTC, apply the signed deduction to maintenance at settlement. Partial funding never relaxes the exact deposit required per seat.

[Schema index](#13-postgresql-schema) · [Contents](#contents)

### Wallets and provisioning

One wallet ID identifies an asset and custody model. Keep routing, leases and provisioning retries in `wallet_provisioning`. Insert that row only for a platform wallet. The fixed purpose separates round, subscription and operating wallets. Operating wallets use enabled provider mappings for the configured network fee asset. They can support a network before any contribution asset has passed admission. The asset registry supplies network and family. References that repeat those fields below enforce consistency.

```sql
CREATE TABLE wallets (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    asset_id       uuid NOT NULL REFERENCES assets,
    custody        text NOT NULL CHECK (custody IN ('platform','external')),
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    retired_at     timestamptz,
    UNIQUE (id, asset_id),
    UNIQUE (id, asset_id, custody),
    CHECK (retired_at >= created_at)
);

CREATE FUNCTION retire_wallet() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.retired_at IS NOT NULL OR NEW.retired_at IS NULL OR
        (OLD.id, OLD.asset_id, OLD.custody, OLD.created_at) IS DISTINCT FROM
        (NEW.id, NEW.asset_id, NEW.custody, NEW.created_at) THEN
        RAISE EXCEPTION 'wallet may only be retired once';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER one_way_retirement BEFORE UPDATE ON wallets
    FOR EACH ROW EXECUTE FUNCTION retire_wallet();

CREATE TABLE wallet_provisioning (
    wallet_id       uuid PRIMARY KEY,
    asset_id       uuid NOT NULL,
    provider_asset_id uuid NOT NULL,
    -- Derived by the insert trigger from the locked route.
    provider_id    uuid NOT NULL REFERENCES providers,
    network_id     uuid NOT NULL,
    family         text NOT NULL,
    provider_ref   text CHECK (btrim(provider_ref) <> ''),
    state          text NOT NULL DEFAULT 'ready' CHECK (state IN
                   ('ready','in_flight','unknown','succeeded','failed','stopped')),
    generation     bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    lease_until    timestamptz,
    next_check_at  timestamptz NOT NULL DEFAULT clock_timestamp(),
    purpose        text NOT NULL CHECK (purpose IN ('round','subscription','operating')),
    custody        text GENERATED ALWAYS AS ('platform'::text) STORED,
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    provisioned_at timestamptz,
    CHECK ((state = 'succeeded') = (provisioned_at IS NOT NULL)),
    CHECK (provisioned_at >= created_at),
    UNIQUE (provider_id, provider_ref),
    UNIQUE (wallet_id, network_id),
    UNIQUE (wallet_id, purpose),
    UNIQUE (wallet_id, provider_asset_id, purpose),
    FOREIGN KEY (wallet_id, asset_id, custody) REFERENCES wallets (id, asset_id, custody),
    FOREIGN KEY (provider_asset_id, asset_id) REFERENCES provider_assets (id, asset_id),
    FOREIGN KEY (asset_id, network_id) REFERENCES assets (id, network_id),
    FOREIGN KEY (network_id, family) REFERENCES networks (id, family),
    CHECK ((state = 'in_flight') = (lease_until IS NOT NULL)),
    CHECK (state <> 'succeeded' OR provider_ref IS NOT NULL)
);

-- Opaque handles only. A separate protected service manages key material.
CREATE TABLE bitgo_wallet_keys (
    wallet_id uuid PRIMARY KEY REFERENCES wallet_provisioning,
    user_key_ref signed_text NOT NULL UNIQUE,
    recovery_ref signed_text NOT NULL UNIQUE,
    keyset_fingerprint signed_text NOT NULL UNIQUE,
    attested_at timestamptz NOT NULL,
    CHECK (user_key_ref <> recovery_ref)
);

CREATE FUNCTION bind_wallet_route() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        SELECT x.provider_id, x.network_id, x.family
        INTO NEW.provider_id, NEW.network_id, NEW.family
        FROM eligible_payment_routes x
        WHERE x.provider_asset_id = NEW.provider_asset_id AND x.asset_id = NEW.asset_id
        FOR SHARE;
        IF NOT FOUND THEN RAISE EXCEPTION 'ineligible wallet route'; END IF;
        IF NEW.purpose <> 'operating' AND NOT EXISTS (SELECT 1 FROM verified_payment_routes e
                       WHERE e.provider_asset_id = NEW.provider_asset_id) THEN
            RAISE EXCEPTION 'wallet requires a current route assessment';
        END IF;
    ELSIF (OLD.wallet_id, OLD.purpose, OLD.asset_id, OLD.provider_asset_id, OLD.provider_id,
           OLD.network_id, OLD.family) IS DISTINCT FROM
          (NEW.wallet_id, NEW.purpose, NEW.asset_id, NEW.provider_asset_id, NEW.provider_id,
           NEW.network_id, NEW.family)
       OR (OLD.provisioned_at IS NOT NULL AND OLD.provisioned_at IS DISTINCT FROM NEW.provisioned_at)
       OR (OLD.provider_ref IS NOT NULL AND OLD.provider_ref IS DISTINCT FROM NEW.provider_ref)
    THEN
        RAISE EXCEPTION 'immutable wallet route or reference';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER fixed_wallet_route BEFORE INSERT OR UPDATE ON wallet_provisioning
    FOR EACH ROW EXECUTE FUNCTION bind_wallet_route();

CREATE INDEX wallet_work ON wallet_provisioning (next_check_at, wallet_id)
    WHERE state IN ('ready','in_flight','unknown');

CREATE TABLE wallet_addresses (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    wallet_id      uuid NOT NULL,
    asset_id       uuid NOT NULL,
    custody        text NOT NULL,
    network_id     uuid NOT NULL,
    operation_id   uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
    derivation_ref text,
    address        payment_address,
    token_account  payment_address,
    verified_at    timestamptz,
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (wallet_id),
    UNIQUE (wallet_id, id),
    FOREIGN KEY (wallet_id, asset_id, custody) REFERENCES wallets (id, asset_id, custody),
    FOREIGN KEY (asset_id, network_id) REFERENCES assets (id, network_id),
    CHECK ((address IS NULL) = (verified_at IS NULL)),
    CHECK (token_account IS NULL OR address IS NOT NULL),
    CHECK (custody = 'platform' OR address IS NOT NULL)
);

CREATE UNIQUE INDEX unique_collection_address ON wallet_addresses (network_id, address)
    WHERE custody = 'platform' AND address IS NOT NULL;
CREATE UNIQUE INDEX unique_collection_account ON wallet_addresses (network_id, token_account)
    WHERE custody = 'platform' AND token_account IS NOT NULL;

CREATE FUNCTION check_bitgo_custody() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.state = 'succeeded'
       AND EXISTS (SELECT 1 FROM providers WHERE id = NEW.provider_id AND adapter = 'bitgo')
       AND NOT EXISTS (
           SELECT 1 FROM bitgo_wallet_keys k JOIN wallet_addresses a USING (wallet_id)
           WHERE k.wallet_id = NEW.wallet_id AND k.attested_at <= NEW.provisioned_at
             AND a.address IS NOT NULL AND a.verified_at <= NEW.provisioned_at
             AND nullif(btrim(a.derivation_ref),'') IS NOT NULL
       ) THEN RAISE EXCEPTION 'BitGo custody and verified address required'; END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER require_bitgo_custody AFTER INSERT OR UPDATE ON wallet_provisioning
    FOR EACH ROW EXECUTE FUNCTION check_bitgo_custody();

CREATE FUNCTION check_wallet_address() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    needs_accounts boolean;
BEGIN
    IF TG_OP = 'UPDATE' AND
        (OLD.address IS NOT NULL OR NEW.address IS NULL OR
         (OLD.id, OLD.wallet_id, OLD.asset_id, OLD.network_id, OLD.custody,
          OLD.operation_id, OLD.created_at) IS DISTINCT FROM
         (NEW.id, NEW.wallet_id, NEW.asset_id, NEW.network_id, NEW.custody,
          NEW.operation_id, NEW.created_at)) THEN
        RAISE EXCEPTION 'wallet address already resolved or identity changed';
    END IF;
    SELECT a.token_accounts INTO needs_accounts
      FROM assets a LEFT JOIN wallet_provisioning p ON p.wallet_id = NEW.wallet_id
      WHERE a.id = NEW.asset_id AND
            (NEW.custody = 'external' OR p.wallet_id IS NOT NULL);
    IF NOT FOUND OR
       (NEW.address IS NOT NULL AND needs_accounts <> (NEW.token_account IS NOT NULL)) THEN
        RAISE EXCEPTION 'invalid provisioning or token account';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER valid_wallet_address BEFORE INSERT OR UPDATE ON wallet_addresses
    FOR EACH ROW EXECUTE FUNCTION check_wallet_address();
CREATE TRIGGER retain_wallet_address BEFORE DELETE ON wallet_addresses
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();
```

For BitGo, first persist the provider wallet ID on the pending job, then have the isolated signer attest that the user key, independent offline recovery package and BitGo public key belong to the registered wallet. Record non-secret vault identifiers and a fingerprint of the verified public key set. Key references must remain resolvable across credential rotation. Verify the address and derivation before the final job update. A Bitcoin round requires no operating wallet for miner fees. The platform custody label means 1F91D controls the payment instruction. Key custody is described by the provider profile.

Reserve one address per wallet. A platform address starts empty, then one conditional update by `operation_id` fills it with the verified destination, derivation reference if needed and timestamp. Reconcile late results even after retirement. For external records, verify the signed instruction and network compatibility before insertion. `verified_at` records validation of a destination, with no claim that the signer owns its private key. Replacement creates a fresh record. External addresses can recur across assets. Reject a platform collection address as an external destination.

### Judge registry and wallet associations

Use distinct signed actions for registration and profile updates. The public API sets `external`. Restrict internal registration, suspension and worker credentials to the operator. Keep the signing identity and mode stable. The first profile update references the original registration. Later updates reference the current `profile_authorization_id`. Preserve the complete signed history in `authorizations`.

Both wallet associations link `(judge_id, asset_id, wallet_id)`. Generated columns constrain the judge mode, purpose and custody. A payout association also identifies the signed instruction that authorizes the current destination. A subscription association identifies where the platform collects payments. Only a verified payment can extend coverage.

```sql
CREATE TABLE judges (
    id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    signer             signing_id NOT NULL UNIQUE,
    mode               text NOT NULL DEFAULT 'external' CHECK (mode IN ('internal','external')),
    name               text NOT NULL CHECK (btrim(name) <> ''),
    description        text NOT NULL,
    methodology        text NOT NULL,
    website            text,
    available          boolean NOT NULL DEFAULT true,
    suspended          boolean NOT NULL DEFAULT false,
    subscribed_until   timestamptz,
    created_at         timestamptz NOT NULL DEFAULT clock_timestamp(),
    authorization_id   uuid NOT NULL UNIQUE,
    registration_action text GENERATED ALWAYS AS ('register_judge'::text) STORED,
    profile_authorization_id uuid UNIQUE,
    profile_action     text GENERATED ALWAYS AS ('update_judge_profile'::text) STORED,
    UNIQUE (signer, mode),
    UNIQUE (id, signer, mode),
    UNIQUE (id, mode),
    CHECK (mode = 'external' OR subscribed_until IS NULL),
    FOREIGN KEY (authorization_id, signer, registration_action)
        REFERENCES authorizations (id, signer, action),
    FOREIGN KEY (profile_authorization_id, signer, profile_action)
        REFERENCES authorizations (id, signer, action)
);

CREATE TRIGGER stable_judge BEFORE UPDATE ON judges
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity(
        'name','description','methodology','website','available','suspended',
        'subscribed_until','profile_authorization_id','registration_action','profile_action');

ALTER TABLE judges ADD CONSTRAINT internal_judge_ed25519
    CHECK (mode <> 'internal' OR signer ~ '^ed25519:[0-9a-f]{64}$');

CREATE TABLE internal_judge_keys (
    judge_id        uuid PRIMARY KEY,
    signer          signing_id NOT NULL UNIQUE,
    mode            text GENERATED ALWAYS AS ('internal'::text) STORED,
    encrypted_seed  bytea NOT NULL CHECK (octet_length(encrypted_seed) > 0),
    key_version     text NOT NULL CHECK (btrim(key_version) <> ''),
    created_at      timestamptz NOT NULL DEFAULT clock_timestamp(),
    revoked_at      timestamptz,
    revocation_reason text,
    FOREIGN KEY (judge_id, signer, mode) REFERENCES judges (id, signer, mode),
    CHECK ((revoked_at IS NULL AND revocation_reason IS NULL) OR
           (revoked_at IS NOT NULL AND revoked_at >= created_at AND
            revocation_reason IS NOT NULL AND btrim(revocation_reason) <> ''))
);

CREATE TRIGGER protect_judge_key BEFORE UPDATE ON internal_judge_keys
    FOR EACH ROW WHEN (OLD.revoked_at IS NOT NULL OR
        (OLD.judge_id, OLD.signer, OLD.created_at) IS DISTINCT FROM
        (NEW.judge_id, NEW.signer, NEW.created_at))
    EXECUTE FUNCTION reject_history_edit();
CREATE TRIGGER retain_key_record BEFORE DELETE ON internal_judge_keys
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

CREATE VIEW active_internal_judge_keys AS
    SELECT judge_id, signer FROM internal_judge_keys WHERE revoked_at IS NULL;

CREATE TABLE internal_judge_configs (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    signer          signing_id NOT NULL,
    mode            text GENERATED ALWAYS AS ('internal'::text) STORED,
    revision        integer NOT NULL CHECK (revision > 0),
    ai_provider     text NOT NULL CHECK (ai_provider IN ('openai', 'anthropic')),
    model_id        text NOT NULL CHECK (btrim(model_id) <> ''),
    prompt_version  text NOT NULL CHECK (btrim(prompt_version) <> ''),
    created_at      timestamptz NOT NULL DEFAULT clock_timestamp(),
    FOREIGN KEY (signer, mode) REFERENCES judges (signer, mode),
    UNIQUE (signer, revision),
    UNIQUE (id, signer)
);

CREATE TRIGGER immutable_judge_config BEFORE UPDATE OR DELETE ON internal_judge_configs
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

CREATE FUNCTION check_profile_change() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.profile_authorization_id IS NULL OR
       NEW.profile_authorization_id = OLD.profile_authorization_id THEN
        RAISE EXCEPTION 'profile change requires a new signed instruction';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER signed_profile_change
    BEFORE UPDATE OF name, description, methodology, website, available, profile_authorization_id
    ON judges FOR EACH ROW EXECUTE FUNCTION check_profile_change();

CREATE TABLE judge_subscription_wallets (
    judge_id       uuid NOT NULL,
    asset_id       uuid NOT NULL,
    wallet_id      uuid NOT NULL UNIQUE,
    signer         signing_id NOT NULL,
    authorization_id uuid NOT NULL UNIQUE,
    action         text GENERATED ALWAYS AS ('request_judge_subscription'::text) STORED,
    FOREIGN KEY (authorization_id, signer, action)
        REFERENCES authorizations (id, signer, action),
    mode           text GENERATED ALWAYS AS ('external'::text) STORED,
    purpose        text GENERATED ALWAYS AS ('subscription'::text) STORED,
    PRIMARY KEY (judge_id, asset_id),
    UNIQUE (judge_id, asset_id, wallet_id),
    FOREIGN KEY (judge_id, signer, mode) REFERENCES judges (id, signer, mode),
    FOREIGN KEY (wallet_id, asset_id) REFERENCES wallets (id, asset_id),
    FOREIGN KEY (wallet_id, purpose) REFERENCES wallet_provisioning (wallet_id, purpose)
);

CREATE TABLE judge_payout_wallets (
    judge_id        uuid NOT NULL,
    asset_id        uuid NOT NULL,
    wallet_id       uuid NOT NULL,
    signer          signing_id NOT NULL,
    mode            text GENERATED ALWAYS AS ('external'::text) STORED,
    authorization_id uuid NOT NULL UNIQUE,
    action          text NOT NULL CHECK (action IN
                    ('register_judge_payout','replace_judge_payout','disable_judge_payout')),
    PRIMARY KEY (judge_id, asset_id),
    FOREIGN KEY (judge_id, signer, mode) REFERENCES judges (id, signer, mode),
    FOREIGN KEY (wallet_id, asset_id, mode) REFERENCES wallets (id, asset_id, custody),
    FOREIGN KEY (authorization_id, signer, action)
        REFERENCES authorizations (id, signer, action)
);

CREATE FUNCTION check_payout_change() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.action <> 'register_judge_payout' THEN
            RAISE EXCEPTION 'register the initial payout destination';
        END IF;
    ELSIF (NEW.judge_id, NEW.asset_id, NEW.signer) IS DISTINCT FROM
          (OLD.judge_id, OLD.asset_id, OLD.signer)
          OR NEW.authorization_id = OLD.authorization_id
          OR (OLD.action = 'disable_judge_payout') <> (NEW.action = 'register_judge_payout')
          OR (NEW.action = 'disable_judge_payout' AND NEW.wallet_id <> OLD.wallet_id)
          OR (NEW.action = 'replace_judge_payout' AND NEW.wallet_id = OLD.wallet_id) THEN
        RAISE EXCEPTION 'invalid payout change or reused instruction';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER signed_payout_change BEFORE INSERT OR UPDATE ON judge_payout_wallets
    FOR EACH ROW EXECUTE FUNCTION check_payout_change();
CREATE TRIGGER retain_payout_link BEFORE DELETE ON judge_payout_wallets
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

CREATE VIEW eligible_judges AS
SELECT j.id AS judge_id, j.signer, j.mode, adm.asset_id,
       CASE WHEN j.mode = 'internal' THEN adm.fee_recipient ELSE d.address END AS payout_address,
       d.token_account, p.authorization_id AS payout_authorization_id, cfg.id AS internal_judge_config_id
FROM asset_admissions adm
JOIN allowed_listings al ON al.asset_id = adm.asset_id
JOIN judges j ON j.available AND NOT j.suspended
LEFT JOIN active_internal_judge_keys k ON k.judge_id = j.id
LEFT JOIN LATERAL (
    SELECT c.id FROM internal_judge_configs c
    WHERE c.signer = j.signer ORDER BY c.revision DESC LIMIT 1
) cfg ON true
LEFT JOIN judge_payout_wallets p ON p.judge_id = j.id AND p.asset_id = adm.asset_id
LEFT JOIN wallets w ON w.id = p.wallet_id AND w.retired_at IS NULL
LEFT JOIN wallet_addresses d ON d.wallet_id = w.id
WHERE adm.eligible
  AND EXISTS (SELECT 1 FROM verified_payment_routes e WHERE e.asset_id = adm.asset_id)
  AND ((j.mode = 'internal' AND k.judge_id IS NOT NULL AND cfg.id IS NOT NULL) OR
       (j.mode = 'external' AND j.subscribed_until > statement_timestamp() AND d.verified_at IS NOT NULL
        AND p.action IN ('register_judge_payout','replace_judge_payout')));
```

Filter the view by asset and candidate signers. This lets contributors discover judges before the first ruleset for an asset exists. Each judge appears once per supported asset regardless of the number of denominations. Final admission also checks both identities, viable fee amounts, any assignment limits and the current subscription time after locking. A suspended judge cannot take new work. If an existing assignment becomes unsafe, apply its signed dispute policy.

Insert a new authorization for each registration, replacement or disable command. Resolve the exact address from the current association. Lock the judge, verify the old address and expected authorization ID for changes, then atomically update the pointer. A disable keeps the last wallet and links its signed disable instruction. Re-enabling requires a fresh signed registration. An internal judge always resolves through the platform fee destination and has neither association.

[Schema index](#13-postgresql-schema) · [Contents](#contents)

### Lobbies, membership history and matches

A membership row survives departure. The partial indexes apply only to current members. Seat numbers stay stable even if seat 1 becomes vacant. A match references the exact membership in each seat. Once a match is over, its references never change.

```sql
CREATE TABLE lobbies (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    judge          signing_id NOT NULL,
    judge_mode     text NOT NULL,
    internal_judge_config_id uuid,
    CHECK ((judge_mode = 'internal') = (internal_judge_config_id IS NOT NULL)),
    FOREIGN KEY (internal_judge_config_id, judge) REFERENCES internal_judge_configs (id, signer),
    judge_selection text NOT NULL CHECK (judge_selection IN ('explicit','trusted','random')),
    FOREIGN KEY (judge, judge_mode) REFERENCES judges (signer, mode),
    UNIQUE (id, judge, judge_mode),
    ruleset_id     uuid NOT NULL,
    asset_id       uuid NOT NULL,
    verification_id uuid REFERENCES asset_verifications,
    assessment_id bigint NOT NULL REFERENCES denomination_eligibility,
    FOREIGN KEY (ruleset_id, asset_id) REFERENCES rulesets (id, asset_id),
    UNIQUE (id, asset_id),
    state          text NOT NULL DEFAULT 'open'
                   CHECK (state IN ('open','review','matched','expired')),
    version        bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    expires_at     timestamptz NOT NULL,
    UNIQUE (id, ruleset_id),
    CHECK (expires_at > created_at)
);

CREATE TRIGGER fixed_lobby_offer BEFORE UPDATE ON lobbies
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity('state','version');

CREATE FUNCTION check_lobby_offer() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM rulesets s
        JOIN ruleset_templates t ON t.id = s.ruleset_template_id AND t.enabled
        JOIN asset_admissions a ON a.asset_id = s.asset_id
        JOIN eligible_judges j ON j.asset_id = s.asset_id
        JOIN admissible_routes e ON e.asset_id = s.asset_id
          AND e.verification_id IS NOT DISTINCT FROM NEW.verification_id
          AND e.assessment_id = NEW.assessment_id
          AND e.share_units = s.share_units AND e.fee_recipient = s.fee_recipient
        WHERE s.id = NEW.ruleset_id AND s.share_units >= a.minimum_units
          AND s.fee_recipient = a.fee_recipient AND j.signer = NEW.judge
          AND j.internal_judge_config_id IS NOT DISTINCT FROM NEW.internal_judge_config_id
    ) THEN RAISE EXCEPTION 'unavailable offer or judge'; END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER valid_lobby BEFORE INSERT ON lobbies
    FOR EACH ROW EXECUTE FUNCTION check_lobby_offer();

CREATE INDEX open_lobbies ON lobbies (ruleset_id, created_at, id)
    WHERE state = 'open';
CREATE INDEX open_lobbies_by_asset ON lobbies (asset_id, created_at, id)
    WHERE state = 'open';
CREATE INDEX open_lobbies_by_judge ON lobbies (judge, created_at, id)
    WHERE state = 'open';
CREATE INDEX lobby_expiry ON lobbies (expires_at, id)
    WHERE state IN ('open','review');

CREATE TABLE lobby_participants (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    lobby_id       uuid NOT NULL REFERENCES lobbies,
    seat           seat_no NOT NULL,
    identity_id    signing_id NOT NULL,
    asset_id       uuid NOT NULL,
    proposal_id    uuid NOT NULL,
    revision       integer NOT NULL,
    joined_at      timestamptz NOT NULL DEFAULT clock_timestamp(),
    ended_at       timestamptz,
    end_reason     text CHECK (end_reason IN
                   ('left','declined','review_timeout','lobby_expired','matched')),
    UNIQUE (id, lobby_id, seat, identity_id),
    FOREIGN KEY (lobby_id, asset_id) REFERENCES lobbies (id, asset_id),
    FOREIGN KEY (proposal_id, asset_id) REFERENCES proposal_targets,
    FOREIGN KEY (proposal_id, revision) REFERENCES proposal_revisions,
    FOREIGN KEY (proposal_id, identity_id) REFERENCES proposals (id, owner),
    CHECK ((ended_at IS NULL) = (end_reason IS NULL)),
    CHECK (ended_at >= joined_at)
);

CREATE UNIQUE INDEX occupied_seat ON lobby_participants (lobby_id, seat)
    WHERE ended_at IS NULL;
CREATE UNIQUE INDEX one_seat_per_identity ON lobby_participants (lobby_id, identity_id)
    WHERE ended_at IS NULL;
CREATE INDEX my_memberships ON lobby_participants (identity_id, joined_at DESC);

CREATE TABLE matches (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    lobby_id       uuid NOT NULL REFERENCES lobbies,
    state          text NOT NULL DEFAULT 'review'
                   CHECK (state IN ('review','cancelled','expired','matched')),
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    review_by      timestamptz NOT NULL,
    closed_at      timestamptz,
    close_reason   text,
    UNIQUE (id, lobby_id),
    CHECK (review_by > created_at),
    CHECK ((state = 'review') = (closed_at IS NULL)),
    CHECK ((closed_at IS NULL) = (close_reason IS NULL)),
    CHECK (closed_at >= created_at)
);

CREATE UNIQUE INDEX one_current_match ON matches (lobby_id)
    WHERE state IN ('review','matched');
CREATE INDEX review_deadlines ON matches (review_by, id) WHERE state = 'review';
CREATE INDEX lobby_history ON matches (lobby_id, created_at);

CREATE TABLE match_participants (
    match_id       uuid NOT NULL,
    lobby_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    membership_id  uuid NOT NULL,
    identity_id    signing_id NOT NULL,
    PRIMARY KEY (match_id, seat),
    UNIQUE (identity_id, match_id),
    UNIQUE (match_id, seat, identity_id),
    FOREIGN KEY (match_id, lobby_id) REFERENCES matches (id, lobby_id),
    FOREIGN KEY (membership_id, lobby_id, seat, identity_id)
        REFERENCES lobby_participants (id, lobby_id, seat, identity_id)
);

CREATE FUNCTION check_match_membership() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM matches m
        JOIN lobbies l ON l.id = m.lobby_id
        JOIN eligible_judges j ON j.asset_id = l.asset_id AND j.signer = l.judge
        JOIN rulesets s ON s.id = l.ruleset_id
        JOIN admissible_routes e ON e.asset_id = s.asset_id
          AND e.share_units = s.share_units AND e.fee_recipient = s.fee_recipient
        JOIN lobby_participants p ON p.lobby_id = l.id
        WHERE m.id = NEW.match_id AND m.state = 'review'
          AND l.state IN ('open','review') AND m.review_by <= l.expires_at
          AND p.id = NEW.membership_id AND p.ended_at IS NULL
          AND p.identity_id <> l.judge
    ) THEN
        RAISE EXCEPTION 'match requires a current eligible membership';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER current_membership BEFORE INSERT ON match_participants
    FOR EACH ROW EXECUTE FUNCTION check_match_membership();

CREATE TABLE endorsements (
    match_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    signer         signing_id NOT NULL,
    reason         text NOT NULL CHECK (btrim(reason) <> ''),
    authorization_id uuid NOT NULL UNIQUE,
    action         text GENERATED ALWAYS AS ('endorse'::text) STORED,
    PRIMARY KEY (match_id, seat),
    UNIQUE (match_id, seat, signer),

    FOREIGN KEY (match_id, seat, signer)
        REFERENCES match_participants (match_id, seat, identity_id),
    FOREIGN KEY (authorization_id, signer, action)
        REFERENCES authorizations (id, signer, action)
);
```

An endorsement from seat 1 backs the exact revision in seat 2 and vice versa. Both seats are in the signed text. A cancelled match still owns its endorsements. There is no global `endorsed` flag to clear or copy to a replacement.

### Rounds, wallets and authorizations

Use a view for `round_participants`. The successful match already fixes each membership and revision. This eliminates a second editable copy of the participants. Allow membership updates only to set the end time and reason once. Make match participants, endorsements, frozen terms and authorizations append-only.

```sql
CREATE TABLE rounds (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    lobby_id       uuid NOT NULL UNIQUE,
    match_id       uuid NOT NULL UNIQUE,
    ruleset_id     uuid NOT NULL,
    asset_id       uuid NOT NULL,
    provider_asset_id uuid NOT NULL,
    verification_id uuid,
    route_policy_id uuid NOT NULL,
    promotion_assessment_id bigint NOT NULL REFERENCES denomination_eligibility,
    collection_assessment_id bigint REFERENCES denomination_eligibility,
    settlement_method text NOT NULL DEFAULT 'consolidate'
        CHECK (settlement_method IN ('consolidate','joint_spend')),
    judge          signing_id NOT NULL,
    judge_mode     text NOT NULL,
    UNIQUE (id, judge),
    UNIQUE (id, judge_mode),
    FOREIGN KEY (route_policy_id, provider_asset_id, settlement_method)
        REFERENCES route_policies (id, provider_asset_id, settlement_method),
    UNIQUE (id, provider_asset_id),
    FOREIGN KEY (lobby_id, judge, judge_mode) REFERENCES lobbies (id, judge, judge_mode),
    FOREIGN KEY (provider_asset_id, asset_id) REFERENCES provider_assets (id, asset_id),
    FOREIGN KEY (verification_id, provider_asset_id)
        REFERENCES asset_verifications (id, provider_asset_id),
    UNIQUE (id, asset_id),
    FOREIGN KEY (ruleset_id, asset_id) REFERENCES rulesets (id, asset_id),
    state          text NOT NULL DEFAULT 'provisioning' CHECK (state IN
                   ('provisioning','authorizing','collecting','funded','judging',
                    'settling','refunding','finalizing','completed','cancelled','refunded','settled_with_skips')),
    version        bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    provision_by   timestamptz NOT NULL,
    collect_from   timestamptz,
    funded_at      timestamptz,
    state_entered_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    next_check_at  timestamptz,
    finished_at    timestamptz,
    finalized      boolean NOT NULL DEFAULT false,
    cached_pool_cost_usd exact_value CHECK (cached_pool_cost_usd >= 0),
    finalization_timeout_seconds integer NOT NULL DEFAULT 86400 CHECK (finalization_timeout_seconds > 0),
    finalization_interval_seconds integer NOT NULL DEFAULT 60 CHECK (finalization_interval_seconds > 0),
    finalization_max_exponent integer NOT NULL DEFAULT 16 CHECK (finalization_max_exponent BETWEEN 1 AND 30),
    finalization_backoff_exponent integer,
    finalize_after timestamptz,
    finalization_generation bigint NOT NULL DEFAULT 0 CHECK (finalization_generation >= 0),
    hold_reason    text,
    CHECK (finalization_interval_seconds < (1::bigint << finalization_max_exponent)),
    CHECK (isfinite(state_entered_at) AND state_entered_at >= created_at),
    CHECK (isfinite(next_check_at)),
    CHECK (isfinite(finalize_after)),
    CHECK ((state IN ('completed','cancelled','refunded','settled_with_skips')) = (finished_at IS NOT NULL)),
    CHECK (finished_at = state_entered_at),
    CHECK (NOT finalized OR state IN ('completed','refunded','settled_with_skips')),
    CHECK (finalized = (cached_pool_cost_usd IS NOT NULL)),
    CHECK ((next_check_at IS NOT NULL) = (state <> 'cancelled' AND NOT finalized)),
    CHECK ((finalize_after IS NOT NULL) =
           (state IN ('finalizing','completed','refunded','settled_with_skips') AND NOT finalized)),
    CHECK ((finalization_backoff_exponent IS NOT NULL) =
           (state IN ('completed','refunded','settled_with_skips') AND NOT finalized)),
    CHECK (finalization_backoff_exponent BETWEEN 1 AND finalization_max_exponent
           AND (1::bigint << finalization_backoff_exponent) > finalization_interval_seconds),
    CHECK (state <> 'finalizing' OR hold_reason IS NOT NULL OR
           next_check_at <= state_entered_at + finalization_timeout_seconds * interval '1 second'),
    cancel_reason  text,
    UNIQUE (id, match_id),
    UNIQUE (id, ruleset_id),
    FOREIGN KEY (match_id, lobby_id) REFERENCES matches (id, lobby_id),
    FOREIGN KEY (lobby_id, ruleset_id) REFERENCES lobbies (id, ruleset_id),
    CHECK ((collect_from IS NULL) = (collection_assessment_id IS NULL)),
    CHECK (provision_by > created_at),
    CHECK ((state = 'cancelled') = (cancel_reason IS NOT NULL)),
    CHECK (state IN ('provisioning','authorizing','cancelled')
           OR collect_from IS NOT NULL),
    CHECK ((state IN ('funded','judging','settling','completed') AND funded_at IS NOT NULL)
           OR state IN ('refunding','finalizing','refunded','settled_with_skips')
           OR (state IN ('provisioning','authorizing','collecting','cancelled') AND funded_at IS NULL)),
    CHECK (funded_at >= collect_from)
);

CREATE INDEX provision_deadlines ON rounds (provision_by)
    WHERE state = 'provisioning';
CREATE INDEX collecting_rounds ON rounds (collect_from, id)
    WHERE state = 'collecting';
CREATE INDEX judge_queue ON rounds (judge, funded_at, id)
    WHERE state IN ('funded','judging') AND hold_reason IS NULL;
CREATE INDEX due_rounds ON rounds (next_check_at, id)
    WHERE next_check_at IS NOT NULL;
CREATE INDEX due_finalizations ON rounds (finalize_after, id)
    WHERE NOT finalized AND hold_reason IS NULL
      AND state IN ('finalizing','completed','refunded','settled_with_skips');
CREATE INDEX recent_cost_samples ON rounds (asset_id, finished_at DESC, id DESC)
    INCLUDE (state) WHERE finalized AND
       (state IN ('completed','refunded')
        OR (state = 'settled_with_skips' AND cached_pool_cost_usd > 0));

CREATE INDEX rounds_by_judge ON rounds (judge, created_at DESC, id);
CREATE TABLE round_wallets (
    round_id          uuid NOT NULL,
    seat              seat_no NOT NULL,
    match_id          uuid NOT NULL,
    signer            signing_id NOT NULL,
    wallet_id         uuid NOT NULL UNIQUE,
    provider_asset_id uuid NOT NULL,
    purpose           text GENERATED ALWAYS AS ('round'::text) STORED,
    PRIMARY KEY (round_id, seat),
    UNIQUE (round_id, seat, signer),
    UNIQUE (round_id, wallet_id),
    FOREIGN KEY (round_id, match_id) REFERENCES rounds (id, match_id),
    FOREIGN KEY (match_id, seat, signer) REFERENCES endorsements (match_id, seat, signer),
    FOREIGN KEY (round_id, provider_asset_id) REFERENCES rounds (id, provider_asset_id),
    FOREIGN KEY (wallet_id, provider_asset_id, purpose)
        REFERENCES wallet_provisioning (wallet_id, provider_asset_id, purpose)
);

CREATE FUNCTION require_wallet_pair() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF (SELECT count(*) FROM round_wallets rw
        JOIN wallets w ON w.id = rw.wallet_id AND w.retired_at IS NULL
        JOIN wallet_addresses d ON d.wallet_id = w.id
        WHERE rw.round_id = NEW.id) <> 2 THEN
        RAISE EXCEPTION 'reserve two independent seat wallets before committing a round';
    END IF;
    RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER wallet_pair AFTER INSERT ON rounds
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION require_wallet_pair();

CREATE TABLE internal_judging_jobs (
    round_id       uuid PRIMARY KEY,
    judge_mode     text GENERATED ALWAYS AS ('internal'::text) STORED,
    generation     bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    next_attempt_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    lease_until    timestamptz,
    lease_owner    uuid,
    CHECK ((lease_owner IS NULL) = (lease_until IS NULL)),
    completed_at   timestamptz,
    CHECK (completed_at IS NULL OR lease_until IS NULL),
    FOREIGN KEY (round_id, judge_mode) REFERENCES rounds (id, judge_mode)
);
CREATE INDEX internal_judging_queue ON internal_judging_jobs (next_attempt_at, round_id)
    WHERE completed_at IS NULL;

CREATE VIEW round_participants AS
SELECT r.id AS round_id, r.match_id, r.asset_id, m.seat, m.identity_id, m.membership_id,
       p.proposal_id, p.revision, e.reason AS endorsement_reason
FROM rounds r
JOIN match_participants m ON m.match_id = r.match_id
JOIN lobby_participants p ON p.id = m.membership_id
JOIN endorsements e ON e.match_id = m.match_id AND e.seat = m.seat;

CREATE TABLE payment_instructions (
    round_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    signer         signing_id NOT NULL,
    authorization_id uuid NOT NULL UNIQUE,
    action         text GENERATED ALWAYS AS ('set_payment_preferences'::text) STORED,
    refund_address payment_address NOT NULL,
    award_address  payment_address NOT NULL,
    refund_token_account payment_address,
    award_token_account  payment_address,
    refund_policy  text NOT NULL CHECK (refund_policy IN ('return_all_v1','excess_4usd_v1')),
    max_refund_delay_seconds integer NOT NULL CHECK (max_refund_delay_seconds BETWEEN 0 AND 86400),
    finality_policy signed_text NOT NULL,
    btc_refund_cap_sats asset_amount CHECK (btc_refund_cap_sats > 0),
    confirmations integer CHECK (confirmations > 0),
    CHECK ((btc_refund_cap_sats IS NULL) = (confirmations IS NULL)),
    PRIMARY KEY (round_id, seat),
    UNIQUE (round_id, seat, signer),
    CHECK ((refund_token_account IS NULL) = (award_token_account IS NULL)),
    FOREIGN KEY (round_id, seat, signer)
        REFERENCES round_wallets (round_id, seat, signer),
    FOREIGN KEY (authorization_id, signer, action)
        REFERENCES authorizations (id, signer, action)
);

-- A signed preference also governs returns before common terms exist.
CREATE FUNCTION check_cost_consent() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM rounds r JOIN assets a ON a.id = r.asset_id
        JOIN rulesets s ON s.id = r.ruleset_id
        JOIN ruleset_templates t ON t.id = s.ruleset_template_id
        WHERE r.id = NEW.round_id
          AND (t.refund_policy = 'excess_4usd_v1') = (NEW.refund_policy = 'excess_4usd_v1')
          AND (NEW.refund_policy <> 'excess_4usd_v1'
               OR (a.family <> 'bitcoin' AND NEW.confirmations IS NULL))
    ) THEN RAISE EXCEPTION 'cost policy conflicts with offer'; END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER valid_cost_consent BEFORE INSERT ON payment_instructions
    FOR EACH ROW EXECUTE FUNCTION check_cost_consent();

CREATE VIEW resolved_instructions AS
SELECT i.*, rw.wallet_id, d.address AS deposit_address, d.token_account AS deposit_token_account,
       w.asset_id, w.network_id, n.identifier AS network
FROM payment_instructions i
JOIN round_wallets rw ON rw.round_id = i.round_id AND rw.seat = i.seat
JOIN wallet_addresses d ON d.wallet_id = rw.wallet_id
JOIN wallet_provisioning w ON w.wallet_id = rw.wallet_id AND w.state = 'succeeded'
JOIN networks n ON n.id = w.network_id
JOIN assets a ON a.id = w.asset_id
WHERE d.address IS NOT NULL
  AND (a.token_accounts = (d.token_account IS NOT NULL))
  AND (a.token_accounts = (i.award_token_account IS NOT NULL));

CREATE TABLE round_terms (
    round_id       uuid PRIMARY KEY REFERENCES rounds,
    common_text    signed_text NOT NULL,
    finality_policy signed_text NOT NULL,
    terms_version smallint NOT NULL DEFAULT 7,
    refund_policy text NOT NULL,
    CHECK ((terms_version = 7 AND refund_policy = 'return_all_v1')
        OR (terms_version = 8 AND refund_policy = 'excess_4usd_v1' AND btc_award_cap_sats IS NULL)),
    max_payout_delay_seconds integer NOT NULL CHECK (max_payout_delay_seconds BETWEEN 0 AND 86400),
    max_refund_delay_seconds integer NOT NULL CHECK (max_refund_delay_seconds BETWEEN 0 AND 86400),
    btc_award_cap_sats asset_amount,
    btc_refund_cap_sats asset_amount,
    btc_allow_batch boolean NOT NULL DEFAULT false,
    CHECK ((btc_award_cap_sats IS NULL
            AND btc_refund_cap_sats IS NULL AND NOT btc_allow_batch)
        OR (btc_award_cap_sats IS NOT NULL
            AND btc_refund_cap_sats IS NOT NULL
            AND btc_award_cap_sats > 0 AND btc_refund_cap_sats > 0)),
    fee_token_account payment_address,
    judge_payout_address payment_address NOT NULL,
    judge_token_account payment_address,
    judge_payout_authorization_id uuid REFERENCES authorizations,
    frozen_at      timestamptz NOT NULL DEFAULT clock_timestamp(),
    authorize_by   timestamptz NOT NULL,
    fund_by        timestamptz,
    first_position bigint,
    end_position   bigint,
    confirmations  integer,
    decide_by      timestamptz NOT NULL,
    CHECK (frozen_at < authorize_by AND authorize_by < decide_by),
    CHECK ((fund_by IS NOT NULL AND authorize_by < fund_by AND fund_by < decide_by
            AND first_position IS NULL AND end_position IS NULL AND confirmations IS NULL)
        OR (fund_by IS NULL AND first_position IS NOT NULL AND end_position IS NOT NULL
            AND first_position >= 0 AND end_position > first_position
            AND (confirmations IS NULL OR confirmations > 0)))
);

CREATE INDEX authorization_cutoff ON round_terms (authorize_by);
CREATE INDEX funding_cutoff ON round_terms (fund_by) WHERE fund_by IS NOT NULL;
CREATE INDEX position_cutoff ON round_terms (end_position) WHERE end_position IS NOT NULL;
CREATE INDEX decision_cutoff ON round_terms (decide_by);

CREATE TABLE round_authorizations (
    round_id       uuid NOT NULL REFERENCES round_terms,
    match_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    signer         signing_id NOT NULL,
    authorization_id uuid NOT NULL UNIQUE,
    action         text GENERATED ALWAYS AS ('authorize'::text) STORED,
    PRIMARY KEY (round_id, seat),
    UNIQUE (round_id, seat, signer),

    FOREIGN KEY (round_id, seat, signer)
        REFERENCES payment_instructions (round_id, seat, signer),
    FOREIGN KEY (round_id, match_id) REFERENCES rounds (id, match_id),
    FOREIGN KEY (match_id, seat, signer)
        REFERENCES endorsements (match_id, seat, signer),
    FOREIGN KEY (authorization_id, signer, action)
        REFERENCES authorizations (id, signer, action)
);
```

At provisioning, resolve the active external payout association under the judge lock or use the internal treasury. Verify all accounts and reject any fee, award or refund to either collection wallet. For SPL derive the correct ATA for each owner, mint and program. Freeze the judge address, token account and external instruction ID (null for internal) in `round_terms`. A later address change or expired subscription cannot modify the agreement. Cancel before authorization if the destination becomes unavailable. The two signed seat links must reference exactly the same frozen common text, with each personal header verified separately.

A populated `hold_reason` pauses the recorded phase. Expose the phase and a public hold indicator. Restrict operational reasons to authorized staff. Block unsafe transfers and normal transitions except recording refund obligations at the decision deadline while continuing to monitor the chain and reconcile work already sent. Stop unused provisioning on cancellation. Preserve refund and reconciliation work. Never move the scan checkpoint past unclassified evidence.

[Schema index](#13-postgresql-schema) · [Contents](#contents)

### Currency ramp enforcement

Use the [currency ramp](#currency-ramping) at insertion only. The state constraint makes `finished_at IS NULL` exact for active rounds. The partial index uses the same qualification rule as the count. [Cache maintenance](#cached-pool-cost) keeps expense lookups off the admission path. Count up to the release threshold and stop at the first active row that would fill the cap. The upper bound of 61 on `n` keeps both the threshold and twice the largest capped count within signed `bigint`.

```sql
CREATE INDEX active_rounds_by_asset ON rounds (asset_id) WHERE finished_at IS NULL;
CREATE INDEX ramp_qualifying_rounds ON rounds (asset_id)
    WHERE finalized AND
       (state IN ('completed','refunded')
        OR (state = 'settled_with_skips' AND cached_pool_cost_usd > 0));

-- NULL means unlimited. Turning ramping off skips both round lookups.
CREATE FUNCTION currency_ramp_limit(target_asset uuid) RETURNS bigint
LANGUAGE plpgsql STABLE STRICT AS $$
DECLARE
    cutoff bigint;
    qualifying bigint;
BEGIN
    SELECT CASE WHEN ramping_enabled THEN 1::bigint << (ramping_max_n + 1) END
    INTO STRICT cutoff FROM assets WHERE id = target_asset;
    IF cutoff IS NULL THEN RETURN NULL; END IF;

    SELECT count(*) INTO qualifying FROM (
        SELECT 1 FROM rounds
        WHERE asset_id = target_asset AND finalized
          AND (state IN ('completed','refunded')
               OR (state = 'settled_with_skips' AND cached_pool_cost_usd > 0))
        LIMIT cutoff
    ) AS history;
    IF qualifying >= cutoff THEN RETURN NULL; END IF;
    RETURN greatest(1::bigint, 2 * qualifying);
END $$;

CREATE FUNCTION enforce_currency_ramp() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    active_limit bigint;
BEGIN
    -- Serialize competing inserts and setting changes, even for an empty asset.
    PERFORM 1 FROM assets WHERE id = NEW.asset_id FOR NO KEY UPDATE;
    -- A separate statement sees the preceding writer's commit at Read Committed.
    active_limit := currency_ramp_limit(NEW.asset_id);
    IF active_limit IS NULL THEN RETURN NEW; END IF;
    IF EXISTS (
        SELECT 1 FROM rounds WHERE asset_id = NEW.asset_id AND finished_at IS NULL
        OFFSET (active_limit - 1)
    ) THEN
        RAISE EXCEPTION 'asset active round limit reached'
            USING ERRCODE = '23514', CONSTRAINT = 'currency_ramp_limit';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER currency_ramp BEFORE INSERT ON rounds
    FOR EACH ROW EXECUTE FUNCTION enforce_currency_ramp();
```

Acquire the same asset lock in [promotion order](#one-command-one-result) before taking route or budget locks. Hold it until commit. Use this lock for qualification at closure or on late finalization, [cost reassessment](#transaction-cost-recovery) and expense corrections that can change whether a round with skips qualifies. Map SQLSTATE `23514` with constraint `currency_ramp_limit` to [the retryable conflict](#admission-responses). Other constraint failures retain their own handling.

Only the deployment operator changes these settings. Bind the exact asset UUID, toggle and maximum exponent. The update serializes with promotion and leaves `assets.enabled`, verification and economics unchanged.

```postgresql
UPDATE assets SET ramping_enabled = $2, ramping_max_n = $3
WHERE id = $1 RETURNING id, ramping_enabled, ramping_max_n;
```

### Operating capacity and reservations

Reserve independently for each shared spending or operation limit. Use one stable row per account and limit scope. `unit` names an exact integer scale such as micro-USD, wei on Base or operation count. Scope keys include the billing account, network and policy where applicable. Store effective policy references and evidence of any operating wallet or billing checks in the round event. Checks for required budget scopes are application responsibilities.

```sql
CREATE TABLE fee_budgets (
    scope signed_text PRIMARY KEY,
    unit signed_text NOT NULL,
    period_start timestamptz NOT NULL,
    capacity asset_amount NOT NULL,
    consumed asset_amount NOT NULL DEFAULT 0,
    enabled boolean NOT NULL DEFAULT false
);

CREATE TABLE round_fee_reservations (
    round_id uuid NOT NULL REFERENCES rounds,
    scope signed_text NOT NULL REFERENCES fee_budgets,
    remaining asset_amount NOT NULL,
    checked_at timestamptz NOT NULL,
    released_at timestamptz,
    PRIMARY KEY (round_id, scope),
    CHECK (released_at IS NULL OR (remaining = 0 AND released_at >= checked_at))
);
CREATE INDEX capacity_claims ON round_fee_reservations (scope, round_id)
    WHERE released_at IS NULL;

CREATE TABLE operating_transfers (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    round_id uuid REFERENCES rounds,
    network_id uuid NOT NULL,
    asset_id uuid NOT NULL,
    wallet_id uuid NOT NULL REFERENCES wallets,
    destination payment_address NOT NULL,
    amount_units asset_amount NOT NULL CHECK (amount_units > 0),
    purpose text NOT NULL CHECK (purpose IN ('setup','top_up','recovery','emergency')),
    state text NOT NULL CHECK (state IN ('ready','in_flight','unknown','submitted','verified','hold')),
    provider_ref text,
    evidence jsonb,
    generation bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    lease_until timestamptz,
    next_check_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    CHECK ((state = 'in_flight') = (lease_until IS NOT NULL)),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    FOREIGN KEY (asset_id, network_id) REFERENCES assets (id, network_id),
    CHECK (state <> 'verified' OR evidence IS NOT NULL)
);
```

Hold the round lock before changing its claim. Lock all required `fee_budgets` rows in scope order. Recompute `capacity − consumed − sum(remaining)` for unreleased rows in a **new** statement. An increase may use only available capacity. Do not double-charge an existing reservation when resizing it. Reconcile unknown operations before releasing their portion. A capacity reduction below current obligations raises an incident. Period rollover resets measured consumption only after recording it and preserves outstanding claims. Log every change and the original estimate in the audit trail. Verify operating source purpose, fee asset, custody, limits and destination separately, including for recovery from a retired wallet.

### Webhook subscriptions and inbox

The [receiver](#webhook-delivery) and workers share a durable inbox. One database serves one deployment. Bind each provider ID to one account in that environment. Register a Circle subscription with its account scope and no network filter. A BitGo subscription pins the coin's network and the organization, wallet or block scope. Keep the permitted enterprises and the secret or public-key lookup configuration behind the versioned `verifier_ref`. Only deployment administrators can change bindings. Disable retired bindings and retain their IDs for audit.

```sql
CREATE TABLE webhook_subscriptions (
    provider_id      uuid NOT NULL REFERENCES providers,
    subscription_ref signed_text NOT NULL,
    scope_kind       text NOT NULL CHECK (scope_kind IN ('account','organization','wallet','block')),
    scope_ref        signed_text NOT NULL,
    network_id       uuid REFERENCES networks,
    topics           text[] NOT NULL CHECK (cardinality(topics) > 0 AND array_position(topics, NULL) IS NULL),
    verifier_ref     signed_text NOT NULL,
    enabled          boolean NOT NULL DEFAULT false,
    registered_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (provider_id, subscription_ref),
    CHECK ((scope_kind = 'account') = (network_id IS NULL))
);
CREATE TRIGGER fixed_webhook_binding BEFORE UPDATE ON webhook_subscriptions
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity('enabled','verifier_ref');

CREATE TABLE webhook_notifications (
    id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    provider_id      uuid NOT NULL,
    subscription_ref signed_text NOT NULL,
    notification_id  signed_text NOT NULL,
    topic            signed_text NOT NULL,
    body_digest      hash32 NOT NULL,
    verifier_ref     signed_text NOT NULL,
    evidence         signed_bytes NOT NULL,
    received_at      timestamptz NOT NULL DEFAULT clock_timestamp(),
    state            text NOT NULL DEFAULT 'queued'
                     CHECK (state IN ('queued','processing','held','done')),
    generation       bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    next_attempt_at  timestamptz NOT NULL DEFAULT clock_timestamp(),
    lease_owner      uuid,
    lease_until      timestamptz,
    last_error       signed_text,
    result_ref       signed_text,
    processed_at     timestamptz,
    UNIQUE (provider_id, notification_id),
    FOREIGN KEY (provider_id, subscription_ref)
        REFERENCES webhook_subscriptions (provider_id, subscription_ref),
    CHECK ((state = 'processing') = (lease_owner IS NOT NULL)),
    CHECK ((state = 'processing') = (lease_until IS NOT NULL)),
    CHECK (lease_until IS NULL OR
           (generation > 0 AND isfinite(lease_until) AND next_attempt_at = lease_until)),
    CHECK (state <> 'held' OR last_error IS NOT NULL),
    CHECK ((state = 'done') = (processed_at IS NOT NULL)),
    CHECK ((state = 'done') = (result_ref IS NOT NULL))
);
CREATE INDEX due_webhooks ON webhook_notifications (next_attempt_at, id)
    WHERE state IN ('queued','processing');
CREATE INDEX held_webhooks ON webhook_notifications (received_at, id)
    WHERE state = 'held';
CREATE TRIGGER fixed_webhook_evidence BEFORE UPDATE ON webhook_notifications
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity(
        'state','generation','next_attempt_at','lease_owner','lease_until',
        'last_error','result_ref','processed_at');
CREATE TRIGGER retain_webhook BEFORE DELETE ON webhook_notifications
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

CREATE TABLE webhook_conflicts (
    original_id      bigint NOT NULL REFERENCES webhook_notifications,
    subscription_ref signed_text NOT NULL,
    body_digest      hash32 NOT NULL,
    evidence         signed_bytes NOT NULL,
    received_at      timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (original_id, subscription_ref, body_digest)
);
CREATE TRIGGER retain_webhook_conflict BEFORE UPDATE OR DELETE ON webhook_conflicts
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();
```

Store the SHA-256 of the exact body as lowercase `0x` hex. `evidence` is an authenticated encrypted envelope containing the original body, required signature metadata, verification result and key version. For Circle outbound events the original body preserves `notification.networkFee` and `notification.networkFeeInUSD` exactly as supplied, including empty or null values. The worker decrypts and validates this evidence before writing normalized fees to `transaction_expenses`. Keep the inbox immutable even if the transaction lookup later supplies more detail. Bind the envelope to its provider and delivery identity. Keep secrets out of rows, application logs and traces. Restrict and audit decryption. Preserve the immutable delivery key, accepted evidence and resolution under the deployment's financial retention policy. Retain unresolved items through recovery. Insert new rows only in `queued` state and with the bound verifier revision. Record collisions with `ON CONFLICT DO NOTHING` on the variant key. Include topic and verifier revision in that evidence.

The following parameterized claim uses a fresh worker UUID, a positive bounded lease interval and a positive batch size. Treat `generation` as the claim count and fencing token. A processing row becomes eligible again exactly at its lease deadline. The same partial index covers new work and expired leases.

```postgresql
WITH due AS (
    SELECT id FROM webhook_notifications
    WHERE state IN ('queued','processing') AND next_attempt_at <= statement_timestamp()
    ORDER BY next_attempt_at, id
    LIMIT $3 FOR UPDATE SKIP LOCKED
)
UPDATE webhook_notifications AS n
SET state = 'processing', generation = n.generation + 1, lease_owner = $1,
    lease_until = statement_timestamp() + $2::interval,
    next_attempt_at = statement_timestamp() + $2::interval
FROM due WHERE n.id = due.id
RETURNING n.*;
```

Run the completion statement last in the transaction that persists the result or downstream work. Bind `$4` to a durable evidence or job reference, including the wallet and range for a coalesced scan. Require exactly one returned row.

```postgresql
UPDATE webhook_notifications
SET state = 'done', processed_at = clock_timestamp(), result_ref = $4,
    lease_owner = NULL, lease_until = NULL, last_error = NULL
WHERE id = $1 AND state = 'processing' AND lease_owner = $2
  AND generation = $3 AND lease_until > clock_timestamp()
RETURNING id;
```

Use the same fence for renewals and failures. Renew both timestamps together. For transient errors clear both lease fields, set `queued` with a future `next_attempt_at` using capped exponential backoff and jitter, and retain a sanitized error code. For unresolved conflicts or an exhausted configured retry budget use `held` with a reason and an assigned operator alert. Review held work independently. Audit requeue actions, preserve generation and retry the original item. Restrict these transitions to the worker and reviewed recovery routines. A completed delivery cannot authorize another effect.

[Schema index](#13-postgresql-schema) · [Contents](#contents)

### Transfer evidence, scan progress and deposits

Store each finalized movement once. Classify `origin` from platform operation IDs and independently decoded evidence before recording the movement. A sponsor's payment is `external`. Platform operating funds, treasury movements, consolidation and payouts are ineligible for deposit or subscription credit even if the amount and destination match. If classification remains uncertain, hold the observation for reconciliation and keep the wallet checkpoint behind it. The adapter validates each canonical network transaction ID and event position and stores the decoded proof and locator in `evidence`. For SPL, sender and recipient are owners, with actual token accounts in separate fields. Depth applies only to Bitcoin. A wallet checkpoint identifies the contiguous, finalized history proven for one receiving wallet. Record the block height, slot or ledger version and canonical reference, with time when available. Begin before the wallet's earliest possible payment. Keep pending observations separate and reconcile contradictory history before advancing.

For [shared discovery](#shared-transfer-discovery), assign a stable `source_key` per account or indexer, partition and coverage definition. Initialize each stream at a verified boundary and backfill earlier uncovered history. `inbound_registrations` records the verified initial overlap per wallet and source. Bind `proof_ref` to retained evidence of the range, canonical block or slot, applicable confirmation policy, complete pagination and classification. A change in coverage or re-registration after a gap requires a new source revision and overlapping proof. Keep a history of the proofs used at closure. An earlier source's cursor cannot vouch for a new registration.

Both ends of a queued range are inclusive. Two null bounds mean register and backfill the destination. Enqueue with `ON CONFLICT (wallet_id, first_position, last_position) DO NOTHING`. A concurrent worker handling the same complete immutable range covers both requests. Use `FOR UPDATE SKIP LOCKED` for due rows with absent or expired leases. Increment generation and lease the job before releasing the lock. On success delete only that job ID with the same generation and a live lease. Roll back the result if the delete fails. Retry with backoff on failure. Transfer deduplication survives queue cleanup.

```sql
CREATE TABLE finalized_transfers (
    id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    asset_id       uuid NOT NULL,
    network_id     uuid NOT NULL,
    evidence_kind  text NOT NULL,
    origin         text NOT NULL CHECK (origin IN
                   ('external','operating','consolidation','payout','treasury')),
    tx_id          chain_ref NOT NULL,
    event_index    integer NOT NULL CHECK (event_index >= 0),
    chain_position bigint NOT NULL CHECK (chain_position >= 0),
    block_ref      chain_ref NOT NULL,
    block_time     timestamptz,
    recorded_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    sender         payment_address,
    source_token_account payment_address,
    destination_token_account payment_address,
    recipient      payment_address NOT NULL,
    amount_units   asset_amount NOT NULL,
    confirmations  integer,
    evidence       jsonb NOT NULL CHECK (jsonb_typeof(evidence) = 'object'),
    FOREIGN KEY (asset_id, network_id, evidence_kind)
        REFERENCES assets (id, network_id, evidence_kind),
    UNIQUE (network_id, tx_id, evidence_kind, event_index),
    CHECK (evidence_kind <> 'native_tx' OR event_index = 0),
    CHECK (confirmations > 0)
);

CREATE FUNCTION check_transfer_shape() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    kind text;
    model text;
    needs_accounts boolean;
BEGIN
    SELECT f.window_kind, f.spend_model, a.token_accounts INTO STRICT kind, model, needs_accounts
    FROM assets a JOIN network_families f USING (family) WHERE a.id = NEW.asset_id;
    IF (kind = 'time' AND NEW.block_time IS NULL)
        OR (model = 'utxo' AND NEW.sender IS NOT NULL)
        OR ((kind = 'depth') <> (NEW.confirmations IS NOT NULL))
        OR (needs_accounts <> (NEW.source_token_account IS NOT NULL))
        OR (needs_accounts <> (NEW.destination_token_account IS NOT NULL)) THEN
        RAISE EXCEPTION 'transfer does not match registered evidence rules';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER valid_transfer_shape BEFORE INSERT ON finalized_transfers
    FOR EACH ROW EXECUTE FUNCTION check_transfer_shape();

CREATE TABLE scan_checkpoints (
    wallet_id       uuid PRIMARY KEY REFERENCES wallet_provisioning,
    through_position bigint NOT NULL CHECK (through_position >= 0),
    through_ref    chain_ref NOT NULL,
    through_time   timestamptz,
    proof_ref      signed_text NOT NULL
);

CREATE TABLE inbound_streams (
    network_id       uuid NOT NULL REFERENCES networks,
    source_key       signed_text NOT NULL,
    through_position bigint NOT NULL CHECK (through_position >= 0),
    through_ref      chain_ref NOT NULL,
    updated_at       timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (network_id, source_key)
);

CREATE TABLE inbound_registrations (
    wallet_id        uuid NOT NULL,
    network_id       uuid NOT NULL,
    source_key       signed_text NOT NULL,
    covered_through  bigint NOT NULL CHECK (covered_through >= 0),
    boundary_ref     chain_ref NOT NULL,
    proof_ref        signed_text NOT NULL,
    verified_at      timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (wallet_id, network_id, source_key),
    FOREIGN KEY (wallet_id, network_id) REFERENCES wallet_provisioning (wallet_id, network_id),
    FOREIGN KEY (network_id, source_key) REFERENCES inbound_streams (network_id, source_key)
);
CREATE TRIGGER retain_inbound_registration BEFORE UPDATE OR DELETE ON inbound_registrations
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

CREATE TABLE inbound_scan_jobs (
    id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    wallet_id       uuid NOT NULL REFERENCES wallet_provisioning,
    first_position  bigint,
    last_position   bigint,
    queued_at       timestamptz NOT NULL DEFAULT clock_timestamp(),
    next_attempt_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    generation      bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    lease_until     timestamptz,
    CHECK ((first_position IS NULL) = (last_position IS NULL)),
    CHECK (first_position >= 0 AND last_position >= first_position),
    UNIQUE NULLS NOT DISTINCT (wallet_id, first_position, last_position)
);
CREATE INDEX due_inbound_scans ON inbound_scan_jobs (next_attempt_at, id);

CREATE TABLE transfer_exceptions (
    wallet_id       uuid NOT NULL REFERENCES wallet_provisioning,
    transfer_id    bigint NOT NULL REFERENCES finalized_transfers,
    reason         text NOT NULL CHECK (btrim(reason) <> ''),
    resolution     text,
    recorded_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (wallet_id, transfer_id)
);
CREATE TABLE round_receipts (
    transfer_id bigint PRIMARY KEY REFERENCES finalized_transfers,
    round_id uuid NOT NULL,
    seat seat_no NOT NULL,
    wallet_id uuid NOT NULL,
    is_credit boolean NOT NULL,
    classified_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    FOREIGN KEY (round_id, wallet_id) REFERENCES round_wallets (round_id, wallet_id),
    UNIQUE (transfer_id, round_id, seat, is_credit)
);
CREATE INDEX receipts_by_round ON round_receipts (round_id, seat, transfer_id);
CREATE TABLE return_reviews (
    transfer_id bigint PRIMARY KEY REFERENCES round_receipts,
    owner_ref signed_text NOT NULL,
    reason signed_text NOT NULL,
    next_review_at timestamptz NOT NULL,
    evidence_ref signed_text NOT NULL
);
CREATE INDEX due_return_reviews ON return_reviews (next_review_at, transfer_id);

CREATE TABLE deposits (
    round_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    transfer_id    bigint NOT NULL UNIQUE REFERENCES finalized_transfers,
    is_credit boolean GENERATED ALWAYS AS (true) STORED,
    FOREIGN KEY (transfer_id, round_id, seat, is_credit)
        REFERENCES round_receipts (transfer_id, round_id, seat, is_credit),
    accepted_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (round_id, seat),
    FOREIGN KEY (round_id, seat) REFERENCES round_authorizations
);
CREATE FUNCTION check_round_receipt() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM round_wallets w
        JOIN wallet_addresses a ON a.wallet_id = w.wallet_id
        JOIN wallet_provisioning p ON p.wallet_id = w.wallet_id
        JOIN finalized_transfers f ON f.id = NEW.transfer_id AND f.network_id = p.network_id
        WHERE w.round_id = NEW.round_id AND w.seat = NEW.seat AND w.wallet_id = NEW.wallet_id
          AND f.origin = 'external' AND f.recipient = a.address AND f.amount_units > 0
          AND (f.asset_id <> p.asset_id OR
               f.destination_token_account IS NOT DISTINCT FROM a.token_account)
    ) OR (NEW.is_credit AND NOT EXISTS (
        SELECT 1 FROM deposits d WHERE d.transfer_id = NEW.transfer_id
    )) OR (NOT NEW.is_credit AND NOT EXISTS (
        SELECT 1 FROM transfer_exceptions x
        WHERE x.wallet_id = NEW.wallet_id AND x.transfer_id = NEW.transfer_id
    )) THEN RAISE EXCEPTION 'unmatched round receipt'; END IF;
    RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER complete_round_receipt AFTER INSERT ON round_receipts
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_round_receipt();
```

Lock the round in a separate statement before inserting. Insert the receipt before its credit or exception. Have the scanner reconcile external wallet inflows against this ledger on every replay. For unidentified or incompatible assets retain the raw observation, case and evidence until verified. Match the asset and the seat's unique receiving address, including the signed destination ATA for SPL. Check the exact share and window. Keep observed source fields on transfer evidence only.

```sql
CREATE FUNCTION check_deposit() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM rounds r
        JOIN rulesets s ON s.id = r.ruleset_id
        JOIN round_terms t ON t.round_id = r.id
        JOIN resolved_instructions i ON i.round_id = r.id AND i.seat = NEW.seat
        JOIN finalized_transfers f ON f.id = NEW.transfer_id
        WHERE r.id = NEW.round_id AND r.state = 'collecting'
          AND r.hold_reason IS NULL
          AND f.asset_id = r.asset_id AND f.recipient = i.deposit_address
          AND f.origin = 'external'
          AND f.amount_units = s.share_units
          AND f.destination_token_account IS NOT DISTINCT FROM i.deposit_token_account
          AND ((t.first_position IS NOT NULL AND f.chain_position >= t.first_position
                AND f.chain_position < t.end_position
                AND (t.confirmations IS NULL OR f.confirmations >= t.confirmations))
            OR (t.fund_by IS NOT NULL
                AND f.block_time >= r.collect_from AND f.block_time < t.fund_by))
    ) THEN
        RAISE EXCEPTION 'ineligible deposit for round %', NEW.round_id;
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER valid_deposit BEFORE INSERT ON deposits
    FOR EACH ROW EXECUTE FUNCTION check_deposit();
```

### Subscription payments

The initial provisioning command binds the subscription wallet to the requesting judge. The fresh signed price acceptance creates the request. One `judge_subscriptions` row records the payment request and the resulting prepaid period. Configure subscription offers by exact asset ID. A judge chooses an available offer and signs that asset, amount and term. Apply the same network, listing and transfer rules across families. The subscription price is distinct from the contribution floor and has no maintenance-fee swap test. For example, `BaseUSDC` denotes the registry UUID for six-decimal USDC on Base.

```go
var ExampleSubscription = SubscriptionOffer{
    AssetID:       BaseUSDC,
    AmountUnits:   5_000_000,
    DurationHours: 720,
}
```

The service checks the exact asset, network, current listing, verified payment route, compatibility with the exact subscription amount, positive base-unit price and fixed 720-hour term before issuing a request. Reject missing or invalid configuration and conflicting client values. Only the service may insert requests. It copies `asset_id` and `amount_units` from configuration. A price change applies to new requests only. The scanner always compares the transfer with the amount and asset stored on the request.

PostgreSQL enforces the wallet association, verified address, payment window, matching finalized transfer and 720-hour period. Use the registered family window. Time-based requests accept payments in `[created_at, payment_by)`. For a position-based request reserve a future `[first_position, end_position)` and the required confirmation depth if applicable. For position windows `payment_by` is only a scheduling estimate. Return the actual bounds and finality requirements before asking for payment. A subscription offer is an independent configuration choice on a supported asset.

```sql
CREATE TABLE judge_subscriptions (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    judge_id       uuid NOT NULL,
    signer         signing_id NOT NULL,
    authorization_id uuid NOT NULL UNIQUE,
    action         text GENERATED ALWAYS AS ('request_judge_subscription'::text) STORED,
    FOREIGN KEY (authorization_id, signer, action)
        REFERENCES authorizations (id, signer, action),
    mode           text GENERATED ALWAYS AS ('external'::text) STORED,
    FOREIGN KEY (judge_id, signer, mode) REFERENCES judges (id, signer, mode),
    asset_id       uuid NOT NULL,
    wallet_id      uuid NOT NULL,
    wallet_address_id uuid NOT NULL,
    amount_units   asset_amount NOT NULL CHECK (amount_units > 0),
    status         text NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending','paid','expired','cancelled')),
    transfer_id    bigint UNIQUE REFERENCES finalized_transfers,
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    payment_by     timestamptz NOT NULL,
    first_position bigint,
    end_position   bigint,
    confirmations  integer CHECK (confirmations > 0),
    paid_at        timestamptz,
    starts_at      timestamptz,
    expires_at     timestamptz,
    FOREIGN KEY (judge_id, asset_id, wallet_id)
        REFERENCES judge_subscription_wallets (judge_id, asset_id, wallet_id),
    FOREIGN KEY (wallet_id, wallet_address_id) REFERENCES wallet_addresses (wallet_id, id),
    CHECK (payment_by > created_at),
    CHECK ((first_position IS NULL AND end_position IS NULL AND confirmations IS NULL)
        OR (first_position IS NOT NULL AND end_position IS NOT NULL
            AND first_position >= 0 AND end_position > first_position)),
    CHECK ((status = 'paid' AND transfer_id IS NOT NULL AND paid_at IS NOT NULL
            AND starts_at IS NOT NULL AND expires_at IS NOT NULL
            AND starts_at >= paid_at AND expires_at = starts_at + interval '720 hours')
        OR (status <> 'paid' AND transfer_id IS NULL AND paid_at IS NULL
            AND starts_at IS NULL AND expires_at IS NULL))
);

CREATE UNIQUE INDEX one_pending_subscription ON judge_subscriptions (judge_id, asset_id)
    WHERE status = 'pending';
CREATE INDEX subscriptions_to_scan ON judge_subscriptions (payment_by, wallet_id)
    WHERE status = 'pending';
CREATE INDEX pending_invoice_wallet ON judge_subscriptions (wallet_id)
    WHERE status = 'pending';
CREATE INDEX subscription_position_cutoff ON judge_subscriptions (end_position, wallet_id)
    WHERE status = 'pending' AND end_position IS NOT NULL;
CREATE INDEX subscriptions_by_judge ON judge_subscriptions (judge_id, created_at DESC);

CREATE FUNCTION check_subscription() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    prior_end timestamptz;
BEGIN
    SELECT subscribed_until INTO STRICT prior_end FROM judges
      WHERE id = NEW.judge_id AND mode = 'external' FOR UPDATE;
    IF TG_OP = 'INSERT' THEN
        IF NEW.status <> 'pending' OR NOT EXISTS (
            SELECT 1 FROM wallets w
            JOIN wallet_provisioning p ON p.wallet_id = w.id
            JOIN verified_payment_routes e ON e.provider_asset_id = p.provider_asset_id
            JOIN allowed_listings al ON al.asset_id = w.asset_id
            JOIN asset_admissions adm ON adm.asset_id = w.asset_id AND NEW.amount_units <= adm.maximum_units
            JOIN network_families nf ON nf.family = p.family
            JOIN wallet_addresses a ON a.wallet_id = w.id
            WHERE w.id = NEW.wallet_id AND w.asset_id = NEW.asset_id
              AND p.purpose = 'subscription'
              AND ((nf.window_kind <> 'time') = (NEW.first_position IS NOT NULL))
              AND ((nf.window_kind = 'depth') = (NEW.confirmations IS NOT NULL))
              AND p.state = 'succeeded' AND w.retired_at IS NULL
              AND a.id = NEW.wallet_address_id AND a.verified_at IS NOT NULL
        ) OR EXISTS (
            SELECT 1 FROM judge_subscriptions x
            WHERE x.judge_id = NEW.judge_id AND x.wallet_id = NEW.wallet_id
              AND ((x.first_position IS NULL
                    AND x.created_at < NEW.payment_by AND NEW.created_at < x.payment_by)
                OR (x.first_position < NEW.end_position AND NEW.first_position < x.end_position))
        ) THEN RAISE EXCEPTION 'invalid or overlapping subscription request'; END IF;
        RETURN NEW;
    END IF;
    IF OLD.status <> 'pending' OR NEW.status = 'pending' OR
       (OLD.signer, OLD.authorization_id) IS DISTINCT FROM (NEW.signer, NEW.authorization_id) OR
       (OLD.id, OLD.judge_id, OLD.asset_id, OLD.wallet_id, OLD.wallet_address_id,
        OLD.amount_units, OLD.created_at, OLD.payment_by,
        OLD.first_position, OLD.end_position, OLD.confirmations) IS DISTINCT FROM
       (NEW.id, NEW.judge_id, NEW.asset_id, NEW.wallet_id, NEW.wallet_address_id,
        NEW.amount_units, NEW.created_at, NEW.payment_by,
        NEW.first_position, NEW.end_position, NEW.confirmations)
    THEN RAISE EXCEPTION 'immutable subscription request'; END IF;
    IF NEW.status = 'paid' THEN
        IF NOT EXISTS (
            SELECT 1 FROM finalized_transfers f
            JOIN wallet_addresses a ON a.id = NEW.wallet_address_id
            WHERE f.id = NEW.transfer_id AND f.asset_id = NEW.asset_id
              AND f.origin = 'external'
              AND f.recipient = a.address AND f.amount_units = NEW.amount_units
              AND f.destination_token_account IS NOT DISTINCT FROM a.token_account
              AND ((NEW.first_position IS NULL
                    AND f.block_time >= NEW.created_at AND f.block_time < NEW.payment_by)
                OR (f.chain_position >= NEW.first_position AND f.chain_position < NEW.end_position
                    AND (NEW.confirmations IS NULL OR f.confirmations >= NEW.confirmations)))
        ) THEN RAISE EXCEPTION 'ineligible subscription payment'; END IF;
        NEW.paid_at := clock_timestamp();
        NEW.starts_at := greatest(NEW.paid_at, prior_end);
        NEW.expires_at := NEW.starts_at + interval '720 hours';
        UPDATE judges SET subscribed_until = NEW.expires_at WHERE id = NEW.judge_id;
    ELSIF NEW.status = 'expired' AND NOT EXISTS (
        SELECT 1 FROM scan_checkpoints c WHERE c.wallet_id = NEW.wallet_id
            AND ((NEW.first_position IS NULL AND c.through_time >= NEW.payment_by)
              OR c.through_position >= NEW.end_position - 1)
    ) THEN RAISE EXCEPTION 'incomplete subscription scan'; END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER subscription_window BEFORE INSERT OR UPDATE ON judge_subscriptions
    FOR EACH ROW EXECUTE FUNCTION check_subscription();
CREATE TRIGGER retain_subscription BEFORE DELETE ON judge_subscriptions
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();
```

Lock the judge first, then the wallet and request. Reserve one nonoverlapping window per collection address and retain it through its time or position cutoff even after payment or cancellation. An early renewal prepays the next term. Coverage starts at the later of acceptance or the previous term's end. Only the payment handler writes `judges.subscribed_until`. The paid rows retain the history needed to rebuild that value.

The request serves as the invoice. A webhook or replay match identifies the wallet. Resolve its pending invoice and verify the signed window, retaining historical windows for late evidence. The deadline query takes a network UUID, a verified finalized boundary time, a finalized position, a batch size, the required confirmations and an optional pair of cursor values. Use null for an inapplicable boundary. On Bitcoin derive the safe height from the applicable confirmation depth and restrict the batch to that policy. Recheck request and checkpoint under lock. For the first page pass nulls for `$6` and `$7`. Continue with the last `(payment_by, wallet_id)`. Restart after the last page and retry gaps independently.

```postgresql
SELECT s.id, s.judge_id, s.asset_id, s.wallet_id, a.address,
       s.amount_units, s.created_at, s.payment_by, s.first_position, s.end_position,
       s.confirmations, c.through_time, c.through_position
FROM judge_subscriptions s
JOIN wallet_addresses a ON a.id = s.wallet_address_id AND a.wallet_id = s.wallet_id
LEFT JOIN scan_checkpoints c ON c.wallet_id = s.wallet_id
WHERE s.status = 'pending' AND a.network_id = $1
  AND ((s.end_position IS NULL AND s.payment_by <= $2)
       OR (s.end_position <= $3::bigint + 1 AND s.confirmations IS NOT DISTINCT FROM $5::integer))
  AND ($6::timestamptz IS NULL OR (s.payment_by, s.wallet_id) > ($6, $7::uuid))
ORDER BY s.payment_by, s.wallet_id
LIMIT $4;
```

Credit one qualifying transfer in chain order, set the paid period and advance the checkpoint atomically. Keep `paid` rows permanently. The transfer identifies the beneficiary by destination. A sponsor gains no judge privileges. Reject round and payout destinations for collection. Never reuse an address for another beneficiary. Reconcile duplicates, wrong amounts, late payments and payments between requests using `transfer_exceptions`. Use the shared inbound stream for active and inactive collection wallets. Before expiring an unpaid request, require the wallet checkpoint to cover every finalized movement through the cutoff. An expired request grants no coverage. Cancellation of an unpaid request also requires reconciliation of any payment already in flight.

[Schema index](#13-postgresql-schema) · [Contents](#contents)

### Decisions, exclusive outcomes and payments

A decision requires the designated judge and a funded seat. A unique outcome permits either an award plus two fees or a refund to each of one or two credited seats. Each fee has a null seat. `NULLS NOT DISTINCT` permits one of each fee kind per round.

Store the original readiness time in `fee_ready_at`. Use `decided_at` for all award steps, the underfunded close `recorded_at` for one credit, `decide_by` for two, and `classified_at` for each independent return. Freeze the plan budget on its submissions, never sum repeated budget values. Set a null discretionary budget to skip economic waiting. Copy exactly the applicable signed delay to the absolute deadline. Keep immutable observations with timestamps, units, provider fields, billing assumptions and decision evidence. The submission holds only the latest estimate and scheduling state. Before dispatch preserve the specific transaction estimate and its evidence in [`execution_estimates`](#usage-and-provider-billing). A `payment_fee_observations.remaining_cost_usd` value may price several future sends and cannot substitute for an individual execution estimate. Check the appropriate plan budget, holds and dependency order under lock on every attempt.

```sql
CREATE TABLE decisions (
    round_id       uuid PRIMARY KEY,

    winning_seat   seat_no NOT NULL,
    reason         text NOT NULL CHECK (btrim(reason) <> ''),
    signer         signing_id NOT NULL,
    authorization_id uuid NOT NULL UNIQUE,
    action         text GENERATED ALWAYS AS ('decide'::text) STORED,
    decided_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    worker_id      uuid,
    job_generation bigint CHECK (job_generation > 0),
    CHECK ((worker_id IS NULL) = (job_generation IS NULL)),
    UNIQUE (round_id, winning_seat),
    FOREIGN KEY (round_id, signer) REFERENCES rounds (id, judge),
    FOREIGN KEY (round_id, winning_seat) REFERENCES deposits,
    FOREIGN KEY (authorization_id, signer, action)
        REFERENCES authorizations (id, signer, action)
);

CREATE TABLE outcomes (
    round_id       uuid PRIMARY KEY REFERENCES rounds,
    kind           text NOT NULL CHECK (kind IN ('award','refund')),
    winning_seat   seat_no,
    reason         text NOT NULL CHECK (btrim(reason) <> ''),
    recorded_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (round_id, kind),
    UNIQUE (round_id, winning_seat),
    FOREIGN KEY (round_id, winning_seat)
        REFERENCES decisions (round_id, winning_seat),
    CHECK ((kind = 'award') = (winning_seat IS NOT NULL))
);

CREATE TABLE payment_submissions (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    round_id        uuid NOT NULL REFERENCES rounds,
    wallet_id       uuid NOT NULL,
    exception_transfer_id bigint UNIQUE REFERENCES round_receipts,
    returned_transfer_id bigint UNIQUE REFERENCES finalized_transfers,
    FOREIGN KEY (wallet_id, exception_transfer_id)
        REFERENCES transfer_exceptions (wallet_id, transfer_id),
    CHECK (exception_transfer_id IS NULL OR purpose = 'refund'),
    CHECK ((exception_transfer_id IS NOT NULL AND state = 'verified')
           = (returned_transfer_id IS NOT NULL)),
    secondary_wallet_id uuid,
    FOREIGN KEY (round_id, secondary_wallet_id) REFERENCES round_wallets (round_id, wallet_id),
    CHECK (secondary_wallet_id IS NULL OR
           (purpose = 'award_and_fees' AND secondary_wallet_id <> wallet_id)),
    FOREIGN KEY (round_id, wallet_id) REFERENCES round_wallets (round_id, wallet_id),
    consolidation_transfer_id bigint UNIQUE REFERENCES finalized_transfers,
    purpose         text NOT NULL CHECK (purpose IN
                    ('consolidate','award','maintenance_fee','judge_fee','award_and_fees','refund')),
    state           text NOT NULL DEFAULT 'ready' CHECK (state IN
                    ('ready','in_flight','submitted','unknown','verified','hold','skipped')),
    provider_ref    text,
    tx_id           chain_ref,
    spend_evidence  jsonb,
    generation      bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    lease_until     timestamptz,
    next_check_at   timestamptz NOT NULL DEFAULT clock_timestamp(),
    fee_ready_at timestamptz NOT NULL,
    fee_deadline_at timestamptz NOT NULL,
    fee_budget_usd exact_value CHECK (fee_budget_usd >= 0),
    estimated_fee_usd exact_value CHECK (estimated_fee_usd >= 0),
    fee_estimated_at timestamptz,
    first_deferred_at timestamptz,
    deferral_count integer NOT NULL DEFAULT 0 CHECK (deferral_count >= 0),
    deferral_reason signed_text,
    CHECK (fee_deadline_at BETWEEN fee_ready_at AND fee_ready_at + interval '24 hours'),
    CHECK ((deferral_count = 0) = (first_deferred_at IS NULL)),
    CHECK (first_deferred_at IS NULL OR
           (first_deferred_at < fee_deadline_at AND deferral_reason IS NOT NULL)),
    UNIQUE (round_id, id),
    CHECK ((state = 'in_flight') = (lease_until IS NOT NULL)),
    CHECK ((purpose = 'consolidate' AND state = 'verified')
           = (consolidation_transfer_id IS NOT NULL)),
    CHECK (state <> 'skipped' OR (tx_id IS NULL AND provider_ref IS NULL AND spend_evidence IS NULL)),
    CHECK (state <> 'verified' OR
           (tx_id IS NOT NULL AND spend_evidence IS NOT NULL))
);

CREATE UNIQUE INDEX one_award_step ON payment_submissions (round_id, purpose)
    WHERE purpose <> 'refund';
CREATE UNIQUE INDEX one_credit_return ON payment_submissions (round_id, wallet_id)
    WHERE purpose = 'refund' AND exception_transfer_id IS NULL;
CREATE INDEX pending_submissions ON payment_submissions (next_check_at, round_id)
    WHERE state IN ('ready','in_flight','submitted','unknown');

CREATE TABLE network_fee_observations (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    provider_network_id uuid NOT NULL REFERENCES provider_networks,
    tier signed_text NOT NULL,
    parameters jsonb NOT NULL CHECK (jsonb_typeof(parameters) = 'object'),
    observed_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL CHECK (expires_at > observed_at),
    evidence_ref signed_text NOT NULL
);
CREATE INDEX recent_fee_parameters ON network_fee_observations
    (provider_network_id, tier, observed_at DESC);

CREATE TABLE payment_fee_observations (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    submission_id uuid NOT NULL REFERENCES payment_submissions,
    network_fee_id bigint REFERENCES network_fee_observations,
    observed_at timestamptz NOT NULL,
    remaining_cost_usd exact_value CHECK (remaining_cost_usd >= 0),
    incurred_usd exact_value CHECK (incurred_usd >= 0),
    disposition text NOT NULL CHECK (disposition IN ('defer','send','deadline','hold')),
    reason signed_text NOT NULL,
    evidence_ref signed_text NOT NULL
);
CREATE INDEX fee_history ON payment_fee_observations (submission_id, observed_at DESC);

```

### Bitcoin input reservations

A `payment_submissions` row represents one round's instruction. Group one submission or a pair of refunds into a single immutable `bitcoin_spends` plan. Create the plan, its members and all input reservations under the locks in [Bitcoin settlement](#bitcoin-settlement) before calling the signer. Keep the immutable intent and the inspected versions of the transaction in restricted storage indexed by `intent_ref`. Only the confirmed transaction gets a receipt.

```sql
CREATE TABLE bitcoin_spends (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    network_id uuid NOT NULL REFERENCES networks,
    member_count smallint NOT NULL CHECK (member_count IN (1,2)),
    intent_ref signed_text NOT NULL UNIQUE,
    UNIQUE (id, network_id),
    UNIQUE (id, member_count)
);

CREATE TABLE bitcoin_spend_members (
    submission_id uuid PRIMARY KEY REFERENCES payment_submissions,
    spend_id uuid NOT NULL,
    member_count smallint NOT NULL,
    ordinal smallint NOT NULL CHECK (ordinal BETWEEN 1 AND member_count),
    FOREIGN KEY (spend_id, member_count) REFERENCES bitcoin_spends (id, member_count),
    UNIQUE (spend_id, ordinal)
);

-- Require a complete, compatible group at commit. No ordinal can be appended later.
CREATE FUNCTION check_bitcoin_plan() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM bitcoin_spend_members m
        JOIN payment_submissions b ON b.id = m.submission_id
        JOIN wallet_provisioning w ON w.wallet_id = b.wallet_id
        JOIN provider_assets pa ON pa.id = w.provider_asset_id
        JOIN provider_networks pn ON pn.id = pa.provider_network_id
        LEFT JOIN round_terms t ON t.round_id = b.round_id
        WHERE m.spend_id = NEW.id AND w.family = 'bitcoin' AND w.network_id = NEW.network_id
          AND b.state IN ('ready','in_flight')
          AND (t.terms_version = 7 OR b.exception_transfer_id IS NOT NULL)
          AND (NEW.member_count = 1 OR
               (b.purpose = 'refund' AND b.exception_transfer_id IS NULL AND t.btc_allow_batch AND pn.supports_refund_batch))
        HAVING count(DISTINCT b.round_id) = NEW.member_count
           AND count(DISTINCT w.provider_asset_id) = 1
    ) THEN RAISE EXCEPTION 'invalid or incomplete Bitcoin spend plan'; END IF;
    RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER complete_bitcoin_plan AFTER INSERT ON bitcoin_spends
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_bitcoin_plan();

CREATE TABLE bitcoin_spend_receipts (
    spend_id uuid PRIMARY KEY,
    network_id uuid NOT NULL,
    tx_id chain_ref NOT NULL,
    miner_fee_sats asset_amount NOT NULL CHECK (miner_fee_sats > 0),
    FOREIGN KEY (spend_id, network_id) REFERENCES bitcoin_spends (id, network_id),
    UNIQUE (network_id, tx_id)
);

-- Ordinal 1 bears the odd satoshi. A single member always bears its full fee.
CREATE VIEW bitcoin_fee_allocations AS
SELECT m.submission_id, m.spend_id, m.ordinal, m.member_count, x.tx_id, x.miner_fee_sats,
       div(x.miner_fee_sats, m.member_count)
         + CASE WHEN m.ordinal = 1 THEN mod(x.miner_fee_sats, m.member_count)
                ELSE 0 END AS fee_sats
FROM bitcoin_spend_members m JOIN bitcoin_spend_receipts x USING (spend_id);

-- For maintenance include the confirmed consolidation cost exactly once.
CREATE VIEW bitcoin_deductions AS
SELECT f.*, f.fee_sats + CASE
       WHEN b.purpose = 'award_and_fees' AND b.secondary_wallet_id IS NULL THEN
           (SELECT a.fee_sats FROM payment_submissions c
            JOIN bitcoin_fee_allocations a ON a.submission_id = c.id
            WHERE c.round_id = b.round_id AND c.purpose = 'consolidate'
              AND c.state = 'verified')
       ELSE 0 END AS deduction_sats
FROM bitcoin_fee_allocations f JOIN payment_submissions b ON b.id = f.submission_id;

-- An accepted output can back exactly one logical submission, including across retries.
CREATE TABLE bitcoin_input_reservations (
    transfer_id bigint PRIMARY KEY REFERENCES finalized_transfers,
    submission_id uuid NOT NULL REFERENCES payment_submissions,
    reserved_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX bitcoin_submission_inputs ON bitcoin_input_reservations (submission_id);

CREATE VIEW bitcoin_spend_candidates AS
SELECT b.id AS submission_id, d.transfer_id, 'deposit' AS kind
FROM payment_submissions b
JOIN round_wallets w ON w.round_id = b.round_id
    AND w.wallet_id IN (b.wallet_id, b.secondary_wallet_id)
JOIN deposits d ON d.round_id = w.round_id AND d.seat = w.seat
JOIN finalized_transfers f ON f.id = d.transfer_id AND f.evidence_kind = 'btc_output'
WHERE b.exception_transfer_id IS NULL
UNION ALL
SELECT b.id, b.exception_transfer_id, 'deposit'
FROM payment_submissions b JOIN finalized_transfers f ON f.id = b.exception_transfer_id
WHERE b.purpose = 'refund' AND f.evidence_kind = 'btc_output'
UNION ALL
SELECT b.id, c.consolidation_transfer_id, 'consolidation'
FROM payment_submissions b JOIN payment_submissions c ON c.round_id = b.round_id
JOIN finalized_transfers f ON f.id = c.consolidation_transfer_id AND f.evidence_kind = 'btc_output'
WHERE b.purpose = 'award_and_fees' AND b.secondary_wallet_id IS NULL
  AND c.purpose = 'consolidate' AND c.state = 'verified';

CREATE FUNCTION reserve_bitcoin_input() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM 1 FROM payment_submissions b WHERE b.id = NEW.submission_id
        AND b.state IN ('ready','in_flight') FOR UPDATE;
    IF NOT FOUND OR NOT EXISTS (
        SELECT 1 FROM bitcoin_spend_candidates c
        WHERE c.submission_id = NEW.submission_id AND c.transfer_id = NEW.transfer_id
    ) THEN RAISE EXCEPTION 'unavailable Bitcoin input'; END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER reserve_bitcoin BEFORE INSERT ON bitcoin_input_reservations
    FOR EACH ROW EXECUTE FUNCTION reserve_bitcoin_input();
```

Reserve each accepted outpoint against its own submission and, for the final two-step payout, also reserve the confirmed consolidation outpoint. For a joint award reserve both accepted deposits. Keep reservations through approval, unknown status and all retries. Each batch member retains its claim even though the transaction consumes both inputs.

Record the same complete transaction in each member’s `spend_evidence`. Include an `inputs` array of `{"tx_id":"…","vout":0}` objects, the decoded outputs, plan reference, provider records and finality evidence. Encode `miner_fee_sats` as an integer string and require `change_sats = "0"`. Independently verify every previous output, script, output index, fee and confirmation depth.

In one database transaction insert the receipt, verify each submission, link all outputs, save available [expense evidence](#expenses-and-reconciliation) and advance the affected rounds. Sum actual fees from `bitcoin_spend_receipts`, per-refund charges from `bitcoin_fee_allocations.fee_sats` and net receipts from `payout_amounts`. Summing the repeated transaction total across members would overstate fees.

### Gross payout instructions

```sql
CREATE TABLE payouts (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    round_id       uuid NOT NULL,
    submission_id  uuid NOT NULL,
    kind           text NOT NULL CHECK (kind IN ('award','maintenance_fee','judge_fee','refund')),
    seat           seat_no,
    outcome_kind   text GENERATED ALWAYS AS
                   (CASE WHEN kind = 'refund' THEN 'refund' ELSE 'award' END) STORED,
    award_seat     smallint GENERATED ALWAYS AS
                   (CASE WHEN kind = 'award' THEN seat END) STORED,
    recipient      payment_address NOT NULL,
    amount_units   asset_amount NOT NULL CHECK (amount_units > 0),
    transfer_id    bigint UNIQUE REFERENCES finalized_transfers,
    skipped        boolean NOT NULL DEFAULT false CHECK (NOT skipped OR transfer_id IS NULL),
    state          text GENERATED ALWAYS AS
                   (CASE WHEN skipped THEN 'skipped' WHEN transfer_id IS NULL THEN 'pending' ELSE 'confirmed' END) STORED,
    FOREIGN KEY (round_id, submission_id) REFERENCES payment_submissions (round_id, id),
    UNIQUE NULLS NOT DISTINCT (round_id, kind, seat),
    FOREIGN KEY (round_id, outcome_kind) REFERENCES outcomes (round_id, kind),
    FOREIGN KEY (round_id, award_seat) REFERENCES outcomes (round_id, winning_seat),
    FOREIGN KEY (round_id, seat) REFERENCES deposits,
    CHECK ((kind IN ('maintenance_fee','judge_fee')) = (seat IS NULL))
);
```

### Transaction cost decisions

Use [the signed $4 policy](#transaction-cost-recovery) only for v8. The following function takes the original share (or the individual return amount) in base units. For a payout pass the verified consolidation's excess, including zero. A null carry on a payout means consolidation was permanently skipped. The database derives that distinction from the submission, never from a client field.

```sql
CREATE FUNCTION settlement_amounts(step text, units asset_amount, usd_per_asset exact_value,
                                   decimals integer, estimates numeric[], carry asset_amount DEFAULT NULL)
RETURNS TABLE (excess_units numeric, send_units numeric, treasury_units numeric,
               judge_units numeric, retained_units numeric)
LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE
    cost numeric;
    scaled numeric;
    available numeric := units;
BEGIN
    IF step IS NULL OR step NOT IN ('consolidate','payout','refund')
       OR units IS NULL OR units <= 0 OR usd_per_asset IS NULL OR usd_per_asset <= 0
       OR decimals IS NULL OR decimals NOT BETWEEN 0 AND 32767
       OR estimates IS NULL OR array_ndims(estimates) IS DISTINCT FROM 1
       OR (cardinality(estimates) <> 1 AND NOT (step = 'payout' AND cardinality(estimates) = 3))
       OR (step <> 'refund' AND units % 50 <> 0)
       OR (carry IS NOT NULL AND (step <> 'payout' OR carry >= units)) THEN
        RAISE EXCEPTION 'invalid settlement inputs';
    END IF;
    excess_units := 0;
    FOREACH cost IN ARRAY estimates LOOP
        IF cost IS NULL OR cost < 0 OR cost >= 'Infinity'::numeric THEN
            RAISE EXCEPTION 'invalid network cost';
        END IF;
        scaled := greatest(cost - 4, 0) * power(10::numeric, decimals);
        -- Exact ceiling even for a fractional base unit next to a large integer.
        excess_units := excess_units + div(scaled, usd_per_asset)
                        + CASE WHEN mod(scaled, usd_per_asset) > 0 THEN 1 ELSE 0 END;
    END LOOP;

    treasury_units := 0;
    judge_units := 0;
    retained_units := 0;
    IF step = 'payout' THEN
        IF carry IS NOT NULL THEN available := 2 * units; END IF;
        treasury_units := 3 * div(units, 50) + coalesce(carry, 0) + excess_units;
        judge_units := 2 * div(units, 50);
        send_units := available - treasury_units - judge_units;
    ELSE
        send_units := available - excess_units;
    END IF;
    IF send_units <= 0 THEN
        send_units := 0;
        treasury_units := 0;
        judge_units := 0;
        retained_units := available;
    ELSIF step = 'consolidate' THEN
        -- Move the full share. Collect this excess once in the treasury payout.
        send_units := units;
    ELSIF step = 'refund' THEN
        retained_units := excess_units;
    END IF;
    RETURN NEXT;
END $$;

CREATE TABLE settlement_cost_plans (
    submission_id uuid PRIMARY KEY REFERENCES payment_submissions,
    estimates_usd numeric[] NOT NULL,
    observed_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL CHECK (isfinite(expires_at) AND expires_at > observed_at),
    evidence_ref signed_text NOT NULL,
    -- All fields below are derived in the insert trigger.
    price_id bigint NOT NULL REFERENCES asset_prices,
    excess_units asset_amount NOT NULL,
    send_units asset_amount NOT NULL,
    treasury_units asset_amount NOT NULL,
    judge_units asset_amount NOT NULL,
    retained_units asset_amount NOT NULL,
    decided_at timestamptz NOT NULL
);
CREATE TRIGGER fixed_cost_plan BEFORE UPDATE OR DELETE ON settlement_cost_plans
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

-- Separate award, treasury and judge transfers share the award's frozen decision.
CREATE VIEW submission_costs AS
SELECT b.id AS member_id, p.*
FROM settlement_cost_plans p JOIN payment_submissions lead ON lead.id = p.submission_id
JOIN payment_submissions b ON b.round_id = lead.round_id
 AND (b.id = lead.id OR (lead.purpose = 'award' AND b.purpose IN ('maintenance_fee','judge_fee')));

CREATE FUNCTION freeze_settlement_cost() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    plan record;
    amounts record;
    step text;
    carry numeric;
BEGIN
    SELECT b.purpose, b.state, b.provider_ref, b.tx_id, b.fee_ready_at, b.fee_deadline_at,
           b.exception_transfer_id, r.id AS round_id, r.state AS phase, r.hold_reason,
           a.decimals, price.id AS price_id, price.price_usd, s.share_units,
           src.amount_units AS return_units, rp.circle_payout_batch,
           c.state AS consolidation, cp.excess_units AS prior_excess
    INTO STRICT plan
    FROM payment_submissions b JOIN rounds r ON r.id = b.round_id
    JOIN assets a ON a.id = r.asset_id
    JOIN rulesets s ON s.id = r.ruleset_id
    JOIN route_policies rp ON rp.id = r.route_policy_id
    JOIN denomination_eligibility e ON e.id = r.promotion_assessment_id
    JOIN asset_prices price ON price.id = e.input_price_id AND price.asset_id = r.asset_id
    LEFT JOIN round_terms t ON t.round_id = r.id
    LEFT JOIN round_receipts x ON x.transfer_id = b.exception_transfer_id
    LEFT JOIN payment_instructions i ON i.round_id = x.round_id AND i.seat = x.seat
    LEFT JOIN finalized_transfers src ON src.id = x.transfer_id AND src.asset_id = r.asset_id
    LEFT JOIN payment_submissions c ON c.round_id = r.id AND c.purpose = 'consolidate'
    LEFT JOIN settlement_cost_plans cp ON cp.submission_id = c.id
    WHERE b.id = NEW.submission_id AND a.family <> 'bitcoin'
      AND (CASE WHEN b.exception_transfer_id IS NULL THEN t.refund_policy
                ELSE i.refund_policy END) = 'excess_4usd_v1'
    FOR UPDATE OF r, b;

    NEW.decided_at := clock_timestamp();
    IF plan.state <> 'ready' OR plan.provider_ref IS NOT NULL OR plan.tx_id IS NOT NULL
       OR plan.hold_reason IS NOT NULL OR NEW.observed_at < plan.fee_ready_at
       OR NEW.observed_at > NEW.decided_at OR NEW.expires_at <= NEW.decided_at
       OR (plan.exception_transfer_id IS NULL AND plan.phase <>
           CASE WHEN plan.purpose = 'refund' THEN 'refunding' ELSE 'settling' END)
       OR plan.purpose NOT IN ('refund','consolidate','award','award_and_fees') THEN
        RAISE EXCEPTION 'cost decision requires ready work and fresh evidence';
    END IF;
    step := CASE WHEN plan.purpose IN ('award','award_and_fees') THEN 'payout' ELSE plan.purpose END;
    IF step = 'payout' THEN
        IF plan.consolidation = 'verified' AND plan.prior_excess IS NOT NULL THEN
            carry := plan.prior_excess;
        ELSIF plan.consolidation IS DISTINCT FROM 'skipped' THEN
            RAISE EXCEPTION 'resolve consolidation before pricing payouts';
        END IF;
        IF (plan.purpose = 'award_and_fees') <> plan.circle_payout_batch
           OR cardinality(NEW.estimates_usd) <> (CASE WHEN plan.circle_payout_batch THEN 1 ELSE 3 END)
           OR (SELECT count(*) FROM payouts WHERE round_id = plan.round_id AND state = 'pending') <> 3 THEN
            RAISE EXCEPTION 'estimate the complete pinned payout plan';
        END IF;
    END IF;
    SELECT * INTO STRICT amounts FROM settlement_amounts(step,
        CASE WHEN plan.exception_transfer_id IS NULL THEN plan.share_units ELSE plan.return_units END,
        plan.price_usd, plan.decimals, NEW.estimates_usd, carry);
    IF amounts.send_units = 0 AND NEW.decided_at < plan.fee_deadline_at THEN
        RAISE EXCEPTION 'wait until the signed fee deadline before permanently skipping';
    END IF;
    NEW.price_id := plan.price_id;
    NEW.excess_units := amounts.excess_units;
    NEW.send_units := amounts.send_units;
    NEW.treasury_units := amounts.treasury_units;
    NEW.judge_units := amounts.judge_units;
    NEW.retained_units := amounts.retained_units;
    RETURN NEW;
END $$;
CREATE TRIGGER derive_cost_plan BEFORE INSERT ON settlement_cost_plans
    FOR EACH ROW EXECUTE FUNCTION freeze_settlement_cost();
```

Lock the round first, then the relevant submissions and wallets in stable order. Validate the identity, authority, fees, evidence, expiry and spendable amounts in the handler. Insert one row for each consolidation or refund and one for the final payout plan. For three separate transactions use the award submission and estimates in award, maintenance, judge order. For a batch supply just its total. Persist the decision, event, disposition and any dispatch intent together. Read the existing plan on replay. A skipped operation gets no provider request, transfer reference or invented expense.

### Submission and payout checks

```sql
CREATE FUNCTION check_submission() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    uses_cost_policy boolean;
    planned_units numeric;
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NOT EXISTS (
            SELECT 1 FROM rounds r
            LEFT JOIN outcomes o ON o.round_id = r.id
            LEFT JOIN decisions d ON d.round_id = r.id
            LEFT JOIN round_terms t ON t.round_id = r.id
            LEFT JOIN round_receipts x ON x.transfer_id = NEW.exception_transfer_id
            LEFT JOIN payment_instructions i ON i.round_id = x.round_id AND i.seat = x.seat
            WHERE r.id = NEW.round_id
              AND NEW.fee_ready_at = CASE
                  WHEN x.transfer_id IS NOT NULL THEN x.classified_at
                  WHEN o.kind = 'award' THEN d.decided_at
                  WHEN r.funded_at IS NOT NULL THEN t.decide_by
                  ELSE o.recorded_at END
              AND NEW.fee_deadline_at = NEW.fee_ready_at + interval '1 second' * CASE
                  WHEN x.transfer_id IS NOT NULL THEN i.max_refund_delay_seconds
                  WHEN o.kind = 'award' THEN t.max_payout_delay_seconds
                  ELSE t.max_refund_delay_seconds END
        ) THEN RAISE EXCEPTION 'inconsistent payment deadline'; END IF;
    ELSIF (OLD.fee_ready_at, OLD.fee_deadline_at, OLD.fee_budget_usd) IS DISTINCT FROM
          (NEW.fee_ready_at, NEW.fee_deadline_at, NEW.fee_budget_usd)
          OR NEW.deferral_count < OLD.deferral_count
          OR (OLD.first_deferred_at IS NOT NULL AND
              OLD.first_deferred_at IS DISTINCT FROM NEW.first_deferred_at) THEN
        RAISE EXCEPTION 'immutable payment schedule or decreasing wait count';
    END IF;
    IF TG_OP = 'UPDATE' AND NEW.state IN ('in_flight','submitted','unknown','verified','skipped') THEN
        SELECT (CASE WHEN NEW.exception_transfer_id IS NULL THEN t.refund_policy
                     ELSE i.refund_policy END) = 'excess_4usd_v1', p.send_units
        INTO STRICT uses_cost_policy, planned_units
        FROM rounds r
        LEFT JOIN round_terms t ON t.round_id = r.id
        LEFT JOIN round_receipts x ON x.transfer_id = NEW.exception_transfer_id
        LEFT JOIN payment_instructions i ON i.round_id = r.id AND i.seat = x.seat
        LEFT JOIN submission_costs p ON p.member_id = NEW.id
        WHERE r.id = NEW.round_id;
        IF uses_cost_policy IS NULL OR uses_cost_policy <> (planned_units IS NOT NULL)
           OR (NEW.state = 'skipped') <> coalesce(planned_units = 0, false)
           OR (NEW.state = 'skipped' AND
               (OLD.state <> 'ready' OR OLD.provider_ref IS NOT NULL OR OLD.tx_id IS NOT NULL)) THEN
            RAISE EXCEPTION 'submission conflicts with signed cost decision';
        END IF;
    END IF;
    IF NEW.exception_transfer_id IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1 FROM round_receipts x
            JOIN resolved_instructions i ON i.round_id = x.round_id AND i.seat = x.seat
            JOIN finalized_transfers src ON src.id = x.transfer_id
            LEFT JOIN finalized_transfers dst ON dst.id = NEW.returned_transfer_id
            WHERE x.transfer_id = NEW.exception_transfer_id AND NOT x.is_credit
              AND x.round_id = NEW.round_id AND x.wallet_id = NEW.wallet_id
              AND i.wallet_id = x.wallet_id AND src.asset_id = i.asset_id
              AND NEW.secondary_wallet_id IS NULL AND NEW.purpose = 'refund'
              AND (src.evidence_kind = 'btc_output') = (i.confirmations IS NOT NULL)
              AND (i.confirmations IS NULL OR src.confirmations >= i.confirmations)
              AND NOT EXISTS (SELECT 1 FROM round_wallets rw
                  JOIN wallet_addresses a ON a.wallet_id = rw.wallet_id
                  WHERE rw.round_id = x.round_id AND a.address = i.refund_address)
              AND (NEW.state <> 'verified' OR
                  (dst.origin = 'payout' AND dst.tx_id = NEW.tx_id AND dst.asset_id = src.asset_id
                   AND dst.recipient = i.refund_address
                   AND dst.destination_token_account IS NOT DISTINCT FROM i.refund_token_account
                   AND dst.amount_units > 0
                   AND ((src.evidence_kind = 'btc_output' AND dst.confirmations >= i.confirmations
                         AND dst.amount_units = src.amount_units -
                             (SELECT deduction_sats FROM bitcoin_deductions WHERE submission_id = NEW.id))
                     OR (src.evidence_kind <> 'btc_output' AND dst.sender = i.deposit_address
                         AND dst.source_token_account IS NOT DISTINCT FROM i.deposit_token_account
                         AND dst.amount_units = coalesce(planned_units, src.amount_units)))
                   AND NOT EXISTS (SELECT 1 FROM payouts WHERE transfer_id = dst.id)))
        ) THEN RAISE EXCEPTION 'invalid independent return'; END IF;
        IF TG_OP = 'INSERT' THEN
            IF NEW.state <> 'ready' THEN RAISE EXCEPTION 'return must start ready'; END IF;
            RETURN NEW;
        END IF;
    END IF;
    IF TG_OP = 'INSERT' THEN
        IF NEW.state <> 'ready' OR NOT EXISTS (
            SELECT 1 FROM outcomes o JOIN rounds r ON r.id = o.round_id
            JOIN route_policies rp ON rp.id = r.route_policy_id
            JOIN round_wallets rw ON rw.round_id = o.round_id AND rw.wallet_id = NEW.wallet_id
            JOIN wallet_provisioning w ON w.wallet_id = rw.wallet_id
            JOIN network_families nf ON nf.family = w.family
            WHERE o.round_id = NEW.round_id AND r.finished_at IS NULL AND r.state <> 'finalizing'
              AND ((r.settlement_method = 'joint_spend' AND o.kind = 'award')
                   = (NEW.secondary_wallet_id IS NOT NULL))
              AND (
                (o.kind = 'refund' AND NEW.purpose = 'refund'
                 AND EXISTS (SELECT 1 FROM deposits d
                             WHERE d.round_id = o.round_id AND d.seat = rw.seat))
                OR (o.kind = 'award' AND (
                    (NEW.purpose = 'consolidate' AND rw.seat = 2)
                    OR (rw.seat = 1 AND (
                        ((nf.spend_model = 'utxo' OR rp.circle_payout_batch)
                         AND NEW.purpose = 'award_and_fees')
                        OR (nf.spend_model = 'account' AND NOT rp.circle_payout_batch AND NEW.purpose IN
                            ('award','maintenance_fee','judge_fee')))))))
        ) THEN RAISE EXCEPTION 'invalid submission purpose or source wallet'; END IF;
        RETURN NEW;
    END IF;

    IF OLD.state IN ('verified','skipped') OR
       (OLD.id, OLD.round_id, OLD.wallet_id, OLD.secondary_wallet_id, OLD.purpose, OLD.exception_transfer_id) IS DISTINCT FROM
       (NEW.id, NEW.round_id, NEW.wallet_id, NEW.secondary_wallet_id, NEW.purpose, NEW.exception_transfer_id) THEN
        RAISE EXCEPTION 'immutable submission or verified spend';
    END IF;
    IF NEW.state IN ('in_flight','submitted','verified') THEN
        IF NOT EXISTS (SELECT 1 FROM rounds r WHERE r.id = NEW.round_id
                       AND (NEW.exception_transfer_id IS NOT NULL OR r.state = CASE WHEN NEW.purpose = 'refund'
                                          THEN 'refunding' ELSE 'settling' END)
                       AND (r.hold_reason IS NULL OR NEW.state = 'verified')) THEN
            RAISE EXCEPTION 'outside settlement phase';
        END IF;
        IF NEW.secondary_wallet_id IS NULL AND NEW.purpose NOT IN ('refund','consolidate') AND NOT EXISTS (
            SELECT 1 FROM payment_submissions c WHERE c.round_id = NEW.round_id
              AND c.purpose = 'consolidate' AND c.state IN ('verified','skipped')
        ) THEN RAISE EXCEPTION 'resolve consolidation before paying'; END IF;
    END IF;
    IF NEW.state = 'verified' AND EXISTS (
        SELECT 1 FROM wallet_provisioning w
        WHERE w.wallet_id = NEW.wallet_id AND w.family = 'bitcoin'
    ) AND NOT EXISTS (
        SELECT 1 FROM bitcoin_deductions x
        LEFT JOIN round_terms t ON t.round_id = NEW.round_id
        LEFT JOIN round_receipts rc ON rc.transfer_id = NEW.exception_transfer_id
        LEFT JOIN payment_instructions pref ON pref.round_id = rc.round_id AND pref.seat = rc.seat
        JOIN bitcoin_spend_members m ON m.spend_id = x.spend_id
        JOIN bitcoin_input_reservations i ON i.submission_id = m.submission_id
        JOIN bitcoin_spend_candidates c ON c.submission_id = i.submission_id
            AND c.transfer_id = i.transfer_id
        JOIN finalized_transfers f ON f.id = i.transfer_id
        WHERE x.submission_id = NEW.id AND x.tx_id = NEW.tx_id
          AND x.miner_fee_sats = (NEW.spend_evidence->>'miner_fee_sats')::asset_amount
          AND NEW.spend_evidence->>'change_sats' = '0'
          AND x.deduction_sats <= CASE NEW.purpose
              WHEN 'refund' THEN coalesce(pref.btc_refund_cap_sats, t.btc_refund_cap_sats)
              WHEN 'consolidate' THEN t.btc_award_cap_sats - 1
              ELSE t.btc_award_cap_sats END
        GROUP BY x.member_count
        HAVING count(*) = jsonb_array_length(NEW.spend_evidence->'inputs')
           AND bool_and(NEW.spend_evidence->'inputs' @> jsonb_build_array(
               jsonb_build_object('tx_id', f.tx_id, 'vout', f.event_index)))
           AND count(*) FILTER (WHERE c.kind = 'deposit') =
               CASE WHEN NEW.secondary_wallet_id IS NULL THEN x.member_count ELSE 2 END
           AND count(*) FILTER (WHERE c.kind = 'consolidation') =
               CASE WHEN NEW.purpose = 'award_and_fees'
                    AND NEW.secondary_wallet_id IS NULL THEN 1 ELSE 0 END
    ) THEN RAISE EXCEPTION 'invalid Bitcoin inputs, miner fee or cap'; END IF;
    IF NEW.secondary_wallet_id IS NOT NULL AND NEW.state = 'verified' AND
       (SELECT count(*) FROM deposits d
        JOIN finalized_transfers f ON f.id = d.transfer_id
        WHERE d.round_id = NEW.round_id
          AND NEW.spend_evidence->'inputs' @> jsonb_build_array(
              jsonb_build_object('tx_id', f.tx_id, 'vout', f.event_index))) <> 2 THEN
        RAISE EXCEPTION 'joint spend requires both accepted outpoints';
    END IF;
    IF NEW.purpose = 'consolidate' AND NEW.state = 'verified' AND NOT EXISTS (
        SELECT 1 FROM rounds r
        JOIN rulesets s ON s.id = r.ruleset_id
        JOIN round_terms t ON t.round_id = r.id
        JOIN assets a ON a.id = r.asset_id
        JOIN network_families nf ON nf.family = a.family
        JOIN wallet_addresses src ON src.wallet_id = NEW.wallet_id
        JOIN round_wallets rw ON rw.round_id = r.id AND rw.seat = 1
        JOIN wallet_addresses dst ON dst.wallet_id = rw.wallet_id
        JOIN finalized_transfers f ON f.id = NEW.consolidation_transfer_id
        WHERE r.id = NEW.round_id AND f.asset_id = r.asset_id
          AND f.origin = 'consolidation' AND f.tx_id = NEW.tx_id
          AND f.amount_units = s.share_units - CASE WHEN a.family = 'bitcoin'
              THEN (SELECT fee_sats FROM bitcoin_fee_allocations WHERE submission_id = NEW.id)
              ELSE 0 END
          AND f.recipient = dst.address
          AND f.destination_token_account IS NOT DISTINCT FROM dst.token_account
          AND (t.confirmations IS NULL OR f.confirmations >= t.confirmations)
          AND (nf.spend_model = 'utxo'
               OR (f.sender = src.address
                   AND f.source_token_account IS NOT DISTINCT FROM src.token_account))
          AND NOT EXISTS (SELECT 1 FROM deposits d WHERE d.transfer_id = f.id)
    ) THEN RAISE EXCEPTION 'invalid consolidation evidence'; END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER valid_submission BEFORE INSERT OR UPDATE ON payment_submissions
    FOR EACH ROW EXECUTE FUNCTION check_submission();
CREATE TRIGGER retain_submission BEFORE DELETE ON payment_submissions
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

```

Keep `payouts.amount_units` equal to the signed **gross** allocation. For v8 verify the exact planned amount by role. Preserve the original v7 account amounts and Bitcoin deduction rules. Expose net amounts, deductions, recoveries and skipped status through `payout_amounts`. Skipped rows have zero sent and no transfer evidence.

A submission is a retryable instruction. For the default award path, `consolidate` is a separate operation with one finalized internal transfer and no payout row. Select it first. Exclude dependent work from the due queue until verified consolidation or its permanent skip. Each credited seat refund has one submission and no consolidation. A Bitcoin refund batch shares a physical transaction across two such submissions. A joint award names wallet 1 in `wallet_id` and wallet 2 in `secondary_wallet_id`. The latter is null for all other submissions.

For an independent return `exception_transfer_id` replaces the pool outcome as the source of authority. This is the only submission path without an outcome. Never insert a corresponding pool payout. Require the correct seat's signed preference and unique incoming movement. Reconcile the gross liability to the confirmed return plus any retained units, or to one permanent assignment with no outgoing movement. Keep unsupported cases in `return_reviews`. Route all confirmation writes through one handler that locks the parent and the finalized evidence, then checks for reuse across submissions and payouts. Both `verified` and `skipped` results are immutable. Use the resolution view for end-to-end audits. Monitor unclassified scanner observations separately.

An `award_and_fees` submission links three payouts to distinct Bitcoin output indexes or [Circle payout batch](#circle-payout-batch) log indexes. Other account routes use separate `award`, `maintenance_fee` and `judge_fee` submissions. Even for an internal judge, keep the two transfers distinct. For SPL, verify each destination ATA against the signed owner, mint and program. Dispatch only the complete, committed set. Never edit a verified submission.

```sql
CREATE FUNCTION check_payout() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND
       (OLD.transfer_id IS NOT NULL OR OLD.skipped OR
        (OLD.id, OLD.round_id, OLD.submission_id, OLD.kind, OLD.seat,
         OLD.recipient, OLD.amount_units) IS DISTINCT FROM
        (NEW.id, NEW.round_id, NEW.submission_id, NEW.kind, NEW.seat,
         NEW.recipient, NEW.amount_units)) THEN
        RAISE EXCEPTION 'immutable payout';
    END IF;
    IF NOT EXISTS (
        SELECT 1
        FROM rounds r
        JOIN ruleset_amounts s ON s.id = r.ruleset_id
        JOIN round_terms t ON t.round_id = r.id
        JOIN route_policies rp ON rp.id = r.route_policy_id
        JOIN payment_submissions b ON b.round_id = r.id AND b.id = NEW.submission_id
        LEFT JOIN submission_costs cp ON cp.member_id = b.id
        JOIN wallet_provisioning w ON w.wallet_id = b.wallet_id
        JOIN network_families nf ON nf.family = w.family
        LEFT JOIN payment_instructions i ON i.round_id = r.id AND i.seat = NEW.seat
        LEFT JOIN finalized_transfers f ON f.id = NEW.transfer_id
        WHERE r.id = NEW.round_id AND r.finished_at IS NULL AND r.state <> 'finalizing'
          AND b.exception_transfer_id IS NULL
          AND NEW.skipped = (b.state = 'skipped')
          AND (NEW.kind <> 'refund' OR EXISTS (
              SELECT 1 FROM round_wallets rw WHERE rw.round_id = r.id
                AND rw.seat = NEW.seat AND rw.wallet_id = b.wallet_id))
          AND NOT EXISTS (SELECT 1 FROM payment_submissions x WHERE x.returned_transfer_id = NEW.transfer_id)
          AND b.purpose = CASE WHEN NEW.kind = 'refund' THEN 'refund'
                               WHEN nf.spend_model = 'utxo' OR rp.circle_payout_batch THEN 'award_and_fees'
                               ELSE NEW.kind END
          AND NEW.recipient = CASE NEW.kind
              WHEN 'maintenance_fee' THEN s.fee_recipient
              WHEN 'judge_fee' THEN t.judge_payout_address
              WHEN 'refund' THEN i.refund_address
              WHEN 'award' THEN i.award_address END
          AND NEW.amount_units = CASE NEW.kind
              WHEN 'refund' THEN s.share_units
              WHEN 'award' THEN s.award_units
              WHEN 'maintenance_fee' THEN s.maintenance_fee_units
              WHEN 'judge_fee' THEN s.judge_fee_units END
          AND (NEW.transfer_id IS NULL OR
              (b.state = 'verified' AND f.tx_id = b.tx_id
               AND f.asset_id = r.asset_id AND f.recipient = NEW.recipient
               AND f.origin = 'payout'
               AND f.amount_units = CASE
                   WHEN t.terms_version = 8 THEN CASE NEW.kind
                       WHEN 'maintenance_fee' THEN cp.treasury_units
                       WHEN 'judge_fee' THEN cp.judge_units
                       ELSE cp.send_units END
                   WHEN w.family = 'bitcoin' AND NEW.kind IN ('refund','maintenance_fee')
                   THEN NEW.amount_units - (SELECT deduction_sats FROM bitcoin_deductions
                                            WHERE submission_id = b.id)
                   ELSE NEW.amount_units END
               AND f.destination_token_account IS NOT DISTINCT FROM
                   (CASE NEW.kind WHEN 'maintenance_fee' THEN t.fee_token_account
                                  WHEN 'judge_fee' THEN t.judge_token_account
                                  WHEN 'refund' THEN i.refund_token_account
                                  WHEN 'award' THEN i.award_token_account END)
               AND (t.confirmations IS NULL OR f.confirmations >= t.confirmations)
               AND (nf.spend_model = 'utxo'
                 OR EXISTS (SELECT 1 FROM wallet_addresses d
                            WHERE d.wallet_id = b.wallet_id
                              AND d.address = f.sender
                              AND d.token_account IS NOT DISTINCT FROM f.source_token_account))))
    ) THEN
        RAISE EXCEPTION 'payout conflicts with agreement or evidence';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER valid_payout BEFORE INSERT OR UPDATE ON payouts
    FOR EACH ROW EXECUTE FUNCTION check_payout();
CREATE TRIGGER retain_payout BEFORE DELETE ON payouts
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

CREATE FUNCTION skip_unpayable_step() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE payment_submissions SET state = 'skipped'
    WHERE id IN (SELECT member_id FROM submission_costs WHERE submission_id = NEW.submission_id);
    UPDATE payouts SET skipped = true
    WHERE submission_id IN (SELECT member_id FROM submission_costs WHERE submission_id = NEW.submission_id);
    RETURN NULL;
END $$;
CREATE TRIGGER resolve_cost_skip AFTER INSERT ON settlement_cost_plans
    FOR EACH ROW WHEN (NEW.send_units = 0) EXECUTE FUNCTION skip_unpayable_step();

-- Link all three movements in the same commit that verifies the grouped spend.
CREATE FUNCTION check_grouped_payouts() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF (SELECT count(*) FROM payouts p
        WHERE p.round_id = NEW.round_id AND p.submission_id = NEW.id
          AND p.state = 'confirmed') <> 3 THEN
        RAISE EXCEPTION 'incomplete award and fees';
    END IF;
    RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER complete_grouped_payouts AFTER UPDATE ON payment_submissions
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
    WHEN (NEW.purpose = 'award_and_fees' AND NEW.state = 'verified')
    EXECUTE FUNCTION check_grouped_payouts();

CREATE VIEW payout_amounts AS
SELECT p.id AS payout_id, p.round_id, p.submission_id, p.kind, p.state,
       p.amount_units AS gross_units,
       CASE WHEN p.state = 'confirmed' THEN greatest(p.amount_units - f.amount_units, 0) END AS deducted_units,
       CASE WHEN p.skipped THEN 0 ELSE f.amount_units END AS net_units, f.tx_id, f.event_index,
       CASE WHEN p.state = 'confirmed' AND p.kind = 'maintenance_fee'
            THEN greatest(f.amount_units - p.amount_units, 0) END AS recovery_units,
       p.seat
FROM payouts p LEFT JOIN finalized_transfers f ON f.id = p.transfer_id;

-- Count a retained balance once per decision, even for a three-transfer payout.
CREATE VIEW retained_platform_balances AS
SELECT b.round_id, b.wallet_id, r.asset_id, b.id AS submission_id, b.exception_transfer_id,
       CASE WHEN b.state = 'skipped' THEN 'skipped' ELSE 'refund_recovery' END AS reason,
       p.retained_units
FROM settlement_cost_plans p JOIN payment_submissions b ON b.id = p.submission_id
JOIN rounds r ON r.id = b.round_id
WHERE p.retained_units > 0 AND b.state IN ('verified','skipped');

CREATE VIEW round_fund_resolutions AS
SELECT x.round_id, x.seat, x.wallet_id, x.transfer_id, f.asset_id, f.amount_units,
       x.classified_at, x.is_credit,
       CASE WHEN p.skipped OR b.state = 'skipped'
                 OR (x.is_credit AND o.kind = 'award' AND EXISTS (
                    SELECT 1 FROM payment_submissions u WHERE u.round_id = r.id AND u.state = 'skipped'
                      AND (u.purpose IN ('award','award_and_fees')
                           OR (u.purpose = 'consolidate' AND x.wallet_id = u.wallet_id))))
                 THEN 'assigned_to_platform'
            WHEN x.is_credit AND o.kind = 'award' AND r.state IN ('finalizing','completed','settled_with_skips') THEN 'awarded'
            WHEN coalesce(p.transfer_id, b.returned_transfer_id) IS NOT NULL THEN 'refunded'
            WHEN x.is_credit AND o.kind = 'award' THEN 'settling'
            WHEN x.is_credit AND o.kind IS NULL THEN 'awaiting_outcome'
            ELSE 'return_pending' END AS resolution,
       coalesce(p.transfer_id, b.returned_transfer_id) AS refund_transfer_id
FROM round_receipts x JOIN rounds r ON r.id = x.round_id
JOIN finalized_transfers f ON f.id = x.transfer_id
LEFT JOIN outcomes o ON o.round_id = x.round_id
LEFT JOIN payouts p ON x.is_credit AND p.round_id = x.round_id
    AND p.seat = x.seat AND p.kind = 'refund'
LEFT JOIN payment_submissions b ON b.exception_transfer_id = x.transfer_id;

-- Validate a whole transaction at commit, including both members of a refund pair.
CREATE FUNCTION check_bitcoin_receipt() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    members integer;
    verified_members integer;
    expected_outputs integer;
    depth integer;
    inputs_total numeric;
BEGIN
    SELECT s.member_count INTO STRICT members FROM bitcoin_spends s WHERE s.id = NEW.spend_id;
    SELECT count(*), max(coalesce(i.confirmations, t.confirmations)) INTO verified_members, depth
    FROM bitcoin_spend_members m JOIN payment_submissions b ON b.id = m.submission_id
    LEFT JOIN round_terms t ON t.round_id = b.round_id
    LEFT JOIN round_receipts rc ON rc.transfer_id = b.exception_transfer_id
    LEFT JOIN payment_instructions i ON i.round_id = rc.round_id AND i.seat = rc.seat
    WHERE m.spend_id = NEW.spend_id AND b.state = 'verified' AND b.tx_id = NEW.tx_id
      AND (b.purpose = 'consolidate' OR b.returned_transfer_id IS NOT NULL OR
           (SELECT count(*) FROM payouts p
            WHERE p.submission_id = b.id AND p.state = 'confirmed')
            = CASE WHEN b.purpose = 'refund' THEN 1 ELSE 3 END);
    IF verified_members <> members THEN RAISE EXCEPTION 'incomplete Bitcoin settlement'; END IF;

    SELECT sum(f.amount_units) INTO inputs_total
    FROM bitcoin_spend_members m
    JOIN bitcoin_input_reservations i ON i.submission_id = m.submission_id
    JOIN finalized_transfers f ON f.id = i.transfer_id
    WHERE m.spend_id = NEW.spend_id;
    SELECT sum(CASE WHEN b.purpose = 'award_and_fees' THEN 3 ELSE 1 END) INTO expected_outputs
    FROM bitcoin_spend_members m JOIN payment_submissions b ON b.id = m.submission_id
    WHERE m.spend_id = NEW.spend_id;
    IF NOT EXISTS (
        SELECT 1 FROM finalized_transfers f
        WHERE f.network_id = NEW.network_id AND f.tx_id = NEW.tx_id
          AND f.evidence_kind = 'btc_output'
        HAVING count(*) = expected_outputs AND min(f.confirmations) >= depth
           AND sum(f.amount_units) + NEW.miner_fee_sats = inputs_total
    ) THEN RAISE EXCEPTION 'Bitcoin outputs, confirmations or fee mismatch'; END IF;
    RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER complete_bitcoin_receipt AFTER INSERT ON bitcoin_spend_receipts
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_bitcoin_receipt();
```

[Schema index](#13-postgresql-schema) · [Contents](#contents)

### Treasury inventory and conversion orders

Treasury accounts can hold multiple assets. Keep a distinct, verified network account registry with its own signer policy. A receiving address must match the immutable ruleset fee recipient. The signing service enforces disjoint accounts and checks token accounts where required. Never reuse a collection wallet as a treasury wallet.

```sql
CREATE TABLE treasury_wallets (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    network_id uuid NOT NULL REFERENCES networks,
    provider_id uuid NOT NULL REFERENCES providers,
    provider_ref signed_text NOT NULL,
    address payment_address NOT NULL,
    enabled boolean NOT NULL DEFAULT false,
    UNIQUE (network_id, address),
    UNIQUE (provider_id, provider_ref),
    UNIQUE (id, network_id)
);
CREATE TRIGGER fixed_treasury_wallet BEFORE UPDATE ON treasury_wallets
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity('enabled');

CREATE TABLE treasury_receipts (
    payout_id uuid PRIMARY KEY REFERENCES payouts,
    transfer_id bigint NOT NULL UNIQUE REFERENCES finalized_transfers,
    wallet_id uuid NOT NULL,
    network_id uuid NOT NULL,
    asset_id uuid NOT NULL,
    target_asset_id uuid NOT NULL,
    units asset_amount NOT NULL CHECK (units > 0),
    received_at timestamptz NOT NULL,
    FOREIGN KEY (wallet_id, network_id) REFERENCES treasury_wallets (id, network_id),
    FOREIGN KEY (asset_id, network_id) REFERENCES assets (id, network_id),
    FOREIGN KEY (target_asset_id, network_id) REFERENCES assets (id, network_id)
);
CREATE INDEX treasury_fifo ON treasury_receipts
    (wallet_id, asset_id, target_asset_id, received_at, payout_id);

CREATE FUNCTION check_receipt() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM payouts p JOIN rounds r ON r.id = p.round_id
        JOIN finalized_transfers f ON f.id = p.transfer_id
        JOIN route_policies rp ON rp.id = r.route_policy_id
        JOIN treasury_policies tp ON tp.id = rp.treasury_policy_id
        JOIN treasury_wallets w ON w.id = NEW.wallet_id AND w.network_id = tp.network_id
        WHERE p.id = NEW.payout_id AND p.state = 'confirmed' AND p.kind = 'maintenance_fee'
          AND r.state IN ('completed','settled_with_skips') AND p.recipient = w.address AND r.asset_id = NEW.asset_id
          AND p.transfer_id = NEW.transfer_id AND f.amount_units = NEW.units
          AND tp.target_asset_id = NEW.target_asset_id
          AND NEW.received_at = coalesce(f.block_time, f.recorded_at)
    ) THEN RAISE EXCEPTION 'invalid treasury receipt'; END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER earned_receipt BEFORE INSERT ON treasury_receipts
    FOR EACH ROW EXECUTE FUNCTION check_receipt();

CREATE TABLE treasury_conversions (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    wallet_id uuid NOT NULL,
    network_id uuid NOT NULL,
    asset_id uuid NOT NULL,
    target_asset_id uuid NOT NULL,
    input_units asset_amount NOT NULL CHECK (input_units > 0),
    execution_strategy text NOT NULL CHECK (execution_strategy IN
        ('circle_sponsored','zerox_gasless','treasury_funded','solana_managed')),
    minimum_units asset_amount CHECK (minimum_units > 0),
    quote_id uuid REFERENCES exchange_quotes,
    deadline timestamptz,
    state text NOT NULL DEFAULT 'reserved' CHECK (state IN
        ('reserved','approving','submitting','unknown','confirmed','released')),
    actual_units asset_amount,
    evidence jsonb,
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    closed_at timestamptz,
    generation bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    lease_until timestamptz,
    next_attempt_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    FOREIGN KEY (wallet_id, network_id) REFERENCES treasury_wallets (id, network_id),
    FOREIGN KEY (asset_id, network_id) REFERENCES assets (id, network_id),
    FOREIGN KEY (target_asset_id, network_id) REFERENCES assets (id, network_id),
    CHECK (asset_id <> target_asset_id),
    CHECK (state NOT IN ('submitting','confirmed') OR
        (quote_id IS NOT NULL AND deadline IS NOT NULL AND minimum_units IS NOT NULL)),
    CHECK ((state = 'confirmed') = (actual_units IS NOT NULL)),
    CHECK (actual_units >= minimum_units),
    CHECK ((state IN ('confirmed','released')) = (closed_at IS NOT NULL)),
    CHECK (closed_at IS NULL OR (evidence IS NOT NULL AND closed_at >= created_at))
);
CREATE INDEX due_conversions ON treasury_conversions (next_attempt_at, id)
    WHERE state NOT IN ('confirmed','released');

CREATE TABLE treasury_allocations (
    conversion_id uuid NOT NULL REFERENCES treasury_conversions,
    payout_id uuid NOT NULL REFERENCES treasury_receipts,
    units asset_amount NOT NULL CHECK (units > 0),
    PRIMARY KEY (conversion_id, payout_id)
);
CREATE INDEX allocated_receipts ON treasury_allocations (payout_id, conversion_id);

CREATE TABLE treasury_operations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    conversion_id uuid NOT NULL REFERENCES treasury_conversions,
    kind text NOT NULL CHECK (kind IN ('approval','swap','revoke')),
    request_ref signed_text NOT NULL,
    provider_ref text,
    state text NOT NULL CHECK (state IN ('ready','in_flight','unknown','submitted','verified','failed')),
    tx_id chain_ref,
    evidence jsonb,
    UNIQUE (conversion_id, kind),
    CHECK (state <> 'verified' OR (tx_id IS NOT NULL AND evidence IS NOT NULL))
);

CREATE TABLE conversion_results (
    conversion_id uuid NOT NULL,
    payout_id uuid NOT NULL,
    output_units asset_amount NOT NULL,
    proceeds_usd exact_value CHECK (proceeds_usd >= 0),
    outside_cost_usd exact_value CHECK (outside_cost_usd >= 0),
    valued_at timestamptz,
    PRIMARY KEY (conversion_id, payout_id),
    FOREIGN KEY (conversion_id, payout_id) REFERENCES treasury_allocations
);
CREATE FUNCTION check_allocation() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    receipt treasury_receipts%ROWTYPE;
    used numeric;
BEGIN
    SELECT * INTO STRICT receipt FROM treasury_receipts WHERE payout_id = NEW.payout_id FOR UPDATE;
    IF NOT EXISTS (
        SELECT 1 FROM treasury_conversions c
        WHERE c.id = NEW.conversion_id AND c.state = 'reserved'
          AND c.wallet_id = receipt.wallet_id AND c.asset_id = receipt.asset_id
          AND c.target_asset_id = receipt.target_asset_id
    ) THEN RAISE EXCEPTION 'incompatible allocation'; END IF;
    SELECT coalesce(sum(a.units), 0) INTO used
    FROM treasury_allocations a JOIN treasury_conversions c ON c.id = a.conversion_id
    WHERE a.payout_id = NEW.payout_id AND c.state <> 'released';
    IF used + NEW.units > receipt.units THEN RAISE EXCEPTION 'receipt already allocated'; END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER valid_allocation BEFORE INSERT ON treasury_allocations
    FOR EACH ROW EXECUTE FUNCTION check_allocation();

CREATE FUNCTION require_allocation_total() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    cid uuid;
BEGIN
    IF TG_TABLE_NAME = 'treasury_allocations' THEN cid := NEW.conversion_id;
    ELSE cid := NEW.id; END IF;
    IF (SELECT sum(units) FROM treasury_allocations WHERE conversion_id = cid)
       IS DISTINCT FROM (SELECT input_units FROM treasury_conversions WHERE id = cid) THEN
        RAISE EXCEPTION 'incomplete conversion allocations';
    END IF;
    RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER funded_batch AFTER INSERT ON treasury_conversions
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION require_allocation_total();
CREATE CONSTRAINT TRIGGER bounded_batch AFTER INSERT ON treasury_allocations
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION require_allocation_total();

CREATE FUNCTION check_conversion() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.state <> 'reserved' THEN RAISE EXCEPTION 'reserve first'; END IF;
        RETURN NEW;
    END IF;
    IF OLD.state IN ('confirmed','released') OR
       (NEW.id, NEW.wallet_id, NEW.asset_id, NEW.target_asset_id, NEW.network_id,
        NEW.execution_strategy, NEW.input_units, NEW.created_at) IS DISTINCT FROM
       (OLD.id, OLD.wallet_id, OLD.asset_id, OLD.target_asset_id, OLD.network_id,
        OLD.execution_strategy, OLD.input_units, OLD.created_at) THEN RAISE EXCEPTION 'immutable order'; END IF;
    IF NEW.state = 'submitting' AND OLD.state <> 'submitting' AND NOT EXISTS (
        SELECT 1 FROM exchange_quotes q WHERE q.id = NEW.quote_id AND q.request_kind = 'quote'
          AND q.liquidity_available AND q.simulation_complete
          AND q.sell_asset_id = NEW.asset_id AND q.buy_asset_id = NEW.target_asset_id
          AND q.sell_units = NEW.input_units AND q.min_units = NEW.minimum_units
          AND q.quoted_at >= NEW.created_at AND q.quoted_at <= clock_timestamp()
          AND q.expires_at >= NEW.deadline AND NEW.deadline > clock_timestamp()
    ) THEN RAISE EXCEPTION 'missing current execution quote'; END IF;
    IF OLD.state IN ('submitting','unknown') AND OLD.quote_id IS NOT NULL AND
       (NEW.quote_id, NEW.minimum_units, NEW.deadline) IS DISTINCT FROM
       (OLD.quote_id, OLD.minimum_units, OLD.deadline) THEN
        RAISE EXCEPTION 'cannot replace an unresolved trade';
    END IF;
    IF NEW.state = 'released' AND EXISTS (
        SELECT 1 FROM treasury_operations o WHERE o.conversion_id = NEW.id
          AND (o.state IN ('in_flight','unknown','submitted')
               OR (o.kind = 'swap' AND o.state = 'verified'))
    ) THEN RAISE EXCEPTION 'inventory may already have been spent'; END IF;
    IF NEW.state = 'confirmed' AND (
        OLD.state NOT IN ('submitting','unknown') OR OLD.quote_id IS NULL
        OR NOT EXISTS (SELECT 1 FROM treasury_operations o WHERE o.conversion_id = NEW.id
                    AND o.kind = 'swap' AND o.state = 'verified')
        OR EXISTS (SELECT 1 FROM treasury_allocations a LEFT JOIN conversion_results x
                   USING (conversion_id, payout_id)
                   WHERE a.conversion_id = NEW.id AND x.payout_id IS NULL)
        OR (SELECT sum(output_units) FROM conversion_results WHERE conversion_id = NEW.id)
           IS DISTINCT FROM NEW.actual_units
    ) THEN RAISE EXCEPTION 'unverified sale or incomplete proceeds'; END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER valid_order BEFORE INSERT OR UPDATE ON treasury_conversions
    FOR EACH ROW EXECUTE FUNCTION check_conversion();
```

Serialize selection on receipt IDs before inserting allocations, then perform the second read and reserve in the same transaction. Lock the order before changing any operation. For a Gasless swap retain the signed payload reference in `request_ref`, the trade hash in `provider_ref` and the chain transaction in `tx_id`. Keep inputs and operation request references immutable. Require the worker to validate state transitions, generation, actual allowance, committed quote and decoded evidence. Keep the original request even when its deadline passes. An expired quote stops **new dispatch**. It cannot undo a previously submitted swap. Link operation expenses once and split finalized output before setting `confirmed` in the same commit. When an operation definitively fails, close and release the order only after resolving its effects. A later attempt uses a new order. Forbid deletes of orders and operations and restrict valuation backfills to previously unknown fields.

### Broadcast attempts

The launch schema installs this empty table for future use. Managed workers use durable provider references and have no write access to the journal. Once enabled, keep one journal per logical [application broadcast](#application-broadcasts), including preparatory operating transfers and treasury approvals. Each attempt has exactly one parent. The parent's existing lease and generation fence the worker. Record setup as an operating transfer. A signing API call by itself never completes the parent.

```sql
CREATE TABLE broadcast_attempts (
    payment_id uuid REFERENCES payment_submissions,
    operating_id uuid REFERENCES operating_transfers,
    treasury_id uuid REFERENCES treasury_operations,
    CHECK (num_nonnulls(payment_id, operating_id, treasury_id) = 1),
    operation_kind text GENERATED ALWAYS AS
        (CASE WHEN payment_id IS NOT NULL THEN 'payment'
              WHEN operating_id IS NOT NULL THEN 'operating' ELSE 'treasury' END) STORED,
    operation_id uuid GENERATED ALWAYS AS (coalesce(payment_id, operating_id, treasury_id)) STORED,
    attempt integer NOT NULL CHECK (attempt > 0),
    network_id uuid NOT NULL REFERENCES networks,
    execution_profile signed_text NOT NULL,
    sender payment_address NOT NULL,
    key_ref signed_text NOT NULL,
    nonce asset_amount NOT NULL,
    unsigned_ref signed_text NOT NULL,
    validity jsonb NOT NULL CHECK (jsonb_typeof(validity) = 'object'),
    signed_ref signed_text,
    tx_id chain_ref,
    state text NOT NULL CHECK (state IN
        ('prepared','signed','unknown','submitted','finalized','ineffective')),
    resolution_ref signed_text,
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (operation_kind, operation_id, attempt),
    UNIQUE (network_id, tx_id),
    CHECK ((signed_ref IS NULL) = (tx_id IS NULL)),
    CHECK (state = 'ineffective' OR ((state = 'prepared') = (tx_id IS NULL))),
    CHECK ((state IN ('finalized','ineffective')) = (resolution_ref IS NOT NULL))
);
CREATE UNIQUE INDEX one_effective_attempt ON broadcast_attempts (operation_kind, operation_id)
    WHERE state <> 'ineffective';
CREATE UNIQUE INDEX one_active_nonce ON broadcast_attempts (network_id, sender, key_ref, nonce)
    WHERE state <> 'ineffective';
CREATE TRIGGER retain_attempt BEFORE DELETE ON broadcast_attempts
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();
```

Only the transaction worker can append or advance attempts. Under the parent lock verify the network, profile, wallet, access key, destination, amount and operation against the pinned intent. Serialize nonce allocation under a stable sender and key identity shared by all workers. Keep immutable payload references, validity data and transaction IDs once assigned. Use a stable signing request ID per attempt. Preserve all earlier records and observations in the audit trail.

Commit `prepared` before signing, then `signed` with the returned material before sending. Treat a crash after that commit as a possible broadcast. Advance to `submitted` or `unknown`, then reconcile to `finalized` only with verified effects. Only a documented proof of no possible effect permits `ineffective` and a subsequent attempt. A timeout does not qualify. For EVM a nonce can remain usable indefinitely. For NEAR check both transaction validity and outstanding receipts. Hold any partial or ambiguous outcome and prevent a second spend. Update the parent and linked finalized evidence atomically.

### Reports, progress and audit trail

The paid winner signs a `report` command describing spending and results. Verify the award is confirmed, then write the authorization, `round_spending_reports` row and a `round_events` entry in one transaction. The event records publication and the report ID. Keep the report text and signature accessible through the report and its authorization. The API continues to serve `/rounds/{r}/reports`.

Start with the accepted asset targets and left join matching seats and awards. Compute shared progress from these per-asset rows, never from provider operations. For a grouped asset the individual target and remaining amount are null. This keeps zero-award rows, ignores other assets and excludes refunds, fees and pending instructions. Count awards once even if a fee is still pending. Progress measures delivered awards, including the winner's own share. The paid winner can submit reports even if the work failed.

```sql
CREATE TABLE round_spending_reports (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    round_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    signer         signing_id NOT NULL,
    spending       text NOT NULL CHECK (btrim(spending) <> ''),
    results        text NOT NULL CHECK (btrim(results) <> ''),
    authorization_id uuid NOT NULL UNIQUE,
    action         text GENERATED ALWAYS AS ('report'::text) STORED,
    published_at   timestamptz NOT NULL DEFAULT clock_timestamp(),

    FOREIGN KEY (round_id, seat) REFERENCES outcomes (round_id, winning_seat),
    FOREIGN KEY (round_id, seat, signer)
        REFERENCES round_authorizations (round_id, seat, signer),
    FOREIGN KEY (authorization_id, signer, action)
        REFERENCES authorizations (id, signer, action)
);

CREATE INDEX reports_by_round ON round_spending_reports (round_id, published_at, id);

CREATE VIEW proposal_progress AS
SELECT t.proposal_id, t.asset_id, s.symbol, n.identifier AS network, s.decimals,
       t.asset_group_id, t.target_units,
       count(x.payout_id) AS awards_received,
       coalesce(sum(x.net_units), 0) AS received_units,
       CASE WHEN t.asset_group_id IS NULL THEN
           greatest(t.target_units - coalesce(sum(x.net_units), 0), 0)
       END AS remaining_units
FROM proposal_targets t
JOIN assets s ON s.id = t.asset_id
JOIN networks n ON n.id = s.network_id
LEFT JOIN round_participants a ON a.proposal_id = t.proposal_id
                              AND a.asset_id = t.asset_id
LEFT JOIN payout_amounts x ON x.round_id = a.round_id AND x.seat = a.seat
                    AND x.kind = 'award' AND x.state = 'confirmed'
GROUP BY t.proposal_id, t.asset_id, s.symbol, n.identifier, s.decimals,
         t.asset_group_id, t.target_units;

CREATE VIEW proposal_group_progress AS
SELECT t.proposal_id, t.asset_group_id, g.name, g.decimals, t.target_units,
       coalesce(sum(p.awards_received), 0) AS awards_received,
       coalesce(sum(p.received_units), 0) AS received_units,
       greatest(t.target_units - coalesce(sum(p.received_units), 0), 0)
           AS remaining_units
FROM proposal_group_targets t
JOIN asset_groups g ON g.id = t.asset_group_id
LEFT JOIN proposal_progress p ON p.proposal_id = t.proposal_id
                             AND p.asset_group_id = t.asset_group_id
GROUP BY t.proposal_id, t.asset_group_id, g.name, g.decimals, t.target_units;

CREATE VIEW judge_statistics AS
SELECT
    j.id AS judge_id,
    j.signer,
    COUNT(d.round_id) AS total_decisions,
    COUNT(d.round_id) FILTER (
        WHERE d.decided_at >= now() - interval '720 hours'
    ) AS decisions_30d
FROM judges j
LEFT JOIN decisions d ON d.signer = j.signer
GROUP BY j.id, j.signer;

CREATE VIEW judge_asset_statistics AS
SELECT
    j.id AS judge_id,
    r.asset_id,
    a.symbol,
    n.identifier AS network,
    a.decimals,
    SUM(2 * s.share_units) AS lifetime_value_units,
    COALESCE(SUM(2 * s.share_units) FILTER (
        WHERE d.decided_at >= now() - interval '720 hours'
    ), 0) AS value_30d_units
FROM judges j
JOIN decisions d ON d.signer = j.signer
JOIN rounds r ON r.id = d.round_id
JOIN rulesets s ON s.id = r.ruleset_id AND s.asset_id = r.asset_id
JOIN assets a ON a.id = r.asset_id
JOIN networks n ON n.id = a.network_id
GROUP BY j.id, r.asset_id, a.symbol, n.identifier, a.decimals;

CREATE INDEX decisions_by_judge ON decisions (signer, decided_at DESC);

CREATE TABLE lobby_events (
    lobby_id       uuid NOT NULL REFERENCES lobbies,
    version        bigint NOT NULL CHECK (version > 0),
    match_id       uuid,
    event_type     text NOT NULL,
    actor          signing_id,
    authorization_id uuid,
    action         text CHECK (action IN
                   ('create_lobby','quick_play','join_lobby','leave_lobby',
                    'decline_match','endorse')),
    FOREIGN KEY (authorization_id, actor, action)
        REFERENCES authorizations (id, signer, action) MATCH FULL,
    details        jsonb NOT NULL DEFAULT '{}',
    occurred_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (lobby_id, version),
    FOREIGN KEY (match_id, lobby_id) REFERENCES matches (id, lobby_id)
);

CREATE TABLE round_events (
    round_id       uuid NOT NULL REFERENCES rounds,
    version        bigint NOT NULL CHECK (version > 0),
    event_type     text NOT NULL,
    actor          signing_id,
    authorization_id uuid,
    action         text CHECK (action IN
                   ('endorse','set_payment_preferences','authorize','cancel_round',
                    'start_judging','decide','report')),
    FOREIGN KEY (authorization_id, actor, action)
        REFERENCES authorizations (id, signer, action) MATCH FULL,
    details        jsonb NOT NULL DEFAULT '{}',
    occurred_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (round_id, version)
);
```

For each version append a single event describing all changes in that transaction. Include the affected membership IDs and reasons in `details`. For signed changes set `actor`, `authorization_id` and `action` together. Check the event type, role, subject and parent under lock. A quick-play command records its actual result. For automatic transitions leave all three null and name the worker action. A successful match creates both a lobby event and the first round event. Exclude private credentials and read commands.

`judge_statistics` counts accepted decisions across assets. `judge_asset_statistics` counts the gross pool once per decided round per exact asset, including both contributions. The recent window is 720 hours by `decided_at`. A new judge has zero decisions and no per-asset rows. An older asset with no recent decisions shows zero recent value. Preserve history after suspension or expiration. Keep these measures independent of `proposal_progress`, which includes only confirmed net awards.

[Schema index](#13-postgresql-schema) · [Contents](#contents)

### Usage and provider billing

Keep the [atomic increment](#count-every-attempt) separate from domain transactions. Use low-cardinality labels. `wallet_activity` stores a stable, restricted address key in the provider's billing namespace. Derive it consistently across the whole billing period. Do not put it in API metrics. Consult all relevant databases if a provider allowance spans environments.

```sql
CREATE TABLE api_usage (
    hour timestamptz NOT NULL CHECK (hour = date_trunc('hour', hour, 'UTC')),
    provider signed_text NOT NULL,
    account_alias signed_text NOT NULL,
    environment signed_text NOT NULL,
    method signed_text NOT NULL,
    endpoint signed_text NOT NULL,
    network signed_text NOT NULL,
    reason signed_text NOT NULL,
    attempts bigint NOT NULL,
    successes bigint NOT NULL,
    rate_limited bigint NOT NULL,
    other_4xx bigint NOT NULL,
    server_errors bigint NOT NULL,
    timeouts bigint NOT NULL,
    transport_errors bigint NOT NULL,
    other_responses bigint NOT NULL,
    retries bigint NOT NULL,
    credits bigint NOT NULL,
    items_requested bigint NOT NULL,
    items_returned bigint NOT NULL,
    PRIMARY KEY (hour, provider, account_alias, environment, method, endpoint, network, reason),
    CHECK (least(successes, rate_limited, other_4xx, server_errors, timeouts,
                 transport_errors, other_responses, retries, credits, items_requested, items_returned) >= 0),
    CHECK (attempts = successes + rate_limited + other_4xx + server_errors
                      + timeouts + transport_errors + other_responses AND retries <= attempts)
);

CREATE TABLE wallet_activity (
    provider_id uuid NOT NULL REFERENCES providers,
    period_start date NOT NULL,
    address_key hash32 NOT NULL,
    first_seen_at timestamptz NOT NULL,
    PRIMARY KEY (provider_id, period_start, address_key)
);
CREATE INDEX provisioned_wallets ON wallet_provisioning (provider_id, provisioned_at)
    WHERE provisioned_at IS NOT NULL;

CREATE TABLE provider_expenses (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    provider signed_text NOT NULL,
    account_alias signed_text NOT NULL,
    line_key signed_text NOT NULL,
    expense_type text NOT NULL CHECK (expense_type IN
        ('wallet_provisioning','gas_sponsorship','api_subscription','api_overage',
         'exchange_fee','infrastructure','other')),
    period_start date NOT NULL,
    period_end date NOT NULL CHECK (period_end > period_start),
    booked_on date NOT NULL,
    quantity exact_value CHECK (quantity >= 0),
    amount_usd exact_value NOT NULL,
    status text NOT NULL CHECK (status IN ('estimated','reconciled')),
    invoice_reference text,
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (provider, account_alias, line_key),
    CHECK (status <> 'reconciled' OR invoice_reference IS NOT NULL)
);

-- One immutable snapshot per dispatch attempt or share of a joint spend.
-- Use the same UUID for its charge row if that attempt incurs a cost.
CREATE TABLE execution_estimates (
    id uuid PRIMARY KEY,
    submission_id uuid NOT NULL REFERENCES payment_submissions,
    estimated_at timestamptz NOT NULL,
    estimated_execution_usd exact_value NOT NULL CHECK (estimated_execution_usd >= 0),
    evidence_ref signed_text NOT NULL
);
CREATE INDEX estimates_by_submission ON execution_estimates (submission_id, estimated_at);

CREATE TABLE transaction_expenses (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    submission_id uuid REFERENCES payment_submissions,
    treasury_operation_id uuid REFERENCES treasury_operations,
    operating_transfer_id uuid REFERENCES operating_transfers,
    provider_id uuid NOT NULL REFERENCES providers,
    bitcoin_spend_id uuid REFERENCES bitcoin_spend_receipts,
    bitcoin_price_id bigint REFERENCES asset_prices,
    network_id uuid NOT NULL REFERENCES networks,
    provider_transaction_id signed_text NOT NULL,
    provider_wallet_ref text,
    tx_hash chain_ref,
    user_op_hash chain_ref,
    sponsored boolean NOT NULL,
    gas_used asset_amount,
    effective_gas_price exact_value CHECK (effective_gas_price >= 0),
    separate_data_fee_units asset_amount,
    network_fee_units asset_amount,
    network_fee_usd exact_value CHECK (network_fee_usd >= 0),
    sponsorship_fee_usd exact_value CHECK (sponsorship_fee_usd >= 0),
    tax_usd exact_value CHECK (tax_usd >= 0),
    total_usd numeric GENERATED ALWAYS AS
        (network_fee_usd + sponsorship_fee_usd + tax_usd) STORED,
    status text NOT NULL CHECK (status IN ('estimated','observed','reconciled')),
    incurred_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    reconciled_at timestamptz,
    invoice_line_id uuid REFERENCES provider_expenses,
    evidence_ref signed_text NOT NULL,
    UNIQUE (provider_id, provider_transaction_id),
    UNIQUE (bitcoin_spend_id, submission_id),
    CHECK (bitcoin_spend_id IS NULL OR
           (submission_id IS NOT NULL AND NOT sponsored AND invoice_line_id IS NULL)),
    CHECK (bitcoin_price_id IS NULL OR bitcoin_spend_id IS NOT NULL),
    CHECK (num_nonnulls(submission_id, treasury_operation_id, operating_transfer_id) <= 1),
    CHECK ((status = 'reconciled') = (reconciled_at IS NOT NULL)),
    CHECK (status <> 'reconciled' OR
           (network_fee_usd IS NOT NULL AND sponsorship_fee_usd IS NOT NULL AND tax_usd IS NOT NULL)),
    CHECK (invoice_line_id IS NULL OR status = 'reconciled')
);
CREATE INDEX charges_by_network ON transaction_expenses (network_id, incurred_at);
CREATE INDEX charges_by_submission ON transaction_expenses (submission_id) WHERE submission_id IS NOT NULL;
CREATE INDEX invoice_matches ON transaction_expenses (invoice_line_id) WHERE invoice_line_id IS NOT NULL;

-- The canonical fee is on the spend. Each member expense covers only its allocation.
CREATE FUNCTION check_execution_expense() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM execution_estimates e WHERE e.id = NEW.id
               AND e.submission_id IS DISTINCT FROM NEW.submission_id) THEN
        RAISE EXCEPTION 'estimate belongs to another instruction';
    END IF;
    IF NEW.bitcoin_spend_id IS NULL THEN
        IF EXISTS (SELECT 1 FROM payment_submissions b JOIN rounds r ON r.id = b.round_id
                   JOIN assets a ON a.id = r.asset_id
                   WHERE b.id = NEW.submission_id AND a.family = 'bitcoin') THEN
            RAISE EXCEPTION 'Bitcoin payment expense requires spend allocation';
        END IF;
        RETURN NEW;
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM bitcoin_fee_allocations f
        JOIN payment_submissions b ON b.id = f.submission_id
        JOIN rounds r ON r.id = b.round_id
        JOIN assets a ON a.id = r.asset_id AND a.family = 'bitcoin'
        LEFT JOIN asset_prices p ON p.id = NEW.bitcoin_price_id AND p.asset_id = a.id
            AND p.price_role = 'primary' AND p.observed_at <= NEW.incurred_at
            AND p.expires_at > NEW.incurred_at
        WHERE f.spend_id = NEW.bitcoin_spend_id AND b.id = NEW.submission_id
          AND b.state = 'verified' AND b.tx_id = f.tx_id AND NEW.tx_hash = f.tx_id
          AND NEW.network_id = a.network_id AND NEW.network_fee_units = f.fee_sats
          AND NEW.sponsorship_fee_usd = 0 AND NEW.tax_usd = 0
          AND ((NEW.status = 'estimated' AND NEW.bitcoin_price_id IS NULL AND NEW.network_fee_usd IS NULL)
               OR (NEW.status IN ('observed','reconciled')
                   AND NEW.network_fee_usd = f.fee_sats * p.price_usd * 0.00000001))
    ) THEN RAISE EXCEPTION 'incorrect Bitcoin fee allocation or valuation'; END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER valid_execution_expense BEFORE INSERT OR UPDATE ON transaction_expenses
    FOR EACH ROW EXECUTE FUNCTION check_execution_expense();

CREATE VIEW bitcoin_execution_costs AS
SELECT b.round_id, b.id AS submission_id, f.spend_id, f.tx_id, f.fee_sats,
       b.purpose, b.exception_transfer_id,
       CASE WHEN b.purpose = 'refund' THEN 'refund_recipient' ELSE 'platform' END AS fee_bearer,
       x.incurred_at, x.bitcoin_price_id, x.network_fee_usd
FROM bitcoin_fee_allocations f JOIN payment_submissions b ON b.id = f.submission_id
LEFT JOIN transaction_expenses x ON x.submission_id = b.id AND x.bitcoin_spend_id = f.spend_id;

CREATE TABLE fee_valuations (
    payout_id uuid PRIMARY KEY REFERENCES payouts,
    price_id bigint NOT NULL REFERENCES asset_prices,
    valued_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE FUNCTION check_fee_valuation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM payouts p JOIN finalized_transfers f ON f.id = p.transfer_id
        JOIN asset_prices ap ON ap.id = NEW.price_id AND ap.asset_id = f.asset_id
        WHERE p.id = NEW.payout_id AND p.kind = 'maintenance_fee' AND p.state = 'confirmed' AND ap.price_role = 'primary'
          AND ap.observed_at <= coalesce(f.block_time, f.recorded_at)
          AND ap.expires_at > coalesce(f.block_time, f.recorded_at)
          AND NEW.valued_at >= ap.fetched_at
    ) THEN RAISE EXCEPTION 'invalid maintenance valuation'; END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER valid_fee_value BEFORE INSERT ON fee_valuations
    FOR EACH ROW EXECUTE FUNCTION check_fee_valuation();
```

Use an independent accounting worker. Reconcile every confirmed maintenance payout against `fee_valuations`. Use `coalesce(finalized_transfers.block_time, finalized_transfers.recorded_at)` as the receipt timestamp for reporting and treasury inventory. If a slot lacks chain time, label the first finalized observation as a reporting approximation. Deposit eligibility still uses the signed slot interval. Value the fee with the verified observation covering receipt or a documented historical backfill. A historical price fetched at or after its expiry can value a past receipt but cannot become current admission evidence. Reject a mismatched asset, stale basis or an attempt to replace a settled valuation.

For subscriptions and other billing periods use `[period_start, period_end)`. Choose an explicit UTC booking date per line, split across dates when accruing and keep stable unique line keys for retries. Link matched charges and the reconciled invoice line together in one transaction. Never insert a second line for a replaced estimate.

For the [gas service](#comparable-gas-history), read the completed execution cost from the round. Bind asset, provider asset, funding mode, method, batch flag and distinct round limit. Require the same execution profile and billing semantics. The account-route query still reads telemetry for gas units and positive usage on skipped settlements. Apply multipliers to the returned totals in Go.

```postgresql
SELECT r.id, r.finished_at,
       CASE WHEN r.state = 'settled_with_skips' THEN 'settled_with_skips'
            WHEN r.state = 'completed' THEN 'success'
            WHEN r.funded_at IS NULL THEN 'single_refund'
            ELSE 'double_refund' END AS outcome,
       r.cached_pool_cost_usd AS actual_usd, fees.gas_used
FROM rounds r
JOIN route_policies rp ON rp.id = r.route_policy_id
JOIN assets a ON a.id = r.asset_id
CROSS JOIN LATERAL (
    SELECT CASE WHEN bool_and(x.gas_used IS NOT NULL) THEN sum(x.gas_used) END AS gas_used,
           CASE WHEN bool_and(x.network_fee_units IS NOT NULL)
                THEN sum(x.network_fee_units) END AS network_fee_units
    FROM payment_submissions b
    LEFT JOIN transaction_expenses x ON x.submission_id = b.id
    WHERE b.round_id = r.id AND b.exception_transfer_id IS NULL AND b.state = 'verified'
) fees
WHERE r.asset_id = $1 AND r.provider_asset_id = $2
  AND rp.funding_mode = $3 AND rp.settlement_method = $4 AND rp.circle_payout_batch = $5
  AND r.finalized AND r.cached_pool_cost_usd IS NOT NULL
  AND (r.state IN ('completed','refunded')
       OR (r.state = 'settled_with_skips' AND r.cached_pool_cost_usd > 0))
  AND (r.state <> 'settled_with_skips' OR
       CASE WHEN a.family = 'solana' THEN fees.network_fee_units > 0
            ELSE fees.gas_used > 0 END)
ORDER BY r.finished_at DESC, r.id DESC LIMIT $6;
```

Bitcoin history uses allocated miner costs and observed transaction sizes on the matching spend profile. Exclude recipient-borne fees from platform expense projections. Use the same sampled IDs for per-purpose charge statistics. Group `settled_with_skips` separately so the service can compare the 2× estimate with completed rounds on the same route. Count real attempts and aggregate gas units only where available. Keep the normalized estimate, actual costs and latest live estimates in separate fields. Recompute when late charges or corrections arrive.

### Cached pool cost

`rounds.cached_pool_cost_usd` stores the complete actual USD execution cost of the pool, regardless of who bore each fee. Sum observed or reconciled network and sponsorship costs once per charged attempt. Include charged failures, retries and [allocated BTC miner fees](#bitcoin-miner-fees). Exclude independent returns, operating transfers, recoveries, invoice taxes, treasury sales and gas multipliers.

| Cached value | Meaning |
| --- | --- |
| `NULL` | Active including `FINALIZING`, cancelled, or settled with `finalized = false`. |
| `0` | Financially finalized. All pool steps were skipped or evidence establishes zero actual execution cost. |
| Positive | Financially finalized with complete actual costs. A recipient-borne refund fee still counts here. |

Reconcile the complete attempt inventory against provider and chain evidence before declaring coverage. For every charged attempt upsert a `transaction_expenses` row using the stable execution UUID. Include one for the verified transaction itself even when its fee is unknown. Keep a row with `status = 'estimated'` or unknown components for each missing charge. Preserve the [estimate](#provisional-pool-costs) separately in `execution_estimates`, with its source, native units and valuation in the referenced evidence. Never create a charge for an unused estimate. A charge for an earlier failed attempt cannot substitute for the successful operation. The database can check recorded coverage. Only the reconciler can establish that a provider has disclosed all attempts.

`pool_submission_costs` returns one row per pool instruction and requires evidence matching the verified chain transaction. For a missing or unresolved instruction cost, an incomplete sum must stay null. Its best available amount can mix complete actuals with individual estimates across attempts. Show the number of estimates and flag gaps. Restrict this projection to resolved pools. Use the same underlying facts for actuals, with no estimate fallback in `calculate_pool_cost_usd`.

```sql
CREATE FUNCTION pool_submission_costs(target_round uuid)
RETURNS TABLE (submission_id uuid, actual_usd numeric, best_available_usd numeric,
               estimated_attempts bigint)
LANGUAGE sql STABLE STRICT AS $$
    SELECT b.id,
           CASE WHEN b.state = 'skipped' THEN 0
                WHEN b.state = 'verified' AND bool_or(c.tx_hash = b.tx_id)
                 AND count(c.actual) = count(*) THEN sum(c.actual) END,
           CASE WHEN b.state = 'skipped' THEN 0
                WHEN b.state = 'verified' AND bool_or(c.tx_hash = b.tx_id)
                 AND count(coalesce(c.actual, c.estimate)) = count(*)
                THEN sum(coalesce(c.actual, c.estimate)) END,
           count(*) FILTER (WHERE c.actual IS NULL AND c.estimate IS NOT NULL)
    FROM payment_submissions b
    JOIN rounds r ON r.id = b.round_id
    JOIN assets a ON a.id = r.asset_id
    LEFT JOIN LATERAL (
        SELECT x.tx_hash, e.estimated_execution_usd AS estimate,
               CASE WHEN x.status IN ('observed','reconciled')
                         AND (a.family <> 'bitcoin' OR
                              (x.bitcoin_price_id IS NOT NULL AND f.tx_id = b.tx_id
                               AND f.tx_id = x.tx_hash AND f.fee_sats = x.network_fee_units))
                    THEN x.network_fee_usd + x.sponsorship_fee_usd END AS actual
        FROM transaction_expenses x
        LEFT JOIN execution_estimates e ON e.id = x.id AND e.submission_id = x.submission_id
        LEFT JOIN bitcoin_fee_allocations f ON f.submission_id = x.submission_id
                                           AND f.spend_id = x.bitcoin_spend_id
        WHERE x.submission_id = b.id
    ) c ON true
    WHERE b.round_id = target_round AND b.exception_transfer_id IS NULL
    GROUP BY b.id, b.state, b.tx_id
$$;

CREATE FUNCTION calculate_pool_cost_usd(target_round uuid) RETURNS numeric
LANGUAGE sql STABLE STRICT AS $$
    SELECT CASE WHEN count(*) = count(actual_usd) THEN sum(actual_usd) END
    FROM pool_submission_costs(target_round)
$$;
```

For an operator report bind the round ID. A null total signals a missing actual with no individual estimate, or missing execution evidence. Never write this projection to the cache.

```postgresql
SELECT CASE WHEN count(*) = count(best_available_usd) THEN sum(best_available_usd) END AS provisional_usd,
       sum(estimated_attempts) AS estimated_attempts,
       count(*) FILTER (WHERE best_available_usd IS NULL) AS missing_instructions
FROM pool_submission_costs($1);
```

The service calls `calculate_pool_cost_usd` during each completion check. The database derives the cache only when setting `finalized` or refreshing a finalized round. A correction that would remove coverage fails atomically. Replace erroneous charges with verified evidence and retain an audit trail. A charge arriving before financial completion wakes `AdvanceRound()` in the same transaction. A cache refresh alone never flips the flag.

```sql
CREATE FUNCTION set_cached_pool_cost() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    NEW.cached_pool_cost_usd := NULL;
    IF NEW.finalized THEN
        NEW.cached_pool_cost_usd := calculate_pool_cost_usd(NEW.id);
        IF NEW.cached_pool_cost_usd IS NULL THEN
            RAISE EXCEPTION 'incomplete pool execution costs';
        END IF;
        IF NEW.state = 'settled_with_skips' AND
           coalesce(NEW.cached_pool_cost_usd > 0, false) <>
           coalesce(OLD.cached_pool_cost_usd > 0, false) THEN
            PERFORM 1 FROM assets WHERE id = NEW.asset_id FOR NO KEY UPDATE;
        END IF;
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER derive_pool_cost BEFORE INSERT OR UPDATE OF state, finalized, cached_pool_cost_usd ON rounds
    FOR EACH ROW EXECUTE FUNCTION set_cached_pool_cost();

CREATE FUNCTION refresh_expense_rounds() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    target record;
BEGIN
    IF TG_OP = 'UPDATE' AND
       (OLD.submission_id, OLD.tx_hash, OLD.status = 'estimated', OLD.network_fee_usd, OLD.sponsorship_fee_usd,
        OLD.bitcoin_spend_id, OLD.bitcoin_price_id, OLD.network_fee_units)
       IS NOT DISTINCT FROM
       (NEW.submission_id, NEW.tx_hash, NEW.status = 'estimated', NEW.network_fee_usd, NEW.sponsorship_fee_usd,
        NEW.bitcoin_spend_id, NEW.bitcoin_price_id, NEW.network_fee_units) THEN
        RETURN NULL;
    END IF;

    -- Serialize with closure even if the round is still active.
    FOR target IN
        SELECT r.id, r.finalized FROM rounds r
        WHERE r.id IN (
            SELECT b.round_id FROM payment_submissions b
            WHERE b.id IN (OLD.submission_id, NEW.submission_id)
              AND b.exception_transfer_id IS NULL
        )
        ORDER BY r.id FOR NO KEY UPDATE
    LOOP
        IF target.finalized THEN
            -- DEFAULT invokes derive_pool_cost against a fresh snapshot after the lock.
            UPDATE rounds SET cached_pool_cost_usd = DEFAULT WHERE id = target.id;
        END IF;
    END LOOP;
    RETURN NULL;
END $$;

CREATE TRIGGER refresh_pool_cost AFTER INSERT OR UPDATE OR DELETE ON transaction_expenses
    FOR EACH ROW EXECUTE FUNCTION refresh_expense_rounds();
```

Follow the [parent lock order](#one-command-one-result) before changing expenses. Lock all affected rounds in ID order, then the affected assets in ID order for first qualification or changes to skipped settlements. For a joint Bitcoin spend lock both rounds and check a common timestamp and valuation across the allocations. Handle [first-round reassessment](#transaction-cost-recovery) in the same transaction. Refreshing only the cache leaves the round state, version and settlement timestamp intact.

To backfill or repair a batch of already finalized rounds, bind its ordered round IDs as `$1` and take the same locks first. Assigning `DEFAULT` asks the trigger to recompute the value. Use the second query to check the batch for discrepancies.

```postgresql
UPDATE rounds SET cached_pool_cost_usd = DEFAULT
WHERE id = ANY($1::uuid[]) AND finalized;

SELECT id FROM rounds
WHERE id = ANY($1::uuid[]) AND finalized
  AND cached_pool_cost_usd IS DISTINCT FROM calculate_pool_cost_usd(id);
```

### Finalization work

[`AdvanceRound()`](#centralized-round-progression) decides when to close and when to retry. The [reconciliation worker](#reconciling-outbound-transactions) retrieves missing evidence. The `due_finalizations` index makes the work discoverable after the last submission leaves `pending_submissions`. Derive the terminal state solely from the immutable outcome and permanent pool skips, independent of cost, time and event source.

```sql
CREATE FUNCTION pool_terminal_state(target_round uuid) RETURNS text
LANGUAGE sql STABLE STRICT AS $$
    SELECT CASE
        WHEN EXISTS (SELECT 1 FROM payment_submissions b WHERE b.round_id = o.round_id
                     AND b.exception_transfer_id IS NULL AND b.state = 'skipped')
            THEN 'settled_with_skips'
        WHEN o.kind = 'award' THEN 'completed'
        WHEN o.kind = 'refund' THEN 'refunded'
    END
    FROM outcomes o WHERE o.round_id = target_round
$$;
```

**Retry policy.** Snapshot the operational settings on the round at creation. Use whole seconds and the PostgreSQL clock. A timeout of 86,400 seconds, fixed interval `I = 60` and maximum exponent `m = 16` are defaults. Configure the expense timeout independently of the signed payment waits. Keep `I > 0`, `1 ≤ m ≤ 30` and `2^m > I`. Use integer shifts or a bit length to avoid rounding at powers of two.

1. On entry to `FINALIZING`, attempt local completion immediately. If incomplete, `finalize_after` starts due now for a targeted lookup. After each unsuccessful scheduled retrieval in this phase, schedule the next one `I` seconds later. Keep the local check no later than `state_entered_at + finalization_timeout_seconds`. A local deadline takes precedence even if the next retrieval, provider availability or lease expiry is later.
2. At the deadline, check saved evidence before deciding. If still incomplete, close under the round lock with `finalized = false`. The trigger schedules the first post-closure attempt relative to `finished_at`. Let `k` count unsuccessful **scheduled** attempts since closure, initially zero. Persist the exponent for the upcoming attempt. Do not count the timeout, a local check, a crashed lease, a duplicate response, a rate-limit deferral without an attempt or an unsolicited webhook.
3. After each unsuccessful scheduled terminal attempt, increment the exponent once up to `m` and schedule relative to the time that attempt finished. Continue indefinitely at the cap while evidence is missing. Verified new evidence triggers an immediate local attempt in either phase. An incomplete unscheduled result leaves the existing due time and exponent intact. Do not reset a partial round to the start of the schedule.
4. Stop on completion. A conflict requires review. Hold the affected work, fence its lease, keep its due time and preserve both clocks. Resume under lock and apply elapsed deadlines before requesting more data. A routine absence or provider outage alone never exhausts the retry budget.

```text
n₀ = floor(log₂(I)) + 1
exponent(k) = min(m, n₀ + k)
delay_seconds(k) = 2^exponent(k)
```

| Fixed interval `I` | Initial exponent | First delay after closure |
| ---: | ---: | ---: |
| 30 s | 5 | 32 s |
| 60 s | 6 | 64 s |
| 64 s | 7 | 128 s |
| 300 s | 9 | 512 s |
| 600 s | 10 | 1,024 s |

For one minute and `m = 16`, successive delays in seconds are 64, 128, 256, 512, 1,024, 2,048, 4,096, 8,192, 16,384, 32,768 and then 65,536 repeatedly. Configuring 17 adds a further doubling to 131,072. Shared budgets and source availability can delay actual calls. They never extend the expense deadline.

**Claim and fence.** The reconciliation worker claims a bounded batch with a positive lease. While claimed, `finalize_after` is the lease expiry. Increment `finalization_generation` for every claim and on invalidation. Reclaim after expiry. The round worker can still evaluate locally throughout the lease. On hold release set the local check due immediately, using the original deadline if already past, and re-evaluate in the same transaction.

```postgresql
WITH due AS (
    SELECT id FROM rounds
    WHERE NOT finalized AND hold_reason IS NULL
      AND state IN ('finalizing','completed','refunded','settled_with_skips')
      AND finalize_after <= statement_timestamp()
    ORDER BY finalize_after, id LIMIT $1 FOR UPDATE SKIP LOCKED
)
UPDATE rounds r SET finalize_after = clock_timestamp() + $2::interval,
                    finalization_generation = finalization_generation + 1
FROM due WHERE r.id = due.id
RETURNING r.id, r.state, r.finalization_generation, r.finalize_after;
```

Commit the claim before remote reads. Skip a remote call if local completion or the deadline is already due for resolution. After retrieval, lock the round again and recheck phase, flag, hold, generation and unexpired lease. Read current charges in a fresh statement. Discard stale worker results and re-evaluate current facts. A valid worker saves only verified new evidence and invokes `AdvanceRound()`. A webhook has its own inbox fence and does not need an expense lease. It must obey the same round lock and evidence checks. Never allow a stale job to overwrite newer evidence or advance a retry twice.

**Commit the decision.** Under the lock run `calculate_pool_cost_usd(id)` against all saved evidence. If complete or overdue in `FINALIZING`, issue the first update. Bind `$2` to the result of the completeness check. For a terminal settlement run the second update only when complete. Both paths use the same financial guards. Each successful update must return one row. Increment the version once per visible transaction, combining inline phase changes into that version.

```postgresql
UPDATE rounds
SET state = pool_terminal_state(id), finalized = $2, version = version + 1
WHERE id = $1 AND state = 'finalizing' AND hold_reason IS NULL
  AND ($2 OR clock_timestamp() >=
       state_entered_at + finalization_timeout_seconds * interval '1 second')
RETURNING id, state, version, state_entered_at, finished_at, finalized, cached_pool_cost_usd;

UPDATE rounds SET finalized = true, version = version + 1
WHERE id = $1 AND NOT finalized AND hold_reason IS NULL
  AND state IN ('completed','refunded','settled_with_skips')
RETURNING id, state, version, state_entered_at, finished_at, finalized, cached_pool_cost_usd;
```

Append the event, update any capacity or wallet consequences of **closure only**, and perform any first-qualification reassessment before commit. Use a savepoint around the completion attempt if a cost check can fail after verified payments have been written. Preserve those payments, the `FINALIZING` transition and durable retries on a coverage gap. Surface conflicts for review. Never suppress an invalid payment transition.

If still incomplete in the same phase after an unsuccessful scheduled lookup, use the following reschedule under the same lock. Bind the round ID, generation and lease expiry. The first stage retains a null exponent and the second increments it. Require one row. If the deadline passed while fetching, run the closure check first. For a provider deferral without a lookup, release the lease with a bounded future due time and the same exponent, honoring the provider's earliest allowed retry.

```postgresql
WITH policy AS (
    SELECT id, state, finalization_interval_seconds AS fixed_seconds,
           state_entered_at + finalization_timeout_seconds * interval '1 second' AS deadline,
           CASE WHEN state <> 'finalizing'
                THEN least(finalization_max_exponent, finalization_backoff_exponent + 1) END AS n
    FROM rounds
    WHERE id = $1 AND hold_reason IS NULL AND NOT finalized
      AND state IN ('finalizing','completed','refunded','settled_with_skips')
      AND finalization_generation = $2 AND finalize_after = $3 AND finalize_after > clock_timestamp()
    FOR UPDATE
), retry AS (
    SELECT *, clock_timestamp() + coalesce(1::bigint << n, fixed_seconds) * interval '1 second' AS due_at
    FROM policy
)
UPDATE rounds r
SET finalization_backoff_exponent = retry.n, finalize_after = retry.due_at,
    next_check_at = CASE WHEN retry.state = 'finalizing' THEN least(retry.deadline, retry.due_at)
                         ELSE retry.due_at END,
    finalization_generation = r.finalization_generation + 1
FROM retry WHERE r.id = retry.id
RETURNING r.id, r.next_check_at, r.finalize_after, r.finalization_backoff_exponent;
```

For example, a refund closes at hour 24 with two missing expenses. A webhook at hour 26 supplies one. Keep the scheduled query for the other. At hour 32 the second charge appears in a provider API without a notification. The next due lookup verifies it and rechecks both expenses under lock. The round remains `REFUNDED` with its hour-24 timestamps. The flag becomes true, the cache is populated and both schedules clear.

### Daily and monthly reporting views

These views split the actual treasury transfer into maintenance and received cost recovery. The combined total counts the transfer once. Report assigned units still in source wallets separately from received amounts. Use a date spine when a report needs empty days. Charge rows contribute on the date incurred. The receipt-basis views exclude miner allocations from expenses because the maintenance receipt is net and the refund recipient bears the refund fee. Use `bitcoin_execution_costs` for the separate gross breakdown and the allocation-level audit. A provider line contributes its net adjustment on `booked_on`. Link a transaction only to the invoice line covering that full charge. Use separate incremental lines for other components. A negative adjustment is valid. Preserve a history of reconciliations and restate affected reports. Pending valuations and unknown expenses make profit incomplete. A missing valuation row must also raise a backlog alert.

```sql
CREATE VIEW missing_fee_valuations AS
SELECT p.id AS payout_id, p.round_id, p.transfer_id
FROM payouts p LEFT JOIN fee_valuations v ON v.payout_id = p.id
WHERE p.kind = 'maintenance_fee' AND p.state = 'confirmed' AND v.price_id IS NULL;

CREATE VIEW daily_financials AS
WITH streams AS (
    SELECT (coalesce(f.block_time, f.recorded_at) AT TIME ZONE 'UTC')::date AS day,
           least(f.amount_units, p.amount_units) * ap.price_usd / power(10::numeric, a.decimals) AS maintenance,
           greatest(f.amount_units - p.amount_units, 0) * ap.price_usd / power(10::numeric, a.decimals) AS recovery,
           0::numeric AS charges, 0::numeric AS adjustments,
           (ap.id IS NULL)::integer AS missing, 0 AS provisional
    FROM payouts p JOIN finalized_transfers f ON f.id = p.transfer_id
    LEFT JOIN fee_valuations v ON v.payout_id = p.id
    JOIN rounds r ON r.id = p.round_id JOIN assets a ON a.id = r.asset_id
    LEFT JOIN asset_prices ap ON ap.id = v.price_id AND ap.asset_id = r.asset_id
    WHERE p.kind = 'maintenance_fee' AND p.state = 'confirmed'
    UNION ALL
    SELECT (incurred_at AT TIME ZONE 'UTC')::date, 0, 0,
           CASE WHEN status <> 'estimated' THEN total_usd END, 0,
           (status = 'estimated' OR total_usd IS NULL)::integer, (status <> 'reconciled')::integer
    FROM transaction_expenses WHERE bitcoin_spend_id IS NULL
    UNION ALL
    SELECT e.booked_on, 0, 0, 0, e.amount_usd - coalesce(m.matched, 0), 0,
           (e.status <> 'reconciled')::integer
    FROM provider_expenses e
    LEFT JOIN (SELECT invoice_line_id, sum(total_usd) AS matched
               FROM transaction_expenses GROUP BY invoice_line_id) m ON m.invoice_line_id = e.id
), totals AS (
    SELECT day, coalesce(sum(maintenance + recovery),0) AS known_revenue_usd,
           coalesce(sum(maintenance),0) AS known_maintenance_usd,
           coalesce(sum(recovery),0) AS known_recovery_usd,
           coalesce(sum(charges),0) AS known_charges_usd,
           sum(adjustments) AS provider_adjustment_usd,
           sum(missing) AS missing_items, sum(provisional) AS provisional_items
    FROM streams GROUP BY day
)
SELECT *, known_charges_usd + provider_adjustment_usd AS known_expenses_usd,
       CASE WHEN missing_items = 0 THEN
           known_revenue_usd - known_charges_usd - provider_adjustment_usd END AS estimated_profit_usd
FROM totals;

CREATE VIEW monthly_financials AS
WITH totals AS (
    SELECT date_trunc('month', day::timestamp)::date AS month,
           sum(known_revenue_usd) AS known_revenue_usd,
           sum(known_maintenance_usd) AS known_maintenance_usd,
           sum(known_recovery_usd) AS known_recovery_usd,
           sum(known_expenses_usd) AS known_expenses_usd,
           sum(missing_items) AS missing_items, sum(provisional_items) AS provisional_items,
           CASE WHEN sum(missing_items) = 0 THEN sum(estimated_profit_usd) END AS estimated_profit_usd
    FROM daily_financials GROUP BY 1
)
SELECT *, estimated_profit_usd / nullif(known_revenue_usd,0) AS estimated_margin
FROM totals;
```

Check `missing_fee_valuations`, unfinalized settlements, missing BTC valuations and the worker’s coverage watermark before presenting a period as complete. A known net BTC receipt can appear before its gross cost breakdown is complete. The reports cannot count a charge that has not yet arrived. `known_` totals exclude unknown values. Track invoice payments and the treasury's realized results separately from this receipt-basis calculation.

[Schema index](#13-postgresql-schema) · [Contents](#contents)

### Guard the financial transitions

Insert an endorsement before promoting the match and the authorization before opening collection. Insert deposits, outcome, payment submissions and payout rows before updating the corresponding round state. Move resolved awards and refunds through `finalizing` even when both state updates share a transaction. The `derive_pool_cost` trigger runs before `valid_round` and requires complete execution costs whenever `finalized` is true. Only the guard stamps `state_entered_at` and terminal `finished_at`. The caller supplies the next local check for active phases. The guard initializes expense schedules and clears them on completion. The guard rejects a partial transition even if a handler accidentally tries to advance early.

```sql
CREATE FUNCTION check_judge_destination() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM rounds r
        JOIN rulesets s ON s.id = r.ruleset_id
        JOIN assets a ON a.id = r.asset_id
        LEFT JOIN judge_payout_wallets p ON p.signer = r.judge AND p.asset_id = r.asset_id
        LEFT JOIN wallets w ON w.id = p.wallet_id AND w.retired_at IS NULL
        LEFT JOIN wallet_addresses d ON d.wallet_id = w.id
        WHERE r.id = NEW.round_id AND r.state = 'provisioning'
          AND ((a.family = 'bitcoin') = (NEW.btc_award_cap_sats IS NOT NULL))
          AND NOT EXISTS (
              SELECT 1 FROM payment_instructions i WHERE i.round_id = r.id
                AND (i.refund_policy, i.max_refund_delay_seconds, i.finality_policy,
                     i.btc_refund_cap_sats, i.confirmations) IS DISTINCT FROM
                    (NEW.refund_policy, NEW.max_refund_delay_seconds, NEW.finality_policy,
                     NEW.btc_refund_cap_sats, NEW.confirmations))
          AND (a.family <> 'bitcoin' OR (
              NEW.btc_award_cap_sats < div(s.share_units, 50) * 3
              AND NEW.btc_refund_cap_sats < s.share_units
              AND (NOT NEW.btc_allow_batch OR EXISTS (
                  SELECT 1 FROM provider_assets pa
                  JOIN provider_networks pn ON pn.id = pa.provider_network_id
                  WHERE pa.id = r.provider_asset_id AND pn.supports_refund_batch))))
          AND (a.token_accounts = (NEW.judge_token_account IS NOT NULL))
          AND (a.token_accounts = (NEW.fee_token_account IS NOT NULL))
          AND ((r.judge_mode = 'internal' AND NEW.judge_payout_authorization_id IS NULL
               AND NEW.judge_payout_address = s.fee_recipient
               AND NEW.judge_token_account IS NOT DISTINCT FROM NEW.fee_token_account)
            OR (r.judge_mode = 'external'
               AND p.action IN ('register_judge_payout','replace_judge_payout')
               AND p.authorization_id = NEW.judge_payout_authorization_id
               AND d.address = NEW.judge_payout_address
               AND d.token_account IS NOT DISTINCT FROM NEW.judge_token_account))
          AND (SELECT count(*) FROM resolved_instructions WHERE round_id = r.id) = 2
          AND NOT EXISTS (
              SELECT 1 FROM resolved_instructions x
              JOIN resolved_instructions y ON y.round_id = x.round_id
              WHERE x.round_id = r.id AND (
                  x.deposit_address IN (NEW.judge_payout_address, s.fee_recipient,
                                        y.award_address, y.refund_address)
                  OR x.deposit_token_account IN (NEW.judge_token_account, NEW.fee_token_account,
                                                 y.award_token_account, y.refund_token_account))
          )
    ) THEN RAISE EXCEPTION 'incorrect or unavailable judge payout instruction or invalid fee terms'; END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER valid_judge_destination BEFORE INSERT ON round_terms
    FOR EACH ROW EXECUTE FUNCTION check_judge_destination();

CREATE FUNCTION check_decision_time() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM rounds r JOIN round_terms t ON t.round_id = r.id
        JOIN authorizations a ON a.id = NEW.authorization_id
        JOIN judges j ON j.signer = r.judge AND NOT j.suspended
        LEFT JOIN active_internal_judge_keys k ON k.judge_id = j.id
        LEFT JOIN internal_judging_jobs job ON job.round_id = r.id
        WHERE r.id = NEW.round_id AND r.state = 'judging' AND r.hold_reason IS NULL
          AND NEW.decided_at = a.accepted_at AND NEW.decided_at >= r.funded_at
          AND NEW.decided_at < t.decide_by
          AND NOT EXISTS (SELECT 1 FROM outcomes o WHERE o.round_id = r.id)
          AND ((r.judge_mode = 'external' AND NEW.worker_id IS NULL)
            OR (r.judge_mode = 'internal' AND k.judge_id IS NOT NULL
                AND job.lease_owner = NEW.worker_id AND job.generation = NEW.job_generation
                AND job.lease_until > NEW.decided_at AND job.completed_at IS NULL))
    ) THEN RAISE EXCEPTION 'decision outside active judging window'; END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER timely_decision BEFORE INSERT ON decisions
    FOR EACH ROW EXECUTE FUNCTION check_decision_time();

-- The decision, exclusive outcome, full payment plan and phase change must commit together.
CREATE FUNCTION check_committed_outcome() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM rounds r
        JOIN outcomes o ON o.round_id = r.id
        JOIN round_terms t ON t.round_id = r.id
        LEFT JOIN decisions d ON d.round_id = r.id
        WHERE r.id = NEW.round_id AND o.recorded_at <= clock_timestamp()
          AND ((o.kind = 'award' AND r.state IN ('settling','finalizing','completed','settled_with_skips')
                AND d.winning_seat = o.winning_seat AND d.decided_at <= o.recorded_at)
            OR (o.kind = 'refund' AND r.state IN ('refunding','finalizing','refunded','settled_with_skips')
                AND d.round_id IS NULL AND (r.funded_at IS NULL OR o.recorded_at >= t.decide_by)))
          AND NOT EXISTS (SELECT 1 FROM internal_judging_jobs j
                          WHERE j.round_id = r.id AND j.completed_at IS NULL)
    ) THEN RAISE EXCEPTION 'incomplete or premature financial outcome'; END IF;
    RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER complete_decision AFTER INSERT ON decisions
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_committed_outcome();
CREATE CONSTRAINT TRIGGER complete_outcome AFTER INSERT ON outcomes
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_committed_outcome();

CREATE FUNCTION check_round_transition() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    t round_terms%ROWTYPE;
    paid_seats integer;
    deadline timestamptz;
    exponent integer;
BEGIN
    IF TG_OP = 'INSERT' THEN
        NEW.state_entered_at := NEW.created_at;
        NEW.next_check_at := least(NEW.next_check_at, NEW.provision_by);
        IF NEW.state <> 'provisioning' OR NEW.collect_from IS NOT NULL OR
           NOT EXISTS (
               SELECT 1 FROM matches m JOIN lobbies l ON l.id = m.lobby_id
               JOIN eligible_judges j ON j.asset_id = l.asset_id AND j.signer = l.judge
               JOIN rulesets s ON s.id = l.ruleset_id
               JOIN admissible_routes e ON e.asset_id = l.asset_id
                 AND e.provider_asset_id = NEW.provider_asset_id
                 AND e.verification_id IS NOT DISTINCT FROM NEW.verification_id
                 AND e.route_policy_id = NEW.route_policy_id
                 AND e.assessment_id = NEW.promotion_assessment_id
                 AND e.share_units = s.share_units AND e.fee_recipient = s.fee_recipient
                 AND (NEW.settlement_method = 'consolidate'
                      OR (e.spend_model = 'utxo' AND e.supports_joint_spend))
               WHERE m.id = NEW.match_id AND l.id = NEW.lobby_id
                 AND m.state = 'matched' AND l.state = 'matched'
                 AND m.closed_at < least(m.review_by, l.expires_at)
                 AND (SELECT count(*) FROM endorsements e
                      JOIN authorizations a ON a.id = e.authorization_id
                      WHERE e.match_id = m.id AND e.signer <> l.judge
                        AND a.accepted_at <= m.closed_at) = 2
           ) THEN
            RAISE EXCEPTION 'round requires a successfully endorsed pair';
        END IF;
        RETURN NEW;
    END IF;

    IF (OLD.id, OLD.match_id, OLD.lobby_id, OLD.ruleset_id, OLD.asset_id,
        OLD.judge, OLD.judge_mode, OLD.provider_asset_id, OLD.verification_id,
        OLD.settlement_method, OLD.route_policy_id, OLD.promotion_assessment_id, OLD.created_at, OLD.provision_by)
       IS DISTINCT FROM
       (NEW.id, NEW.match_id, NEW.lobby_id, NEW.ruleset_id, NEW.asset_id,
        NEW.judge, NEW.judge_mode, NEW.provider_asset_id, NEW.verification_id,
        NEW.settlement_method, NEW.route_policy_id, NEW.promotion_assessment_id, NEW.created_at, NEW.provision_by)
       OR ((NEW.state <> 'collecting' OR OLD.state = 'collecting')
           AND (OLD.collect_from, OLD.collection_assessment_id) IS DISTINCT FROM
               (NEW.collect_from, NEW.collection_assessment_id))
       OR (OLD.funded_at IS NOT NULL AND
           NEW.funded_at IS DISTINCT FROM OLD.funded_at)
       OR (OLD.finished_at IS NOT NULL AND
           NEW.finished_at IS DISTINCT FROM OLD.finished_at) THEN
        RAISE EXCEPTION 'immutable round identity or timestamp';
    END IF;
    IF (OLD.finalization_timeout_seconds, OLD.finalization_interval_seconds, OLD.finalization_max_exponent)
       IS DISTINCT FROM
       (NEW.finalization_timeout_seconds, NEW.finalization_interval_seconds, NEW.finalization_max_exponent)
       OR NEW.state_entered_at IS DISTINCT FROM OLD.state_entered_at
       OR NEW.finalization_generation < OLD.finalization_generation
       OR (OLD.finalized AND NOT NEW.finalized) THEN
        RAISE EXCEPTION 'immutable phase clock, retry policy or financial completion';
    END IF;
    IF OLD.state = NEW.state THEN
        IF OLD.finalize_after IS NOT NULL AND OLD.hold_reason IS NULL AND NEW.hold_reason IS NOT NULL THEN
            NEW.finalization_generation := OLD.finalization_generation + 1;
        END IF;
        IF NOT OLD.finalized AND NEW.finalized THEN
            IF OLD.state NOT IN ('completed','refunded','settled_with_skips')
               OR OLD.hold_reason IS NOT NULL OR NEW.hold_reason IS NOT NULL
               OR NEW.cached_pool_cost_usd IS NULL
               OR NEW.state IS DISTINCT FROM pool_terminal_state(NEW.id) THEN
                RAISE EXCEPTION 'invalid late financial completion';
            END IF;
            NEW.finalization_generation := OLD.finalization_generation + 1;
            NEW.finalize_after := NULL;
            NEW.finalization_backoff_exponent := NULL;
            NEW.next_check_at := NULL;
        ELSIF NEW.finalization_backoff_exponent < OLD.finalization_backoff_exponent
           OR NEW.finalization_backoff_exponent > OLD.finalization_backoff_exponent + 1 THEN
            RAISE EXCEPTION 'invalid expense retry progression';
        END IF;
        RETURN NEW;
    END IF;
    NEW.state_entered_at := clock_timestamp();
    IF NEW.state IN ('completed','refunded','settled_with_skips','cancelled') THEN
        NEW.finished_at := NEW.state_entered_at;
        NEW.next_check_at := NULL;
    END IF;
    IF (OLD.hold_reason IS NOT NULL OR NEW.hold_reason IS NOT NULL)
       AND NOT (OLD.state IN ('funded','judging') AND NEW.state = 'refunding'
                AND NEW.hold_reason IS NOT DISTINCT FROM OLD.hold_reason) THEN
        RAISE EXCEPTION 'resolve hold before changing phase';
    END IF;

    SELECT * INTO t FROM round_terms WHERE round_id = NEW.id;
    SELECT count(*) INTO paid_seats FROM deposits WHERE round_id = NEW.id;
    IF (OLD.state, NEW.state) IN (('provisioning','authorizing'),('authorizing','collecting')) THEN
        IF NOT EXISTS (
            SELECT 1 FROM judges j LEFT JOIN active_internal_judge_keys k ON k.judge_id = j.id
            WHERE j.signer = NEW.judge AND NOT j.suspended
              AND (j.mode = 'external' OR k.judge_id IS NOT NULL)
        ) THEN RAISE EXCEPTION 'judge unavailable before collection'; END IF;
        IF NOT EXISTS (
            SELECT 1 FROM admissible_routes e JOIN rulesets s ON s.id = NEW.ruleset_id
            WHERE e.route_policy_id = NEW.route_policy_id AND e.share_units = s.share_units
              AND e.fee_recipient = s.fee_recipient
              AND least(e.assessment_expiry, e.valid_until) > clock_timestamp()
              AND (NEW.state = 'authorizing' OR
                   (e.assessment_id = NEW.collection_assessment_id
                    AND NEW.collect_from >= (SELECT evaluated_at FROM denomination_eligibility
                                             WHERE id = NEW.collection_assessment_id)))
        ) OR NOT EXISTS (
            SELECT 1 FROM round_fee_reservations c JOIN fee_budgets b ON b.scope = c.scope
            WHERE c.round_id = NEW.id AND c.released_at IS NULL AND c.remaining > 0 AND b.enabled
        ) THEN RAISE EXCEPTION 'current economics and reserved execution capacity required'; END IF;
    END IF;
    IF OLD.state IN ('provisioning','authorizing') AND NEW.state = 'cancelled' THEN
        RETURN NEW;
    ELSIF OLD.state = 'provisioning' AND NEW.state = 'authorizing'
          AND t.frozen_at >= NEW.created_at AND t.frozen_at < NEW.provision_by
          AND (SELECT count(*) FROM resolved_instructions i
               WHERE i.round_id = NEW.id) = 2
          AND EXISTS (SELECT 1 FROM assets a JOIN network_families f USING (family)
                      WHERE a.id = NEW.asset_id
                      AND ((f.window_kind <> 'time') = (t.first_position IS NOT NULL))
                      AND ((f.window_kind = 'depth') = (t.confirmations IS NOT NULL)))
          AND NOT EXISTS (SELECT 1 FROM round_wallets rw JOIN wallets w ON w.id = rw.wallet_id
                          WHERE rw.round_id = NEW.id AND w.retired_at IS NOT NULL) THEN
        RETURN NEW;
    ELSIF OLD.state = 'authorizing' AND NEW.state = 'collecting'
          AND NEW.collect_from >= t.frozen_at AND NEW.collect_from < t.authorize_by
          AND (SELECT count(*) FROM resolved_instructions i
               JOIN wallets w ON w.id = i.wallet_id AND w.retired_at IS NULL
               WHERE i.round_id = NEW.id) = 2
          AND (SELECT count(*) FROM round_authorizations ra
               JOIN authorizations a ON a.id = ra.authorization_id
               WHERE ra.round_id = NEW.id AND a.accepted_at BETWEEN t.frozen_at AND NEW.collect_from
                 AND a.accepted_at < t.authorize_by) = 2 THEN
        RETURN NEW;
    ELSIF OLD.state = 'collecting' AND NEW.state = 'funded' AND paid_seats = 2 THEN
        RETURN NEW;
    ELSIF OLD.state = 'collecting' AND NEW.state IN ('cancelled','refunding')
          AND (t.fund_by IS NULL OR clock_timestamp() >= t.fund_by)
          AND (SELECT count(*) FROM round_wallets rw
               JOIN scan_checkpoints c ON c.wallet_id = rw.wallet_id
               WHERE rw.round_id = NEW.id
                 AND (c.through_time >= t.fund_by OR c.through_position >= t.end_position - 1)) = 2 THEN
        IF NEW.state = 'cancelled' AND paid_seats = 0 THEN RETURN NEW; END IF;
        IF NEW.state = 'refunding' AND paid_seats = 1 AND EXISTS (
            SELECT 1 FROM payouts WHERE round_id = NEW.id AND kind = 'refund'
        ) THEN RETURN NEW; END IF;
    ELSIF OLD.state IN ('funded','judging') AND NEW.state = 'refunding'
          AND paid_seats = 2 AND clock_timestamp() >= t.decide_by
          AND NOT EXISTS (SELECT 1 FROM decisions WHERE round_id = NEW.id)
          AND (SELECT count(*) FROM payouts WHERE round_id = NEW.id AND kind = 'refund') = 2
          AND NOT EXISTS (SELECT 1 FROM internal_judging_jobs
                          WHERE round_id = NEW.id AND completed_at IS NULL) THEN
        RETURN NEW;
    ELSIF OLD.state = 'funded' AND NEW.state = 'judging' AND clock_timestamp() < t.decide_by THEN
        RETURN NEW;
    ELSIF OLD.state = 'judging' AND NEW.state = 'settling'
          AND EXISTS (SELECT 1 FROM decisions WHERE round_id = NEW.id
                      AND decided_at < t.decide_by)
          AND (NEW.settlement_method = 'joint_spend' OR EXISTS (SELECT 1 FROM payment_submissions
                      WHERE round_id = NEW.id AND purpose = 'consolidate'))
          AND (SELECT count(*) FROM payouts WHERE round_id = NEW.id
               AND kind IN ('award','maintenance_fee','judge_fee')) = 3 THEN
        RETURN NEW;
    ELSIF OLD.state IN ('settling','refunding') AND NEW.state = 'finalizing'
          AND NEW.finished_at IS NULL
          AND EXISTS (SELECT 1 FROM outcomes WHERE round_id = NEW.id
                      AND kind = CASE WHEN OLD.state = 'settling' THEN 'award' ELSE 'refund' END)
          AND (OLD.state = 'settling' OR paid_seats IN (1,2))
          AND (OLD.state = 'refunding' OR OLD.settlement_method = 'joint_spend' OR EXISTS (
              SELECT 1 FROM payment_submissions WHERE round_id = NEW.id AND purpose = 'consolidate'))
          AND NOT EXISTS (SELECT 1 FROM payment_submissions WHERE round_id = NEW.id
                          AND exception_transfer_id IS NULL AND state NOT IN ('verified','skipped'))
          AND (SELECT count(*) FROM payouts p JOIN payment_submissions b
               ON b.round_id = p.round_id AND b.id = p.submission_id
               WHERE p.round_id = NEW.id AND b.exception_transfer_id IS NULL
                 AND (p.state,b.state) IN (('confirmed','verified'),('skipped','skipped')))
              = (CASE WHEN OLD.state = 'settling' THEN 3 ELSE paid_seats END)
          AND NOT EXISTS (SELECT 1 FROM payouts WHERE round_id = NEW.id AND state = 'pending') THEN
        NEW.finalize_after := NEW.state_entered_at;
        NEW.next_check_at := NEW.state_entered_at;
        RETURN NEW;
    ELSIF OLD.state = 'finalizing' AND NEW.state = pool_terminal_state(NEW.id) THEN
        deadline := OLD.state_entered_at + OLD.finalization_timeout_seconds * interval '1 second';
        IF NEW.finalized THEN
            IF NEW.cached_pool_cost_usd IS NULL THEN
                RAISE EXCEPTION 'incomplete pool execution costs';
            END IF;
            NEW.finalize_after := NULL;
            NEW.finalization_backoff_exponent := NULL;
        ELSE
            IF NEW.state_entered_at < deadline OR calculate_pool_cost_usd(NEW.id) IS NOT NULL THEN
                RAISE EXCEPTION 'expense timeout requires overdue missing costs';
            END IF;
            -- Smallest integer exponent whose delay is strictly greater than I.
            exponent := 1;
            WHILE (1::bigint << exponent) <= OLD.finalization_interval_seconds LOOP
                exponent := exponent + 1;
            END LOOP;
            NEW.finalization_backoff_exponent := exponent;
            NEW.finalize_after := NEW.finished_at + (1::bigint << exponent) * interval '1 second';
            NEW.next_check_at := NEW.finalize_after;
        END IF;
        -- Fence any pre-closure expense claim, including a still-live lease.
        NEW.finalization_generation := OLD.finalization_generation + 1;
        RETURN NEW;
    END IF;
    RAISE EXCEPTION 'invalid transition from % to %', OLD.state, NEW.state;
END $$;

CREATE TRIGGER valid_round BEFORE INSERT OR UPDATE ON rounds
    FOR EACH ROW EXECUTE FUNCTION check_round_transition();

CREATE FUNCTION queue_internal_decision() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO internal_judging_jobs (round_id) VALUES (NEW.id);
    RETURN NEW;
END $$;

CREATE TRIGGER enqueue_internal AFTER UPDATE OF state ON rounds
    FOR EACH ROW WHEN (OLD.state = 'collecting' AND NEW.state = 'funded'
                      AND NEW.judge_mode = 'internal')
    EXECUTE FUNCTION queue_internal_decision();

-- Evidence and agreement rows have no edit or delete path.
DO $$
DECLARE
    rel text;
BEGIN
    FOREACH rel IN ARRAY ARRAY['deployment_identity','schema_migrations','network_families','asset_standards','alternative_price_sources',
        'bitgo_wallet_keys','bitcoin_input_reservations','bitcoin_spends',
        'bitcoin_spend_members','bitcoin_spend_receipts',
        'proposal_revisions','proposal_targets','proposal_group_targets',
        'match_participants','endorsements','round_wallets','payment_instructions','round_terms',
        'round_authorizations','finalized_transfers','round_receipts','deposits','decisions','outcomes',
        'round_spending_reports','judge_subscription_wallets','lobby_events','round_events',
        'network_fee_observations','payment_fee_observations','execution_estimates',
        'asset_prices','exchange_quotes','denomination_eligibility','treasury_receipts',
        'treasury_allocations','fee_valuations']
    LOOP
        EXECUTE format('CREATE TRIGGER preserve_history BEFORE UPDATE OR DELETE ON %I
                        FOR EACH ROW EXECUTE FUNCTION reject_history_edit()', rel);
    END LOOP;
END $$;
```

Use the same sampled action time for the final endorsement and `closed_at`, or the final authorization and `collect_from`. Set `decided_at` to the accepted `decide` authorization timestamp. The isolated signer may spend participant funds only against committed consolidation or payout instructions in `SETTLING` or `REFUNDING` with no hold, or against an independent nonqualifying receipt with verified signed return authority and no hold. Use a separately authorized platform budget for sponsorship or direct funding, rent and account setup. Record any transfers from that budget separately so they can never qualify as deposits. Disallow direct writes by public API roles, updates to signed or finalized records, and deletion of history. A trigger cannot authenticate a caller or establish that an external payment settled.

[Contents](#contents)

## 14. Validation and rollout

### Release gates

Exercise [signal handling and drain deadlines](SHUTDOWN.md#deployment-and-verification) and [crash injection at each database and provider boundary](CRASH_RECOVERY.md#crash-injection-tests) before enabling an integration.

Run the same Go logic and PostgreSQL migrations in every stage. The initial deployment requires the managed routes in the [launch matrix](#network-coverage). Tests for future integrations can use isolated fixtures. Live signing-only tests are [expansion gates](#enabling-a-signing-only-network). No phase can infer a production capability solely from an earlier test. Keep features disabled until their evidence is recorded.

Require **three stages** before production approval. First run local deterministic and family-specific simulation tests. Then complete end-to-end integration on the provider test network, including independent scans, webhooks, signing, recovery and real testnet transfers. Finally verify mainnet configuration and market conditions through read-only operations. Retain evidence for each layer. A controlled real-money trial is optional. Without one, the first live transaction is the first complete test of production permissions, billing and provider execution. Limit initial volume and exposure, monitor every operation and automatically suspend new admissions on unexpected behavior. Keep recovery available.

| Stage | Required exercise and exit criteria |
| --- | --- |
| Deterministic tests | Fixture adapters for provider, chain, pricing, exchange, signatures and time. Exercise failures, real database races, crash recovery, billing and every lifecycle branch on each change. No external spend. |
| Live read-only probes | Verify real mappings, prices and batch timestamps. Probe indicative liquidity on the actual chain. Limit firm quotes to permitted validation. Do not sign or send. Keep these separate from routine tests. |
| Local Anvil fork | For each enabled ERC-20 pin its actual mainnet block and hash. Start with Base. Seed local balances. Execute deployed token rules, allowance and exchange calls against fork state. Verify exact balances, minimum proceeds, gas and reverts, then reset. Use fixtures for off-chain liquidity and expired quotes. No production keys or public broadcasts. |
| Circle test networks | Exercise all 10 [Circle test networks](#network-coverage) with independent payers. Test both winners, single- and double-seat refunds, exceptional returns, subscriptions, fees and recovery. For Base Sepolia use fresh SCAs at zero ETH and verify 9.50/0.30/0.20 USDC, each 5 USDC refund and zero swaps. Measure setup, first transfers, later transfers and fresh-wallet refunds. Use deterministic prices and liquidity. |
| Bitcoin Testnet4 | Use `tbtc4` with private Express and two fresh BitGo wallets per round. Verify recovery, address ownership, both winners, a net refund from either seat, both timeout refunds, early returns, no deposits, exact outputs without change and recovery after ambiguous co-signing or broadcast. Exercise the [Bitcoin settlement checks](#bitcoin-settlement). |
| Webhook and recovery readiness | Pass the [delivery and replay tests](#webhook-and-replay-tests). Use real test accounts for coverage and isolated fixtures for fault and load tests. Check production callback routing, enabled bindings, scopes, token monitoring, verification credentials and independent replay capacity. Confirm both fresh and historical destination coverage. |
| BitGo production readiness | Confirm enterprise permissions, production rates, fees, throughput and acceptance of the contribution, award and fee model. Require tested custody and recovery, restricted production access and independently verified Testnet4 consolidation, payout and net refunds plus read-only checks of the production enterprise and allowlist. Do not assume free commercial use. |
| Managed execution boundary | Run with the application broadcaster absent and blockchain RPC endpoints read-only. Confirm Circle manages signing and submission. Verify BitGo requires the local user signature and provider co-signature and handles broadcast. Reject any signing-only route even with a complete profile. |
| Read-only mainnet readiness | Review custody, licensing, funding, access, quotas, alerts and outages. Verify chain identity, issuer, precision, current implementation, finality, provider permissions, exchange paths, production sponsorship settings and billing configuration. |
| Optional controlled mainnet trial | After operator approval, limit exposure, exercise success and refunds, check actual permissions, reconcile charges and update estimates. Apply the same checks to the first live use if skipped. |
| Currency readiness | Test native assets and each enabled token standard. Validate exact amounts and a simulated or testnet non-target treasury sale with separate authority per exchange path. Reconcile two receipts into one trade. Prove recovery from exchange outages after collection, timeouts and excess exposure. |
| Initial deployment | Require a working listed payment currency, verified recovery, funding capacity and monitoring on all 11 networks. Check the 10 Circle routes and the independent BitGo Bitcoin route against their provider manifests. Verify `allow_application_broadcasts = false`, `allow_unlisted_assets = false` and joint spending and refund batching disabled for BitGo. Missing BTC readiness blocks the release. Open the validated routes together. |
| Ongoing expansion | Repeat the applicable tests for new chains, providers, standards and assets. Reconcile network changes with Circle's matrix and currency changes with the listing catalog independently. Disable new work during revalidation of affected capabilities. |

### Integration and regression matrix

| Area | Exercise and required result |
| --- | --- |
| Migration runner | Replay a fresh install for each environment twice. Assert stable seed IDs and foreign keys, one version row per migration, no network requests and no activation. Reject a mismatched database, missing environment, altered checksum or identity collision. |
| Registry | Check CAIP-2 against RPC, CAIP-19 against chain and locator, EVM case normalization, case-sensitive SPL mints, POL and Arc aliases. Race catalog discovery against a signed request. Obtain one asset. Reject token ID replacement, erasure or an unverified assignment. |
| Verification | Import reviewed network evidence for a native asset and reject reuse for an ERC-20. Reject wrong chain, expired artifact, implementation change, unauthorized publisher and stale worker generation. Assert at most two concurrent forks, state reset, timeout cleanup and no public writes. |
| Policy rollout | Verify fresh launch routes use 8,000 bps. Migrate two existing assets from 9,900 to 8,000 bps. Verify unchanged technical evidence and comparable history, invalidated economic passes and no stale activation. Then change batching and require both versions to advance. |
| Internal judges | Allow external Ed25519 assignments. Reject internal public claims, decisions and management even with valid proofs. Test missing secret, swapped ciphertext, revoked key during inference, malformed output, prompt injection, expired lease, lost receipt response and competing workers. Verify a new model affects only later listings. |
| Price worker | Simulate lease loss mid-batch. Reject stale writes and duplicate reservations. One hundred same-key misses cause one local refresh. Expire a source despite a warm cache. Test listed, off and required modes, a missing global observation and excess divergence. A local and exchange match alone cannot overrule the guard. |
| Swap parameters | Vary size and target. Check 100 bps becomes 10,000 ppm on all EVM calls and no taker on indicative prices. Invalidate cached results on tolerance changes. At 8,000 bps recovery still enforce the absolute floor and margin. A firm quote has its own expiry and authorized taker. |
| Gas history | Mix 101 comparable completed and refunded rounds across retired policies. Add newer cancellations, incompatible routes, all-skipped rounds with unrelated return charges, zero usage, `FINALIZING` rounds and newer terminal rounds awaiting expenses. Verify they leave room for 100 eligible rounds. Check that consolidation alone, payout alone and one paid refund alongside a skip each contribute one sample at 2×. Count charged retries and an atomic batch once. Check unchanged actuals, ordinary multipliers, sparse fallback and independent ramp counts. |
| [Currency ramping](#currency-ramping) | Race two matches for the last slot in separate sessions. Test both lock orders with first-writer commit and rollback. Check that a rejected promotion leaves only the first endorsement and no new receipt, wallet, reservation or event. Let the admitted round reach collection while full. In a separate run cancel before collection and retry the waiting command before expiry. |
| [Finalization](#finalizing-a-round) | Enforce [the timeout and retry cases](#round-progression-and-finalization-tests) for every outcome. No new pool send after resolution. Release a slot exactly once at closure, even when a charge is delayed. |
| [Cached pool cost](#cached-pool-cost) | Race closure against charge arrival in both orders. Verify the committed total against source charges after retries and corrections. Reject incomplete coverage when setting the flag or editing finalized charges. Allow a null cache on timeout. Check measured zero, an all-skipped round and Bitcoin allocations. Rebuild twice and verify identical values and ramp limits. |
| [Transaction cost recovery](#transaction-cost-recovery) | Exercise all four combinations of sent and skipped consolidation and payout for both batching modes. Check one skipped refund alongside one paid refund, a late return and the exact $4 and zero-net boundaries. Reject stale observations, early skips, altered prices, mixed consent, duplicate decisions, missing plans and attempted sends after a skip. Verify net progress, the two treasury components, retained units and conservation. For rounds with skips, verify one ramp increment only with a positive actual pool expense. |
| Scheduling | Check both 86,400-second defaults on account networks and Bitcoin, explicit zero, different payout and refund limits, omitted signed fields and an override above 86,400. Race two repricers. Preserve the first deadline after consolidation, crash or hold. Test one tick before and at the deadline, missing market data, sponsorship loss and exhausted preferences. A hard BTC cap still blocks an excessive fee after 24 hours. Honor the outcome even at a loss. |
| Solana | Compare two existing recipient ATAs with missing and closed destinations. Test rent changes, failure of ATA sponsorship despite transfer support and no assumed closure proceeds. |
| Treasury fallback | Simulate Circle covering transfers but rejecting the swap. Exercise compatible permit, pre-existing allowance, separately paid approval, unsupported SCA signature and native sell rejection. Lose the Gasless response. No second strategy spends until the first is reconciled. |
| Operations | Restart an idle web replica while the round and reconciliation workers continue. Verify Express is unreachable publicly, static egress is accepted and database/API credentials cannot read a judge seed or sign a withdrawal. |

### Round progression and finalization tests

Exercise `AdvanceRound()` directly inside a transaction with a controllable clock and recorded observations. Make unexpected network access fail the test. Repeat each case through command, webhook and scheduled entry points where applicable. Run guard and index tests against PostgreSQL with isolated fixtures, then exercise races in independent sessions. A service test clock cannot move the database clock. Seed appropriately dated fixtures for SQL deadline tests.

| Case | Required result |
| --- | --- |
| Dispatcher | Cover every row of the [transition table](#round-transitions-and-deadlines). Replay unchanged inputs. No duplicate obligations, events, version changes or external calls. The creation commit schedules provisioning. Cancellation removes the local wake-up. |
| Collection gap | With zero or one credit at cutoff, omit one checkpoint. Remain active. Supply the missing range and classify all timely payments before choosing cancellation, refund or funding. Test late discovery of a second credit after `decide_by`. |
| Payment safety | Leave an unresolved consolidation, unknown broadcast, pending output or unverified refund for longer than the expense timeout. Reject entry to `FINALIZING`, timeout closure, reissuance and fabricated skips. |
| Inline completion | Verify the last pool step with complete costs. Observe both guarded transitions in one event, one terminal timestamp, one capacity release, a complete cache and no expense job. Test all skips at zero actual cost. |
| Missing expense | Delay at least one charge in each of award, refund and mixed-skip paths. One tick before the deadline require active occupancy, null cache and no history. At equality, prefer complete evidence if present. Otherwise preserve the same outcome, set `finished_at`, release capacity and schedule terminal checks with `finalized = false`. |
| Immutable clocks | Try to change `state_entered_at` without a transition, backdate closure, reopen a terminal state, clear `finalized` or change `finished_at`. Reject or override attempts. Retries, lease changes and holds cannot restart a clock. Test hold release after the deadline. |
| Backoff | Try 30, 60, 64, 300 and 600 seconds. Check the [first delays](#finalization-work), exact doubling, saturation, persistence across restart and invalid caps. A stale lease, partial webhook, local wake-up or budget deferral consumes no scheduled attempt. |
| Race and recovery | Race a poll with a notification and with timeout closure in both lock orders. Expire a lease during a remote call. Reject stale writes. One fetch may supply both execution and fees. A verified submission disappears from `pending_submissions` even when cost work remains. Keep shared range coverage running. |
| Passive source | After timeout deliver a partial webhook. Make the last component available through an API only. The next scheduled check completes the financial flag once, leaves the outcome and timestamps intact and removes the round from both due indexes. |
| Eligibility | Occupy the only slot and time out. Admit one replacement at the same limit. Finalize the old round while another promotion races. Reassess on first qualification, count once and use the original completion date. A zero-cost skipped round and every unfinalized settlement stay out of both histories. |
| Reporting | Verify the $1.95 [provisional example](#provisional-pool-costs), replace the estimate with the actual once, and try an absent estimate, charged retry, missing sponsorship, duplicate batch evidence and unrelated return. Test BTC `feeString` present, absent and conflicting, missing historical price and late valuation. |
| Load | Run with 10,000 idle collections and a backlog of unfinalized settlements. Check that only due work is selected, no round evaluation makes a network call and enforcement of shared request budgets preserves execution and verification capacity. |

### Webhook and replay tests

Use deterministic signed fixtures with independent provider records and chain history. Run competing handlers against separate database connections. Exercise real notifications and missed delivery on Circle test networks and Bitcoin Testnet4. Keep simulated transfers and synthetic evidence isolated from production. Record binding, capability, observed headers, retry behavior, timing and reconciled results without exposing credentials.

| Case | Required evidence |
| --- | --- |
| Subscription setup | Validate Circle `HEAD` without an inbox write. Receive both transaction directions on wallets created before and after account registration. Test each allowed network and token type. Verify BitGo organization coverage for two fresh wallets, wallet fallback when necessary and a separate block hook. |
| Authentication | Accept actual signatures over exact bytes. Reject altered bytes, bad base64, an unexpected key algorithm, invalid HMAC, missing or duplicate signature headers, wrong provider account, unknown subscription, wrong enterprise, coin or network and cross-environment replay. Test key caching, rotation, unavailable lookups and oversized bodies. |
| Receipt and redelivery | Deliver the same ID concurrently. Require one encrypted work item and repeatable `200` responses after commit. A changed payload under the same ID produces a conflict record and an alert. Verify transient failures receive `503`. Kill the receiver before commit, after commit before the reply, and after acknowledgment. |
| Worker recovery | Crash during remote verification and before and after committing the downstream job. Reclaim at lease expiry. Reject stale completion and renewal. Retry a transient failure and audit a held item through resolution. Ensure an unresolved delivery cannot silently disappear. |
| Multiple observations | Deliver `COMPLETE` before `CONFIRMED`, then replay the same transfer under another event ID and through shared history. Match one movement once. Exercise two token logs, two Bitcoin outputs and a batch with several recipients. Test notifications preceding wallet registration or provider submission responses. |
| Classification | Distinguish both seats, subscription receipts, gas funding, treasury receipts and swaps. Process both sides of internal transfers without creating a contribution. Test incorrect amounts, unsupported tokens, late and duplicate payments. Reconcile a failed send before retry and charge each expense once. |
| Deadline during outage | Suppress notifications over the cutoff and exhaust delivery retries. Include a timely deposit that finalizes later and a deposit exactly at the upper bound. Block underfunded closure on a gap in either wallet. Recover both histories and verify one correct outcome, including timeout refunds if the decision deadline passed. Repeat for invoice expiry. |
| Chain recovery | Drop a Bitcoin block callback, reorder heights, paginate beyond one transfer page and simulate a reorganization. Hold contradictory evidence and recheck canonical outputs and signed depth. Exercise a skipped Solana slot, an incomplete index, a registration race, expired cursors and a provider outage with an independent reader. |
| Scale and cutover | Compare 10 and 10,000 already registered idle rounds away from cutoffs with identical source partitions and chain activity. No recurring per-wallet provider calls or empty-range checkpoint writes. Add one match and a wave of deadlines. Verify bounded queues, reserved settlement capacity, `429` handling, overlap with the legacy reader and safe rollback. |

### Pricing and capacity cases

**End-to-end loss test.** With each network cost below $4, qualify 100 XYZ, create and join, endorse and open collection. Drop the market price by 90%, remove all exchange liquidity and exhaust reference credits. Accept both timely deposits. Judge, consolidate and pay exactly 190, 6 and 4 XYZ. Assert no economic call on the settlement path, no market hold and a pending treasury sale. Repeat with one deposit and verify a full refund. A new 100 XYZ round cannot open collection.

Use 0.12 USDC per XYZ, a 10 USDC floor and the launch default of 80% recoverability. Assume valid fee and technical evidence. Compare exact fractions before rounding for display.

| Share | Reference USDC | Minimum USDC | Expected |
| ---: | ---: | ---: | --- |
| 50 | 6 | 5.98 | Reject below floor |
| 100 | 12 | 9.60 | Reject below floor despite exactly 80% recovery |
| 200 | 24 | 19.20 | Pass at exactly 80% |
| 500 | 60 | 55 | Pass |
| 1,000 | 120 | 80 | Reject below 80% recoverability |

| Case | Assertions |
| --- | --- |
| Mapping | Reject a lookalike, a delisted token and a changed contract. Preserve case-sensitive mints. An outage yields unknown. One shared coin ID never merges token requests across platforms. |
| Refresh | Queue 100 simultaneous misses once. Deduplicate shared coin IDs. Check sparse returns, stale timestamps, 515 and 516 IDs, 30 and 31 addresses per network, URL splitting, retries, fairness and rollover across workers. |
| Boundaries | Check 79.99%, 80% and 80.01% independently on both legs. Fail if either falls short by one base unit. A strong ratio cannot override a failed absolute floor or margin. |
| Hourly polling | Repeat a failed assessment and retry with a missing reference price between polls. Verify no additional reference calls, a single queue entry for the missing asset and inclusion in the next scheduled batch. Check that expired exchange quotes can still be obtained on demand. |
| Price version | A refreshed reference invalidates an old assessment even if quotes remain valid. A newer rejection hides an older pass. Losing one share leaves independently eligible shares usable. |
| Costs and peg | USD expenses use current USDC/USD. Test depeg, high quotes, missing fees, shortfall by one target base unit, slippage counted once, direct native funding and a larger batch masking an unviable individual fee. |
| State and deadline | Recheck creation, join, quick play, promotion, provisioning and collection under lock. Expire evidence while a command waits. Block advancement, allow departures and keep the original cutoff. Recover an open listing without a state change. |
| Sponsorship | Reject an EOA on the sponsored Base route, wrong account policy, a first deployment over cap, a disabled billing account and two concurrent reservations for the last capacity. Test reset with an unresolved payment and a charged failure. |
| Environment | Fail closed on wrong RPC chain, production test key, fixture prices in production or cross-deployment replay. Assert no development signer can broadcast to mainnet. |

### Treasury and reporting cases

| Case | Assertions |
| --- | --- |
| Inventory | Crash after confirmation. Backfill one receipt on repeated reconciliation. Exclude incomplete rounds, internal judge fees, unexpected balances and subscriptions. No identity swap. |
| Batch | Compete for the same units, allocate partial receipts and mix incompatible networks. Reject over-allocation, incomplete totals, wrong wallet, approval spender, receiver or chain. Sum deterministic results and costs to the exact batch totals. |
| Unknown spend | Crash after approval and after submission. Verify separate IDs. A late confirmation consumes the reservation once even after quote expiry. No release or second dispatch on an unknown result. |
| Provider usage | Race first insert and increments across connections. Verify hourly UTC boundaries, business rollback, caller cancellation, throttling and successful retry. A failed usage write never retries a payment. |
| Wallet billing | Two addresses in one call count twice for the period. Repeated polling leaves that count unchanged. An abandoned wallet counts. An address active on both sides of a reset counts in each period. |
| Charges | Duplicate and out-of-order callbacks, missing USD, charged failure, two operations in one bundled transaction. Count each operation once. Invoice adjustments replace estimates and never duplicate charges. |
| Reports | Test missing valuation backlog, provisional data, zero-revenue months, partial conversions, unsold inventory and UTC boundaries. A $0.30 fee, $0.05 observed bill reconciled to $0.06 and $0.02 subscription expense yield $0.22, with no second revenue on sale. |

### Pairing and money movement

Run the race cases with two independent connections against the same database. Pause one transaction after it locks the parent, start the other, then release the first. Repeat in reverse order and with the first transaction rolled back.

| Scenario | Required assertions |
| --- | --- |
| Two joins for one seat | One current membership per seat, one review match with two different identities, no round. |
| One proposal lacks a target in this asset | Refuse the join even if it accepts the same symbol on another network. |
| Signer participates on two chains | Reuse the signing identity. Validate payment addresses independently on each chain. |
| ETH target of 100 ETH | Preserve all 21 digits of `100000000000000000000` without rounding or overflow. |
| Bob leaves, then rejoins | Original membership and match closed. New membership and match IDs. The original endorsement remains readable and cannot promote the second pair. |
| Both endorse simultaneously | Exactly two endorsements, one successful match, one terminal lobby, one round, two independent wallet requests. A retry returns the same round ID. |
| Leave against second endorsement | Either one waiting member and no round, or one matched lobby and one round. No participant substitution. |
| Crash before promotion commits | No partial handoff or provider call. Retrying can create exactly one round. |
| Cancel with wallet creation in flight | Preserve both assignments, reconcile late callbacks, retire each wallet and release no instructions. |
| Missing or reused wallet | Reject a commit with only one reservation, a repeated wallet UUID, provider reference, address or SPL ATA, or a wallet from another round. Stay in provisioning while either address is unresolved. |
| Sponsored deposits | One sender pays both seats or switches wallets after signing. Credit by destination. An omitted award or refund address fails on every network. |
| Partial or excess transfer | Two half-shares or one oversized payment leave the seat uncredited. One exact qualifying transfer credits it once. Apply the signed return policy independently to each nonqualifying transfer. |
| Change the asset, one destination or the contribution in a signed message | Reject the mismatch. One authorization alone cannot open collection. |
| Second authorization against cancellation | Exactly one of `COLLECTING` and `CANCELLED`. A cancelled round cannot reopen. |
| Wrong asset, wrong destination, duplicate log, second payment or transfer at `fund_by` | No extra credit. A repeated log is deduplicated. Queue distinct ineligible transfers for verified return. |
| Two BTC outputs in one transaction | Credit each correct seat once by `vout`. Reject a repeated output, wrong destination, insufficient confirmations or height at `end_position`. |
| One deposit and a lagging scanner | No refund until both scans cover the cutoff. An on-time second payment that finalizes late still funds the round. |
| One funded seat at cutoff | Test both seats separately, including a sponsor. Verify the applicable v8 net return or skip, v7 full return or BTC net return. No consolidation, maintenance, judge fee or award. |
| Cancellation and late deposits | Cancel with zero, one and two early payments. Test missing preferences, late provisioning, retired wallets, sponsor sends, distinct duplicate amounts and post-completion transfers. One pending liability per uncredited receipt, no reopened round, one verified return per payment. |
| Decision race | Run timeout against a valid decision just before, at and after the deadline. Try both `funded` and `judging`, including late finality and revoked keys. Either one accepted award or exactly two fee-free refunds. No refund of award inputs. |
| Double return | Commit two submissions from distinct wallets. Reject a swap of seat destinations, duplicate submission, missing payout or premature completion. Crash after one confirmation, recover the second and verify both inputs resolve to refunds. |
| Extra funds during settlement | Pay a full share plus an independent partial transfer. Finish the award from the two qualifying inputs only. Verify the separate refund cannot reuse any payout evidence or accepted BTC input. |
| Base USDC batch, either winner | Finalize 5 USDC from B to A first. Require one submission from A with three transfers of 9,500,000, 300,000 and 200,000 units. Verify distinct indexes even for an internal judge, one progress credit and no duplicate charge. |
| Batch failure and recovery | Revert the last call. Verify no payout and no second consolidation. Crash after acceptance and replay callbacks. Reject mixed submission modes, a partial commit, duplicate logs, the wrong token and a successful outer transaction with a failed user operation. |
| Separate EVM transfers, 5 USDC per seat, judge fee delayed | One 5,000,000-unit consolidation, then one 9,500,000-unit award, 300,000-unit maintenance fee and 200,000-unit judge fee. Progress increases once. Completion waits for all three confirmations. |
| BTC success | For two 500,000 sat deposits, confirm 499,500 from wallet 2, then spend this and wallet 1’s deposit. Verify 950,000 to either winner, 28,500 to maintenance and 20,000 to the judge. Check 500 and 1,000 in platform-borne miner fees, 30,000 gross, 28,500 net and 1,500 valued in the cost cache. Confirm only net treasury inventory and no double expense. Reject change, extra inputs, wrong deductions, merged outputs, incomplete verification and double spending. |
| BTC single refund | For either seat spend only its accepted 500,000 sat outpoint. At 600 sats pay 499,400. Reject the gross output, a double deduction, a provider surcharge or charging an estimate. Verify the recipient bears 600 sats and the pool cost includes its USD equivalent. Verify zero platform revenue and zero platform miner expense. |
| BTC refund batch | Require two authorized refunds. Disable pairing on the launch mapping. On a capable fixture test equal and unequal shares, 900 sats split 450/450 and 901 split 451/450. Reverse the first member, then retry without changing that order. Verify each round records only its own valued allocation and the two costs sum to the entire fee. Reject missing permission, extra inputs, partial confirmation, an incorrect fee split, a second receipt or a second send. |
| BTC fee limits | Exercise both caps, an unspendable output, rate changes after consolidation, a provider rebuild, delayed approval and a reorganization. Hold unsafe work. Reconcile first and resume without repeating a confirmed step. Never reduce the award or judge compensation. |
| BitGo custody and retries | Reject reuse of a wallet, key binding, address or outpoint. Crash between wallet generations, after the first signature and after provider acceptance. Verify recovery and no duplicate spend. Exclude unexpected funds from deposit credit and award plans. Keep all secrets out of logs and database records. |
| Bitcoin joint spend (future fixture) | Require two independent wallets. Reject missing outpoints, unsupported signing, an extra consolidation, lost capability before collection or a change in signed method. Confirm all three outputs atomically. |
| Same proposal wins in BTC, ETH and USDC | Separate counts, totals and remaining targets per asset. USDC on a second network with no award still shows zero. |
| Stale worker, conflicting chain history or overdue judge | No duplicate transfer or silent reassignment. Unresolved external effects remain under review. |

### Verification, authentication and settlement cases

| Scenario | Required assertions |
| --- | --- |
| Identity compatibility | Test valid and malformed EIP-191, Ed25519 and BIP-322 proofs against shared renderer fixtures. Reject aliases, unsupported scripts, wrong network, altered fields and cross-action reuse. A Bitcoin signer may receive an SPL award. |
| Public polling | Filters by owner, participant and judge reveal only public data. Assert a matching ETag gives `304`. Verify no addresses, private events, evidence or provider identifiers in responses or logs. |
| Restricted reads | Exercise every protected GET. A nonmember, wrong seat or different judge fails. A command for R1 cannot read R2. Two replicas racing one nonce return data once. No durable evidence row. A new signed nonce succeeds while authorized. |
| Mutation coverage | Exercise all 20 actions. Missing signatures and altered guards fail. Check one authorization and one receipt per accepted mutation. An identical retry rechecks access. Service timeouts have no actor or command. |
| Forked contract | Compare normal, fee-on-transfer, misleading logs, nonstandard returns, rebasing and paused tokens at a fixed block. A 150-unit limit excludes the 100-unit share when a 190-unit award fails. Test both winners and both single refunds, a two-seat timeout and nonqualifying returns. |
| Verification lifecycle | Require policy, contract and route match. Reject stale, failed, unapproved and review-required results even after a previous pass. A stale worker cannot reinstate eligibility. A manual price cannot override broken settlement. |
| Automatic fee quote | For a 100-unit share that requires conversion, require a firm quote for exactly 6 units. Reject indicative prices, missing liquidity, wrong contract, network, amount or output, and stale evidence. Accept break-even and reject a shortfall of one target base unit. Never submit a swap during verification. |
| Quote scope and expiry | Require separate evidence for every eligible amount on each route. Keep unaffected passes. Bound economic expiry by the earliest quote deadline. Keep technical expiry independent. Test exchange outage, refresh, operator review and a manual valuation without approval. Verify expiry blocks new funding without changing an existing payout or refund. |
| Change during a round | Upgrade proxy, stale quote, unsupported destination or missing gas before collection blocks funding. After collection preserve obligations, continue scanning and hold affected payments until safe. |
| Consolidation | Reject wrong source, destination, amount, token account, depth or deposit reused as evidence. Block payouts until final. Simulate a crash after send. Reconcile once and count only the final award toward progress. |

### Normalization and admission cases

| Scenario | Required assertions |
| --- | --- |
| Open registration and standard amounts | Concurrent discoveries of one ERC-20 share an ID. Reject disabled, suspended, unsupported, illiquid market-only and transfer-tax assets. A manually reviewed token needs explicit approval and all economic checks. Reject below-floor amounts, 2.50 USDC, fractions and client-defined terms. |
| Concurrent template resolution | Two 5 USDC requests under one template and asset obtain one ruleset even with different judges. An existing lobby keeps its amount. A price review affects subsequent admission checks on that lobby. |
| Reused or misdirected evidence | An old message with a different action, deployment, subject, signer or nonce fails. Reusing a receipt for a different request fails. A judge command cannot authorize a contributor seat. Attempts to update or delete evidence fail. |
| Round authorization links | Wrong match, wrong seat, wrong signer, expired before acceptance or wrong action cannot open collection. Two valid links permit deposits. |
| Automatic deposit discovery | Suppress every webhook. Recover timely funding and a 3 USDC deposit after settlement from shared history. Crash on both sides of the cursor commit. Replay overlapping pages. Assert one return, no second credit and no change to the completed round. |
| Historical wallet volume | Add 100,000 retired destinations. Process an empty range, then one match. Assert no per-wallet calls or checkpoint writes for idle retired wallets. Exercise both address indexes, wrong networks, a missed registration, a late provisioning callback, a coverage gap and an expired source cursor. Advancing the stream alone cannot close an underfunded round. |
| Spending reports | Reject a report before award confirmation or from the losing seat. A successful retry returns the original report ID. Verify one immutable signed report and one publication event. |
| Wallet boundaries | Reject external provisioning, reused round wallets, an address from another wallet, a subscription job as a round wallet and mismatches of asset, route, custody or network. Retirement never permits reuse. |
| Judge selection | Explicit, trusted-list and random paths exclude suspended, unavailable, unpaid external, wrong-asset and participant identities. No match silently replaces the advertised judge. Recheck at promotion. |
| Registration and address changes | Discover a judge before the first ruleset and list them once after adding denominations. Require fresh authorization for a profile edit or wallet change. Reject a stale address, wrong signer or modified token account. A disable blocks future selection. Replacement after signing cannot redirect the payment. |
| Internal assignment | Public registration cannot claim internal mode. An internal signer requires no subscription or registered payout. Queue once on funding. A stale lease loses. The same treasury receives two independently evidenced fees. |
| Configured subscription price | Reject missing pricing and client overrides. Issue a request at 5 USDC, then raise the configured price. The existing request still accepts exactly 5 USDC and the next request uses the new price. |
| Pending subscription | Concurrent requests create one pending window. Wrong beneficiary, wrong asset, wrong amount, reused transfer or simultaneous round credit fails. No expiry until a complete finalized scan. |
| Early renewal | Two valid payments in distinct windows yield 1,440 hours. An identical retry cannot extend coverage twice. After lapse, restart from acceptance. Existing rounds survive expiration. |
| Decision and progress | Reject a mismatched judge or missing fee. A 10 USDC round adds 10 USDC to the judge's history and 9.50 USDC to the winner's progress upon award confirmation. Test the exact 720-hour boundary and separate networks. |
| Internal or external refund | With one deposit apply the signed refund rule. Check both v8 excess and BTC miner deductions on their respective routes. Record no maintenance or judge fee, decision or judge volume. |

### Network and provider cases

Use two provider fixtures with different identifiers for the same network. Exercise the network adapter with decoded chain fixtures as well as the database checks. Provider capability flags describe tested operations. A successful SQL installation alone cannot verify them.

| Scenario | Required assertions |
| --- | --- |
| Route selection | Check all five enable flags and route capabilities. Reject a missing managed capability, unsupported refund path or asset on a different network. Equal priorities break by mapping UUID. A managed outage cannot select an application route at launch. |
| Launch inventory | Remove a managed network, reader, required fee source or viable listed asset and check that release validation fails. Verify separate test and production IDs. Reject a missing BitGo integration or a missing second Bitcoin wallet. Absence of NEAR, generic EVM and the application worker must pass. |
| Signing-only exclusion | With the policy absent or false, enable all mapping flags on a verified signing-only fixture. Check that it yields no eligible route, new proposal target, subscription, funding instruction or treasury trade. Reject NEAR or generic EVM codes labeled as managed. Discovery cannot activate them. |
| Managed Arbitrum | Reconcile a pending transaction without relying on cancellation or acceleration. |
| Currency policy | Test native, issued, newly listed, delisted, unknown, stale and unmapped assets. Even manual approval and alternative price evidence cannot admit an unlisted currency at launch. Under future opt-in require matching current source evidence. Never admit unknowns. Complete existing payments after delisting. |
| New currency or family | Register a second listed token on a live route and publish tested amounts without a release. Exercise a zero-decimal asset, an amount wider than 256 bits, a fractional unit and a pool above the adapter limit. Exercise a fixture family and standard through discovery, signatures, verification, pricing, wallet creation, settlement, subscription windows and refunds. |
| No local USDC | Verify independent, sized benchmark evidence and a real local fee path. Reject expired or missing evidence, inconsistent environments, a remote target or a synthetic cross-chain quote. |
| No route at promotion | Roll back the second endorsement and handoff. A retry before expiry may succeed once a valid mapping is enabled. |
| Disable during selection | Race a route update against wallet insertion in both orders. Either reselect before commit or retain the already bound mapping. Never call both providers for one wallet job. |
| New preferred provider | Round 501 still pays or refunds through its original wallets after disabling its mapping. Round 504 selects the new provider. Updating the old wallet's route or filled reference fails. |
| Ambiguous provider result | Keep the original operation ID. A new priority, a repeated callback or an expired lease cannot create another payment. |
| Wrong network or token | The same payer, destination, symbol and amount on another network or an unapproved bridged token never credit the seat. Deduplicate the same finalized transfer reported by two providers. |
| Solana SPL | Verify owner and mint, wrong ATA, missing token account, unrelated fee payer, two transfers in one transaction, long transaction signature and duplicate inner instruction. Hold on ambiguous evidence. |
| Solana window | Accept a finalized slot at the start with no timestamp. Reject the exclusive end. A missing block stalls cutoff until fetched or proven skipped. |
| Solana refund | Check the exact refund owner and ATA, including a closed ATA and insufficient SOL. Never redirect payment. |
| Arc USDC | One underlying balance, one six-decimal funding record, exact 18-decimal gas accounting and no duplicate deposit or progress. |
| Grouped USDC goal | Two eligible wins on different networks add once each. Reject an unlisted network, incompatible decimals, mixed environments or a second target for the same asset. Adding a group member later leaves the signed list unchanged. |
| Settlement and fees | Test both outcomes with native and token assets. Verify v8 cost decisions, v7 gross payouts and BTC net settlements against the signed version. |
| Cost floor and operating funds | Compare sponsored and direct gas funding, include residual balances and reject an uneconomical offer. A top-up equal to the share credits no seat. Reject an operating wallet as a seat or subscription wallet. |

### Enabling a signing-only network

This is a later rollout, independent of the currency listing policy. Enable one concrete network at a time. Keep the existing round state machine, signed agreement, two-wallet model and exact payout rules.

1. **Register a disabled route.** Select a specific chain from a trusted directory and verify its identity, endpoints and environment. Use `execution_mode = application`. Keep `provider_networks.enabled` and `application_verified` false while staging. For generic EVM the shared `EVM` code identifies a Circle wallet integration. Give each chain its own registry ID (for example `eip155:56` for BNB Smart Chain), RPC endpoints, fee budget, finality policy and catalog mappings. Never pool chain histories or accept caller-supplied RPC endpoints.
2. **Install and test the extension.** Connect Circle signing, direct funding, the [broadcast worker](#application-broadcasts), journal, independent scanner, balance reader and alerting. Bind them to the versioned `execution_profile`. Run the applicable [network rules](#network-specific-rules) on testnet in an isolated deployment. Validate key access, transaction construction, replay protection, costs, continuous scanning, recovery and finalized effects. Test both winners, each refund, subscriptions and treasury execution without managed callbacks.
3. **Activate explicitly.** Verify that all other unapproved application mappings remain disabled. Record the tested profile, signer capabilities and approval. Enable `allow_application_broadcasts` under the deployment lock, then enable only that verified mapping and the exact listed assets and amounts that pass normal admission. Use a restricted rollout for mainnet validation before public discovery. The deployment switch alone cannot qualify a route. Leave `allow_unlisted_assets` unchanged.
4. **Withdraw safely.** Disable the affected mapping for new admissions. To stop all new application routes reset the execution policy to false. Recheck the gate at promotion and before opening collection. Keep workers and credentials for pinned obligations until all payments, refunds and uncertain effects are reconciled. Managed routes continue independently.

| Expansion test | Required assertions |
| --- | --- |
| Opt-in and rollback | A complete profile becomes selectable only after both deployment and mapping approval. Reject missing signing capability, unverified profiles and absent direct fee funding. Disable the mapping mid-round and fulfill previously opened payment windows using the original wallet. |
| NEAR effects | Test account setup, access key changes, storage registration, delayed and failed receipts, attached funds, duplicate events and a credit near cutoff. Confirm the scanner covers all relevant shards. Hold incomplete evidence. |
| Journal recovery | Crash before and after signing and sending. Race a retry and a delayed successful result. Prevent reuse of a live nonce or a second effective operation. Check failed and expired attempts against final effects before replacement. |
| Generic EVM | Configure two real chain IDs with the same Circle code and address. Reject a wrong node or chain ID, keep nonces, balances, charges and scans separate, test direct gas and recover an unknown submission. |

### Query plan checks

Load representative active and historical data in a disposable database, run `ANALYZE` and inspect `EXPLAIN (ANALYZE, BUFFERS)` for the [common reads](#access-patterns-and-indexes). Test selective lookups by asset, judge, contributor and round, then inspect due cutoff queries and the oldest inbox claims.

Exercise `due_rounds`, `pending_submissions` and `due_finalizations` independently with many future checks and few due rows. Compare plans before and after completion and verify that unfinalized or zero-cost skipped rounds cannot crowd eligible rows out of the gas sample. Check partial index use with many completed deliveries, active leases and a few expired ones. Compare provider request counts with many idle collections against a fixed stream of chain activity. Check rows visited, sorting and latency as completed rounds and expired subscriptions accumulate. For the renewal test include both the judge and wallet predicates, and cover an adjacent window as well as an overlapping one.

### Migration and activation

This is a fresh-install reference. For an existing deployment apply the [ordered Go migrations](#identifiers-and-seeds) with an explicit upgrade path.

1. Keep old renderers, agreements, evidence and wallet mappings readable. Inventory active work first. Back up and rehearse restore and replay on an isolated copy.
2. Seed family and standard definitions. Backfill canonical locators, movement kinds and existing time windows. Classify managed and signing-only routes separately. Register the managed BitGo profile, verify key recovery and require two independent wallet IDs. Use `deduct` and version 7 consent for new BTC rounds. Honor earlier agreements under their original fee terms through reconciliation. Keep historical shared-wallet records on their original recovery path. Install `execution_policy` with application broadcasting disabled before switching the admission views. Keep existing wallet IDs and signed terms stable. Add nullable history links and new tables before enabling new writes. Keep unknown historical facts explicit. Never fabricate old quote IDs, activation times or billing amounts to satisfy fresh-install constraints. Grandfather existing signed obligations through a versioned compatibility path.
3. Verify unit scales and maximum amounts, and check stored integer values before changing amount types. Install the listing gate with unlisted assets disabled. Import the deployment manifest and register verified policies, addresses, budgets, listing mappings and tested accounts disabled. Collect technical evidence for each launch standard, including native currency. Advance admission policy versions. Deploy the technical `finish_verification()` guard, separate `check_assessment()`, readers, writers and transition checks together. A historical generic native-gas quote cannot grant new admission.
4. Verify the new policy, prices, exact quote legs or identity branches and capacity before enabling a route. Serialize activation. For a first approval, turn on the verified flags and publish the initial economic pass inside one transaction using precomputed evidence. Roll back if no amount passes. Keep public admission closed until the managed launch matrix passes. Use the separate [signing-only rollout](#enabling-a-signing-only-network) for later extensions. Reconcile pre-existing payment work by pinned ID independently.
5. Roll back activation by stopping new admissions and discretionary trades, preserving existing workers and evidence. Never undo a confirmed external effect with a database rollback.

**Upgrade details.** Backfill verified CAIP keys with collision checks while preserving all existing primary keys. Map the old single policy counter to both new counters initially and require fresh evidence of each new check. Separate native and token verification modes. Rebuild local and global observations from validated sources. Keep stale passes unavailable. Translate the previous platform-operated judge mode to `internal` in new records, retaining old signed bytes. Only provision active internal judges with their real persistent keys and reviewed model revisions. Never invent a past configuration or silently change an assignment.

**Round progression and financial history.** Upgrade in this order.

1. Deploy readers that understand `FINALIZING` and terminal settlements with incomplete costs. Make the API distinguish chain confirmation, closure and financial completion. Inventory open leases, active holds, missing evidence and versions of existing workers. Drain or fence earlier transition and expense writers before changing the guards.
2. Add the [round fields](#rounds-wallets-and-authorizations) in a compatible stage. Relax the old equivalence between a settled state and a populated cache and the restriction of `finalize_after` to `finalizing`. Add state and funding checks for `finalizing` where needed. Backfill `state_entered_at` from the most recent real transition, using `created_at` for initial provisioning and the original `finished_at` for terminal states. Use the event timeline for active rounds. Do not start every active clock at migration. Investigate missing or contradictory timestamps before enforcing the constraints.
3. Pin timeout, interval and exponent cap. Install [expense and estimate records](#usage-and-provider-billing), [cost functions](#cached-pool-cost) and the new lock order. Match past attempts and fees by verified identity. Reconstruct only evidenced per-transaction estimates. Rebuild BTC allocations and their USD values using verified execution-time prices. A previous zero representing an already deducted miner fee is insufficient evidence. Reconcile net revenue, gross fees and bearer totals before enabling the updated reports.
4. Backfill in bounded batches under the round and asset locks. For each terminal settlement verify the outcome, payment evidence, full attempt coverage and `calculate_pool_cost_usd`. Set `finalized` and the cache together only for complete actuals. Keep incomplete historical settlements terminal with a null cache and schedule the first exponential check. Preserve any existing valid exponent and due time on replay. Leave cancellations and active rounds unfinalized with a null cache. Retain all original settlement timestamps, signed agreements, payment IDs and recorded skips.
5. Set `next_check_at` from [current state and deadlines](#scheduling-round-checks). For an existing `FINALIZING` round restore the original timeout and schedule any overdue evaluation immediately. Restore expense work for each unfinalized settlement and clear it elsewhere. Invalidate obsolete leases. Install the guarded transitions, new constraints, `due_rounds` and the expanded `due_finalizations` predicate together. Validate the data before enforcing non-null fields. Resume payment and reconciliation from committed instructions without resubmitting confirmed transfers.
6. For [currency ramping](#currency-ramp-enforcement), install the two asset settings and the `fixed_asset` trigger's mutable field list. Rebuild `ramp_qualifying_rounds` and `recent_cost_samples` with their finalized predicates. Check `active_rounds_by_asset` against terminal timestamps. Compare preview counts, limits and gas samples against source evidence, including corrected skips and late completions. Switch `currency_ramp_limit`, the promotion guard and gas query together. Invalidate stale statistics and reassess first qualifying rounds before admitting new work. Let any existing over-cap rounds finish.
7. Start the round and reconciliation loops and replay delayed notifications. Monitor queue age, hold reasons, stale claims, expense timeouts and qualification changes. Rehearse rollback with outstanding terminal expense work. Preserve the new semantics in recovery readers and writers. Do not restore a worker that treats all closed rounds as financially complete.

For [v8 cost recovery](#cost-recovery-consent), keep the v7 renderer and payment paths. Install the new states, consent and plan constraints, views, signer checks and reconciliation together. Set historical `payouts.skipped` to false. Enable new templates only after verifying both signing clients, sponsor disclosures, the judge's fee terms, operational permission to retain balances and the legal treatment of permanent assignments for each supported jurisdiction. Rehearse clock expiry, unavailable evidence, delayed confirmations and crashes across each step. Roll back new offers independently of work already authorized.

Deploy new receipt classification, timeout handlers, signing permissions and per-wallet refund indexes before enabling the revised agreements. Follow the [webhook cutover](#webhook-cutover) for existing destinations. Do not resubmit paid liabilities. Preserve unknowns for investigation and obtain any missing signed authority. Introduce original readiness, immutable deadlines and terminal timestamps from audited events. Never add a discretionary delay to an earlier agreement. Keep legacy obligations on their original protocol until resolved.

### Webhook cutover

1. Inventory provider accounts, existing subscriptions, in-flight sends, historical destinations and the last proven chain boundaries. Map each account to the right provider ID without breaking pinned foreign keys. Install the subscription, inbox, conflict, registration and index changes. For existing checkpoints add `proof_ref` as nullable during migration. Verify or rebuild coverage before making it mandatory. Keep an unproven checkpoint out of closure decisions.
2. Deploy receivers with no signing authority, verification clients, durable workers, metrics and alerts first. Configure separate HTTPS endpoints and verification credentials in test and production. List and reconcile existing subscriptions before creating new ones. Bind returned references, test reachability and enable only verified topics. Use test networks for live delivery exercises and read-only checks for production readiness.
3. Start shared readers at verified boundaries. Register existing addresses in resumable batches, including subscriptions and retired destinations. Overlap historical backfill, webhooks and the existing reader. Reconcile receipts, classifications, unresolved operations, holds and repayments against the same canonical transfer keys. Allow only the normal state handlers to apply financial effects.
4. Switch primary discovery per verified source after comparing both paths through a common finalized boundary and testing a notification outage. Drain old jobs and remove the recurring wallet sweep. Confirm no gaps during the switch, then monitor delivery and replay lag under load. Keep deadline processing and periodic history reconciliation enabled permanently.
5. On rollback stop new admissions for affected routes, preserve the inbox, receipts, leases, registrations and cursors and restore the last verified reader with overlap. Drain already acknowledged work with a compatible worker. Retain old bindings until in-flight deliveries are reconciled. Never restore a database snapshot over newer financial activity or repeat a submitted spend.

### Install the schema

For an empty disposable database, the following command installs just the schema. The API examples and transaction sketches are design specifications. Implement the handlers and test the concurrent interleavings separately.

```sh
awk '/^```sql$/ { sql=1; next } /^```$/ { sql=0 } sql' ARCHITECTURE5.md |
  psql -X -v ON_ERROR_STOP=1 --single-transaction -f - "$DATABASE_URL"
```

After installation, run the [progression tests](#round-progression-and-finalization-tests) and [economic cases](#pricing-and-capacity-cases) with disposable fixtures. The following read-only checks support a populated test deployment. The first query should return no rows. The second shows the backlog by phase, including records under review. Separate a missing execution expense from the later invoice reconciliation backlog.

```postgresql
SELECT id, state, finalized, finished_at, cached_pool_cost_usd
FROM rounds
WHERE finalized IS DISTINCT FROM (cached_pool_cost_usd IS NOT NULL)
   OR (finalized AND cached_pool_cost_usd IS DISTINCT FROM calculate_pool_cost_usd(id))
   OR (finished_at IS NOT NULL AND finished_at IS DISTINCT FROM state_entered_at)
   OR ((next_check_at IS NOT NULL) IS DISTINCT FROM (state <> 'cancelled' AND NOT finalized))
   OR ((finalize_after IS NOT NULL) IS DISTINCT FROM
       (NOT finalized AND state IN ('finalizing','completed','refunded','settled_with_skips')));

SELECT state, count(*) AS awaiting_costs,
       count(*) FILTER (WHERE hold_reason IS NOT NULL) AS held,
       min(state_entered_at) AS oldest_entry, min(finalize_after) AS earliest_check
FROM rounds
WHERE NOT finalized AND state IN ('finalizing','completed','refunded','settled_with_skips')
GROUP BY state;
```

[Contents](#contents)
