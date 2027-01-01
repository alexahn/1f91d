# An LLM Catalog for AI Judges in 1F91D

**Record every inference attempt, but charge each shared container session only once.** A judge can run Python several times on one page, reuse the same container on the next page, then start a replacement after expiry. The number of calls, requests, containers and billable sessions can all differ.

**Price judgments for the worst case and pursue savings during execution.** See [the container reuse policy](#container-reuse-and-cost-estimation-for-ai-judgments) and [how to set LLM spending limits](#applying-the-project-maxim-to-llm-spending).

The [PostgreSQL proposal](./work/llm-accounting.sql) extends the [architecture schema](./ARCHITECTURE5.md#13-postgresql-schema) and leaves existing tables and signed terms intact. The catalog supports judge selection and budgeting. The usage records support per-round cost estimates and comparison with provider bills.

| Question | Records |
|---|---|
| Which model and capabilities did the judge select? | `llm_providers`, `llm_models`, `llm_model_prices` |
| What did we send and what did the provider report? | [`llm_requests`](#4-llm_requests), `llm_request_tools` |
| Which prices applied? | [`llm_tools`](#5-llm_tools), [`llm_tool_prices`](#6-llm_tool_prices), `llm_request_charges` |
| Which requests shared a container and what did it cost? | [`llm_containers`, `llm_request_containers`, `llm_container_sessions`](#8-container-accounting) |
| How much has the round spent? | [`llm_cost_lines`, `llm_round_costs`](#10-round-costs-and-reconciliation) |

See [what the provider APIs expose](#9-what-the-provider-apis-expose) and the [worked example](#worked-example). To verify the proposal, load the architecture's SQL blocks into the public schema of a disposable PostgreSQL 15+ database. From the repository root, run `psql -v ON_ERROR_STOP=1 -f tests/llm_accounting.sql` against that database. The test loads the proposal in an isolated schema, substitutes two job IDs and rolls back.

## 1. `llm_providers`

| Column | Purpose |
|---|---|
| `id` | UUID |
| `name` | OpenAI, Anthropic |
| `adapter` | Identifier for the Go implementation |
| `enabled` | Whether to allow new assignments |

Keep API credentials in Fly Secrets, as currently planned.

## 2. `llm_models`

One record per exact model version offered by a provider.

| Column | Purpose |
|---|---|
| `id` | UUID |
| `provider_id` | References `llm_providers` |
| `model_id` | Exact provider model identifier |
| `name` | Human-readable model name |
| `context_window` | Maximum combined context tokens |
| `max_input_tokens` | Maximum input tokens |
| `max_output_tokens` | Maximum output tokens |
| `tokens_per_second` | Estimated generation throughput |
| `supports_reasoning` | Reasoning capability |
| `supports_tools` | Tool calling capability |
| `supports_prompt_caching` | Prompt caching capability |
| `enabled` | Available for new assignments |
| `retired_at` | Retirement timestamp |

I'd enforce `UNIQUE (provider_id, model_id)`.

## 3. `llm_model_prices`

**I would version pricing separately from model specifications.** Providers can change prices without changing the model, and we need to reproduce historical judgment expenses.

| Column | Purpose |
|---|---|
| `id` | UUID |
| `model_id` | References `llm_models` |
| `service_tier` | Provider billing tier |
| `min_input_tokens` | Inclusive pricing tier threshold |
| `price_type` | Input, output, cache read, cache write |
| `cache_ttl_seconds` | Applicable cache lifetime, if any |
| `usd_per_million_tokens` | Exact decimal price |
| `effective_at` | When pricing becomes applicable |
| `source_ref` | Published rate or account contract used for this revision |

This accommodates the pricing scenarios we've been exploring in [AI.md](./AI.md), including long-context pricing and multiple cache-write lifetimes.

Publish a complete schedule per model and tier at each `effective_at`. Select the latest schedule in effect at the request's pricing time, then the highest applicable input threshold within that schedule. Resolve each component and cache lifetime there. A missing rate keeps pricing pending. Retain the selected price IDs on the charge lines. Use exact decimal USD throughout.

## 4. `llm_requests`

> This section and the reference SQL describe the original proposal. The [first discussion](#llm-request-states-replays-and-cost-accounting) explains its fields. The [follow-up](#tool-use-retries-and-revised-request-reservations) revises the recommendations for retries and reservations. See also [how to calculate the outstanding reservation](#how-to-calculate-the-outstanding-reservation).

Create one row **before each outbound attempt**. Page 2 is a continuation. Retrying page 2 creates a new attempt on that page. Receiving the same streaming event twice updates the existing attempt.

| Columns | Type and meaning |
|---|---|
| `id`, `round_id` | UUID primary key and reference to `internal_judging_jobs.round_id` |
| `generation`, `page_no`, `attempt_no` | Job lease generation and positive page and attempt numbers. Unique on `(round_id, page_no, attempt_no)` across lease changes |
| `provider_id`, `account_alias`, `model_id` | Provider UUID, stable account and project or workspace alias, and local model UUID. Match the pinned judge configuration before sending |
| `requested_tier`, `served_tier`, `reasoning_effort`, `max_output_tokens` | Requested settings and actual tier when known. Price the served tier |
| `provider_request_id`, `response_id`, `returned_model_id` | Provider trace ID, response or message ID and returned model identifier. Preserve them separately |
| `replay_of` | Canonical attempt UUID when a retry returns a response already recorded for this account |
| `state` | `prepared`, `sent`, `completed`, `incomplete`, `failed`, `timed_out` or `cancelled` |
| `pricing_status`, `pricing_evidence_ref` | `pending`, `priced` or `no_charge` for request charges. A no-charge decision requires evidence. Sessions have their own status |
| `created_at`, `sent_at`, `completed_at` | Local timestamps with time zone. Record the end of the attempt even on timeout |
| `input_tokens`, `cache_read_tokens`, `cache_write_tokens` | Total input including both cache categories, with separate counts for each |
| `output_tokens`, `reasoning_tokens` | Total billed output and its reasoning subset when reported |
| `usage_data` | Restricted JSONB copy of provider usage and tool counters, including cache lifetime details. Exclude prompts, proposals, generated code and tool results |
| `projected_usd`, `reserved_usd` | Original forecast and current outstanding reservation. Each is a nonnegative decimal |

Keep unknown counters null. Normalize the providers before choosing a pricing tier. For [OpenAI](https://developers.openai.com/api/docs/guides/prompt-caching), the reported input includes cache reads and writes. For [Anthropic](https://platform.claude.com/docs/en/build-with-claude/prompt-caching), add `cache_read_input_tokens` and `cache_creation_input_tokens` to the reported `input_tokens` to get the same total.

```text
ordinary_input = input_tokens - cache_read_tokens - cache_write_tokens
token_cost_usd = sum(component_tokens × component_usd_per_million) / 1,000,000
```

Price ordinary input, cache reads, writes by lifetime and output separately. Count reasoning once inside output. Retain the original provider counters if the split is incomplete and keep the request pending.

## 5. `llm_tools`

One row per provider, API and exact tool variant. Versioned tool names matter because they can change the applicable price or waiver.

| Column | Type and meaning |
|---|---|
| `id`, `provider_id` | UUID primary key and provider reference |
| `api` | API family, such as `responses` or `messages` |
| `tool_key` | Exact API identifier, such as `web_search`, `code_interpreter`, `shell` or `web_fetch_20260209` |
| `name`, `enabled` | Display name and permission to offer this tool on new requests |
| `is_container` | Generated flag for the reserved key `hosted_container`. This row holds the shared execution rate and can never be offered as a callable tool |

Enforce `UNIQUE (provider_id, api, tool_key)`. Both OpenAI hosted shell and Code Interpreter use the same container rate. A local shell has no hosted-container charge. Keep provider-specific rules in the adapter, including which tool variants an approved model can use.

## 6. `llm_tool_prices`

Store one immutable rate per `(tool_id, rate_key, effective_at)`. The adapter selects a reviewed `rate_key` using the actual resource, memory tier, account terms and billing mode. Pick the latest applicable version at the charge's pricing time. Never fall back to the cheapest rate when eligibility is uncertain.

| Columns | Type and meaning |
|---|---|
| `id`, `tool_id`, `provider_id` | UUIDs binding a rate to one provider's tool |
| `rate_key` | Stable variant such as `search`, `storage` or `4g_minute` |
| `unit`, `unit_size` | `call`, `token`, `gib_day` or `container_second` and the positive quantity covered by the published price |
| `price_usd` | Exact decimal USD for `unit_size` units |
| `minimum_quantity`, `increment_by` | Minimum per incurred charge and optional rounding increment in the same units. Null increment means no extra rounding |
| `effective_at`, `source_ref` | Start of validity and a link or contract reference |
| `is_container` | Generated from the unit. Foreign keys restrict container rates to session records |

Examples checked January 1, 2027 against [OpenAI pricing](https://developers.openai.com/api/docs/pricing) and [Anthropic pricing](https://platform.claude.com/docs/en/about-claude/pricing). The table shows the proposed representation before any applicable free allowance. Confirm the account's billing mode before using a rate.

| Provider and component | Unit | Unit size | USD | Minimum | Increment |
|---|---|---:|---:|---:|---:|
| OpenAI web search | call | 1,000 | 10.00 | 0 | 1 |
| OpenAI file search | call | 1,000 | 2.50 | 0 | 1 |
| OpenAI vector storage | gib_day | 1 | 0.10 | 0 | — |
| OpenAI 4 GB, eligible minute billing | container_second | 1,200 | 0.12 | 300 | 60 |
| Anthropic execution, paid usage | container_second | 3,600 | 0.05 | 300 | — |

The unit size is a price denominator. Three $10-per-thousand searches cost $0.03. For an incurred time charge, round up to the specified increment if applicable, apply the minimum once and multiply by `price_usd / unit_size`. Round money only at the agreed accounting boundary. Persistent storage and organization-wide free allowances belong in account-level reconciliation unless attribution is independently supported.

## 7. Recording tools and request charges

**`llm_request_tools`** has one row per `(request_id, tool_id)`. Store `provider_id`, whether the tool was `offered`, `observed_calls`, `billable_calls` and reduced JSONB `evidence` such as unique output item IDs. Record enabled tools even with zero invocations. Deduplicate streamed events by item ID and use the final cumulative counters once.

- For [OpenAI Responses](https://developers.openai.com/api/reference/python/resources/responses/methods/create), use `tool_usage.web_search.num_requests` when available. Opening a result can produce a tool action without another billable search. An omitted usage object leaves the count unknown.
- For [Anthropic Messages](https://platform.claude.com/docs/en/about-claude/pricing), retain `usage.server_tool_use`. An execution count alone gives no duration. Check for applicable waivers and file preloads.

**`llm_request_charges`** has one row per `(request_id, component, revision)`. Use a stable component key such as `model.input`, `model.cache_write.1800` or `tool.web_search.calls`. Store quantity, exactly one applicable model or tool price ID, `basis` (`estimated` or `calculated`), evidence reference and recording time. Split distinct prices into separate components. For a correction, append the full replacement quantity under the same key with a higher revision. Keep container time exclusively in the session records.

## 8. Container accounting

Use a single container within one judgment whenever reuse is appropriate. A request can touch several containers. Reuse across rounds would mix both private working files and costs, so the proposed foreign keys prohibit it.

> The reference SQL assigns one request as the reporting owner. See [shared container costs and reconciliation](#shared-container-costs-and-reconciliation) for the distinction between that reporting choice and the actual session charge.

| Table | One row represents | Key and evidence |
|---|---|---|
| `llm_containers` | A provider container bound to one round | Local UUID `id`, unique `(provider_id, account_alias, provider_container_id)`, `round_id`, memory tier, provider timestamps, expiry settings and status |
| `llm_request_containers` | One request's use of one container | Primary key `(request_id, container_id)`, matching provider, account and round, `preloaded` flag and reduced JSONB evidence such as tool item IDs and timestamps |
| `llm_container_sessions` | A revision of the cost for one billing interval | Primary key `(container_id, session_no, revision)`, `owner_request_id`, `provider_id`, pinned `tool_price_id`, `started_at`, `ended_at`, `duration_seconds`, `basis`, `evidence_ref` and `recorded_at` |

Keep provider timestamps (`provider_created_at`, `last_active_at`, `expires_at`) separate from local observations (`first_seen_at`, `last_seen_at`, `last_retrieved_at`, `delete_confirmed_at`). Preserve `expires_after_minutes` separately from any reported expiry time. Leave unavailable fields null.

### Recording a session

1. When the adapter receives a container ID, upsert the scoped container and link the request. For an explicitly created container, record the ID immediately, even if inference subsequently fails. With a possible charge and no ID, keep the attempt pending and preserve its reservation.
2. Under the container row lock, reuse the current local `session_no` for a continuous interval. Attribute the whole session to the first linked request for reporting. Record all other links without multiplying the charge. Ignore duplicate evidence.
3. Append a revision as the interval grows. The latest revision contains the **whole** duration and replaces the earlier estimate. Create another session number only with evidence of a distinct billing interval. Neither a page boundary nor a retry establishes one. A new provider container ID gets its own record.
4. If a container might span several billing intervals and their boundaries are unclear, preserve that uncertainty. Never invent a new minimum for every tool call or assume a single lifetime maximum. Keep any rate transition unresolved until the applicable rule is known.

| Session basis | Interpretation |
|---|---|
| `unknown` | A charge is possible. The amount remains null until there is enough evidence to estimate it |
| `estimated` | A rate applied to an inferred duration or assumed billing mode. Save the assumptions with the evidence |
| `calculated` | Attributable billed units and the applicable rate are established. Aggregate invoice agreement alone cannot establish this |
| `waived` | A documented exemption covers the entire interval. Record the evidence and zero execution fee |

## 9. What the provider APIs expose

Checked January 1, 2027 for OpenAI Responses and Anthropic Messages. The APIs support useful attribution and estimates. The public fields reviewed do not establish an exact invoice amount for each container.

### OpenAI

The [Code Interpreter guide](https://developers.openai.com/api/docs/guides/tools-code-interpreter) says auto mode can create a container or reuse one from the conversation. Read `container_id` from each `code_interpreter_call` output item. For [hosted shell](https://developers.openai.com/api/docs/guides/tools-shell), an explicit `container_reference` lets the worker record the ID before dispatch. Prefer explicit creation for a planned multi-page session when knowing the tier and ID in advance matters. Use auto mode for optional execution to avoid creating unnecessary resources.

```http
GET /v1/containers/{container_id}
```

The [retrieve endpoint](https://developers.openai.com/api/reference/resources/containers/methods/retrieve) provides creation time and status, with optional `memory_limit`, `last_active_at` and `expires_after`. It exposes neither billed minutes nor a charge. **Retrieving an active container refreshes its activity timestamp.** Polling it can delay expiry and contaminate the very interval we want to measure. OpenAI documents a 20-minute inactivity timeout and a metadata snapshot after expiry in the [container lifecycle guide](https://developers.openai.com/api/docs/guides/tools-code-interpreter).

- Capture creation data, requested memory and the times of genuine tool activity as they arrive. If necessary, retrieve missing metadata once and log the retrieval. Prefer the expired snapshot when no active operation is needed. Avoid a periodic keep-alive loop.
- Allow [reuse and automatic expiry](#container-reuse-and-cost-estimation-for-ai-judgments) by default. If explicit cleanup is necessary, wait until the last use, save required files, [delete the dedicated container](https://developers.openai.com/api/reference/resources/containers/methods/delete) and record the acknowledgement. The response does not certify the billing cutoff.
- For an explicitly managed interval, use creation through confirmed deletion as one **elapsed-time estimate**. For auto mode, use reliable creation and last genuine activity timestamps when available. Record which proxy was used. If reads affected the timestamps, idle periods are unclear or a response was lost, flag the estimate or leave it unknown. Never add the full inactivity timeout automatically.

[OpenAI pricing](https://developers.openai.com/api/docs/pricing) quotes $0.03, $0.12, $0.48 and $1.92 per 20 minutes at 1, 4, 16 and 64 GB respectively. [The pricing change](https://developers.openai.com/api/docs/changelog) confirms per-minute billing with a five-minute minimum for **eligible** sessions. The lookup does not identify eligibility. Keep a separate rate key for confirmed full-session pricing and compare both scenarios while eligibility is unknown.

### Anthropic

The [code execution guide](https://platform.claude.com/docs/en/agents-and-tools/tool-use/code-execution-tool) documents `container.id` and `container.expires_at` at the top level of a Messages response. Reuse the ID through the request's `container` field. The rolling expiry describes availability. A checkpointed container can be restored, so time between requests is a poor proxy for execution. I found no documented Messages endpoint returning billable seconds for an individual container.

[Anthropic's execution pricing](https://platform.claude.com/docs/en/about-claude/pricing) has three consequences for this design.

- Including `web_search_20260209`, `web_fetch_20260209` or a qualifying later version waives the execution fee for that request. Retain the exact offered versions. Other charges, including search and model tokens, still apply. Avoid mixing waived and paid requests on the same container. A later waiver cannot erase an earlier charge.
- Preloading files can incur execution time with **zero code calls**. Record the preload independently. For paid execution, use any attributable execution measurements available. Treat observed tool intervals as estimates. Without usable timing evidence, leave the duration unknown.
- The published terms include a five-minute minimum and 1,550 free hours per organization per month, then $0.05 per container-hour. Estimate the gross marginal cost before the shared allowance. Apply the allowance once at the organization level. Do not promise every round the same remaining free hours.

### Worked example

Two pages use the same 4 GB OpenAI container. The first page has three observed web actions and two billable searches. The second has one billable search. The first elapsed-time estimate is 120 seconds. By cleanup, the same interval spans 370 seconds. Assume minute eligibility and round a partial minute up for planning.

| Component | Calculation | USD |
|---|---|---:|
| Searches across both pages | 3 × $10 / 1,000 | $0.030 |
| Earlier session estimate | 5-minute minimum × $0.12 / 20 | $0.030 |
| Replacement session estimate | 7 minutes × $0.12 / 20 | $0.042 |
| **Current tool subtotal** | **Searches + replacement estimate** | **$0.072** |

The earlier $0.030 session estimate stays in history. Only $0.042 enters the current subtotal for the container. If the account instead incurred one full 20-minute session, the corresponding tool subtotal would be **$0.150**. Both scenarios exclude model tokens and any other resources. The [SQL test](./tests/llm_accounting.sql) exercises the first scenario, including a corrected search count.

## 10. Round costs and reconciliation

The [judgment worker](./ARCHITECTURE5.md#internal-judging-worker) should separate execution from billing. Preserve usage on a failed or stale attempt even when its answer is ineligible to decide the round.

1. **Before dispatch**, lock the round and validate the job generation, model and remaining [execution budget](./AI.md#enforcing-a-spending-limit-across-chained-ai-judgments-and-tool-calls). Reserve the maximum additional exposure, persist the attempt and commit before calling the provider. Account for retries made by the SDK. If duration or resource count cannot be bounded, disable that tool for a strict ceiling or explicitly assign the excess risk to the platform.
2. **On response**, save usage, request-tool rows, request charges, container links and session revisions together. A repeated response ID within the same provider account points to the original attempt via `replay_of`. Keep the duplicate's `response_id` null and avoid posting the same charges again. A fresh billed retry has its own charges. A timeout alone cannot release the reservation.
3. **After pricing**, convert the resolved part of the reservation to calculated costs. Hold the remaining exposure once against the owning request, including the full unresolved amount behind an estimate. A reused session needs only the additional exposure reserved. The service validates component coverage, rates, evidence, revision ordering and eligibility before marking an attempt priced.

```text
available_usd = execution_budget_usd - calculated_usd - reserved_usd
forecast_for_work_so_far_usd = calculated_usd + estimated_usd
```

The forecast is partial while usage is missing. An estimate already covered by a reservation must never be subtracted a second time. A metadata estimate alone cannot guarantee a spending ceiling.

```postgresql
SELECT round_id, calculated_usd, estimated_usd, reserved_usd,
       pending_requests, unknown_sessions, complete_calculated_usd
FROM llm_round_costs
WHERE round_id = $1;
```

`llm_cost_lines` selects the latest revision of each request component and container interval. `llm_round_costs` sums those separately from reservations. It leaves `complete_calculated_usd` null while there are pending attempts, unknown sessions, estimates or outstanding reservations. Even a complete rate calculation can differ from an invoice because of account credits or discounts.

| Reconciliation source | What to compare |
|---|---|
| OpenAI [Code Interpreter sessions](https://developers.openai.com/api/reference/resources/admin/subresources/organization/subresources/usage/methods/code_interpreter_sessions) | `GET /v1/organization/usage/code_interpreter_sessions` gives session counts by time bucket and optionally project. Use as a check on Code Interpreter activity |
| OpenAI [Costs](https://developers.openai.com/api/reference/resources/admin/subresources/organization/subresources/usage/methods/costs) | `GET /v1/organization/costs` grouped by project and line item. Match account, period and resource category |
| Anthropic [Usage and Cost Analytics](https://platform.claude.com/docs/en/manage-claude/usage-cost-analytics-api) | `GET /v1/organizations/analytics/usage` and `GET /v1/organizations/analytics/cost` with the documented beta header. Group costs by `cost_type`, including `code_execution`. Recheck after the reporting data refreshes |

Use a separate billing worker with reporting credentials. Compare complete, paginated periods in the same account scope. Reuse [`provider_expenses`](./ARCHITECTURE5.md#expenses-and-reconciliation) for the account bill, keyed by provider, account alias and stable invoice line. The current schema accepts `expense_type = 'other'` for these charges. Keep per-round lines as cost attribution. Posting both the invoice and those lines to `daily_financials` would count the expense twice.

If the only evidence is an aggregate invoice, reconcile the difference at account level and retain the per-round estimate. Once a request can no longer create new exposure, any unresolved amount that must be released requires an explicit platform risk decision. Under the [proposed capped reimbursement policy](./JUDGES3.md#a-base-fee-and-capped-expenses-for-all-judges), I recommend excluding unverifiable amounts from the signed claim and leaving them with the platform. Never raise a signed budget, delay the decision deadline or revise a settled award to match a later invoice.

## How I would handle generation speed

I'd initially populate `tokens_per_second` from published benchmarks, then progressively rely on our own measurements from `llm_requests`.

We could eventually calculate throughput and latency by model, reasoning effort, service tier and input size. This would improve our cache-expiration forecasts and judgment deadline estimates.

## How this fits our judge architecture

With the current [internal judge configurations](./ARCHITECTURE5.md#internal-judge-identities-and-models), resolve the pinned provider and exact model ID to a catalog row. Under the immutable judge proposal in [JUDGES3.md](./JUDGES3.md), each internal judge would reference `llm_models.id` directly.

```text
llm_providers
    └── llm_models
            ├── llm_model_prices
            ├── llm_requests
            └── judges
```

Multiple judges could use the same model with different judging instructions, methodologies and fee structures.

A price change wouldn't require creating a new judge. A model version change would.

## My recommendation

Start by enabling only tools for which the adapter can identify the billable unit and enforce the round's spending policy. Validate container estimates against an isolated project or workspace before relying on them for budget decisions.

The important architectural distinction is that **model specifications, provider pricing, observed performance and judge policies have different lifecycles**. Keeping them separate allows us to update any one of them without unnecessarily affecting the others.

This would also make it considerably easier to build a model comparison directory and a dynamic judgment cost calculator using the same data as our actual judgment engine.

# LLM Request States, Replays, and Cost Accounting

> This discussion records the original rationale. The [follow-up on retries](#2-what-exactly-is-replay_of) revisits the $0 replay example and recommends removing `replay_of`. A retry alone provides no evidence of a free inference.

## 1. How do we determine `llm_requests.state`?

The inference worker determines the state from the request lifecycle and the provider's response.

| State | Meaning |
|---|---|
| `prepared` | Request constructed and budget reserved |
| `sent` | Request dispatched, awaiting a result |
| `completed` | Provider finished generating the response normally |
| `incomplete` | Generation stopped prematurely |
| `failed` | Provider or request execution returned an error |
| `timed_out` | Our application stopped waiting for a response |
| `cancelled` | Request cancellation confirmed |

### OpenAI

OpenAI explicitly returns a `status` field. For example, when the output token allowance is exhausted, the response can include the following fields.

```json
{
  "status": "incomplete",
  "incomplete_details": {
    "reason": "max_output_tokens"
  }
}
```

We can use this directly to determine whether to initiate another page of our judgment chain.

[OpenAI Responses API](https://developers.openai.com/api/reference/python/resources/responses/methods/create) · [Handling incomplete responses](https://developers.openai.com/api/docs/guides/reasoning)

### Anthropic

Anthropic returns a `stop_reason` field. I would normalize it as follows.

| `stop_reason` | Our state | Next action |
|---|---|---|
| `end_turn` | `completed` | Evaluate response |
| `stop_sequence` | `completed` | Evaluate response |
| `max_tokens` | `incomplete` | Consider continuation |
| `model_context_window_exceeded` | `incomplete` | Handle context exhaustion |
| `tool_use` | `completed` | Execute requested tool |
| `pause_turn` | `incomplete` | Resume generation |
| `refusal` | `completed` | Handle refusal |

[Anthropic stop reasons documentation](https://platform.claude.com/docs/en/build-with-claude/handling-stop-reasons)

**A completed request doesn't necessarily mean a completed judgment.** The model could return a tool request, refuse to answer or produce an invalid decision.

I would also retain the provider's original `status` and `stop_reason` so we can distinguish these outcomes.

## 2. What is `replay_of`?

Its purpose is to prevent duplicate accounting when separate attempts return the same previously recorded provider response.

| Request | Attempt | Response ID | `replay_of` | Cost |
|---|---:|---|---|---:|
| A | 1 | `resp_123` | `NULL` | $1.50 |
| B | 2 | Already recorded as `resp_123` | A | $0.00 |
| C | 3 | `resp_456` | `NULL` | $1.75 |

In this example, B is a confirmed replay of A. C represents a fresh inference.

This is a defensive accounting mechanism. We cannot assume that providers will return the same response when we retry a request.

An ordinary continuation also has its own response ID and expenses, so its `replay_of` remains null.

## 3. What are `projected_usd` and `reserved_usd`?

These correspond to the budgeting algorithm we discussed in [AI.md](./AI.md).

| Field | Meaning |
|---|---|
| `projected_usd` | Expected request cost calculated **before execution**, including anticipated tool expenses |
| `reserved_usd` | Amount of the execution budget currently withheld to cover outstanding financial exposure |
| `calculated_usd` | Cost calculated from reported usage and applicable prices |
| `estimated_usd` | Cost inferred from incomplete billing information, such as container duration |

The latter two are derived from the accounting records.

### Example

Suppose we have a $10 judgment budget and are preparing an inference request.

| Component | Projected | Maximum |
|---|---:|---:|
| Input tokens | $0.20 | $0.80 |
| Output tokens | $1.50 | $2.00 |
| Tool calls | $0.10 | $0.20 |
| Container | $0.03 | $0.12 |
| **Total** | **$1.83** | **$3.12** |

Assuming those maximum expenses are enforceable, we initially store the following amounts.

```text
projected_usd = 1.83
reserved_usd  = 3.12
```

The request finishes and we calculate $1.60 in confirmed token and tool expenses. The container expense remains uncertain.

```text
projected_usd  = 1.83
calculated_usd = 1.60
estimated_usd  = 0.03
reserved_usd   = 0.12
```

We can now authorize another request using the remaining budget.

```text
available_budget = 10.00 - 1.60 - 0.12
                 = $8.28
```

Once the container expense is established, we can release the remaining reservation.

**Reservations are particularly important when requests time out.** The provider might still execute and charge for a request even though we never received its response.

## 4. What is `is_container` on `llm_tools`?

I introduced it because container pricing is shared across multiple tools.

| Tool | `is_container` | Billing mechanism |
|---|---|---|
| `web_search` | `false` | Per search |
| `file_search` | `false` | Per invocation |
| `code_interpreter` | `false` | Container usage |
| `shell` | `false` | Container usage |
| `hosted_container` | `true` | Memory tier and duration |

`hosted_container` is a synthetic catalog entry that allows us to reuse `llm_tool_prices` for container pricing.

The field is generated automatically.

```sql
is_container boolean GENERATED ALWAYS AS
    (tool_key = 'hosted_container') STORED
```

It allows PostgreSQL to enforce two constraints through foreign keys.

- Container prices can only be applied to container sessions.
- Ordinary tool prices can only be applied to request charges.

Importantly, **`is_container` doesn't indicate whether a tool requires a container**. It identifies the catalog entry representing the container resource itself. This prevents charging separately for every Python or shell invocation when those invocations share a single container session.

# Tool Use, Retries, and Revised Request Reservations

## 1. What happens when `stop_reason` is `tool_use`?

We have the complete output of the current API request, assuming we received the entire response successfully. However, the model is waiting for us to provide additional information before continuing its reasoning.

Suppose we provide Claude with a custom tool for retrieving a proposal's funding history.

### Request 1

Claude might respond with the following message.

```json
{
  "id": "msg_001",
  "stop_reason": "tool_use",
  "content": [
    {
      "type": "text",
      "text": "I will examine the project's funding history."
    },
    {
      "type": "tool_use",
      "id": "tool_001",
      "name": "get_funding_history",
      "input": {
        "proposal_id": "123"
      }
    }
  ]
}
```

At this point, the following steps apply.

- The API request has finished.
- We have its token usage and can calculate its cost.
- We execute `get_funding_history` ourselves.
- We submit another API request containing the previous conversation and the tool result.

### Request 2

We include the following result in the conversation.

```json
{
  "role": "user",
  "content": [
    {
      "type": "tool_result",
      "tool_use_id": "tool_001",
      "content": "This project received $5,000 last year."
    }
  ]
}
```

Claude continues reasoning and may eventually return `stop_reason: "end_turn"`.

Both requests incur their own token expenses.

[Anthropic stop reasons documentation](https://platform.claude.com/docs/en/build-with-claude/handling-stop-reasons)

**An important distinction for 1F91D** is that if we exclusively use provider-hosted tools, such as web search and code execution, the provider generally handles their execution internally. We would primarily encounter `tool_use` when offering our own client-side tools.

I would classify `tool_use` as `completed` and preserve the original `stop_reason` in a separate column.

## 2. What exactly is `replay_of`?

I originally introduced `replay_of` to protect against duplicate accounting. However, after looking further into the providers' retry behavior, **I would remove it from our initial schema.**

My previous example assumed the provider could recognize a repeated request and return a previously generated response without performing another inference. I haven't established that guarantee for our integrations.

Consider three different scenarios.

### Scenario A — A genuine retry

1. We submit request A.
2. The provider processes it.
3. Our connection times out before receiving the response.
4. We submit request B with identical input.
5. The provider processes it again.

| Request | State | Cost |
|---|---|---:|
| A | `timed_out` | Unknown, potentially $1.50 |
| B | `completed` | $1.65 |
| **Potential total** | | **$3.15** |

Identical input doesn't entitle us to a free second inference.

Anthropic even explicitly documents that each served retry of a resumable request incurs charges and can execute server tools again. [Anthropic retry documentation](https://platform.claude.com/docs/en/build-with-claude/resumption-troubleshooting)

### Scenario B — Processing the same response twice

Suppose our application receives response `resp_123`, saves its expenses and accidentally processes the same response again after a worker restart.

There was only one inference. We should prevent duplicate accounting through our existing uniqueness constraint.

```sql
UNIQUE (provider_id, account_alias, response_id)
```

We don't need another `llm_requests` record for that duplicate processing.

### Scenario C — Continuing a previous response

The model exhausts its output allowance, and we submit another request asking it to continue.

| Request | Page | State | Cost |
|---|---:|---|---:|
| A | 1 | `incomplete` | $5.32 |
| B | 2 | `completed` | $3.15 |

Both requests are independently billable.

### Recommendation

Remove `replay_of`. Keep `page_no`, `attempt_no` and the unique provider response identifier. These cover our current requirements without assuming unsupported provider behavior.

## 3. How would we determine `projected_usd`?

My original intention was to distinguish an anticipated expense from the maximum possible expense.

Suppose we are preparing the following request.

| Expense | Projected | Maximum |
|---|---:|---:|
| Input tokens | $0.20 | $0.80 |
| Output tokens | $2.00 | $2.00 |
| Web searches | $0.00 | $0.20 |
| Container execution | $0.00 | $0.12 |
| **Total** | **$2.20** | **$3.12** |

The projection assumes a successful cache hit, full output utilization and zero tool usage. The maximum assumes a cache miss and full utilization of every permitted resource.

Several inputs to the projection are unknown before dispatch.

- How many output tokens the model will generate.
- Whether it will use any tools.
- How many searches it will perform.
- Whether it will spawn a container.
- Whether cache reuse will succeed.

We could eventually develop statistical forecasts using historical request data. At launch, a projection would largely reflect our assumptions.

I would retain projected costs in our **budgeting calculator** because they're useful for exploring hypothetical judgment scenarios. I don't see a compelling reason to persist them on every inference request.

## 4. Is `reserved_usd` sufficient?

**Yes, for controlling execution expenditure.**

Before submitting a request, calculate the following amount.

```text
reserved_usd =
    maximum_input_cost
    + maximum_output_cost
    + maximum_tool_cost
    + maximum_container_cost
    + maximum_additional_cost
```

This constitutes an absolute maximum only when every billable resource has an enforceable upper bound. Container duration and additional tool-generated input tokens require particular attention.

I'd actually distinguish two reservation fields for historical accounting.

| Field | Purpose |
|---|---|
| `initial_reserved_usd` | Original maximum expenditure authorized before dispatch |
| `reserved_usd` | Remaining outstanding financial exposure |

| Lifecycle stage | Initial reservation | Outstanding reservation | Calculated cost |
|---|---:|---:|---:|
| Prepared | $3.12 | $3.12 | $0.00 |
| Sent | $3.12 | $3.12 | $0.00 |
| Response received | $3.12 | $0.12 | $1.60 |
| Container reconciled | $3.12 | $0.00 | $1.63 |

Preserving the initial reservation would allow us to measure how efficiently we're allocating judgment budgets and how conservative our spending limits are.

## 5. Recommended schema changes

Based on this discussion, I would make the following adjustments to `llm_requests`.

| Column | Recommendation |
|---|---|
| `state` | Keep |
| `stop_reason` | Add |
| `provider_status` | Add, nullable |
| `replay_of` | Remove |
| `projected_usd` | Remove |
| `initial_reserved_usd` | Add |
| `reserved_usd` | Keep |

This gives us three useful financial measurements for every request. We can see how much spending we authorized, how much financial exposure remains outstanding, and how much the request ultimately cost.

## How to calculate the outstanding reservation

**The outstanding reservation is the most we could still owe in addition to charges already counted.** Recalculate it from the unresolved items. As soon as we know an expense came in under its maximum, return the savings to the judgment budget.

In this example, the initial $3.12 covers two groups of expenses. Assume the $0.12 container limit is enforceable and the response settles all other charges.

| Expense at response time | Initially held | Calculated cost | Still held | Released to budget |
|---|---:|---:|---:|---:|
| Tokens and searches | $3.00 | $1.60 | $0.00 | $1.40 |
| Container | $0.12 | $0.00 | $0.12 | $0.00 |
| **Total** | **$3.12** | **$1.60** | **$0.12** | **$1.40** |

Subtracting $1.60 from $3.12 leaves $1.52. Of that amount, we can spend $1.40 again immediately. Only the $0.12 for the container must stay reserved. The $0.00 in the container's calculated column means we have booked no container cost yet.

For a request with one initial reservation and no later increases, the amounts balance as follows. Released funds are cumulative.

```text
initial reservation = calculated cost + outstanding reservation + released funds
response received       $3.12 = $1.60 + $0.12 + $1.40
container reconciled    $3.12 = $1.63 + $0.00 + $1.49
```

When the container charge comes in at $0.03, apply $0.03 of the hold to the expense and release the other $0.09. The outstanding reservation falls to zero. With a $10 judgment budget and no other requests, the budget available for the next request rises from $8.28 to $8.37.

# Committed Costs, Estimates, and Spending Limits for LLM Requests

> The examples below assume one request uses one container session. The [shared container example](#shared-container-costs-and-reconciliation) explains how to account for a session that spans requests. The proposed column names below differ from the [reference SQL](./work/llm-accounting.sql).

Yes. I think splitting the cost into **known and estimated components** makes considerably more sense. It also naturally accommodates expenses that become known at different times.

I'd propose the following fields on `llm_requests`.

| Column | Purpose |
|---|---|
| `reserved_usd` | Maximum expenditure authorized before submitting the request |
| `committed_cost_usd` | Expenses established from reported usage and applicable prices |
| `estimated_cost_usd` | Estimated expenses for components whose exact costs remain unknown |

We can calculate the total anticipated expenditure by adding the two components.

```text
total_cost_usd = committed_cost_usd + estimated_cost_usd
```

### Example lifecycle

Using our previous example, suppose the container ultimately costs $0.05.

| Lifecycle stage | Reserved | Committed | Estimated | Total anticipated |
|---|---:|---:|---:|---:|
| Prepared | $3.12 | $0.00 | $3.12 | $3.12 |
| Sent | $3.12 | $0.00 | $3.12 | $3.12 |
| Response received | $3.12 | $1.60 | $0.12 | $1.72 |
| Container estimated | $3.12 | $1.60 | $0.03 | $1.63 |
| Container reconciled | $3.12 | $1.65 | $0.00 | $1.65 |

Here we're initially using the maximum possible expenditure as a conservative estimate.

As more information becomes available, we progressively replace estimated expenses with committed expenses.

### One important consideration

If we want to enforce a strict spending ceiling, an estimated container expense of $0.03 could still ultimately cost $0.12.

For that reason, I'd consider defining `estimated_cost_usd` specifically as the **maximum remaining unresolved expenditure**, provided that maximum is enforceable.

With that definition, the example changes as follows.

| Lifecycle stage | Reserved | Committed | Estimated | Budget allocated |
|---|---:|---:|---:|---:|
| Prepared | $3.12 | $0.00 | $3.12 | $3.12 |
| Sent | $3.12 | $0.00 | $3.12 | $3.12 |
| Response received | $3.12 | $1.60 | $0.12 | $1.72 |
| Container reconciled | $3.12 | $1.65 | $0.00 | $1.65 |

This makes calculating the remaining judgment budget straightforward.

```sql
SELECT COALESCE(
    SUM(committed_cost_usd + estimated_cost_usd),
    0
)
FROM llm_requests
WHERE round_id = $1;
```

### Could we eliminate `reserved_usd` altogether?

Potentially, yes. If we initialize `estimated_cost_usd` with the maximum authorized expenditure, `reserved_usd` serves primarily as a historical record.

I'd keep it for auditing and measuring the efficiency of our budgeting algorithm.

### My recommendation

I would adopt your two-component approach, with a slight naming adjustment for clarity.

```sql
reserved_usd        numeric NOT NULL,
committed_cost_usd  numeric NOT NULL DEFAULT 0,
pending_cost_usd    numeric NOT NULL DEFAULT 0
```

I prefer `pending_cost_usd` if we're storing conservative maximums and `estimated_cost_usd` if we're storing our best approximation.

**The distinction is important because a best estimate is useful for financial reporting, whereas a conservative maximum is useful for enforcing spending limits.**

## Shared container costs and reconciliation

**Each billable interval belongs to a container.** The single-request example above combined direct and shared costs for simplicity. Its $1.65 is the judgment subtotal for one $1.60 request and one $0.05 session. The request's own cost stays at $1.60.

Both [OpenAI](https://developers.openai.com/api/docs/guides/tools-code-interpreter) and [Anthropic](https://platform.claude.com/docs/en/agents-and-tools/tool-use/code-execution-tool) support reusing a container across requests. A container can remain available between calls. Availability alone does not establish billable time.

### When is a session reconciled?

1. **Request complete.** Record its tokens and directly billed tool calls. Link the request to each container it used through `llm_request_containers`. The next request may still use the same container.
2. **Session finished.** Once use has ended, record the available evidence of closure. A deletion acknowledgement or expiry can establish that a container is unavailable. Its final charge may still be unknown. Keep any cost inferred from timing as an estimate.
3. **Charge reconciled.** Match the session to attributable provider billing evidence and resolve any difference. Only then can we treat that individual charge as reconciled. The `calculated` basis in the reference SQL records a calculation from known units and rates. It does not certify an invoice match.

[OpenAI's container lookup](https://developers.openai.com/api/reference/resources/containers/methods/retrieve) gives lifecycle metadata. [OpenAI Costs](https://developers.openai.com/api/reference/resources/admin/subresources/organization/subresources/usage/methods/costs) and [Anthropic's Usage and Cost Analytics](https://platform.claude.com/docs/en/manage-claude/usage-cost-analytics-api) provide grouped reporting. If the bill only establishes a total for the period, reconcile that total in `provider_expenses`. An individual session may remain estimated indefinitely.

### Counting a shared session once

Suppose requests A and B use the same container during one billable interval. Assume the provider establishes a $0.05 session charge.

| Record | Direct charge |
|---|---:|
| Request A, tokens and per-call fees | $1.60 |
| Request B, tokens and per-call fees | $0.80 |
| Container C, session 1 | $0.05 |
| **Round total** | **$2.45** |

Adding the $0.05 to both requests would produce $2.50. The two links document usage. They create no additional charges.

For a round, sum direct request charges and add the latest revision of each `(container_id, session_no)` once. The [reference view](./work/llm-accounting.sql) already does this in `llm_cost_lines`. Its `owner_request_id` attributes a session to one request for reporting. To report direct request costs alone, filter that view to `container_id IS NULL`. The round can identify the session through `llm_containers.round_id` without any allocation to an individual request.

Apply the same rule to reservations. Hold the maximum unresolved session cost once for the round. If reuse increases that maximum, reserve only the increase. When a session charge is established, replace the corresponding hold with the charge. The request-only query above would omit separately tracked sessions, so use the round-level aggregation for shared containers.

# Accounting for Shared Container Sessions Across Judgment Requests

**Container costs belong to the container's billing session, independently of individual requests.** My previous example oversimplified this by assuming a single request used the container.

## 1. Can a container outlive a request?

Yes. Both [OpenAI](https://developers.openai.com/api/docs/guides/tools-code-interpreter) and [Anthropic](https://platform.claude.com/docs/en/agents-and-tools/tool-use/code-execution-tool) support container reuse across requests.

A judgment could look like this.

```text
Request 1 ──────┐
Request 2 ──────┼── Container A
Request 3 ──────┘
Request 4 ───────── Container B
```

Container A could remain available throughout the first three requests. Its availability duration and billable duration, however, are not necessarily identical.

## 2. When is a container reconciled?

There are three distinct events.

| Event | Meaning |
|---|---|
| Request completed | We received the model's response |
| Container terminated | The container expired or was deleted |
| Container reconciled | We established and verified its charge against provider billing evidence |

The complication is that neither provider's documented billing APIs guarantee individually attributable container expenses. We may only be able to reconcile aggregate expenditure while retaining individual container estimates.

## 3. Wouldn't we be overcounting container costs?

Yes, if we included the entire shared container expense in every associated request.

Consider this example.

| Resource | Cost |
|---|---:|
| Request 1 | $1.60 |
| Request 2 | $2.10 |
| Request 3 | $1.30 |
| Request 4 | $0.90 |
| Container A | $0.12 |
| Container B | $0.03 |
| **Total** | **$6.05** |

Each container session contributes its expense exactly once.

## 4. How I would structure the accounting

I'd maintain independent financial records for requests and container sessions.

### `llm_requests`

- Input tokens
- Output tokens
- Cache reads and writes
- Individually billed tool invocations
- Other request-specific expenses

### `llm_container_sessions`

- Container ID
- Memory allocation through the associated container
- Billable duration
- Applicable pricing
- Committed and pending expenses

### `llm_request_containers`

A many-to-many association recording which requests used which containers. No financial amounts are necessary here.

We can then calculate the judgment's total expenditure as follows.

```text
committed_cost =
    sum(request.committed_cost)
    + sum(container_session.committed_cost)

pending_cost =
    sum(request.pending_cost)
    + sum(container_session.pending_cost)

available_budget =
    judge_budget
    - committed_cost
    - pending_cost
```

The same principle applies to reservations. Reusing an existing container should only require reserving any additional potential expense.

**I would eliminate the need to assign a container session to an owning request for accounting purposes.** Both requests and containers belong to the judgment, and we can aggregate their expenses independently at the round level.

The [existing SQL](./work/llm-accounting.sql) already counts each session once, but retains `owner_request_id` for reporting. I've documented this distinction in `LLM.md` without changing the SQL.

# Container Reuse and Cost Estimation for AI Judgments

## Problem statement

A judgment may need the same files and execution environment across several model requests. Deleting the container after each response can force us to pay another session minimum and repeat setup. Keeping it available makes its cost harder to attribute, and even a confirmed deletion does not establish the exact billed duration. How can 1F91D benefit from reuse, price judgments profitably and enforce spending limits when providers may only report aggregate charges?

I would prioritize **financial efficiency while preserving enough information for reliable aggregate cost accounting**.

I don't think we should interfere with a container's natural lifecycle solely to improve our accounting accuracy.

## 1. Allow container reuse

Both providers support container reuse, and both have minimum billing durations under applicable paid execution pricing.

| Consideration | OpenAI | Anthropic |
|---|---|---|
| Container reuse | Supported | Supported |
| Minimum billing duration | 5 minutes for eligible sessions | 5 minutes for paid execution |
| Automatic lifecycle management | Yes | Yes |

[OpenAI pricing](https://developers.openai.com/api/docs/pricing) · [Anthropic code execution](https://platform.claude.com/docs/en/agents-and-tools/tool-use/code-execution-tool)

Reusing containers can avoid repeated minimum charges, file uploads and initialization work. Whether reuse always produces savings depends on how idle time is billed.

I would allow reuse throughout the same judgment, avoid periodic polling and permit automatic expiration. I would also prohibit reuse across independent judgments to preserve isolation.

## 2. Accept that container costs are estimates

Even explicitly deleting an OpenAI container only confirms deletion. It doesn't establish the exact invoiced duration.

We can still collect useful information without interfering with execution.

- Container ID
- Memory allocation
- First observed usage
- Last observed usage
- Associated requests
- Number of executions
- Applicable pricing

This gives us a reasonable basis for estimation, although it cannot establish exact billing.

## 3. Reconcile expenses in aggregate

Suppose our monthly financial report contains the following figures.

| Expense | Amount |
|---|---:|
| Calculated token expenses | $10,000 |
| Calculated search expenses | $500 |
| Estimated container expenses | $200 |
| **Estimated total** | **$10,700** |
| Actual provider invoice | $10,735 |
| **Unallocated difference** | **$35** |

We can recognize that $35 difference at the provider level without artificially distributing it among individual judgments. We should investigate its source before attributing it specifically to containers.

Over time, these differences can help us improve our estimation methodology.

## 4. Implications for 1F91D

The important distinction is between financial reporting and execution budgeting.

| Purpose | Approach |
|---|---|
| Request cost tracking | Calculate from reported usage |
| Container cost tracking | Estimate from observed activity |
| Execution budget enforcement | Reserve conservative, enforceable maximums |
| Round profitability | Include estimated container expenses |
| Platform profitability | Reconcile against actual provider invoices |

If a container expense cannot be bounded, the platform must explicitly accept the potential overrun or restrict that tool when enforcing a strict budget.

## My recommendation

I would adopt the following architectural principle.

> 1F91D should minimize actual execution expenses, preserve observable usage information, and tolerate uncertainty in individual expense attribution when authoritative billing information is available at an aggregate level.

We already have a similar distinction in our financial architecture between estimated expenses and reconciled provider invoices.

I would also **remove any requirement that individual container expenses must be reconciled before a judgment can be finalized**. Otherwise, we'd introduce an operational dependency on information the providers may never supply.

## Applying the project maxim to LLM spending

The [project maxim](./README.md#project-maxim) applies twice. Before accepting a judgment, price the permitted work to cover its worst-case cost and leave room for the intended profit. Before each request, check that its maximum additional cost fits the remaining execution budget. A cache hit or a reused container can improve the margin, but the judgment should still be affordable if those savings disappear.

**A known unit price gives us a hard cost maximum only when we can also enforce a maximum quantity.** Use the applicable provider rates and the most expensive combination of events that can occur together.

| Decision | Worst case to budget for |
|---|---|
| Select a model and price the input | Assume a full cache miss, including any applicable cache-write charge. Use the highest pricing tier the permitted context can reach |
| Set the output limit | Allow for every authorized output token, including reasoning. Count each token once |
| Enable tools | Cover the most expensive allowed mix of calls, retrieved content and other billable resources |
| Reuse a container | Count each session once. Include the cost of a replacement if the existing container can expire and the worker is allowed to start another |
| Continue or retry | Keep unresolved charges reserved. Cover each additional billable attempt, including automatic retries, before sending it |

If a required bound is missing, reduce the allowed work, disable the unbounded feature or decline the judgment under a strict spending limit. A planning estimate can inform a separate decision to accept risk, but it cannot guarantee a ceiling.

### Choosing an affordable output limit

In the [fourth-page example](./AI.md#4-the-budgeting-algorithm), the judge has $9.9136 left, tools are disabled and output costs $60 per million tokens. The input costs $2.7808 on a cache hit or $8.0800 on a complete miss.

| Input outcome | Budget left for output | Affordable output tokens |
|---|---:|---:|
| Cache hit | $7.1328 | 118,880 |
| Cache miss | $1.8336 | 30,560 |

Set `max_output_tokens` to **30,560** if the cache hit is uncertain. With a miss and full output, the page costs exactly $9.9136. With a hit and the same output, it costs $4.6144. The $5.2992 saved becomes available for later work once usage is known.
