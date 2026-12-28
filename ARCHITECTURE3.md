# 1F91D · Architecture 3 · Signed commands, asset verification and funding

**Two contributors choose a judge, endorse each other's proposals and authorize one round.** Each contributor occupies one of two seats. Each seat has its own deposit wallet and owes the same amount in the same asset. Either contributor or a sponsor can pay.

For example, two 5 USDC deposits fund a 10 USDC pool. The winner receives 9.50 USDC, the platform receives 0.30 USDC for maintenance and the judge earns 0.20 USDC. If only one seat receives a qualifying deposit by the deadline, the full 5 USDC goes to that seat's signed refund address.

## Contents

| Section | Topics |
| --- | --- |
| [Design decisions from Architecture 2](#design-decisions-from-architecture-2) | Assets, denominations, rulesets, judge selection and compensation, wallet associations and authorization records |
| [Design decisions in Architecture 3](#design-decisions-in-architecture-3) | ERC-20 verification, independent funding, settlement costs, signing identities, access and retries |
| [1. Architecture](#1-architecture) | [When choices become final](#what-the-service-chooses) · [Network coverage](#network-coverage) · [Wallets and evidence](#wallet-ownership-and-signed-evidence) · [Proposal progress](#proposal-progress) |
| [2. Lifecycle](#2-lifecycle) | [What each transition commits](#what-each-transition-commits) · [Departures, cancellations and timeouts](#departures-and-timeouts) |
| [3. Matchmaking API](#3-matchmaking-api) | [Authentication](#one-signed-command-format) · [Read permissions](#public-status-and-restricted-reads) · [Matchmaking](#browse-join-and-review) · [Judges](#judge-directory-and-payments) · [Rounds](#authorize-fund-and-settle) · [Signed terms](#what-the-contributors-sign) |
| [4. Transactions and races](#4-transactions-and-races) | [Retries](#one-command-one-result) · [Seat allocation](#locking-the-last-seat-and-handling-a-departure) · [Round creation](#creating-a-round-and-opening-collection) · [Concurrent requests](#which-request-wins) · [Provider selection](#selecting-and-pinning-a-provider) · [Worker recovery](#durable-provider-operations) |
| [5. Deposits and settlement](#5-deposits-and-settlement) | [Adapters](#network-and-provider-adapters) · [Network rules](#network-specific-rules) · [Finality](#collection-windows-and-finality) · [Deposits and refunds](#deposit-attribution-and-refunds) · [Award and fees](#award-settlement) |
| [6. PostgreSQL schema](#6-postgresql-schema) | [Table relationships](#6-postgresql-schema) · [Access patterns and indexes](#access-patterns-and-indexes) · [Financial safeguards](#guard-the-financial-transitions) |
| [7. Acceptance tests](#7-acceptance-tests) | [Verification and settlement](#verification-authentication-and-settlement-cases) · [Admission](#normalization-and-admission-cases) · [Networks and providers](#network-and-provider-cases) · [Query plans](#query-plan-checks) · [Schema installation](#install-the-schema) |

### Design decisions from Architecture 2

| Topic | Decision and rationale |
| --- | --- |
| [Round assets](#the-ruleset-selects-the-asset) | One round uses one asset on one network. Its network, asset type and contract or mint identify it. Two tokens with the same symbol can have different issuers, units or settlement rules. |
| [Proposal goals](#proposal-progress) | The owner signs the exact assets a proposal accepts. Count confirmed awards separately per asset or toward a shared goal for explicitly approved equivalents. Adding a new token to a group cannot expand a signed proposal. |
| [Contribution denominations](#asset-admission-and-denominations) | Generate allowed amounts in code using 1, 2 and 5 times powers of ten. Apply the asset minimum, precision and payout checks. A ruleset fixes one seat's contribution in base units as `share_units`. The pool is twice that amount. |
| [On-demand rulesets](#templates-and-rulesets) | Create one immutable ruleset when a template, asset and denomination are first requested. Reuse it across lobbies. Keeping the judge outside the ruleset lets a new judge serve existing offers without duplicating every combination. |
| [Matching and consent](#what-each-transition-commits) | A lobby finds a partner. A match fixes two members and proposal revisions for mutual endorsement. A replacement requires fresh endorsements. Both contributors separately authorize the final financial terms after provisioning. |
| [Judge selection and reputation](#judges-and-subscriptions) | Contributors can name a judge, provide a trusted list or opt into random selection. The lobby advertises the judge's signing identity and operating mode. The round preserves both. Communities can assess experience using lifetime and 30-day decision counts and the gross value decided in each asset. |
| [Compensation](#award-settlement) | A successful round pays 95% to the winner, 3% for maintenance and 2% to the judge. Hosted judges use the platform treasury. Record both fees separately even when they share a destination. |
| [Judge eligibility](#judge-registry-and-wallet-associations) | An external judge needs active prepaid coverage and a signed payout destination for the round asset. Hosted judges are exempt from subscriptions and receive work through a [worker queue](#hosted-work-and-subscription-payments). Expiration blocks new assignments and preserves existing obligations. |
| [Subscription collection](#subscription-payments) | Collect from an external judge through a dedicated platform wallet. A pending subscription fixes the price, address and payment window. A verified payment buys 720 hours of coverage. The judge can receive compensation in other supported assets. |
| [Wallet associations](#wallets-and-provisioning) | Store wallet identity, addresses and provider work separately. Link each judge and asset to a collection wallet or a payout destination according to purpose. Registering an external payout address gives the platform no custody of its funds. |
| [Provider routing](#selecting-and-pinning-a-provider) | Choose a tested provider mapping at round creation and keep it for the round's lifetime. A priority change can route new rounds elsewhere while earlier payments and refunds remain recoverable. |
| [Authorization records](#signed-commands) | For each accepted signed mutation, store the exact message and signature once in `authorizations`. Business records link the authorization ID, signer and action so an endorsement cannot be reused as payment consent. |

### Design decisions in Architecture 3

| Topic | Decision and rationale |
| --- | --- |
| [Automated ERC-20 verification](#automated-erc-20-verification) | Anyone with a signing identity can propose a contract. Automatic admission requires a recognized, reviewed implementation and a viable exchange quote for the exact 3% platform fee at each admitted amount. Unfamiliar contracts require operator review. |
| [Verification by denomination](#reproducible-simulation) | Simulate both winners, refunds, delayed settlement and every fee on a pinned fork. A 150-token transfer limit allows two 100-token deposits but blocks the 190-token award. Test smaller denominations independently. |
| [Monitoring and suspension](#monitoring-and-suspension) | Keep [verification history by provider route](#verification-evidence-and-eligible-routes). Require a current pass for the exact share. A failure, upgrade or expired result can block new funding while workers continue monitoring and reconciling existing obligations. |
| [Independent seat wallets](#one-independent-wallet-per-contributor-per-round) | Provision two fresh platform wallets and unique receiving addresses per round, including on Bitcoin. Credit by destination. A contributor can change payers, use an exchange or have the same sponsor fund both seats without changing either signing identity. |
| [Deposit attribution and refunds](#deposit-attribution-and-refunds) | Each seat needs one exact transfer in the signed window. Credit it once it reaches [network finality](#collection-windows-and-finality). Both contributors sign the deposit, award and refund destinations. After both scans cover the cutoff, refund a lone deposit from its own wallet to the agreed destination, even when a sponsor paid. |
| [Settlement from two wallets](#award-settlement) | After the judge's decision, transfer one share from seat 2 to seat 1 and confirm it before paying the award and fees. A [Bitcoin joint spend](#network-specific-rules) can use both wallets in one transaction when supported and agreed in advance. |
| [Network costs](#network-fees-and-minimum-contributions) | Funders pay their own sending costs. The platform pays for setup, consolidation, payouts and refunds using sponsorship or a network operating wallet. Include those costs in admission minimums so promised amounts remain intact. |
| [Signing identities](#one-signed-command-format) | Accept EIP-191, Ed25519 and BIP-322 simple P2WPKH proofs with no default scheme. The signer controls the identity independently of the payment asset. A Bitcoin signer can participate in a USDC round. |
| [Public and restricted reads](#public-status-and-restricted-reads) | Browsing and aggregate status polling are public. Filtering by signer grants no access to private data. Require a signed command and check the caller's role for financial details, match history, reports and judge payment records. |
| [One command format](#one-signed-command-format) | For every [external mutation](#what-the-contributors-sign) and restricted read, the caller signs the deployment, signer, action, resource, parameters, nonce and expiry. Verify the signature and check permission for that specific operation without a login session. Internal workers act under service authority. |
| [Replay protection and retries](#one-command-one-result) | Keep accepted mutations and their results so an authorized retry with the same nonce returns the recorded result. Restricted reads keep only a short-lived nonce shared across replicas. A read retry needs a fresh signature and nonce. |

**Design notes.** The original discussions cover [denominations](DENOMINATIONS.md), [judges](JUDGES.md), [authorizations](AUTHORIZATION.md), [provider routing](NETWORKS.md), [ERC-20 verification](ERC-20.md), [funding](FUNDING.md) and [signatures](SIGNATURE.md). The sections below specify the current behavior.

## 1. Architecture

### What the service chooses

| Decision | When | Authoritative record |
| --- | --- | --- |
| Which assets can fund this proposal? | Publication | Signed targets and explicit list of accepted asset IDs |
| What does each seat owe? | Lobby creation | Immutable ruleset with exact asset ID and amount in base units |
| Who can decide? | Lobby creation, rechecked on promotion | One eligible signer and mode on the lobby and round. Each decision references that round and signer. |
| Which assets qualify? | Discovery, offer, pairing and promotion | Asset admission, eligible provider route and current denomination-specific verification for ERC-20 |
| Who administers each deposit wallet? | Promotion to `PROVISIONING` | One pinned provider mapping for two `round_wallets` rows and two independent provisioning jobs |
| Where and when can funds move? | After both wallets and destinations are ready | Frozen terms signed by both contributors |
| What was actually received? | After network finality | Verified transfer evidence, with positions unique on the network |

```text
Proposals → lobbies → matches → rounds → decisions and accounting
                                  │
                            Payment service
                         ┌────────┴─────────┐
                   Network adapter     Provider adapter
                   EVM, Solana,        Circle, BitGo,
                   Aptos, Bitcoin      Fireblocks or fixtures
```

### The ruleset selects the asset

Each `asset_id` identifies an immutable network, asset type and token address (or null for a native coin). A symbol is a display label. A network has a stable identifier such as `eip155:8453`, an environment and an adapter family. A provider has separate mappings for its chain codes, account types and token IDs. For example, a Polygon PoS payment uses network `eip155:137`, the approved token contract and a base-unit amount. The Circle adapter translates that network to `MATIC`. A second provider can have a different code for the identical asset.

Before a lobby opens, resolve its ruleset. Both seats, deposits, award, maintenance fee, judge fee and refund must use that exact asset. Alice paying USDC on Ethereum and Bob paying USDC on Polygon cannot fund a single round. Even the same address on a second EVM network is a different destination. No bridge, exchange rate or mixed pool is implied by grouping progress.

Use integer base units throughout. For each 500,000-satoshi contribution, a pool of 1,000,000 satoshis pays 950,000 to the winner, 30,000 to the platform and 20,000 to the judge. Funders cover their own sending fees and deliver the exact amount. 1F91D covers wallet setup, consolidation, payouts and refunds, including gas, rent and fee inputs. Fee reserves never count toward a seat or proposal.

### Asset admission and denominations

1. **Discover.** Accept an ERC-20 contract on a supported network through `POST /assets/discover`. Canonicalize the network and contract, deduplicate concurrent requests and track `DISCOVERED → VALIDATING → ELIGIBLE`, `REVIEW_REQUIRED` or `REJECTED`. Save untrusted metadata separately until verified. A ticker never establishes eligibility or group membership.
2. **Qualify.** Verify decimals, transfer semantics, finality, provider mappings, monitoring and the ability to deliver both fees, the net award and a full refund. Reject transfer taxes, incompatible rebasing or restrictions that prevent exact settlement at the requested amount. Reassess upgrades, liquidity and provider changes. An eligible asset can become `SUSPENDED`. Block new admissions and promotions, preserve routes and signed obligations already in progress.
3. **Generate.** In `internal/denominations/generator.go` enumerate 1, 2 and 5 times powers of ten in the asset's own units, including fractions. The next scale begins at 10. Keep only exactly representable integer base units within network limits, divisible by 50, above or equal to the configured minimum and viable for every output. For six-decimal USDC with a 5 USDC floor, the first choices are `5000000`, `10000000`, `20000000`, `50000000` and `100000000`. A different network can start higher.
4. **Review.** A pricing service can propose a floor using sufficiently liquid, reliable markets. A soft target of 5 USDC could enable at 6 and disable below 4, retaining prior eligibility between those thresholds. A strict policy checks a fresh quote at lobby creation and fails closed if unavailable. Community tokens can use an explicitly approved minimum in native units. For example, at an illustrative 0.075 USDC per XYZ, 100 XYZ is the first standard amount worth at least 5 USDC. Prices never enter a signed payout calculation.
5. **Resolve.** Accept an existing eligible `ruleset_id` or an exact `(ruleset_template_id, asset_id, share_units)` request. Apply the same server checks to both paths. For an ERC-20 require a fresh pass for this share on at least one enabled route before either creating or reusing a ruleset. Only the service creates rulesets. Insert on demand with `ON CONFLICT DO NOTHING`, then read the unique row in a new statement. A changed floor is applied when opening a lobby. Existing offers keep their amount but must still pass current safety and viability checks at each admission. Issue a new template ID for changed settlement policy or treasury routing, preserving all historical offers.

### Automated ERC-20 verification

The first signed `discover_asset` request creates a discovery keyed by network and canonical contract. Concurrent requests reuse it. Preserve each accepted mutation and receipt while keeping the original initiating authorization on the discovery. Record pre-registration failures and manual review reasons on `asset_discoveries`. Create disabled asset and provider mappings once their identifiers and precision are verified. Workers can evaluate a candidate while it is disabled. Only approved mappings can receive live funds.

Run the pipeline asynchronously in `internal/verification/`. The service coordinates contract, provider, simulation, settlement, pricing, liquidity, eligibility and monitoring modules. Reuse the production network adapters, denomination generator and payout arithmetic. API handlers consult [stored verification results](#verification-evidence-and-eligible-routes) under lock. Keep RPC calls, simulation and price queries outside matchmaking transactions.

| Stage | Required observations and decision |
| --- | --- |
| Contract | Pin chain ID and finalized block number and hash. Check `eth_getCode`, `name`, `symbol`, `decimals`, `totalSupply` and `balanceOf`. Require reliable precision even if optional in [ERC-20](https://eips.ethereum.org/EIPS/eip-20). Bound untrusted metadata. Record bytecode hash, [source match](https://docs.sourcify.dev/docs/exact-match-vs-match/) where available, upgradeability, implementation address and hash. Inspect recognized [ERC-1967](https://eips.ethereum.org/EIPS/eip-1967) slots with `eth_getStorageAt`. Escalate unknown proxies and unexpected changes. |
| Provider | Check the exact provider account, network and token mapping. Exercise two independent wallets, address creation, balance reads, deposit scans, sends, broadcasting, confirmation, [fee estimates](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-transfer-estimate-fee) and recovery after ambiguous results. Require independent evidence of actual capabilities beyond a successful estimate. |
| Transfers | On a pinned fork execute the deployed code for each candidate share. Check success and supported return data, sender debit, recipient credit, contract and fields of each `Transfer` log, and gas bounds. Compare integer balance deltas. Reject a 100-unit send that credits 98, missing or misleading events, rebasing, pauses, blacklists or limits that break settlement. |
| Settlement | Simulate the full two-wallet lifecycle described below with the route's account types. Test both winners, a sole deposit on either seat, distinct and shared fee recipients and delayed execution after advancing time and blocks. Reconcile every output and residual balance. |
| Economics | Compare independent fresh price sources, market depth, trading volume, price history, quote consistency, estimated sale proceeds and total network costs including consolidation. Use quotes without executing swaps. At a 5 USDC floor a reported 10 USDC position realizing 0.84 fails. A documented community-token approval can replace market valuation only. |
| [Platform fee quote](ERC-20.md#required-exchange-quote-for-automatic-admission) | For automatic admission, obtain a fresh quote for the exact maintenance fee on both shares from an approved [exchange provider](EXCHANGE.md). Require a liquid route from the verified contract to native gas currency on the same network. The minimum output after slippage must cover conversion expenses and the [entire round cost](#network-fees-and-minimum-contributions). Count costs already reflected in the quote only once. |
| Decision | Persist each stage's evidence, reason codes and passed and rejected base-unit amounts. Explicitly approve established assets and monitor them. Permit automatic admission only for recognized, reviewed implementations under the active policy. Unknown, complex or unverifiable implementations require operator review even after successful simulation. |

#### Reproducible simulation

Use [Anvil](https://www.getfoundry.sh/anvil/index.html) initially. For a production asset pin a mainnet RPC snapshot for the actual network and contract, verify its block hash, and run isolated local transactions with simulated gas and token balances. Provision test balances from fork state or documented fixtures for a known implementation. Record the engine version, configuration, accounts, overrides and assumptions. Reset between scenarios. Keep mainnet signing credentials and broadcast access out of the simulator. No testnet equivalent of the token is required. [Geth `eth_simulateV1`](https://geth.ethereum.org/docs/interacting-with-geth/rpc/ns-eth) is an alternative for supported networks when the sequence fits one simulation request.

For 100 XYZ per seat, verify both deposits, a 100 XYZ consolidation, a 190 XYZ award, 6 XYZ maintenance and 4 XYZ judge compensation. The two wallets end with zero round principal. A 150 XYZ transfer limit blocks the award even when both deposits succeed. Test 50 XYZ independently. For one deposit refund 100 XYZ to that seat's signed refund destination with zero fees. If a future policy enables two refunds, require a separate simulation and execution path sending each full share from its own wallet before enabling that policy. This version holds unresolved two-deposit disputes for reconciliation.

Forks exercise on-chain behavior at the pinned state. They cannot guarantee future administrator decisions, off-chain approvals, honest metadata or production provider behavior. Use fixtures for races, separate public testnet configurations for provider provisioning, broadcasting and monitoring, and controlled production validation where warranted. Keep untested routes disabled.

#### Monitoring and suspension

| When | Work |
| --- | --- |
| Each finalized block or change notification | Detect reorganization, code, proxy, implementation and restriction changes. Invalidate affected approvals immediately. |
| Every 5–15 minutes for active assets | Refresh market evidence and evaluate denomination thresholds. Refresh fee quotes sooner if their validity or material changes in costs or liquidity require it. |
| Daily for active assets and after material changes | Repeat transfer and settlement scenarios. Retain earlier results for audit. |
| Before offering, joining and promoting | Recheck policy, freshness, approved denomination and route. Recheck provider availability before provisioning. |
| Before opening collection | Recheck verification and quote freshness for the pinned route and share. Test actual receiving, consolidation, award, refund and fee destinations, account setup and execution budget. Bind results to the exact frozen terms. |
| Every real deposit, consolidation and payout | Independently verify the finalized movement, including exact token deltas and logs. |

Publish the intersection of generated amounts, exact transfer and settlement passes, and economic approvals for each route. An empty intersection cannot pass. The denominations endpoint presents the union of those sets across eligible routes, subject to the current floor. Route selection still requires one route covering the whole agreement. Mark a discovery eligible only after activating a verified mapping and its admission in the same transaction. Expose a sanitized status and rejection category for polling.

A failed route or amount loses only its own eligibility where isolation is justified. A contract-wide failure suspends the asset, blocks discovery of new offers, ruleset creation and admission, and identifies affected rounds for review. Keep their pinned mappings and signed obligations. Hold unsafe operations, keep scanning and reconcile in-flight funds. Reopen only after successful reevaluation and any required manual approval. A price change alone never rewrites an accepted contribution.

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

### Judges and subscriptions

A judge has a stable signing identity and a profile. Only an operator may register a `hosted` judge. Hosted judges use a service worker, pay no subscription and receive their 2% at the ruleset's platform treasury destination, including the same token account where applicable. External judges run independently, sign their own decisions and choose their payout wallets. Keep both fee records even when their recipients coincide.

An external judge's first subscription request allocates a dedicated collection wallet on the configured subscription asset. A pending `judge_subscriptions` row binds the payment window, exact amount and receiving address. The initial example is 5 USDC for 720 hours on one configured network. Subscription currency is independent of the assets a judge accepts for compensation. [Renewal processing](#subscription-payments) extends prepaid time. Expiration prevents new assignments while preserving existing work, compensation and reputation.

For explicit selection, the caller names a signer. For a trusted list, choose from the eligible intersection. For random selection, sample from eligible judges. Resolve all three modes before publishing the lobby. Show signer, hosted or external mode, criteria, selection method and history. Check the joiner's preferences against that identity. Never silently substitute judges. Distinct keys alone cannot prove independent operators. Monitor repeated pairings, cancellations and concentration. Publish aggregate lifetime and rolling 30-day decision counts and gross pool values per asset. These are activity measures. Allow communities to assess trust themselves.

### Network coverage

The [Circle Wallets support matrix](https://developers.circle.com/wallets/supported-blockchains) and [token registry](https://developers.circle.com/wallets/tokens) guide the following candidate configuration for developer-controlled wallets. These are **deployment targets**. All registry flags default to disabled. Verify current provider support, the network's identity and each issuer address before enabling a route.

| Network | Family | Circle mainnet code | Gas currency | Candidate fungible assets |
| --- | --- | --- | --- | --- |
| Ethereum | EVM | `ETH` | ETH | ETH, USDC, EURC |
| Polygon PoS | EVM | `MATIC` | POL | POL, USDC |
| Base | EVM | `BASE` | ETH | ETH, USDC, EURC |
| Avalanche C-Chain | EVM | `AVAX` | AVAX | AVAX, USDC, EURC |
| Optimism | EVM | `OP` | ETH | ETH, USDC |
| Monad | EVM | `MONAD` | MON | MON, USDC |
| Unichain | EVM | `UNI` | ETH | ETH, USDC |
| Arbitrum One | EVM | `ARB` | ETH | ETH, USDC |
| Arc | EVM | `ARC` | USDC | USDC, one shared balance |
| Solana | Solana | `SOL` | SOL | SOL, USDC, EURC |
| Aptos | Aptos | `APTOS` | APT | APT, USDC |

These 11 networks give 25 distinct network-specific assets in the initial catalog. Circle's NEAR and generic `EVM` integrations require separate broadcasting work. Exclude signing-only routes. A NEAR registry entry may describe a network, but this version has no NEAR payment adapter. Bitcoin uses a separate provider such as BitGo, subject to approval and testing.

Start with fixtures and Base Sepolia USDC through Circle. Reuse the EVM adapter across the nine named EVM networks with chain-specific finality and fee settings. Test Solana and Aptos independently, then Bitcoin and alternative providers. Expand to other fungible tokens only after verifying exact transfers, reliable observation, fee funding, awards and full refunds. Exclude NFTs and tokens whose taxes, rebasing or transfer restrictions break those invariants. Keep provider-discovered assets disabled until reviewed.

### One independent wallet per contributor per round

```text
Round R1     Agreement                 Who can fund it?          Where the funds go
Seat 1       Alice signs for P1        any compatible payer  ──► wallet W1 / address D1
Seat 2       Bob signs for P2          any compatible payer  ──► wallet W2 / address D2
```

Provision two distinct platform wallets, two provider references and two unique receiving addresses, even for Bitcoin. Each SPL wallet also has its own mint-specific token account. A new round always gets a fresh pair, even with the same contributors. A provider that can only allocate two addresses in a shared wallet cannot serve this design.

| Question | Answer |
| --- | --- |
| Who participates? | Two distinct signing identities, each bound to a proposal revision and a seat. |
| Who supplies the funds? | A person, exchange, business wallet or sponsor able to deliver the exact amount. The funding wallet can change after authorization. The same payer can fund both seats. |
| What gets credited? | One finalized transfer of the exact asset and share to the unique seat destination in the signed window. No partial sums or overpayment credit. |
| Where does an award go? | The winning seat's explicitly signed award destination. |
| Where does a refund go? | The funded seat's explicitly signed refund destination, even if another party paid. |

Require valid, network-compatible award and refund destinations for every seat. They may coincide with each other. Reject either collection address as a refund, award or fee destination. Preserve observed sender data as evidence where available. The service never derives a destination or identity from the payer. Paying creates no membership, voting, refund or award rights for the sender. Display this policy with deposit instructions so it can be shared with a sponsor. Two independent commitments do not establish independent funding sources or independent operators.

### Network fees and minimum contributions

Use a dedicated platform operating wallet per network. Keep its signer and spending limits in the isolated payments service. Configure the active `wallets.id` by network, with platform custody and provisioning purpose `operating`. Check the enabled fee asset, network and provider mapping on startup. Keep the operating balance separate from round principal and judge subscriptions. The maintenance treasury receives revenue and may replenish this budget under separate authority.

* Prefer provider gas sponsorship billed to the platform. Verify coverage for each operation. Otherwise fund each wallet's estimated native costs from the operating wallet, for example ETH for USDC on Base. Supply rent or additional miner fee inputs as needed. Use a tested provider estimate with a fee reserve for each required transfer. Verify funds before opening collection and refresh the estimate before dispatch.
* Record any top-up with its own stable operation ID, amount, destination, transaction evidence and reconciliation state in the payment service's operating ledger. Reference that operation in `round_events.details` for round-specific costs. Classify it as internal before deposit attribution, particularly when fees and principal use the same asset. Treat unknown results as unresolved and account for residual gas separately on retirement.
* Before admitting a share, compare the 3% maintenance amount with setup, monitoring, consolidation, payout and gas provisioning costs. Budget for a full refund from either wallet even when no fee is earned. A 5 USDC share yields 0.30 USDC maintenance on success. Raise the network-specific minimum or exclude the route if costs are unsustainable. Never reduce signed payouts to cover a cost increase.

With individual account transfers a fully funded round has two deposits and four platform-paid transfers, including consolidation. This adds one platform-paid transfer to the earlier three, about 33% more by count. Actual cost depends on the route, sponsorship and any separate gas transfers. The [Bitcoin joint spend](#network-specific-rules) can reduce the platform's settlement to one transaction.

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

Show zeros for accepted assets without awards. Keep the full amount received and clamp remaining need at zero. Show the target and remaining amount once for the group. A later registry expansion cannot change an existing proposal. Never combine unrelated goals into one completion percentage.

## 2. Lifecycle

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
                  │     └─── one eligible deposit at cutoff ──────► REFUNDING ─► REFUNDED
                  │ two eligible deposits
                  ▼
               FUNDED ──► JUDGING ── signed decision ──► SETTLING ──► COMPLETED
```

A lobby is **single-use after a successful match**. `MATCHED` is terminal even if the round is cancelled. Before that point, the lobby can cycle through many reviews. A contributor who creates a lobby gets a seat and no special power to eject a partner, select a winner or redirect a payment.

### What each transition commits

1. **Open a lobby.** Resolve approved terms and an eligible judge. Verify the caller owns the proposal revision and accepts the exact asset. Create the lobby and first membership together. A service-created empty lobby is also valid. An `OPEN` lobby has zero or one current member.
2. **Fill the second seat.** Verify two distinct signing identities and proposals, eligible targets in the advertised asset and a judge distinct from both. Create a `REVIEW` match with two permanent seat references. Publish the exact proposals, terms preview and review deadline to both.
3. **Endorse the other proposal.** Each contributor signs an independent explanation of why the other project deserves the full award. On the second valid endorsement, close the match and lobby as `MATCHED`, end both waiting memberships, recheck the advertised judge, select an eligible route, create one `PROVISIONING` round and queue one wallet request per seat on that route. All these changes commit together.
4. **Provision.** Verify both wallets, receiving destinations and fee funding. Each seat signs its payment preferences. Resolve award and refund destinations, check recipient compatibility and freeze both instructions, fee destinations, judge, settlement method and deadlines. Enter `AUTHORIZING` only when both wallets and all terms are ready.
5. **Authorize.** Both contributors sign the same common terms with individual identity, seat and nonce. After the second authorization and final safety checks, record `collect_from` and enter `COLLECTING`. Either seat may be sponsored.
6. **Judge and settle.** A valid deposit on each seat makes the round `FUNDED`. The judge starts `JUDGING` and signs a winner and explanation. Commit the decision, outcome, required submissions and payout instructions together. In `SETTLING` confirm any required consolidation before dispatching the award and both fees. Mark `COMPLETED` after all three payouts confirm. The winner reports spending and results to both contributors.

A contributor may use a proposal in multiple rounds, including rounds on different networks. Publishing revision 4 leaves a match reviewing revision 3 untouched. To change the entry, leave and rejoin with the new revision. Each agent must budget for every outstanding authorization across its own rounds.

### Departures and timeouts

A **leave** ends a particular lobby membership. A **decline** during review means “leave this pairing and give up my seat.” After matching, a contributor can **cancel the entire round** until collection opens. There is never a replacement seat in a round.

| Current state | Request or timeout | Committed result |
| --- | --- | --- |
| `OPEN` | Leave | End only that membership. The empty lobby remains discoverable until expiry. |
| `REVIEW` | Leave or decline | End the departing membership, mark that match `CANCELLED` and reopen with the other member in their original seat. All endorsements for that match become historical. |
| `REVIEW` | Review deadline | Mark the match `EXPIRED`. Release each member who did not endorse. An endorser may keep their seat. Reopen with zero or one member. |
| `OPEN` or `REVIEW` | Lobby lifetime expires | Expire any active match, release all seats and mark the lobby `EXPIRED`. A review cannot extend the lobby lifetime. |
| `MATCHED` | Old leave, decline or join | Return `409 LOBBY_MATCHED`. Participants can follow the round link. Never translate a stale leave into a round cancellation. |
| `PROVISIONING` | Either contributor cancels, provisioning fails or its deadline passes | Cancel the round. Stop unsent work, reconcile work already dispatched and retire both wallets, including late results. |
| `AUTHORIZING` | Either contributor declines, withdraws a first signature or misses the deadline | Cancel the entire round. Keep signatures as evidence. Retire both wallets and addresses. |
| `COLLECTING` | Leave or cancel | Return `409 COLLECTION_OPEN`. A payment could already be in flight. Apply the signed deadline and refund policy. |
| `FUNDED` through settlement, or `REFUNDING` | Disconnect or leave | No membership changes. Finish the recorded financial obligation or pause for reconciliation. |
| Terminal round | Retry, reconnect or late transfer | Return the recorded result for a duplicate command. Record unexpected funds for review. Keep the lobby and round closed. |

**A disconnect preserves the seat until the applicable deadline.** An agent can reconnect to any API replica and read durable state. Heartbeats can drive a presence indicator only. A worker checks timeouts even when no client is connected. Record the actor, reason and timestamp of each departure or cancellation. If the review deadline and lobby expiry coincide, lobby expiry takes precedence.

Example timers are 24 hours for the lobby, five minutes for review and a configurable provisioning window that includes both address submissions. Use the earlier of the review and lobby cutoffs. When instructions are ready at `T`, freeze `authorize_by = T + 5 minutes`. An example EVM or Aptos round uses `fund_by = authorize_by + 15 minutes` and `decide_by = fund_by + 24 hours`. For Bitcoin or Solana, sign a future block-height or slot range respectively and a UTC judging deadline allowing for finality delays. The [collection rules](#collection-windows-and-finality) define the boundary cases.

## 3. Matchmaking API

All routes below use `/v1`. Public reads are anonymous. Every external mutation and every restricted read carries one signed command. Keep both platform wallets' private keys out of the API, messages and responses.

The API spells states in uppercase. SQL stores lowercase. IDs like `L1` and `M2` stand for UUIDs. Network identifiers such as `eip155:1` and `bitcoin:mainnet` are stable registry keys. Amounts travel as unsigned base-10 integer strings in the asset's smallest unit. Reject fractions, exponents and out-of-range values before database conversion. Use exact arithmetic in Go.

### One signed command format

A signing identity is a public claim of signing authority. Verify it over the exact command, then check the signer's permission for the named resource, seat and phase. There is no login, session cookie, bearer token, separate HTTP signature or default scheme. A client needs no prior account or platform CLI. Keep provider credentials and wallet access independent from identity.

| Canonical `signing_id` | Initial verifier |
| --- | --- |
| `eip191:0x…` | [EIP-191](https://eips.ethereum.org/EIPS/eip-191) personal message over the UTF-8 bytes. Compare the recovered externally owned account with the normalized 20-byte address in lowercase hex. Contract-wallet validation via ERC-1271 is outside this version. |
| `ed25519:…` | A 32-byte public key in lowercase hex. Verify the 64-byte signature over the original bytes with [Go's Ed25519 library](https://pkg.go.dev/crypto/ed25519). No blockchain account is needed. |
| `bip322:bc1q…` | [BIP-322](https://bips.dev/322/) simple proofs for native P2WPKH only. Validate the deployment's configured Bitcoin network, address checksum, witness version and program. Render lowercase Bech32. Verify the proof for the exact message and script with a tested library. Reject unsupported proof formats and scripts. |

Validate scheme, encoding, length and network before canonicalization. Reject mixed-case invalid encodings, aliases in signed bytes, unknown schemes and ambiguous proofs. Dispatch to exactly one verifier. An agent can generate Ed25519 keys locally, as can a browser using [Web Crypto](https://developer.mozilla.org/en-US/docs/Web/API/SubtleCrypto/generateKey). An optional identity creation page runs entirely on the client. Never send private keys to the service. A Bitcoin-only contributor can use BIP-322 without obtaining an EVM wallet. Any supported identity can participate in any supported asset. Changing payment destinations in later rounds preserves identity. Different keys or schemes have independent histories. There is no implicit linking, key recovery or reputation transfer.

Use a shared renderer for clients, servers and witnesses. Version 5 separates these two-wallet agreements from earlier formats. Retain the original renderers for historical verification only. Every message starts with the following lines, then the ordered action fields. This example abbreviates the public key and round UUID.

```text
1F91D v5 read_round_terms

deployment=1f91d.com
signer=ed25519:8f3a…
nonce=14299e25-4df5-4471-bc96-9706fbef7496
expires_at=2027-01-15T12:05:00Z
round_id=R1
```

Use UTF-8, LF including a final LF, one blank line after the first line, lowercase UUIDs, decimal integers without leading zeros, UTC seconds ending in `Z` and explicit `null` for absent fields. Use the network adapter's canonical address spelling. Encode free text as JSON strings with control characters escaped and ordered lists as compact JSON arrays with fixed field order. Reject duplicate, unknown, omitted or trailing fields. A command binds one deployment, signer, action, subject and all behavior-changing parameters, including path IDs, query filters, pagination and concurrency guards. Pin action-to-route mappings and renderer versions. Reconstruct the expected bytes from the request and authoritative records. Require byte equality, a valid signature, timely acceptance and permission. A valid signature alone confers no role. A `read_round_terms` command for R1 cannot authorize R1 or disclose R2. Use one verification entry point with a scheme-specific implementation. Only the action's handler can apply its resource and role checks.

* **Transport.** Use TLS. Send `message` and `signature` in the JSON body for POST, PATCH and PUT. For GET and DELETE send `1F91D-Command` (unpadded base64url of message bytes) and `1F91D-Signature`. Use prefixed hex for EIP-191 signatures and standard base64 for Ed25519 signatures and BIP-322 simple proofs. Redact both fields and headers. Never place proofs in URLs. For every mutation set `Idempotency-Key` to the signed nonce UUID.
* **Restricted reads.** Apply a short lifetime, for example at most 60 seconds from server time. Verify and authorize against one consistent snapshot. Atomically insert `(signer, nonce, expires_at)` into `read_nonces` on the shared primary. After any lock wait recheck expiry. Commit the reservation before releasing data. Reject duplicates and expired requests across replicas. Delete expired rows using the same database clock. Use a fresh nonce on retry, `Cache-Control: private, no-store` and no durable receipt, response or authorization. Read and mutation actions are disjoint.
* **Mutations.** Keep accepted bytes and decoded signatures in `authorizations` and results in `command_receipts`. Reuse the same nonce on an exact retry. See [transaction ordering](#one-command-one-result).
* **Workers.** Timers, provisioning, scans, verification, reconciliation and hosted job claims use internal service authority and audited events. Never fabricate a contributor signature. A hosted judge still signs its own decision.

### Public status and restricted reads

Public filters select already public rows. They establish no permissions. Publish proposal revisions, goals, aggregate progress, open listings, public judge profiles and statistics, round participants, amounts, state, deadlines, aggregate funded seat count and completed judgments. Use explicit response field lists. Exclude financial addresses and token accounts, individual payment activity, transaction references, raw signatures, full agreements, private history, internal IDs for payment operations and worker data. Public identities and their activity remain linkable. Some signing IDs themselves contain address strings. Never identify those strings as verified funding or payout addresses. Explain that visibility before publication.

For example, poll `GET /v1/rounds/R1` with `If-None-Match` and backoff. Compute the ETag from public fields only. Return `304` when unchanged. Public responses never expand based on who asks.

```json
{"round_id":"R1","state":"COLLECTING","asset_id":"U1","share_units":"5000000",
 "participants":["ed25519:8f3a…","bip322:bc1q…"],"judge":"eip191:0x…",
 "funded_seats":1,"fund_by":"2027-01-15T12:25:00Z"}
```

The following GETs require signed commands. Each action signs the named resource ID and any requested filters or cursor. For `/me` bind the judge ID and resolve it from the verified signer. Keep match details and reports private pending a publication policy.

| GET path | Action | Access |
| --- | --- | --- |
| `/matches/{m}` | `read_match` | Either original member of that pairing, including after departure. No later pairings. |
| `/rounds/{r}/terms` | `read_round_terms` | Both contributors once frozen |
| `/rounds/{r}/deposit-instructions` | `read_deposit_instructions` | Unpaid contributor, own seat during open collection only. Sign the seat and check the window. |
| `/rounds/{r}/evidence` | `read_round_evidence` | Round contributors and assigned judge, limited to relevant evidence. Exclude unrelated commands and private judge records. |
| `/rounds/{r}/reports` | `read_round_reports` | Both contributors |
| `/me/judge/payout-wallets` | `read_judge_payout_wallets` | That judge only |
| `/me/judge/subscriptions` | `read_judge_subscriptions` | That judge only |
| `/me/judge/subscriptions/{id}` | `read_judge_subscription` | That judge only, with the specific subscription ID |

All other GETs below are public. All POST, PATCH, PUT and DELETE routes require the corresponding [mutation command](#what-the-contributors-sign). Apply rate limits for public searches and signature verification. Limit discovery work per signer and contract before scheduling expensive simulations.

### Browse, join and review

| Method and route | Behavior |
| --- | --- |
| `GET /networks` · `GET /assets?network=eip155:8453` · `GET /rulesets?asset_id=U1` | Discover networks, exact token identifiers, precision and previously resolved offers eligible for new lobbies. Omit routes and provider credentials. Each ruleset fixes one asset and its settlement policy. |
| `POST /assets/discover` | Supply `network` and `token_address`. Return the discovery ID and admission state. Repeated requests for a contract share one review. |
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
| `GET /judges?asset_id=U1&mode=external` · `GET /judges/{id}` | Filter discovery by eligibility and mode. Show profile, availability, aggregate counts and values by asset, keeping private evidence restricted. |
| `GET /judges/{id}/assets` · `GET /me/judge/payout-wallets` | List supported assets or the authenticated judge's current destinations. |
| `PUT /me/judge/payout-wallets/{asset_id}` · `DELETE /me/judge/payout-wallets/{asset_id}` | Register, replace or disable an external destination using a signed command. Compare the previous assignment under lock. |
| `POST /me/judge/subscriptions` | Request a term at the configured price. Return `202` with a status link while the wallet is provisioning. Once ready, return the pending request ID, asset ID, payment deadline, address and amount. |
| `GET /me/judge/subscriptions` · `GET /me/judge/subscriptions/{id}` | Read the current quote and expiry, collection wallet readiness, payment history, coverage and verified receiving instructions for an open request. Hosted judges are exempt. |

For example, a judge can authorize a new receiving account with `PUT /v1/me/judge/payout-wallets/U1`. Here and below, sample IDs, messages and signatures are abbreviated.

```json
{"address":"0xJudge…","previous_address":null,
 "message":"1F91D v5 register_judge_payout…","signature":"0x…"}
```

Derive the judge from the verified signer. Validate the exact network, asset, address and resolved token account. The judge's signature directs payment even to a custodial address. Resolve, display and sign every payout destination before collection.

### Authorize, fund and settle

| Method and route | Behavior |
| --- | --- |
| `GET /rounds/{r}` | Public status, deadlines, aggregate funding and completed outcome. |
| `POST /rounds/{r}/payment-preferences` | During `PROVISIONING` sign both award and refund destinations for the caller's seat. Accept once, with idempotent retries. |
| `GET /rounds/{r}/terms` | Read both resolved instructions, immutable asset metadata and exact common message once frozen. |
| `POST /rounds/{r}/authorize` | Submit the caller's exact signed authorization. Return the collection window only when both have signed. |
| `POST /rounds/{r}/cancel` | Cancel during provisioning or authorization. Include the reason. |
| `GET /rounds/{r}/deposit-instructions` | For the unpaid caller while collection is open, return the signed asset, exact amount, seat address, required token accounts and time or position window. |
| `POST /rounds/{r}/start-judging` | Only the assigned external signer can claim through the public route. Hosted workers claim internally. Include in-progress work on resume. |
| `POST /rounds/{r}/decide` | The assigned judge signs one eligible seat and an explanation. |
| `GET /rounds/{r}/evidence` | Download the ruleset and template, proposal revisions, endorsements, referenced signed commands, frozen terms, decision and transfer references available to the caller. A judge receives only adjudication evidence. Exclude payment instructions, private agreements and signatures containing them from that projection. |
| `POST /rounds/{r}/reports` · `GET /rounds/{r}/reports` | The paid winner publishes signed spending reports. Both contributors can read them in `(published_at, id)` order. |
| `GET /proposals/{p}/progress` | Return one row per accepted asset. Optionally filter by `asset_id`. Group members have `asset_group_id` and null target and remaining amounts. |
| `GET /proposals/{p}/progress?by=group` | Return one row per shared goal from `proposal_group_progress`. Do not add these totals to the per-asset amounts. |

An independent witness can verify a participant's exported evidence offline and compare payments with the chain. Export only the commands relevant to that agreement. Never export a live read credential.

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

A different proposal P2 could publish the following target fields for the shared goal above. The service checks the approved group, sorts the UUIDs and rejects duplicate asset IDs across targets. Here U3, U4, U5 and U6 denote Ethereum, Arbitrum, Polygon and Solana USDC respectively.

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
 "message":"1F91D v5 create_lobby…","signature":"0x…"}
```

```json
{"lobby_id":"L1","asset_id":"U1","judge":"eip191:0xJudge…","judge_mode":"EXTERNAL","state":"OPEN","version":1,"membership_id":"A1","seat":1}
```

Equivalently, a client can ask the service to resolve the offer in the same request. `trusted_judges` and `judge` are mutually exclusive. Use `"judge_selection":"random"` to opt into random selection. Reject unsupported amounts, conflicting selectors and empty intersections. An explicit signer also constrains quick play.

```json
{"ruleset_template_id":"T1","asset_id":"U1","share_units":"5000000",
 "trusted_judges":["eip191:0xJudge…"],"proposal_id":"PA","revision":3,
 "message":"1F91D v5 create_lobby…","signature":"0x…"}
```

Bob joins at version 2. Alice endorses at version 3. Bob leaves at version 4. David discovers L1 and joins the reopened lobby. The server generates a new pairing ID. Headers are omitted below.

```http
POST /v1/lobbies/L1/join

{"proposal_id":"PD","revision":2,"expected_version":4,
 "message":"1F91D v5 join_lobby…","signature":"0x…"}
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

Both contributors submit explicit payment preferences. Alice chooses two destinations. David can use the same address for both. Neither has to name a payer.

```http
POST /v1/rounds/R1/payment-preferences

{"award_address":"0xAlice…","refund_address":"0xRefund…",
 "message":"1F91D v5 set_payment_preferences…","signature":"0x…"}
```

After provisioning, both read `GET /v1/rounds/R1/terms` and independently sign. The first response is `AUTHORIZING` with one signature. The second opens collection.

```http
POST /v1/rounds/R1/authorize

{"message":"…","signature":"0x…"}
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
 "message":"1F91D v5 set_payment_preferences…","signature":"0x…"}
```

The following excerpt shows the resolved common terms shared by both signers. The service chooses the deposit addresses. Each belongs to a different wallet. The network and heights are illustrative.

```json
{
  "round_id":"R2","asset_id":"B1","network":"bitcoin:mainnet",
  "symbol":"BTC","asset_type":"native","decimals":8,"token_address":null,
  "finality_policy":"btc-depth-v1",
  "share_units":"500000","pool_units":"1000000","award_units":"950000",
  "maintenance_fee_units":"30000","fee_recipient":"bc1qplatform…",
  "judge":"eip191:0xJudge…","judge_mode":"EXTERNAL",
  "judge_fee_units":"20000","judge_payout_address":"bc1qjudge…",
  "position_kind":"height","first_position":1000100,"end_position":1000112,"confirmations":6,
  "settlement_method":"consolidate","consolidation":{"from_seat":2,"to_seat":1,"amount_units":"500000"},
  "instructions":[
    {"seat":1,"deposit_address":"bc1qX…",
     "refund_address":"bc1qrefundA…","award_address":"bc1qawardA…"},
    {"seat":2,"deposit_address":"bc1qY…",
     "refund_address":"bc1qrefundB…","award_address":"bc1qawardB…"}
  ]
}
```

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

### What the contributors sign

Use the [shared format](#one-signed-command-format) for all 20 mutation actions. A signature authorizes the specified business operation. It grants no token allowance and sends no funds. The first two proposal routes both use `publish` with the revision identifying creation or append.

| Action | Signed fields after the header |
| --- | --- |
| `publish` | Proposal ID, revision, independent targets sorted by asset ID, shared targets sorted by group ID with amounts and sorted member IDs, title, plan and verification method |
| `discover_asset` | Network and canonical token contract |
| `create_lobby`, `quick_play` | Proposal ID and revision, ruleset ID or template, asset and share, any asset assertion, selection method and exact judge or sorted trusted set. Quick play explicitly permits either joining or hosting. |
| `join_lobby` | Lobby ID, expected version, exact offer and judge, proposal ID and revision |
| `leave_lobby` | Lobby ID, membership ID and expected match ID or null |
| `decline_match` | Match ID, membership ID and reason if supplied |
| `endorse` | Lobby ID, match ID, signing seat, both membership IDs and proposal IDs, revisions and content hashes in seat order, ruleset ID, asset ID, share units, judge signer, mode, selection method and reason for backing the other project |
| `set_payment_preferences` | Round ID, seat, asset, network, award and refund addresses and resolved token accounts or null |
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

**Freeze the following common fields once per round**, using the same rendering rules and order for both contributors.

| Group | Included in the message |
| --- | --- |
| Identity | Lobby, match, round and ruleset IDs |
| Asset | Asset ID, stable network identifier, environment, symbol, asset type, token address or null, program where applicable, decimals, finality policy version and required depth if applicable |
| Participants in seat order | Seat, signer, proposal ID, revision, publication hash, endorsement and preference references, unique deposit destination, explicit refund and award destinations. For SPL include each owner and resolved ATA. |
| Payment | Contribution per seat, total pool, maintenance and judge basis points, amounts, both recipients and resolved token accounts, judge payout authorization ID or null for hosted, net award, who covers network costs and settlement method (`consolidate` with one share from seat 2 to seat 1, or Bitcoin `joint_spend` with both inputs) |
| Decision | Judge signing identity, mode, selection method, template ID, criteria, policy for a missing judge or dispute and whether partial funding is acceptable |
| Time and failure | Authorization and decision deadlines, collection rule, EVM or Aptos funding cutoff, or position kind and exclusive-end range for Solana slots or Bitcoin heights, deposit eligibility, timeout and refund policy |
| Consent | Explicit permission for the full contribution to fund either proposal, even if the signer's own project receives nothing. Any payer may fund a seat. Only one exact deposit counts. Any refund goes to the signed refund destination |

Exclude provider names, provider wallet and token IDs, API settings, priority and credentials from the agreement. Pin the actual network, underlying token and destinations. Use the match ID and seat as the endorsement reference. Set endorsement expiry to `review_by` and authorization expiry to `authorize_by`. These deadlines govern acceptance of the signatures. An accepted pair remains evidence through payment and settlement. No separate `terms_digest` is needed when the full common text is included. Comparing messages byte for byte requires removing only the personal header and signing seat.

A witness can check both authorization signatures, compare the two copies of the common text and match observed outputs to the signed seat instructions. A signature establishes consent. Wallet control and disbursement need separate evidence. If a material term or address changes, cancel before collection and start again with new IDs and signatures. After collection opens, follow the signed failure policy.

For every mutation render the expected bytes from locked records, including action, deployment, signer, nonce, expiration and the exact subject. Compare the bytes, verify the signature and enforce role and deadline before writing. A foreign key verifies the relationship to a stored signer and action. The service must also verify the message contents. Store the authorization, the business record, event and receipt in the same transaction. Reject reusing a command on a different subject. Recheck access before returning a stored result. Expiry limits acceptance and never erases historical evidence. Only round consent uses `round_authorizations`.

## 4. Transactions and races

Use one PostgreSQL writer and the same command handlers for API replicas, scheduled workers and operator actions. Each transition runs in a short transaction at [Read Committed](https://www.postgresql.org/docs/15/transaction-iso.html). Calls to wallets, judges and blockchain nodes happen outside the transaction.

### One command, one result

1. Bound input sizes and verify the mutation command's encoding, signature, deployment, action, resource, nonce and expiry. Reserve `(actor, nonce)` in `command_receipts` using `INSERT … ON CONFLICT DO NOTHING RETURNING`. Fingerprint the method, route, IDs, parameters, exact body and signed envelope including DELETE headers. On conflict, use a fresh statement to compare fingerprints. Return `409 KEY_REUSED` for any difference. For an exact match recheck current access to the recorded result before replaying its status and body. Expired commands cannot retrieve protected responses. Use a fresh signed read to recover current information. Retain mutation receipts for the life of this prototype.
2. Acquire the [parent row lock](https://www.postgresql.org/docs/15/explicit-locking.html#LOCKING-ROWS) with `SELECT … FOR UPDATE`. A lobby owns all membership and match changes. A round owns the seat links to signed authorizations, deposits, decisions, payment work and reports. Look up the immutable parent ID first. Read child rows again **after** obtaining the parent lock in a separate statement. A query that locks only existing seat rows cannot protect an empty seat.
3. When several locks are necessary, use ruleset for quick play, then lobby, match, round, judge, asset admission, template, provider mapping, wallet, provisioning job and dependent rows in that order. Sort multiple IDs within a class. A round worker never locks the lobby. Recheck command expiry, exact signed fields, state, role, current membership, target match or frozen terms, and sample `clock_timestamp()` after waiting. Apply timeouts at or beyond the cutoff even if the scheduler is behind.
4. Commit the accepted authorization, business writes, updated parent version, corresponding event, any work requests and completed receipt together. Advance the version once per externally visible change. A terminal rejection can commit only its receipt or an overdue transition and receipt. Roll back on transient failure. Retry the whole command with the same key after deadlock, serialization failure or a lost commit response.

Use `expected_version` for a direct join based on an advertised listing. For review and consent, bind the command to its immutable match or round terms. A partner's first signature increments the stored version while leaving the other partner's prepared signature usable. Return a consistent snapshot from a single read query. Use scoped events for audit and the current resource for recovery.

### Locking the last seat and handling a departure

The direct join and quick-play handlers share a seat allocation routine. Quick play locks the chosen ruleset and looks for the oldest open lobby with that exact ruleset, an acceptable judge, space and no active membership for the caller. Both paths require an enabled network and asset, a verified route for the exact share and an owned proposal explicitly accepting that asset. Recheck availability under lock during promotion. Disabling an asset blocks new admissions and promotions. Keep the adapter available for existing obligations.

After the relevant parent locks, lock the admission, template and selected mapping in consistent order before relying on current verification. Read eligibility again in a new statement. Verification publishers take the same admission lock and never acquire parent locks while holding it. Recheck the floor for a new lobby even if its ruleset already exists. During a join and promotion recheck asset status, judge status and route viability. Lock the judge before changing any of its wallet associations. Serialize renewals on that judge. Never hold a lock during provider calls or model evaluation. Lock an existing round before taking any of its wallet locks. A wallet worker must discover the parent first and reacquire all locks in this order.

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
      if ineligible, roll back this command and return 409 JUDGE_UNAVAILABLE
      select a verified route for this share or roll back this command and return 503 PAYMENT_ROUTE_UNAVAILABLE
      set match and lobby MATCHED, end both memberships as matched
      create PROVISIONING round with route, settlement method, verification ID, ruleset, asset, judge and mode
      for each seat in this match
          create a fresh platform wallet and provisioning job on the pinned route
          reserve its wallet_addresses row and link round_wallets to the seat and signer
      record creation in round_events with the final endorsement's authorization
  link signed command to lobby event and result, commit

finish_provisioning(round)
  lock round, require PROVISIONING and time before provision_by
  lock the judge and load the current external payout instruction or the hosted treasury
  require two successful provisioning jobs with distinct wallets and verified destinations
  require both seats' signed preferences, resolved destinations and fresh preflight evidence
  verify the selected chain, token accounts, both fee destinations, judge payout authorization if external, fee budget and refund path
  render common terms with all resolved addresses and settlement method, the exact 95/3/2 split and signed cutoff policy
  store terms and set AUTHORIZING, record round event and commit

authorize(round, actor, message, signature)
  verify the envelope and prepare any network observations outside the transaction
  for BTC or Solana, read the current height or slot
  begin with receipt, lock round, read frozen terms and authorizations
  require AUTHORIZING and time before authorize_by
  verify caller, signature, asset, both payment instructions and exact terms
  for BTC or Solana, require a fresh network position below first_position before opening collection
  insert shared authorize record and round_authorizations link for (round, seat)
  if both seats authorized
      join both links to authorizations and verify both messages against the same frozen terms
      recheck pinned route, verification for this share, actual destinations and execution budget
      record collect_from and set COLLECTING
  record round event and result, commit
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
| Old signature arrives after re-pairing | Require the active match ID, memberships and frozen revisions. Even the same two signers need fresh signatures for a new match. |
| Both authorize, or a decline races the second signature | Serialize on the round. Cancellation first prevents collection. Second signature first opens collection and disallows cancellation. Two simultaneous signatures open collection once. |
| Wallet or address callback arrives after cancellation | Reconcile the original operation, retain the mapping and retire every allocated address. Never publish deposit instructions. |
| One seat's allocation times out | Reconcile by its own stable wallet and address operation IDs. Keep the other result. Both wallets must be ready before authorization. |
| Deadline worker races the scanner | Lock the same round. Closing for missing deposits requires two completed scans through the cutoff. In either order, consider all timely deposits first. |
| Duplicate judgment or competing refund | Accept decisions only in `JUDGING` from the frozen judge before the cutoff. One outcome per round excludes a second winner or a conflicting refund. |
| A provider accepts a transfer but the worker crashes | Reconcile by the same operation ID and chain evidence. A lease expiring cannot establish whether money moved. |
| Two renewals or duplicate observations | Serialize on the judge. One pending request per judge and asset. Credit each finalized transfer once. |
| Payout replacement races freezing terms | Lock the judge and re-read the assignment. Sign the resolved version or abort before collection. Later profile changes cannot modify frozen terms. |
| Hosted worker loses its lease | A new generation may resume the job. A stale generation cannot record a decision or release funds. |

### Selecting and pinning a provider

Use the [verified routes](#verification-evidence-and-eligible-routes) for discovery, admission and final selection. For the second endorsement, run this parameterized query in the promotion transaction after locking the lobby and match. Pass the immutable asset UUID and contribution in base units from the ruleset. This example is a runtime query and is excluded from schema installation.

```postgresql
SELECT provider_asset_id, provider_id, network_id, family, adapter,
       provider_identifier, account_type, provider_token_id, verification_id,
       supports_fee_sponsorship, supports_joint_spend
FROM verified_payment_routes
WHERE asset_id = $1
  AND (verification_id IS NULL OR $2::asset_amount = ANY(eligible_denominations))
ORDER BY priority, provider_asset_id;
```

Lower priority numbers win. In order, check each candidate against locally registered adapter capabilities, independent wallets, supported settlement methods, token semantics, fee funding, full refunds and finality evidence. Prefer a tested route with a managed transfer lifecycle. The view requires creation, monitoring, balances, deposits, withdrawals, transfers **and provider broadcasting**. Acceleration, cancellation and typed signing are optional. A new route stays disabled until verified. Do not perform a remote health check while holding database locks.

Pin the first eligible mapping, settlement method and current verification ID on the round. Insert the same mapping for both wallet jobs before any external call. The trigger rechecks the selected mapping under shared row locks. If a concurrent change invalidates it, roll back and repeat selection in a fresh transaction. With no usable route, keep the review open until its deadline and return retryable `503 PAYMENT_ROUTE_UNAVAILABLE` without committing the second endorsement or a receipt for that transient failure. A priority change can affect the next selection without rerouting the one underway.

**Switching providers.** Suppose Ethereum USDC rounds 501–503 use Circle. Enable and test a second mapping, then change priority or disable the old route for admissions. Round 504 can use Fireblocks. Rounds 501–503 continue to load their original mapping by ID, including both external wallet references, even for refunds, reconciliation and post-retirement monitoring. Bypass the eligibility view for those lookups. Keep the account, credentials and adapter available. If the old provider is unreachable, pause affected work and reconcile. A new provider may lack signing access to an existing wallet. Never switch a pinned wallet or resend an uncertain payment via a fallback.

### Durable provider operations

Each platform wallet has one durable request in `wallet_provisioning`. External wallets skip this queue. Each reserved address has a stable operation ID. Serialize address allocation through the wallet job. Each consolidation, award, fee or refund transaction has a durable submission ID, which may cover multiple outputs. Select due work in parent lock order using [`FOR UPDATE SKIP LOCKED`](https://www.postgresql.org/docs/15/sql-select.html#SQL-FOR-UPDATE-SHARE). Check eligibility, increment the work item's generation, set an in-flight lease and commit before any external call. Recheck the generation and operation ID under the same parent and wallet locks when applying the response.

For a provider such as Circle, supply the wallet UUID for [wallet creation](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-wallet) and the submission UUID for [payment](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-developer-transaction-transfer). For Bitcoin, persist a recoverable wallet reference and the derivation reference for each wallet before asking for an address. Record each result under its operation ID and set the wallet job to `succeeded` only after its own receiving address is verified. Verify that each returned address belongs to that same wallet. An ambiguous result or expired lease goes to `unknown`. Reconcile the original operation. When no safe retry exists, hold the affected operation for reconciliation. Never create a replacement wallet, allocate a replacement address or submit another spend merely because an API call timed out.

`ready` means queued for provisioning. `in_flight` means a worker holds a timed lease. `unknown` requires a lookup by operation ID before any retry. Use `succeeded` only after the provider reference and required addresses have been verified. A definitive failure is `failed`. Stop unsent work with `stopped`. Keep `wallets.retired_at` separate from job state. A late callback can establish custody of a retired wallet without reopening it.

### Hosted work and subscription payments

When the second eligible deposit funds a hosted round, enqueue one `hosted_judging_jobs` row in the same transaction. Hosted workers claim due jobs for unheld `funded` or `judging` rounds, ordered by next attempt and ID. Lock the round first with `FOR UPDATE SKIP LOCKED`, recheck the job, advance its generation and lease, and enter `judging` if necessary. Commit before fetching a model response. Re-lock, verify the generation, lease, phase, signer and decision deadline, then accept a signed `decide` command, mark the job finished and create the outcome and payout work together. A stale reply cannot commit. An external operator claims their own inbox instead. Both modes use the same settlement service.

The first subscription request creates the dedicated subscription wallet, its provisioning job, address reservation and the judge association together. If the API returns `202`, use signed reads to poll `GET /me/judge/subscriptions`. Replaying the same key returns the original receipt. When the wallet is ready, submit a new command with a fresh key to accept the current price. Existing ready wallets skip provisioning.

Under the judge lock, return any pending request for the same asset with its original terms. Otherwise, validate the [subscription configuration](#subscription-payments) and start a new payment window with a fixed amount and exclusive cutoff. If a previous window is still reserved, return its next available start time. Poll pending requests through the finalized cutoff. Send late payments or unsupported amounts to reconciliation.

## 5. Deposits and settlement

### Network and provider adapters

The payment service owns admission, consent, deadlines, payment instructions, retries and accounting. It loads the network adapter by `networks.family` and the provider adapter by the pinned provider's `adapter`. Each request carries its immutable network, asset, route and operation context. The network adapter checks the expected spend inputs for the signed settlement method, including both wallets for a joint spend. Keep signing credentials in an isolated service. A Go implementation can use these two interfaces.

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

The provider adapter handles credentials, external IDs, pagination, managed broadcasting and status lookups. Translate integer units exactly at its boundary. For example, [Circle transfers](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-developer-transaction-transfer) take a decimal string in whole token units. The `9500000`-unit award becomes `"9.5"` for six-decimal USDC. Use the pinned wallet ID and either the configured token ID or the required network and token address. Reject conflicting metadata and conversions that lose precision.

The network adapter validates evidence from the provider or a separate read-only node or indexer. Use an independent reader if the provider lacks raw receipts, inner instructions, observed transfer details, finality or contiguous history. A webhook can expedite a scheduled scan. Provider status and balance changes alone cannot establish a deposit or payout. Preserve the raw references needed for independent verification. Review [LEGAL.md](LEGAL.md), provider eligibility, custody and recovery before real-value use.

### Network-specific rules

**EVM.** Check the destination assigned to the seat. For a native payment check the successful top-level sender, recipient and value on the intended chain. Exclude internal transfers in the first implementation. For [ERC-20 payments](https://eips.ethereum.org/EIPS/eip-20#transfer-1), check the successful receipt, emitting token contract, event sender, recipient and base-unit amount. Validate actual token debit and credit with transaction-level state changes or replay. Hold ambiguous movements. Record the observed owner when available. A relayer's transaction sender can differ from the token owner. Select the finality policy per network, including rollup settlement requirements. Circle does not offer acceleration or cancellation on Arbitrum. A pending payment remains subject to reconciliation.

**Arc.** Register one USDC funding asset through the six-decimal ERC-20 interface. The native gas balance has 18 decimals and represents the same funds. Store its provider alias in the fee configuration. One accounting unit equals `10^12` native units. Reserve gas from separately supplied funds, keep native remainders in fee accounting and never sum these two balance views or credit both representations of one payment. An unsupported native deposit is an exception. See [Arc integration guidance](https://docs.arc.io/integrate).

**Solana.** Pin the cluster. Preserve case-sensitive base58 addresses. For SOL, verify a successful direct System Program transfer and actual source. For SPL, validate the [mint and token accounts](https://solana.com/docs/tokens), token program, owner authority and amount. Require direct owner-authorized transfers between canonical ATAs for this initial integration. Verify the actual owners at execution, including the assigned receiving owner. The fee payer can be a different account. A delegated or ambiguous transfer goes to review.

Derive every [ATA](https://solana.com/docs/tokens/basics/create-token-account) from the signed owner, mint and token program. Verify both deposit ATAs and the contributors' award and refund ATAs and both fee ATAs. Before authorization, have the provider create and fund missing required destinations if supported, or require the owner to prepare them. Budget SOL for fees and rent or verify sponsorship. Recheck destinations before dispatch. A closed ATA may be recreated only at the same signed address. Hold if that is unsafe. Circle supports only ATAs for SPL and lacks typed signing, arbitrary contract execution, acceleration and cancellation on Solana. See [Circle's network limits](https://developers.circle.com/wallets/supported-blockchains).

**Aptos.** Bind the network and receiving account. For APT verify the successful native transfer. For a Fungible Asset pin its metadata object, resolve each primary store to its owner and match the corresponding withdrawal and deposit within the same successful transfer. Count one movement even when compatibility events coexist. Reject an ambiguous event pairing or an unexpected store. Circle's balance queries cover primary storage only, and its Aptos contract execution is limited to batch transfers. Use ordinary managed transfers and reserve APT for fees. See [Aptos asset stores](https://aptos.dev/build/smart-contracts/fungible-asset) and the [exchange integration guide](https://aptos.dev/build/guides/exchanges).

**Bitcoin.** Use one independent wallet and verified address per seat. A deposit pays the expected locking script and exact amount. Attribute by receiving script. A transaction can have many input owners. Require explicit award and refund destinations. Confirm a spend by tracing wallet inputs, recipient outputs, any change and the miner fee. Reserve fee inputs independently of contributors' signed amounts.

Prefer `joint_spend` on Bitcoin only when the route demonstrates signing and reconciling one transaction across **two independent wallets**. Reserve the two accepted outpoints and separate fee inputs, produce three exact outputs, and verify all inputs, outputs, change and fee together. If joint signing is unavailable, use `consolidate` when the route supports both steps. Select the method before provisioning and sign it in the terms. A provider offering only one wallet with two receiving addresses is ineligible. Never switch methods after consent.

### Collection windows and finality

Both contributors sign a policy version with a stable interpretation for the lifetime of the agreement. The service resolves the version from the ruleset and network before freezing terms, rejects unsupported versions and validates the expected window shape for the family. Keep old policy definitions available for historical rounds. Use canonical transaction IDs and zero-based event positions. Evidence is unique by `(network_id, tx_id, evidence_kind, event_index)` across provider retries, repeated scans and data sources.

| Evidence kind | Transaction ID and event index | Position and required finality |
| --- | --- | --- |
| `native_tx` | EVM transaction hash, index 0 | Block height and approved finality for that chain |
| `erc20_log` | Transaction hash and receipt log index on the canonical chain | Same EVM policy |
| `sol_transfer`, `spl_transfer` | Full base58 [first signature](https://solana.com/docs/core/transactions/transaction-structure) encoding 64 bytes, and instruction ordinal | Slot at [finalized commitment](https://solana.com/docs/rpc) |
| `apt_transfer`, `fa_transfer` | Aptos transaction hash and matched deposit event index | Committed ledger version and transaction timestamp |
| `btc_output` | Bitcoin transaction ID and output index (`vout`) | Active-chain height and signed minimum [confirmation depth](https://developer.bitcoin.org/devguide/payment_processing.html#verifying-payment) |

Normalize 32-byte transaction hashes to lowercase prefixed hex, using Bitcoin's display byte order. Retain Solana's full signature. Enumerate Solana top-level instructions in order, including each instruction's [inner instructions](https://solana.com/docs/rpc/json-structures) immediately after it in execution order. Count all instructions before filtering and preserve the original outer and inner indexes. Never classify the same movement twice. Reject failed transactions. If necessary evidence is missing, retry the scan or hold.

* **EVM and Aptos.** Use the canonical block or committed transaction timestamp in `[collect_from, fund_by)`. Advance the scan through a finalized block or committed version at or beyond the deadline before closing for underfunding.
* **Solana and Bitcoin.** Sign a future `[first_position, end_position)` interval in slots or block heights. Only Bitcoin requires `confirmations`. Solana uses slots because [block time is an estimate](https://solana.com/docs/rpc/http/getblocktime). Before opening collection, obtain a fresh tip outside the round lock and require it to be below the start. Cancel a missed window. Only instruct payment after both signatures and when the next position can qualify. Scan through `end_position - 1` at the required finality. For skipped Solana slots require evidence of the skip against finalized history. An unavailable block is a gap, never proof of a skip. Store the last produced block reference with the covered slot watermark.

### Deposit attribution and refunds

**Discover deposits.** Workers page through `collecting` rounds in `(collect_from, id)` order. Join `round_wallets` and resume each of the two wallets from its `scan_checkpoints` row or backfill from at or before wallet creation. Restart the sweep after the last page so older rounds continue to receive attention. This runs independently of webhooks and contributor activity.

**Observe and credit.** For each seat process its receiving address in a separate contiguous scan ordered by chain position, transaction order and event index. Lock the round and recheck its state and checkpoint before crediting. Match network, asset, unique destination (including token account), amount and window to the authorized seat. Record the sender where available. Credit the first qualifying movement in canonical order. Never sum partial deposits. Quarantine duplicates and classify internal transfers, rent and fee funding separately. The second credit sets `funded_at` and `FUNDED`. Record evidence, classifications and checkpoint together. A single BTC transaction may pay both seats via two distinct outputs. Never credit an output twice.

**Close and refund.** Stop issuing instructions at the signed cutoff. Complete both seats’ scans through the applicable time or position cutoff above. Late observation of an eligible deposit still counts. Zero deposits cancels the round. One creates a refund of the entire contribution to that seat's signed refund address, with neither maintenance nor judge fee. Refund from the funded wallet directly. Never infer a refund destination from the transfer. Record unsupported, early, late, excess or otherwise ineligible transfers as exceptions for reconciliation.

### Award settlement

**Consolidate for an award.** When the signed method requires consolidation, the decision transaction creates one `consolidate` submission from seat 2 and queues the three logical payouts against seat 1. In `SETTLING` move exactly one accepted share from wallet 2 into wallet 1, independent of which contributor won. Leave any unexpected balance for reconciliation. Check the actual source wallet, destination, token accounts, asset, exact amount and finality. For BTC verify the spent output belongs to wallet 2. Keep its miner fees separate. Save the finalized transfer once as consolidation evidence. Exclude it from deposits, fees, judge statistics and proposal progress. Keep payouts blocked while the result is uncertain. Reconcile the same submission after a crash. A failed consolidation leaves the obligation on hold.

**Pay and confirm.** Recheck the full two-share principal and fee reserves in wallet 1 after consolidation, or the reserved inputs across both wallets for `joint_spend`. Pay 95% to the winner, 3% to the maintenance treasury and 2% to the frozen judge destination. Hosted judging sends both fees to the same treasury in separate transfers or distinct outputs. Preserve a separate finalized movement for each. A supported Bitcoin route must preserve all three outputs even when two scripts coincide. For EVM, Solana and Aptos, submit each separately. For BTC, use one three-output payout submission. With `joint_spend` it spends both deposits directly and is the only award submission. A refund always spends from the funded wallet only. Reserve and verify all input outpoints, account for network fees and any change, and pin the output mapping. Verify the wallet spend before confirming any output. Record all three Bitcoin confirmations atomically. An account network can confirm an award while a fee is pending. Retry only the unresolved operation.

**Pause and retire.** If the judge misses the deadline, the chain stalls or evidence conflicts, preserve the phase and follow the signed dispute policy. Never switch judges or start a refund while an award may be in flight. Retire both wallets on a terminal outcome. Never reuse a retired wallet or address. Continue monitoring all addresses, including any recovered after cancellation.

## 6. PostgreSQL schema

Run the `sql` blocks below in order in an empty UTF-8 PostgreSQL 15+ database. This standalone schema targets a fresh database. Existing deployments would need a separate migration. The service validates commands, verification results, address formats, provider operations and chain evidence. Restrict database writes to those handlers. The [constraints](https://www.postgresql.org/docs/15/ddl-constraints.html) and triggers below provide additional enforcement.

| Schema area | Main relationships |
| --- | --- |
| [Network and provider registry](#network-and-provider-registry) | Networks → assets and eligible wallet routes |
| [Assets and identities](#assets-and-identities) | Exact or grouped proposal targets → eligible assets → lobbies |
| [Signed commands](#signed-commands) | Receipts → immutable evidence → business records |
| [ERC-20 evidence](#verification-evidence-and-eligible-routes) | Contract and provider mapping → time-limited verification → permitted shares |
| [Rulesets](#templates-and-rulesets) | Admission policy + template + amount → immutable offer |
| [Wallets](#wallets-and-provisioning) | Wallet → provisioning job when platform-controlled → one address |
| [Judges](#judge-registry-and-wallet-associations) | Judge, mode, subscriptions, payout instructions and eligibility |
| [Pairing](#lobbies-membership-history-and-matches) | Lobby memberships → match seats → endorsements |
| [Provisioning](#rounds-wallets-and-authorizations) | Round → two seat wallets → seat instructions → signed terms |
| [Evidence](#transfer-evidence-scan-progress-and-deposits) | Asset-specific transfers → deposits and exceptions |
| [Subscription payments](#subscription-payments) | Dedicated receiving wallet → pending request → paid period |
| [Settlement](#decisions-exclusive-outcomes-and-payments) | Judge decision or refund → outcome → submissions and payouts |
| [Progress](#reports-progress-and-audit-trail) | Confirmed awards grouped by proposal and asset, signed spending reports and versioned events |
| [Transitions](#guard-the-financial-transitions) | Cross-table checks before the round changes state |

### Access patterns and indexes

The schema has 48 tables and 10 views. Use the following filters and ordering for common reads. Include the state predicate when using a partial index.

| Access pattern | Query and index |
| --- | --- |
| Browse open lobbies or use quick play | Filter `state = 'open'` by ruleset, asset or judge and paginate by `(created_at, id)`. The matching indexes are `open_lobbies`, `open_lobbies_by_asset` and `open_lobbies_by_judge`. |
| Browse proposals and memberships | Use `proposals_by_owner` for newest first and `my_memberships` for current seats. Filter out ended memberships on public queries. |
| Verify an offer | Read the last completed result for each candidate route via `latest_verification`. Compare active policy, expiry and exact units. |
| Resume a contributor's rounds | Filter `match_participants` by `identity_id` and join `rounds` on `match_id`. The unique key `(identity_id, match_id)` supports this lookup. The primary key `(match_id, seat)` supports reading both seats. |
| Discover round wallets to scan | Filter `state = 'collecting'` and page by `(collect_from, id)` using `collecting_rounds`. Track each wallet's scan position separately. |
| Find judging work | Use `rounds_by_judge` for public history, `judge_queue` for a signer's funded and in-progress rounds. Use `hosted_judging_queue` for unfinished jobs ordered by `(next_attempt_at, round_id)` and recheck leases under lock. |
| Read subscriptions or check a renewal | Use `subscriptions_by_judge` for history ordered by newest first. Restrict the overlap check to the same judge and wallet. Use `subscriptions_to_scan` for pending payment discovery. |
| Read spending reports and audit history | Use `reports_by_round` for one round in `(published_at, id)` order. The event tables use their primary keys to read versions for a lobby or round. |

Compute proposal progress and judge statistics from their views initially. Measure the cost of history aggregation under realistic workloads before introducing daily aggregates or materialized views.

### Network and provider registry

Use UUIDs for joins. Expose the immutable `networks.identifier` in messages and APIs. Each testnet has its own identifier, network row, tokens and provider mappings. Keys such as `solana:mainnet`, `aptos:mainnet` and `bitcoin:mainnet` are internal identifiers. Pin the actual chain ID or genesis fingerprint in the adapter settings and check it on every connection. The family is repeated only where composite keys let PostgreSQL check network-specific invariants. The application validates registered chain IDs, canonical addresses, decimals and supported program versions before activation.

```sql
CREATE DOMAIN signing_id AS text CHECK (VALUE ~ '^(eip191|ed25519|bip322):[^[:space:]]+$');
CREATE DOMAIN payment_address AS text CHECK (VALUE ~ '^[^[:space:]]+$');
CREATE DOMAIN asset_amount AS numeric(78,0)
    CHECK (VALUE >= 0 AND VALUE <> 'NaN'::numeric);
CREATE DOMAIN hash32 AS text
    CHECK (VALUE ~ '^0x[0-9a-f]{64}$');
CREATE DOMAIN seat_no AS smallint CHECK (VALUE IN (1, 2));
CREATE DOMAIN signed_text AS text CHECK (btrim(VALUE) <> '');
CREATE DOMAIN signed_bytes AS bytea CHECK (octet_length(VALUE) > 0);

-- Hashes of service messages remain hash32. External identifiers are network-specific.
CREATE DOMAIN chain_ref AS text CHECK (length(VALUE) <= 256 AND VALUE ~ '^[^[:space:]]+$');

CREATE TABLE networks (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    identifier     text NOT NULL UNIQUE CHECK (identifier ~ '^[a-z0-9_-]+:[^[:space:]]+$'),
    name           text NOT NULL CHECK (btrim(name) <> ''),
    family         text NOT NULL CHECK (family IN ('evm','solana','aptos','bitcoin','near')),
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
    decimals       smallint NOT NULL CHECK (decimals BETWEEN 0 AND 77),
    enabled        boolean NOT NULL DEFAULT false,
    evidence_kind  text GENERATED ALWAYS AS (CASE
        WHEN family = 'bitcoin' THEN 'btc_output'
        WHEN asset_type = 'erc20' THEN 'erc20_log'
        WHEN asset_type = 'spl_token' THEN 'spl_transfer'
        WHEN asset_type = 'aptos_fungible_asset' THEN 'fa_transfer'
        WHEN family = 'solana' THEN 'sol_transfer'
        WHEN family = 'aptos' THEN 'apt_transfer'
        ELSE 'native_tx' END) STORED,
    FOREIGN KEY (network_id, family) REFERENCES networks (id, family),
    CHECK ((asset_type = 'native') = (token_address IS NULL)),
    CHECK ((family = 'evm' AND asset_type IN ('native','erc20'))
        OR (family = 'solana' AND asset_type IN ('native','spl_token'))
        OR (family = 'aptos' AND asset_type IN ('native','aptos_fungible_asset'))
        OR (family = 'bitcoin' AND asset_type = 'native' AND symbol = 'BTC' AND decimals = 8)),
    UNIQUE NULLS NOT DISTINCT (network_id, token_address),
    UNIQUE (id, network_id, token_address),
    UNIQUE (id, network_id),
    UNIQUE (id, network_id, evidence_kind)
);

CREATE TABLE providers (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name           text NOT NULL UNIQUE CHECK (btrim(name) <> ''),
    adapter        text NOT NULL CHECK (btrim(adapter) <> ''),
    enabled        boolean NOT NULL DEFAULT false
);

CREATE TABLE provider_networks (
    id                       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    provider_id              uuid NOT NULL REFERENCES providers,
    network_id               uuid NOT NULL REFERENCES networks,
    provider_identifier      text NOT NULL CHECK (btrim(provider_identifier) <> ''),
    account_type             text NOT NULL CHECK (btrim(account_type) <> ''),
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
    enabled                  boolean NOT NULL DEFAULT false,
    UNIQUE (provider_id, network_id, account_type),
    UNIQUE (id, network_id)
);

CREATE TABLE provider_assets (
    id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    provider_network_id  uuid NOT NULL,
    network_id           uuid NOT NULL,
    asset_id             uuid NOT NULL,
    provider_token_id    text,
    supports_deposits    boolean NOT NULL DEFAULT false,
    supports_withdrawals boolean NOT NULL DEFAULT false,
    priority             integer NOT NULL DEFAULT 100 CHECK (priority >= 0),
    enabled              boolean NOT NULL DEFAULT false,
    FOREIGN KEY (provider_network_id, network_id)
        REFERENCES provider_networks (id, network_id),
    FOREIGN KEY (asset_id, network_id) REFERENCES assets (id, network_id),
    UNIQUE (provider_network_id, asset_id),
    UNIQUE (id, asset_id)
);

CREATE INDEX route_priority ON provider_assets (asset_id, priority, id) WHERE enabled;

CREATE VIEW eligible_payment_routes AS
SELECT pa.id AS provider_asset_id, a.id AS asset_id, n.id AS network_id, n.family,
       p.id AS provider_id, p.adapter, pn.provider_identifier, pn.account_type,
       pn.supports_fee_sponsorship, pn.supports_joint_spend,
       pa.provider_token_id, pa.priority
FROM provider_assets pa
JOIN provider_networks pn ON pn.id = pa.provider_network_id
JOIN providers p ON p.id = pn.provider_id
JOIN assets a ON a.id = pa.asset_id
JOIN networks n ON n.id = a.network_id
WHERE n.enabled AND a.enabled AND p.enabled AND pn.enabled AND pa.enabled
  AND pn.supports_wallet_creation AND pn.supports_transfers
  AND pn.supports_broadcasting AND pn.supports_monitoring
  AND pn.supports_balance_queries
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
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity('enabled','evidence_kind');
CREATE TRIGGER fixed_provider BEFORE UPDATE ON providers
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity('enabled');
CREATE TRIGGER fixed_provider_network BEFORE UPDATE ON provider_networks
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity(
        'enabled','supports_wallet_creation','supports_transfers','supports_broadcasting',
        'supports_monitoring','supports_balance_queries','supports_acceleration',
        'supports_cancellation','supports_typed_signing',
        'supports_fee_sponsorship','supports_joint_spend');
CREATE TRIGGER fixed_provider_asset BEFORE UPDATE ON provider_assets
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity(
        'enabled','priority','supports_deposits','supports_withdrawals');
```

A provider row names one operational account namespace. Map it to credentials in the isolated signing service. Different accounts can use the same adapter. Preserve registry rows for audit. Changes to capabilities, priority and admission flags affect route selection only. Use a new mapping for a different external token or account identity. PostgreSQL computes `evidence_kind` after the before-update trigger, so the trigger ignores that generated column.

### Assets and identities

A signing identity names a verifier and key. A payment address belongs to one network. Verify the signature format and length for the selected scheme. Use integer strings and exact arithmetic, rejecting fractional values before binding SQL parameters because PostgreSQL [numeric types](https://www.postgresql.org/docs/15/datatype-numeric.html) can round on conversion.

```sql
CREATE TABLE asset_groups (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name           text NOT NULL UNIQUE,
    environment    text NOT NULL CHECK (environment IN ('mainnet','testnet')),
    decimals       smallint NOT NULL CHECK (decimals BETWEEN 0 AND 77)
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

Track discovery by network and canonical contract, including requests that fail before an asset UUID exists. The service verifies candidate metadata and links the admitted registry entry in one transaction. Native assets can be seeded directly. `asset_admissions.eligible` controls new business for each exact asset. Update it and the corresponding discovery state atomically on approval, suspension or reinstatement. The registry enable flags and provider capabilities still apply.

```sql
CREATE TABLE asset_discoveries (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    network_id     uuid NOT NULL REFERENCES networks,
    token_address  payment_address NOT NULL,
    requester      signing_id NOT NULL,
    authorization_id uuid NOT NULL UNIQUE,
    action         text GENERATED ALWAYS AS ('discover_asset'::text) STORED,
    FOREIGN KEY (authorization_id, requester, action)
        REFERENCES authorizations (id, signer, action),
    state          text NOT NULL DEFAULT 'discovered'
                   CHECK (state IN ('discovered','validating','review_required','rejected','eligible','suspended')),
    asset_id       uuid,
    review_notes   text,
    UNIQUE (network_id, token_address),
    FOREIGN KEY (asset_id, network_id, token_address)
        REFERENCES assets (id, network_id, token_address),
    CHECK (state NOT IN ('eligible','suspended') OR asset_id IS NOT NULL)
);
CREATE TRIGGER fixed_discovery BEFORE UPDATE ON asset_discoveries
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity('action','state','review_notes','asset_id');

CREATE TABLE asset_admissions (
    asset_id       uuid PRIMARY KEY REFERENCES assets,
    policy         text NOT NULL CHECK (policy IN ('market','manual')),
    policy_version integer NOT NULL DEFAULT 1 CHECK (policy_version > 0),
    minimum_units  asset_amount NOT NULL CHECK (minimum_units > 0),
    fee_recipient  payment_address NOT NULL,
    reviewed_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    eligible       boolean NOT NULL DEFAULT false
);

CREATE TABLE asset_verifications (
    id                     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    run_number             bigint GENERATED ALWAYS AS IDENTITY UNIQUE,
    asset_id               uuid NOT NULL REFERENCES asset_admissions,
    provider_asset_id      uuid NOT NULL,
    policy_version         integer NOT NULL CHECK (policy_version > 0),
    block_number           asset_amount NOT NULL,
    block_hash             hash32 NOT NULL,
    contract_code_hash     hash32 NOT NULL,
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
        WHERE a.id = NEW.asset_id AND a.asset_type = 'erc20'
          AND adm.policy_version = NEW.policy_version
    ) THEN RAISE EXCEPTION 'start a pending ERC-20 verification under current policy'; END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER pending_verification BEFORE INSERT ON asset_verifications
    FOR EACH ROW EXECUTE FUNCTION start_verification();

CREATE FUNCTION finish_verification() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    chain text;
    token payment_address;
    units asset_amount;
    q jsonb;
BEGIN
    IF OLD.status <> 'pending' OR NEW.status = 'pending' THEN
        RAISE EXCEPTION 'verification can finish only once';
    END IF;
    IF NEW.status = 'passed' AND NOT EXISTS (
        SELECT 1 FROM asset_admissions adm WHERE adm.asset_id = NEW.asset_id
          AND adm.policy_version = NEW.policy_version
    ) THEN RAISE EXCEPTION 'superseded verification policy'; END IF;
    IF NEW.status = 'passed' AND NEW.approved_by IS NULL THEN
        IF NEW.verified_at > clock_timestamp() OR NEW.expires_at <= clock_timestamp() THEN
            RAISE EXCEPTION 'automatic verification must be current at publication';
        END IF;
        SELECT n.identifier, a.token_address INTO STRICT chain, token
        FROM assets a JOIN networks n ON n.id = a.network_id
        WHERE a.id = NEW.asset_id;
        FOREACH units IN ARRAY NEW.eligible_denominations LOOP
            q := NEW.results -> 'fee_quotes' -> (units::text);
            IF (units % 50 = 0
                AND q ->> 'network' = chain AND q ->> 'sell_token' = token
                AND q ->> 'sell_units' = (div(units, 50) * 3)::text
                AND q ->> 'buy_asset' = 'native'
                AND jsonb_typeof(q -> 'exchange') = 'string' AND q ->> 'exchange' ~ '[^[:space:]]'
                AND jsonb_typeof(q -> 'quote_id') = 'string' AND q ->> 'quote_id' ~ '[^[:space:]]'
                AND isfinite((q ->> 'quoted_at')::timestamptz)
                AND (q ->> 'quoted_at')::timestamptz <= NEW.verified_at
                AND isfinite((q ->> 'expires_at')::timestamptz)
                AND (q ->> 'expires_at')::timestamptz >= NEW.expires_at
                AND q ->> 'min_out_units' ~ '^[1-9][0-9]{0,77}$'
                AND q ->> 'conversion_cost_units' ~ '^(0|[1-9][0-9]{0,77})$'
                AND q ->> 'round_cost_units' ~ '^(0|[1-9][0-9]{0,77})$'
                AND (q ->> 'min_out_units')::numeric >=
                    (q ->> 'conversion_cost_units')::numeric + (q ->> 'round_cost_units')::numeric
            ) IS NOT TRUE THEN
                RAISE EXCEPTION 'missing or nonviable platform fee quote for share %', units;
            END IF;
        END LOOP;
    END IF;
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
SELECT e.*, v.id AS verification_id, v.eligible_denominations
FROM eligible_payment_routes e
JOIN assets a ON a.id = e.asset_id
JOIN asset_admissions adm ON adm.asset_id = a.id AND adm.eligible
LEFT JOIN LATERAL (
    SELECT x.* FROM asset_verifications x
    WHERE x.provider_asset_id = e.provider_asset_id AND x.status <> 'pending'
      AND a.asset_type = 'erc20'
    ORDER BY x.run_number DESC LIMIT 1
) v ON true
WHERE a.asset_type <> 'erc20'
   OR (v.status = 'passed' AND v.policy_version = adm.policy_version
       AND v.verified_at <= statement_timestamp() AND v.expires_at > statement_timestamp());
```

Store a complete assessment per route. A pass without `approved_by` is automatic. For each eligible share, store a quote in `results.fee_quotes` keyed by the share's base-unit integer string. For example, a hypothetical zero-decimal token could pass only 50 units. Store `{50}` in `eligible_denominations` and record the quote for selling 3 units in `results`.

```json
{"contract":"passed","provider":"passed","exact_transfers":"passed",
 "settlement":"passed","refunds":"passed","pricing":"passed","liquidity":"passed",
 "fee_quotes":{"50":{"exchange":"fixture","quote_id":"xyz-base-3","network":"eip155:8453",
   "sell_token":"0x1111111111111111111111111111111111111111","sell_units":"3","buy_asset":"native",
   "min_out_units":"600000000000000","conversion_cost_units":"100000000000000",
   "round_cost_units":"500000000000000","quoted_at":"2026-12-27T12:00:00Z","expires_at":"2026-12-27T12:01:00Z"}},
 "rejected_denominations":[{"amount":"100","reason":"AWARD_EXCEEDS_TRANSFER_LIMIT"}]}
```

Workers validate the original quote, provider, treasury compatibility, liquidity, native output, costs and timestamps before publishing. Retain the response by reference. Bound the effective quote expiry by the provider's validity and the policy freshness limit. A missing, stale or insufficient quote excludes the affected share from automatic admission. Record the reason, even when the exchange is unavailable. If no share qualifies, publish a failure or request review. Only an explicit operator decision can populate `approved_by`. A manual price alone grants no exception. Admission never signs or broadcasts a trade.

When adopting the quote requirement, advance the admission policy version for affected assets. Require new verification before reusing a previous automatic approval. Keep existing financial obligations and their original evidence intact.

Only verification workers can publish results. Serialize creation and completion on the admission row. Reserve one pending run per mapping, then release locks during probes. Finish by ID under the same lock after comparing policy, finalized snapshot and observed implementation. On invalidation, fail any obsolete pending run and suspend affected routes before releasing the lock. Advance the policy version for material changes and never reuse an old version to restore eligibility. Require a new pass before reactivation. A stale worker cannot overwrite a completed run. Record an outage before a snapshot exists on the discovery or monitoring record and disable an unsafe mapping immediately.

For each passed result, require all technical checks and the applicable valuation policy. Record operator approval for established and unfamiliar contracts, including the reviewed hashes and policy. Reuse unchanged technical results by reference only while fresh. Set expiry to the earliest deadline of any required check. The view reads the newest completed run **before** filtering. A pending refresh can coexist with an unexpired pass. Failure, review, expiry or a policy mismatch never falls back to an older success. Non-ERC-20 assets follow their network admission rules with a null verification ID.

### Templates and rulesets

Keep immutable offer identities independent of changing verification results. Record opening evidence in `lobbies.verification_id` and promotion evidence in `rounds.verification_id`. For joins and collection, record the current check in event details. A later valid assessment can support the same offer without rewriting earlier references.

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
                         AND share_units::text ~ '^[125]0*$'
                         AND length((share_units * 2)::text) <= 78),
    fee_recipient       payment_address NOT NULL,
    UNIQUE (ruleset_template_id, asset_id, share_units),
    UNIQUE (id, asset_id)
);

CREATE TRIGGER immutable_ruleset BEFORE UPDATE OR DELETE ON rulesets
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

CREATE FUNCTION check_new_ruleset() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM verified_payment_routes e
        JOIN asset_admissions a ON a.asset_id = e.asset_id
        JOIN ruleset_templates t ON t.id = NEW.ruleset_template_id AND t.enabled
        WHERE e.asset_id = NEW.asset_id AND NEW.share_units >= a.minimum_units
          AND NEW.fee_recipient = a.fee_recipient
          AND (e.verification_id IS NULL OR NEW.share_units = ANY(e.eligible_denominations))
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

Keep eligibility checks separate from historical amounts. Only admit a new lobby under an enabled template, approved asset and permitted denomination, with the treasury snapshot matching the current admission. Check route and fee viability before publishing the lobby. A second request for the same combination reuses the existing UUID. If partial funding is disabled, the net award must cover each project's applicable target. Resolve it with `coalesce(proposal_targets.target_units, proposal_group_targets.target_units)`. The two equal shares make all three payouts exact multiples of one base unit. Partial funding never relaxes the exact deposit required per seat.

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
    UNIQUE (provider_id, provider_ref),
    UNIQUE (wallet_id, purpose),
    UNIQUE (wallet_id, provider_asset_id, purpose),
    FOREIGN KEY (wallet_id, asset_id, custody) REFERENCES wallets (id, asset_id, custody),
    FOREIGN KEY (provider_asset_id, asset_id) REFERENCES provider_assets (id, asset_id),
    FOREIGN KEY (asset_id, network_id) REFERENCES assets (id, network_id),
    FOREIGN KEY (network_id, family) REFERENCES networks (id, family),
    CHECK ((state = 'in_flight') = (lease_until IS NOT NULL)),
    CHECK (state <> 'succeeded' OR provider_ref IS NOT NULL)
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

CREATE FUNCTION check_wallet_address() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    spl boolean;
BEGIN
    IF TG_OP = 'UPDATE' AND
        (OLD.address IS NOT NULL OR NEW.address IS NULL OR
         (OLD.id, OLD.wallet_id, OLD.asset_id, OLD.network_id, OLD.custody,
          OLD.operation_id, OLD.created_at) IS DISTINCT FROM
         (NEW.id, NEW.wallet_id, NEW.asset_id, NEW.network_id, NEW.custody,
          NEW.operation_id, NEW.created_at)) THEN
        RAISE EXCEPTION 'wallet address already resolved or identity changed';
    END IF;
    SELECT a.asset_type = 'spl_token' INTO spl
      FROM assets a LEFT JOIN wallet_provisioning p ON p.wallet_id = NEW.wallet_id
      WHERE a.id = NEW.asset_id AND
            (NEW.custody = 'external' OR p.wallet_id IS NOT NULL);
    IF NOT FOUND OR
       (NEW.address IS NOT NULL AND spl <> (NEW.token_account IS NOT NULL)) THEN
        RAISE EXCEPTION 'invalid provisioning or token account';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER valid_wallet_address BEFORE INSERT OR UPDATE ON wallet_addresses
    FOR EACH ROW EXECUTE FUNCTION check_wallet_address();
CREATE TRIGGER retain_wallet_address BEFORE DELETE ON wallet_addresses
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();
```

Reserve one address per wallet. A platform address starts empty, then one conditional update by `operation_id` fills it with the verified destination, derivation reference if needed and timestamp. Reconcile late results even after retirement. For external records, verify the signed instruction and network compatibility before insertion. `verified_at` records validation of a destination, with no claim that the signer owns its private key. Replacement creates a fresh record. External addresses can recur across assets. Reject a platform collection address as an external destination.

### Judge registry and wallet associations

Use distinct signed actions for registration and profile updates. The public API sets `external`. Restrict hosted registration, suspension and worker credentials to the operator. Keep the signing identity and mode stable. The first profile update references the original registration. Later updates reference the current `profile_authorization_id`. Preserve the complete signed history in `authorizations`.

Both wallet associations link `(judge_id, asset_id, wallet_id)`. Generated columns constrain the judge mode, purpose and custody. A payout association also identifies the signed instruction that authorizes the current destination. A subscription association identifies where the platform collects payments. Only a verified payment can extend coverage.

```sql
CREATE TABLE judges (
    id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    signer             signing_id NOT NULL UNIQUE,
    mode               text NOT NULL DEFAULT 'external' CHECK (mode IN ('hosted','external')),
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
       CASE WHEN j.mode = 'hosted' THEN adm.fee_recipient ELSE d.address END AS payout_address,
       d.token_account, p.authorization_id AS payout_authorization_id
FROM asset_admissions adm
JOIN judges j ON j.available AND NOT j.suspended
LEFT JOIN judge_payout_wallets p ON p.judge_id = j.id AND p.asset_id = adm.asset_id
LEFT JOIN wallets w ON w.id = p.wallet_id AND w.retired_at IS NULL
LEFT JOIN wallet_addresses d ON d.wallet_id = w.id
WHERE adm.eligible
  AND EXISTS (SELECT 1 FROM verified_payment_routes e WHERE e.asset_id = adm.asset_id)
  AND (j.mode = 'hosted' OR
       (j.subscribed_until > statement_timestamp() AND d.verified_at IS NOT NULL
        AND p.action IN ('register_judge_payout','replace_judge_payout')));
```

Filter the view by asset and candidate signers. This lets contributors discover judges before the first ruleset for an asset exists. Each judge appears once per supported asset regardless of the number of denominations. Final admission also checks both identities, viable fee amounts, any assignment limits and the current subscription time after locking. A suspended judge cannot take new work. If an existing assignment becomes unsafe, apply its signed dispute policy.

Insert a new authorization for each registration, replacement or disable command. Resolve the exact address from the current association. Lock the judge, verify the old address and expected authorization ID for changes, then atomically update the pointer. A disable keeps the last wallet and links its signed disable instruction. Re-enabling requires a fresh signed registration. A hosted judge always resolves through the platform fee destination and has neither association.

### Lobbies, membership history and matches

A membership row survives departure. The partial indexes apply only to current members. Seat numbers stay stable even if seat 1 becomes vacant. A match references the exact membership in each seat. Once a match is over, its references never change.

```sql
CREATE TABLE lobbies (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    judge          signing_id NOT NULL,
    judge_mode     text NOT NULL,
    judge_selection text NOT NULL CHECK (judge_selection IN ('explicit','trusted','random')),
    FOREIGN KEY (judge, judge_mode) REFERENCES judges (signer, mode),
    UNIQUE (id, judge, judge_mode),
    ruleset_id     uuid NOT NULL,
    asset_id       uuid NOT NULL,
    verification_id uuid REFERENCES asset_verifications,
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
        JOIN verified_payment_routes e ON e.asset_id = s.asset_id
          AND e.verification_id IS NOT DISTINCT FROM NEW.verification_id
          AND (e.verification_id IS NULL OR s.share_units = ANY(e.eligible_denominations))
        WHERE s.id = NEW.ruleset_id AND s.share_units >= a.minimum_units
          AND s.fee_recipient = a.fee_recipient AND j.signer = NEW.judge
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
        JOIN verified_payment_routes e ON e.asset_id = s.asset_id
          AND (e.verification_id IS NULL OR s.share_units = ANY(e.eligible_denominations))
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
    settlement_method text NOT NULL DEFAULT 'consolidate'
        CHECK (settlement_method IN ('consolidate','joint_spend')),
    judge          signing_id NOT NULL,
    judge_mode     text NOT NULL,
    UNIQUE (id, judge),
    UNIQUE (id, judge_mode),
    UNIQUE (id, provider_asset_id),
    FOREIGN KEY (lobby_id, judge, judge_mode) REFERENCES lobbies (id, judge, judge_mode),
    FOREIGN KEY (provider_asset_id, asset_id) REFERENCES provider_assets (id, asset_id),
    FOREIGN KEY (verification_id, provider_asset_id)
        REFERENCES asset_verifications (id, provider_asset_id),
    UNIQUE (id, asset_id),
    FOREIGN KEY (ruleset_id, asset_id) REFERENCES rulesets (id, asset_id),
    state          text NOT NULL DEFAULT 'provisioning' CHECK (state IN
                   ('provisioning','authorizing','collecting','funded','judging',
                    'settling','completed','cancelled','refunding','refunded')),
    version        bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    provision_by   timestamptz NOT NULL,
    collect_from   timestamptz,
    funded_at      timestamptz,
    hold_reason    text,
    cancel_reason  text,
    UNIQUE (id, match_id),
    UNIQUE (id, ruleset_id),
    FOREIGN KEY (match_id, lobby_id) REFERENCES matches (id, lobby_id),
    FOREIGN KEY (lobby_id, ruleset_id) REFERENCES lobbies (id, ruleset_id),
    CHECK (provision_by > created_at),
    CHECK ((state = 'cancelled') = (cancel_reason IS NOT NULL)),
    CHECK (state IN ('provisioning','authorizing','cancelled')
           OR collect_from IS NOT NULL),
    CHECK ((state IN ('funded','judging','settling','completed'))
           = (funded_at IS NOT NULL)),
    CHECK (funded_at >= collect_from)
);

CREATE INDEX provision_deadlines ON rounds (provision_by)
    WHERE state = 'provisioning';
CREATE INDEX collecting_rounds ON rounds (collect_from, id)
    WHERE state = 'collecting';
CREATE INDEX judge_queue ON rounds (judge, funded_at, id)
    WHERE state IN ('funded','judging') AND hold_reason IS NULL;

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

CREATE TABLE hosted_judging_jobs (
    round_id       uuid PRIMARY KEY,
    judge_mode     text GENERATED ALWAYS AS ('hosted'::text) STORED,
    generation     bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    next_attempt_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    lease_until    timestamptz,
    completed_at   timestamptz,
    CHECK (completed_at IS NULL OR lease_until IS NULL),
    FOREIGN KEY (round_id, judge_mode) REFERENCES rounds (id, judge_mode)
);
CREATE INDEX hosted_judging_queue ON hosted_judging_jobs (next_attempt_at, round_id)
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
    PRIMARY KEY (round_id, seat),
    UNIQUE (round_id, seat, signer),
    CHECK ((refund_token_account IS NULL) = (award_token_account IS NULL)),
    FOREIGN KEY (round_id, seat, signer)
        REFERENCES round_wallets (round_id, seat, signer),
    FOREIGN KEY (authorization_id, signer, action)
        REFERENCES authorizations (id, signer, action)
);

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
  AND ((a.asset_type = 'spl_token') = (d.token_account IS NOT NULL))
  AND ((a.asset_type = 'spl_token') = (i.award_token_account IS NOT NULL));

CREATE TABLE round_terms (
    round_id       uuid PRIMARY KEY REFERENCES rounds,
    common_text    signed_text NOT NULL,
    finality_policy signed_text NOT NULL,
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

At provisioning, resolve the active external payout association under the judge lock or use the hosted treasury. Verify all accounts and reject any fee, award or refund to either collection wallet. For SPL derive the correct ATA for each owner, mint and program. Freeze the judge address, token account and external instruction ID (null for hosted) in `round_terms`. A later address change or expired subscription cannot modify the agreement. Cancel before authorization if the destination becomes unavailable. The two signed seat links must reference exactly the same frozen common text, with each personal header verified separately.

A populated `hold_reason` pauses the recorded phase. Expose the phase and a public hold indicator. Restrict operational reasons to authorized staff. Block new transfers and normal transitions while continuing to monitor the chain and reconcile work already sent. Stop unsent work on cancellation. Never move the scan checkpoint past unclassified evidence.

### Transfer evidence, scan progress and deposits

Store each finalized movement once. Classify `origin` from platform operation IDs and independently decoded evidence before recording the movement. A sponsor's payment is `external`. Platform operating funds, consolidation and payouts are ineligible for deposit or subscription credit even if the amount and destination match. If classification remains uncertain, hold the observation for reconciliation and keep the checkpoint behind it. The adapter validates each canonical network transaction ID and event position and stores the decoded proof and locator in `evidence`. For SPL, sender and recipient are owners, with actual token accounts in separate fields. Depth applies only to Bitcoin. A cursor covers one contiguous finalized scan of one receiving wallet. Record the block height, slot or ledger version and canonical reference, with time when available. Begin before the wallet's earliest possible payment. Keep pending observations separate and reconcile contradictory history before advancing.

```sql
CREATE TABLE finalized_transfers (
    id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    asset_id       uuid NOT NULL,
    network_id     uuid NOT NULL,
    evidence_kind  text NOT NULL,
    origin         text NOT NULL CHECK (origin IN
                   ('external','operating','consolidation','payout')),
    tx_id          chain_ref NOT NULL,
    event_index    integer NOT NULL CHECK (event_index >= 0),
    chain_position bigint NOT NULL CHECK (chain_position >= 0),
    block_ref      chain_ref NOT NULL,
    block_time     timestamptz,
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
    CHECK (evidence_kind IN ('sol_transfer','spl_transfer') OR block_time IS NOT NULL),
    CHECK ((evidence_kind = 'spl_transfer') = (source_token_account IS NOT NULL)),
    CHECK ((evidence_kind = 'spl_transfer') = (destination_token_account IS NOT NULL)),
    CHECK (evidence_kind <> 'native_tx' OR event_index = 0),
    CHECK (evidence_kind <> 'btc_output' OR sender IS NULL),
    CHECK ((evidence_kind = 'btc_output') = (confirmations IS NOT NULL)),
    CHECK (confirmations > 0)
);

CREATE TABLE scan_checkpoints (
    wallet_id       uuid PRIMARY KEY REFERENCES wallet_provisioning,
    through_position bigint NOT NULL CHECK (through_position >= 0),
    through_ref    chain_ref NOT NULL,
    through_time   timestamptz
);

CREATE TABLE transfer_exceptions (
    wallet_id       uuid NOT NULL REFERENCES wallet_provisioning,
    transfer_id    bigint NOT NULL REFERENCES finalized_transfers,
    reason         text NOT NULL CHECK (btrim(reason) <> ''),
    resolution     text,
    recorded_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (wallet_id, transfer_id)
);

CREATE TABLE deposits (
    round_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    transfer_id    bigint NOT NULL UNIQUE REFERENCES finalized_transfers,
    accepted_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (round_id, seat),
    FOREIGN KEY (round_id, seat) REFERENCES round_authorizations
);
```

Lock the round in a separate statement before inserting. Match the asset and the seat's unique receiving address, including the signed destination ATA for SPL. Check the exact share and window. Keep observed source fields on transfer evidence only.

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
          AND ((f.evidence_kind = 'btc_output' AND f.confirmations >= t.confirmations
                AND f.chain_position >= t.first_position AND f.chain_position < t.end_position)
            OR (f.evidence_kind IN ('sol_transfer','spl_transfer')
                AND f.chain_position >= t.first_position AND f.chain_position < t.end_position)
            OR (f.evidence_kind IN ('native_tx','erc20_log','apt_transfer','fa_transfer')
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

The initial provisioning command binds the subscription wallet to the requesting judge. The fresh signed price acceptance creates the request. One `judge_subscriptions` row records the payment request and the resulting prepaid period. At launch the service reads one subscription price from application configuration. For example, `BaseUSDC` denotes the registry UUID for six-decimal USDC on Base.

```go
var JudgeSubscription = SubscriptionOffer{
    AssetID:       BaseUSDC,
    AmountUnits:   5_000_000,
    DurationHours: 720,
}
```

The service checks the exact asset, network, currently verified payment route, compatibility with the exact subscription amount, positive base-unit price and fixed 720-hour term before issuing a request. Reject missing or invalid configuration and conflicting client values. Only the service may insert requests. It copies `asset_id` and `amount_units` from configuration. A price change applies to new requests only. The scanner always compares the transfer with the amount and asset stored on the request.

PostgreSQL enforces the wallet association, verified address, payment window, matching finalized transfer and 720-hour period. Subscription collection uses a timestamp-based EVM route. Extend the window rules before accepting position-based assets for subscriptions. Round support remains independent.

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
    paid_at        timestamptz,
    starts_at      timestamptz,
    expires_at     timestamptz,
    FOREIGN KEY (judge_id, asset_id, wallet_id)
        REFERENCES judge_subscription_wallets (judge_id, asset_id, wallet_id),
    FOREIGN KEY (wallet_id, wallet_address_id) REFERENCES wallet_addresses (wallet_id, id),
    CHECK (payment_by > created_at),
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
            JOIN wallet_addresses a ON a.wallet_id = w.id
            WHERE w.id = NEW.wallet_id AND w.asset_id = NEW.asset_id
              AND p.purpose = 'subscription' AND p.family = 'evm'
              AND p.state = 'succeeded' AND w.retired_at IS NULL
              AND a.id = NEW.wallet_address_id AND a.verified_at IS NOT NULL
        ) OR EXISTS (
            SELECT 1 FROM judge_subscriptions x
            WHERE x.judge_id = NEW.judge_id AND x.wallet_id = NEW.wallet_id
              AND x.created_at < NEW.payment_by AND NEW.created_at < x.payment_by
        ) THEN RAISE EXCEPTION 'invalid or overlapping subscription request'; END IF;
        RETURN NEW;
    END IF;
    IF OLD.status <> 'pending' OR NEW.status = 'pending' OR
       (OLD.signer, OLD.authorization_id) IS DISTINCT FROM (NEW.signer, NEW.authorization_id) OR
       (OLD.id, OLD.judge_id, OLD.asset_id, OLD.wallet_id, OLD.wallet_address_id,
        OLD.amount_units, OLD.created_at, OLD.payment_by) IS DISTINCT FROM
       (NEW.id, NEW.judge_id, NEW.asset_id, NEW.wallet_id, NEW.wallet_address_id,
        NEW.amount_units, NEW.created_at, NEW.payment_by)
    THEN RAISE EXCEPTION 'immutable subscription request'; END IF;
    IF NEW.status = 'paid' THEN
        IF NOT EXISTS (
            SELECT 1 FROM finalized_transfers f
            JOIN wallet_addresses a ON a.id = NEW.wallet_address_id
            WHERE f.id = NEW.transfer_id AND f.asset_id = NEW.asset_id
              AND f.origin = 'external'
              AND f.recipient = a.address AND f.amount_units = NEW.amount_units
              AND f.destination_token_account IS NOT DISTINCT FROM a.token_account
              AND f.block_time >= NEW.created_at AND f.block_time < NEW.payment_by
        ) THEN RAISE EXCEPTION 'ineligible subscription payment'; END IF;
        NEW.paid_at := clock_timestamp();
        NEW.starts_at := greatest(NEW.paid_at, prior_end);
        NEW.expires_at := NEW.starts_at + interval '720 hours';
        UPDATE judges SET subscribed_until = NEW.expires_at WHERE id = NEW.judge_id;
    ELSIF NEW.status = 'expired' AND NOT EXISTS (
        SELECT 1 FROM scan_checkpoints c WHERE c.wallet_id = NEW.wallet_id
            AND c.through_time >= NEW.payment_by
    ) THEN RAISE EXCEPTION 'incomplete subscription scan'; END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER subscription_window BEFORE INSERT OR UPDATE ON judge_subscriptions
    FOR EACH ROW EXECUTE FUNCTION check_subscription();
CREATE TRIGGER retain_subscription BEFORE DELETE ON judge_subscriptions
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();
```

Lock the judge first, then the wallet and request. Reserve one nonoverlapping window per collection address and retain it through `payment_by` even after payment or cancellation. An early renewal prepays the next term. Coverage starts at the later of acceptance or the previous term's end. Only the payment handler writes `judges.subscribed_until`. The paid rows retain the history needed to rebuild that value.

The request serves as the invoice. For high-frequency polling, select pending requests, including past-due requests whose scans have not caught up. Use the wallet ID to resume scanning. Recheck the status and checkpoint under lock before committing results.

```postgresql
SELECT s.id, s.judge_id, s.asset_id, s.wallet_id, a.address,
       s.amount_units, s.created_at, s.payment_by, c.through_position
FROM judge_subscriptions s
JOIN wallet_addresses a ON a.id = s.wallet_address_id AND a.wallet_id = s.wallet_id
LEFT JOIN scan_checkpoints c ON c.wallet_id = s.wallet_id
WHERE s.status = 'pending'
ORDER BY s.payment_by, s.wallet_id;
```

Credit one qualifying transfer in chain order, set the paid period and advance the checkpoint atomically. Keep `paid` rows permanently. The transfer identifies the beneficiary by destination. A sponsor gains no judge privileges. Reject round and payout destinations for collection. Never reuse an address for another beneficiary. Reconcile duplicates, wrong amounts, late payments and payments between requests using `transfer_exceptions`. Use periodic catch-up scans on inactive collection wallets. Do not close a request until the scanner has classified every finalized movement through the cutoff. An expired request grants no coverage. Cancellation of an unpaid request also requires reconciliation of any payment already in flight.

### Decisions, exclusive outcomes and payments

A decision requires the designated judge and a funded seat. A unique outcome permits either an award plus two fees or a refund to the single funded seat. Each fee has a null seat. `NULLS NOT DISTINCT` permits one of each fee kind per round.

```sql
CREATE TABLE decisions (
    round_id       uuid PRIMARY KEY,

    winning_seat   seat_no NOT NULL,
    reason         text NOT NULL CHECK (btrim(reason) <> ''),
    signer         signing_id NOT NULL,
    authorization_id uuid NOT NULL UNIQUE,
    action         text GENERATED ALWAYS AS ('decide'::text) STORED,
    decided_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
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
    round_id        uuid NOT NULL REFERENCES outcomes,
    wallet_id       uuid NOT NULL,
    secondary_wallet_id uuid,
    FOREIGN KEY (round_id, secondary_wallet_id) REFERENCES round_wallets (round_id, wallet_id),
    CHECK (secondary_wallet_id IS NULL OR
           (purpose = 'award_and_fees' AND secondary_wallet_id <> wallet_id)),
    FOREIGN KEY (round_id, wallet_id) REFERENCES round_wallets (round_id, wallet_id),
    consolidation_transfer_id bigint UNIQUE REFERENCES finalized_transfers,
    purpose         text NOT NULL CHECK (purpose IN
                    ('consolidate','award','maintenance_fee','judge_fee','award_and_fees','refund')),
    state           text NOT NULL DEFAULT 'ready' CHECK (state IN
                    ('ready','in_flight','submitted','unknown','verified','hold')),
    provider_ref    text,
    tx_id           chain_ref,
    spend_evidence  jsonb,
    generation      bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    lease_until     timestamptz,
    next_check_at   timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (round_id, purpose),
    UNIQUE (round_id, id),
    CHECK ((state = 'in_flight') = (lease_until IS NOT NULL)),
    CHECK ((purpose = 'consolidate' AND state = 'verified')
           = (consolidation_transfer_id IS NOT NULL)),
    CHECK (state <> 'verified' OR
           (tx_id IS NOT NULL AND spend_evidence IS NOT NULL))
);

CREATE INDEX pending_submissions ON payment_submissions (next_check_at, round_id)
    WHERE state IN ('ready','in_flight','submitted','unknown');

CREATE FUNCTION check_submission() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.state <> 'ready' OR NOT EXISTS (
            SELECT 1 FROM outcomes o JOIN rounds r ON r.id = o.round_id
            JOIN round_wallets rw ON rw.round_id = o.round_id AND rw.wallet_id = NEW.wallet_id
            JOIN wallet_provisioning w ON w.wallet_id = rw.wallet_id
            WHERE o.round_id = NEW.round_id
              AND ((r.settlement_method = 'joint_spend' AND o.kind = 'award')
                   = (NEW.secondary_wallet_id IS NOT NULL))
              AND (
                (o.kind = 'refund' AND NEW.purpose = 'refund'
                 AND (SELECT count(*) FROM deposits WHERE round_id = o.round_id) = 1
                 AND EXISTS (SELECT 1 FROM deposits d
                             WHERE d.round_id = o.round_id AND d.seat = rw.seat))
                OR (o.kind = 'award' AND (
                    (NEW.purpose = 'consolidate' AND rw.seat = 2)
                    OR (rw.seat = 1 AND (
                        (w.family = 'bitcoin' AND NEW.purpose = 'award_and_fees')
                        OR (w.family <> 'bitcoin' AND NEW.purpose IN
                            ('award','maintenance_fee','judge_fee')))))))
        ) THEN RAISE EXCEPTION 'invalid submission purpose or source wallet'; END IF;
        RETURN NEW;
    END IF;

    IF OLD.state = 'verified' OR
       (OLD.id, OLD.round_id, OLD.wallet_id, OLD.secondary_wallet_id, OLD.purpose) IS DISTINCT FROM
       (NEW.id, NEW.round_id, NEW.wallet_id, NEW.secondary_wallet_id, NEW.purpose) THEN
        RAISE EXCEPTION 'immutable submission or verified spend';
    END IF;
    IF NEW.state IN ('in_flight','submitted','verified') THEN
        IF NOT EXISTS (SELECT 1 FROM rounds r WHERE r.id = NEW.round_id
                       AND r.state = CASE WHEN NEW.purpose = 'refund'
                                          THEN 'refunding' ELSE 'settling' END
                       AND (r.hold_reason IS NULL OR NEW.state = 'verified')) THEN
            RAISE EXCEPTION 'outside settlement phase';
        END IF;
        IF NEW.secondary_wallet_id IS NULL AND NEW.purpose NOT IN ('refund','consolidate') AND NOT EXISTS (
            SELECT 1 FROM payment_submissions c WHERE c.round_id = NEW.round_id
              AND c.purpose = 'consolidate' AND c.state = 'verified'
        ) THEN RAISE EXCEPTION 'verify consolidation before paying'; END IF;
    END IF;
    IF NEW.secondary_wallet_id IS NOT NULL AND NEW.state = 'verified' AND
       (SELECT count(*) FROM deposits d
        JOIN finalized_transfers f ON f.id = d.transfer_id
        WHERE d.round_id = NEW.round_id AND f.evidence_kind = 'btc_output'
          AND NEW.spend_evidence->'inputs' @> jsonb_build_array(
              jsonb_build_object('tx_id', f.tx_id, 'vout', f.event_index))) <> 2 THEN
        RAISE EXCEPTION 'joint spend requires both accepted outpoints';
    END IF;
    IF NEW.purpose = 'consolidate' AND NEW.state = 'verified' AND NOT EXISTS (
        SELECT 1 FROM rounds r
        JOIN rulesets s ON s.id = r.ruleset_id
        JOIN round_terms t ON t.round_id = r.id
        JOIN wallet_addresses src ON src.wallet_id = NEW.wallet_id
        JOIN round_wallets rw ON rw.round_id = r.id AND rw.seat = 1
        JOIN wallet_addresses dst ON dst.wallet_id = rw.wallet_id
        JOIN finalized_transfers f ON f.id = NEW.consolidation_transfer_id
        WHERE r.id = NEW.round_id AND f.asset_id = r.asset_id
          AND f.origin = 'consolidation' AND f.tx_id = NEW.tx_id AND f.amount_units = s.share_units
          AND f.recipient = dst.address
          AND f.destination_token_account IS NOT DISTINCT FROM dst.token_account
          AND ((f.evidence_kind = 'btc_output' AND f.confirmations >= t.confirmations)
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
    state          text GENERATED ALWAYS AS
                   (CASE WHEN transfer_id IS NULL THEN 'pending' ELSE 'confirmed' END) STORED,
    FOREIGN KEY (round_id, submission_id) REFERENCES payment_submissions (round_id, id),
    UNIQUE NULLS NOT DISTINCT (round_id, kind, seat),
    FOREIGN KEY (round_id, outcome_kind) REFERENCES outcomes (round_id, kind),
    FOREIGN KEY (round_id, award_seat) REFERENCES outcomes (round_id, winning_seat),
    FOREIGN KEY (round_id, seat) REFERENCES deposits,
    CHECK ((kind IN ('maintenance_fee','judge_fee')) = (seat IS NULL))
);
```

A submission is a retryable provider operation. For the default award path, `consolidate` is a separate operation with one finalized internal transfer and no payout row. Select it first. Exclude dependent work from the due queue until verification. A refund has one submission and no consolidation. A joint spend names wallet 1 in `wallet_id` and wallet 2 in `secondary_wallet_id`. The latter is null for all other submissions. Record each decoded input as `{"tx_id":"…","vout":0}` in `spend_evidence.inputs` and independently check ownership and fee inputs.

Each Bitcoin `award_and_fees` submission has three payouts with distinct finalized output indexes. EVM, Solana and Aptos use separate `award`, `maintenance_fee` and `judge_fee` submissions. Even for a hosted judge, keep the two transfers distinct. For SPL, verify each destination ATA against the signed owner, mint and program. Dispatch only the complete, committed set. Record spend evidence including Bitcoin inputs, change, miner fee and transaction ID. Mark a submission verified and link all its outputs in one transaction under the round lock. Never edit a verified submission.

```sql
CREATE FUNCTION check_payout() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND
       (OLD.transfer_id IS NOT NULL OR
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
        JOIN payment_submissions b ON b.round_id = r.id AND b.id = NEW.submission_id
        JOIN wallet_provisioning w ON w.wallet_id = b.wallet_id
        LEFT JOIN payment_instructions i ON i.round_id = r.id AND i.seat = NEW.seat
        LEFT JOIN finalized_transfers f ON f.id = NEW.transfer_id
        WHERE r.id = NEW.round_id
          AND b.purpose = CASE WHEN NEW.kind = 'refund' THEN 'refund'
                               WHEN w.family = 'bitcoin' THEN 'award_and_fees'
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
               AND f.amount_units = NEW.amount_units
               AND f.destination_token_account IS NOT DISTINCT FROM
                   (CASE NEW.kind WHEN 'maintenance_fee' THEN t.fee_token_account
                                  WHEN 'judge_fee' THEN t.judge_token_account
                                  WHEN 'refund' THEN i.refund_token_account
                                  WHEN 'award' THEN i.award_token_account END)
               AND ((f.evidence_kind = 'btc_output' AND f.confirmations >= t.confirmations)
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
```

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
       count(x.id) AS awards_received,
       coalesce(sum(x.amount_units), 0) AS received_units,
       CASE WHEN t.asset_group_id IS NULL THEN
           greatest(t.target_units - coalesce(sum(x.amount_units), 0), 0)
       END AS remaining_units
FROM proposal_targets t
JOIN assets s ON s.id = t.asset_id
JOIN networks n ON n.id = s.network_id
LEFT JOIN round_participants a ON a.proposal_id = t.proposal_id
                              AND a.asset_id = t.asset_id
LEFT JOIN payouts x ON x.round_id = a.round_id AND x.seat = a.seat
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

### Guard the financial transitions

Insert an endorsement before promoting the match and the authorization before opening collection. Insert deposits, outcome, payment submissions and payout rows before updating the corresponding round state. These operations share their parent transaction. The guard rejects a partial transition even if a handler accidentally tries to advance early.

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
          AND ((a.asset_type = 'spl_token') = (NEW.judge_token_account IS NOT NULL))
          AND ((a.asset_type = 'spl_token') = (NEW.fee_token_account IS NOT NULL))
          AND ((r.judge_mode = 'hosted' AND NEW.judge_payout_authorization_id IS NULL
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
    ) THEN RAISE EXCEPTION 'incorrect or unavailable judge payout instruction'; END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER valid_judge_destination BEFORE INSERT ON round_terms
    FOR EACH ROW EXECUTE FUNCTION check_judge_destination();

CREATE FUNCTION check_decision_time() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM rounds r JOIN round_terms t ON t.round_id = r.id
        JOIN authorizations a ON a.id = NEW.authorization_id
        WHERE r.id = NEW.round_id AND r.state = 'judging' AND r.hold_reason IS NULL
          AND NEW.decided_at = a.accepted_at AND NEW.decided_at >= r.funded_at
          AND NEW.decided_at < t.decide_by
    ) THEN RAISE EXCEPTION 'decision outside active judging window'; END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER timely_decision BEFORE INSERT ON decisions
    FOR EACH ROW EXECUTE FUNCTION check_decision_time();

CREATE FUNCTION check_round_transition() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    t round_terms%ROWTYPE;
    paid_seats integer;
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.state <> 'provisioning' OR NEW.collect_from IS NOT NULL OR
           NOT EXISTS (
               SELECT 1 FROM matches m JOIN lobbies l ON l.id = m.lobby_id
               JOIN eligible_judges j ON j.asset_id = l.asset_id AND j.signer = l.judge
               JOIN rulesets s ON s.id = l.ruleset_id
               JOIN verified_payment_routes e ON e.asset_id = l.asset_id
                 AND e.provider_asset_id = NEW.provider_asset_id
                 AND e.verification_id IS NOT DISTINCT FROM NEW.verification_id
                 AND (e.verification_id IS NULL OR s.share_units = ANY(e.eligible_denominations))
                 AND (NEW.settlement_method = 'consolidate'
                      OR (e.family = 'bitcoin' AND e.supports_joint_spend))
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
        OLD.settlement_method, OLD.created_at, OLD.provision_by)
       IS DISTINCT FROM
       (NEW.id, NEW.match_id, NEW.lobby_id, NEW.ruleset_id, NEW.asset_id,
        NEW.judge, NEW.judge_mode, NEW.provider_asset_id, NEW.verification_id,
        NEW.settlement_method, NEW.created_at, NEW.provision_by)
       OR ((NEW.state <> 'collecting' OR OLD.state = 'collecting')
           AND OLD.collect_from IS DISTINCT FROM NEW.collect_from)
       OR (OLD.funded_at IS NOT NULL AND
           NEW.funded_at IS DISTINCT FROM OLD.funded_at) THEN
        RAISE EXCEPTION 'immutable round identity or timestamp';
    END IF;
    IF OLD.state = NEW.state THEN RETURN NEW; END IF;
    IF OLD.hold_reason IS NOT NULL OR NEW.hold_reason IS NOT NULL THEN
        RAISE EXCEPTION 'resolve hold before changing phase';
    END IF;

    SELECT * INTO t FROM round_terms WHERE round_id = NEW.id;
    SELECT count(*) INTO paid_seats FROM deposits WHERE round_id = NEW.id;
    IF OLD.state IN ('provisioning','authorizing') AND NEW.state = 'cancelled' THEN
        RETURN NEW;
    ELSIF OLD.state = 'provisioning' AND NEW.state = 'authorizing'
          AND t.frozen_at >= NEW.created_at AND t.frozen_at < NEW.provision_by
          AND (SELECT count(*) FROM resolved_instructions i
               WHERE i.round_id = NEW.id) = 2
          AND EXISTS (SELECT 1 FROM assets a WHERE a.id = NEW.asset_id
                      AND ((a.family IN ('bitcoin','solana')) = (t.first_position IS NOT NULL))
                      AND ((a.family = 'bitcoin') = (t.confirmations IS NOT NULL)))
          AND NOT EXISTS (SELECT 1 FROM round_wallets rw JOIN wallets w ON w.id = rw.wallet_id
                          WHERE rw.round_id = NEW.id AND w.retired_at IS NOT NULL) THEN
        RETURN NEW;
    ELSIF OLD.state = 'authorizing' AND NEW.state = 'collecting'
          AND NEW.collect_from >= t.frozen_at AND NEW.collect_from < t.authorize_by
          AND (SELECT count(*) FROM resolved_instructions i
               JOIN wallets w ON w.id = i.wallet_id AND w.retired_at IS NULL
               WHERE i.round_id = NEW.id) = 2
          AND EXISTS (SELECT 1 FROM verified_payment_routes e
                      JOIN rulesets s ON s.id = NEW.ruleset_id
                      WHERE e.provider_asset_id = NEW.provider_asset_id
                        AND (NEW.settlement_method = 'consolidate' OR e.supports_joint_spend)
                        AND (e.verification_id IS NULL OR s.share_units = ANY(e.eligible_denominations)))
          AND (SELECT count(*) FROM round_authorizations ra
               JOIN authorizations a ON a.id = ra.authorization_id
               WHERE ra.round_id = NEW.id AND a.accepted_at BETWEEN t.frozen_at AND NEW.collect_from
                 AND a.accepted_at < t.authorize_by) = 2 THEN
        RETURN NEW;
    ELSIF OLD.state = 'collecting' AND NEW.state = 'funded' AND paid_seats = 2 THEN
        RETURN NEW;
    ELSIF OLD.state = 'collecting' AND NEW.state IN ('cancelled','refunding')
          AND (SELECT count(*) FROM round_wallets rw
               JOIN scan_checkpoints c ON c.wallet_id = rw.wallet_id
               WHERE rw.round_id = NEW.id
                 AND (c.through_time >= t.fund_by OR c.through_position >= t.end_position - 1)) = 2 THEN
        IF NEW.state = 'cancelled' AND paid_seats = 0 THEN RETURN NEW; END IF;
        IF NEW.state = 'refunding' AND paid_seats = 1 AND EXISTS (
            SELECT 1 FROM payouts WHERE round_id = NEW.id AND kind = 'refund'
        ) THEN RETURN NEW; END IF;
    ELSIF OLD.state = 'funded' AND NEW.state = 'judging' THEN
        RETURN NEW;
    ELSIF OLD.state = 'judging' AND NEW.state = 'settling'
          AND EXISTS (SELECT 1 FROM decisions WHERE round_id = NEW.id
                      AND decided_at < t.decide_by)
          AND (NEW.settlement_method = 'joint_spend' OR EXISTS (SELECT 1 FROM payment_submissions
                      WHERE round_id = NEW.id AND purpose = 'consolidate'))
          AND (SELECT count(*) FROM payouts WHERE round_id = NEW.id
               AND kind IN ('award','maintenance_fee','judge_fee')) = 3 THEN
        RETURN NEW;
    ELSIF (OLD.state, NEW.state) IN (('settling','completed'),('refunding','refunded'))
          AND NOT EXISTS (SELECT 1 FROM payouts WHERE round_id = NEW.id
                          AND state <> 'confirmed') THEN
        RETURN NEW;
    END IF;
    RAISE EXCEPTION 'invalid transition from % to %', OLD.state, NEW.state;
END $$;

CREATE TRIGGER valid_round BEFORE INSERT OR UPDATE ON rounds
    FOR EACH ROW EXECUTE FUNCTION check_round_transition();

CREATE FUNCTION queue_hosted_decision() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO hosted_judging_jobs (round_id) VALUES (NEW.id);
    RETURN NEW;
END $$;

CREATE TRIGGER enqueue_hosted AFTER UPDATE OF state ON rounds
    FOR EACH ROW WHEN (OLD.state = 'collecting' AND NEW.state = 'funded'
                      AND NEW.judge_mode = 'hosted')
    EXECUTE FUNCTION queue_hosted_decision();

-- Evidence and agreement rows have no edit or delete path.
DO $$
DECLARE
    rel text;
BEGIN
    FOREACH rel IN ARRAY ARRAY['proposal_revisions','proposal_targets','proposal_group_targets',
        'match_participants','endorsements','round_wallets','payment_instructions','round_terms',
        'round_authorizations','finalized_transfers','deposits','decisions','outcomes',
        'round_spending_reports','judge_subscription_wallets','lobby_events','round_events']
    LOOP
        EXECUTE format('CREATE TRIGGER preserve_history BEFORE UPDATE OR DELETE ON %I
                        FOR EACH ROW EXECUTE FUNCTION reject_history_edit()', rel);
    END LOOP;
END $$;
```

Use the same sampled action time for the final endorsement and `closed_at`, or the final authorization and `collect_from`. Set `decided_at` to the accepted `decide` authorization timestamp. The isolated signer may spend participant funds only against committed consolidation or payout instructions in `SETTLING` or `REFUNDING` with no hold. Use a separately authorized operating budget for gas, rent and account setup. Record any transfers from that budget separately so they can never qualify as deposits. Disallow direct writes by public API roles, updates to signed or finalized records, and deletion of history. A trigger cannot authenticate a caller or establish that an external payment settled.

## 7. Acceptance tests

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
| Partial or excess transfer | Two half-shares or one oversized payment leave the seat uncredited. One exact qualifying transfer credits it once. |
| Change the asset, one destination or the contribution in a signed message | Reject the mismatch. One authorization alone cannot open collection. |
| Second authorization against cancellation | Exactly one of `COLLECTING` and `CANCELLED`. A cancelled round cannot reopen. |
| Wrong asset, wrong destination, duplicate log, second payment or transfer at `fund_by` | No extra credit. A repeated log is deduplicated. Distinct ineligible transfers are reviewable. |
| Two BTC outputs in one transaction | Credit each correct seat once by `vout`. Reject a repeated output, wrong destination, insufficient confirmations or height at `end_position`. |
| One deposit and a lagging scanner | No refund until both scans cover the cutoff. An on-time second payment that finalizes late still funds the round. |
| One funded seat at cutoff | Test each seat separately. One full refund from its own wallet to its signed refund destination, even for a sponsor. No consolidation, fee or award. |
| Two EVM payers at 5 USDC each, judge fee delayed | One 5,000,000-unit consolidation, then one 9,500,000-unit award, 300,000-unit maintenance fee and 200,000-unit judge fee. Progress increases once. Completion waits for all three confirmations. |
| BTC settlement | Test both a joint spend and a finalized consolidation followed by one payout transaction with three distinct output references for 950,000, 30,000 and 20,000 satoshis. Only the winner's 950,000 satoshis count toward progress. |
| Bitcoin joint spend | Require two independent wallets. Reject missing outpoints, unsupported signing, an extra consolidation, lost capability before collection or a change in signed method. Confirm all three outputs atomically. |
| Same proposal wins in BTC, ETH and USDC | Separate counts, totals and remaining targets per asset. USDC on a second network with no award still shows zero. |
| Stale worker, conflicting chain history or overdue judge | No duplicate transfer or silent reassignment. Unresolved external effects remain under review. |

### Verification, authentication and settlement cases

| Scenario | Required assertions |
| --- | --- |
| Identity compatibility | Test valid and malformed EIP-191, Ed25519 and BIP-322 proofs against shared renderer fixtures. Reject aliases, unsupported scripts, wrong network, altered fields and cross-action reuse. A Bitcoin signer may receive an SPL award. |
| Public polling | Filters by owner, participant and judge reveal only public data. Assert a matching ETag gives `304`. Verify no addresses, private events, evidence or provider identifiers in responses or logs. |
| Restricted reads | Exercise every protected GET. A nonmember, wrong seat or different judge fails. A command for R1 cannot read R2. Two replicas racing one nonce return data once. No durable evidence row. A new signed nonce succeeds while authorized. |
| Mutation coverage | Exercise all 20 actions. Missing signatures and altered guards fail. Check one authorization and one receipt per accepted mutation. An identical retry rechecks access. Service timeouts have no actor or command. |
| Forked contract | Compare normal, fee-on-transfer, misleading logs, nonstandard returns, rebasing and paused tokens at a fixed block. A 150-unit limit excludes the 100-unit share when a 190-unit award fails. Test both winners and both single refunds. |
| Verification lifecycle | Require policy, contract and route match. Reject stale, failed, unapproved and review-required results even after a previous pass. A stale worker cannot reinstate eligibility. A manual price cannot override broken settlement. |
| Automatic fee quote | For a 100-unit share require a quote for exactly 6 units. Reject indicative prices, missing liquidity, wrong contract, network, amount or output, and stale evidence. Accept break-even and reject a shortfall of one gas base unit. Never submit a swap during verification. |
| Quote scope and expiry | Require separate evidence for every eligible amount on each route. Keep unaffected passes. Bound verification expiry by the earliest quote deadline. Test exchange outage, refresh, operator review and a manual valuation without approval. Verify expiry blocks new funding without changing an existing payout or refund. |
| Change during a round | Upgrade proxy, stale quote, unsupported destination or missing gas before collection blocks funding. After collection preserve obligations, continue scanning and hold affected payments until safe. |
| Consolidation | Reject wrong source, destination, amount, token account, depth or deposit reused as evidence. Block payouts until final. Simulate a crash after send. Reconcile once and count only the final award toward progress. |

### Normalization and admission cases

| Scenario | Required assertions |
| --- | --- |
| Open registration and standard amounts | Concurrent discoveries of one ERC-20 share an ID. Reject disabled, suspended, unsupported, illiquid market-only and transfer-tax assets. A manual token needs explicit approval. Reject below-floor amounts, 2.50 USDC, fractions and client-defined terms. |
| Concurrent template resolution | Two 5 USDC requests under one template and asset obtain one ruleset even with different judges. A price review changes new offers only. An existing lobby keeps its amount. |
| Reused or misdirected evidence | An old message with a different action, deployment, subject, signer or nonce fails. Reusing a receipt for a different request fails. A judge command cannot authorize a contributor seat. Attempts to update or delete evidence fail. |
| Round authorization links | Wrong match, wrong seat, wrong signer, expired before acceptance or wrong action cannot open collection. Two valid links permit deposits. |
| Automatic deposit discovery | Send funds with no follow-up API call and suppress webhooks. The next sweep finds the finalized transfer. Restart from the checkpoint and verify that replay never credits a seat twice. |
| Spending reports | Reject a report before award confirmation or from the losing seat. A successful retry returns the original report ID. Verify one immutable signed report and one publication event. |
| Wallet boundaries | Reject external provisioning, reused round wallets, an address from another wallet, a subscription job as a round wallet and mismatches of asset, route, custody or network. Retirement never permits reuse. |
| Judge selection | Explicit, trusted-list and random paths exclude suspended, unavailable, unpaid external, wrong-asset and participant identities. No match silently replaces the advertised judge. Recheck at promotion. |
| Registration and address changes | Discover a judge before the first ruleset and list them once after adding denominations. Require fresh authorization for a profile edit or wallet change. Reject a stale address, wrong signer or modified token account. A disable blocks future selection. Replacement after signing cannot redirect the payment. |
| Hosted assignment | Public registration cannot claim hosted mode. A hosted signer requires no subscription or registered payout. Queue once on funding. A stale lease loses. The same treasury receives two independently evidenced fees. |
| Configured subscription price | Reject missing pricing and client overrides. Issue a request at 5 USDC, then raise the configured price. The existing request still accepts exactly 5 USDC and the next request uses the new price. |
| Pending subscription | Concurrent requests create one pending window. Wrong beneficiary, wrong asset, wrong amount, reused transfer or simultaneous round credit fails. No expiry until a complete finalized scan. |
| Early renewal | Two valid payments in distinct windows yield 1,440 hours. An identical retry cannot extend coverage twice. After lapse, restart from acceptance. Existing rounds survive expiration. |
| Decision and progress | Reject a mismatched judge or missing fee. A 10 USDC round adds 10 USDC to the judge's history and 9.50 USDC to the winner's progress upon award confirmation. Test the exact 720-hour boundary and separate networks. |
| Hosted or external refund | With one deposit, return its full share. Neither fee is due. Record no decision or judge volume. |

### Network and provider cases

Use two provider fixtures with different identifiers for the same network. Exercise the network adapter with decoded chain fixtures as well as the database checks. Provider capability flags describe tested operations. A successful SQL installation alone cannot verify them.

| Scenario | Required assertions |
| --- | --- |
| Route selection | Check all five enable flags and the required capabilities. A signing-only provider, unsupported refund path or mismatch between token and network cannot open a round. Equal priorities break by mapping UUID. |
| No route at promotion | Roll back the second endorsement and handoff. A retry before expiry may succeed once a valid mapping is enabled. |
| Disable during selection | Race a route update against wallet insertion in both orders. Either reselect before commit or retain the already bound mapping. Never call both providers for one wallet job. |
| New preferred provider | Round 501 still pays or refunds through its original wallets after disabling its mapping. Round 504 selects the new provider. Updating the old wallet's route or filled reference fails. |
| Ambiguous provider result | Keep the original operation ID. A new priority, a repeated callback or an expired lease cannot create another payment. |
| Wrong network or token | The same payer, destination, symbol and amount on another network or an unapproved bridged token never credit the seat. Deduplicate the same finalized transfer reported by two providers. |
| Solana SPL | Verify owner and mint, wrong ATA, missing token account, unrelated fee payer, two transfers in one transaction, long transaction signature and duplicate inner instruction. Hold on ambiguous evidence. |
| Solana window | Accept a finalized slot at the start with no timestamp. Reject the exclusive end. A missing block stalls cutoff until fetched or proven skipped. |
| Solana refund | Check the exact refund owner and ATA, including a closed ATA and insufficient SOL. Never redirect payment. |
| Aptos APT and Fungible Asset | Reject a wrong metadata object, failed transaction and secondary store. Credit one confirmed transfer even if multiple event formats describe it. Refund the sole funded seat from its original wallet. |
| Arc USDC | One underlying balance, one six-decimal funding record, exact 18-decimal gas accounting and no duplicate deposit or progress. |
| Additional EVM network | Register another tested chain without editing the match state machine. A pending Arbitrum spend cannot require cancellation or acceleration. |
| Grouped USDC goal | Two eligible wins on different networks add once each. Reject an unlisted network, incompatible decimals, mixed environments or a second target for the same asset. Adding a group member later leaves the signed list unchanged. |
| Settlement and fees | Test both outcomes with native and token assets. Fee funding, sponsorship and account setup never decrement a signed award or full refund. |
| Cost floor and operating funds | Compare sponsored and direct gas funding, include residual balances and reject an uneconomical offer. A top-up equal to the share credits no seat. Reject an operating wallet as a seat or subscription wallet. |

### Query plan checks

Load representative active and historical data in a disposable database, run `ANALYZE` and inspect `EXPLAIN (ANALYZE, BUFFERS)` for the [common reads](#access-patterns-and-indexes). Test selective lookups by asset, judge, contributor and round, then page through active collections. Check rows visited, sorting and latency as completed rounds and expired subscriptions accumulate. For the renewal test include both the judge and wallet predicates, and cover an adjacent window as well as an overlapping one.

### Install the schema

For an empty disposable database, the following command installs just the schema. The API examples and transaction sketches are design specifications. Implement the handlers and test the concurrent interleavings separately.

```sh
awk '/^```sql$/ { sql=1; next } /^```$/ { sql=0 } sql' ARCHITECTURE3.md |
  psql -X -v ON_ERROR_STOP=1 --single-transaction -f - "$DATABASE_URL"
```
