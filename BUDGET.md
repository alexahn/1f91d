# Cost Ceilings and Generation Time Estimates for AI Judgments

**We can calculate a hard upper bound for most components of an inference request without knowing their exact cost.** The remaining challenge is establishing a maximum quantity for every billable resource.

The examples below use the provider pricing and model limits reviewed on January 1, 2027. Apply the rates for the selected model, account and service tier when authorizing a request. See also the [project maxim on worst-case pricing](./README.md#project-maxim) and the [LLM catalog](./LLM.md).

## 1. Input tokens

For a conservative estimate, treat every input token as a long-duration cache write, assuming zero cache hits.

Using GPT-6.3 Astra Standard pricing, the rates per million tokens are as follows.

| Input category | Short context | Long context |
|---|---:|---:|
| Ordinary input | $8 | $16 |
| Cache read | $0.40 | $0.80 |
| 30-minute cache write | $10 | $20 |
| 12-hour cache write | $20 | $40 |

[OpenAI pricing](https://developers.openai.com/api/docs/pricing)

At the model's maximum input size, this gives the following upper bound for the initial input.

```text
922,000 × $40 / 1,000,000 = $36.88
```

Once we receive the API response, we can use the reported token counts and [cache breakdown](https://developers.openai.com/api/docs/guides/prompt-caching) to calculate a more accurate expense. Count each input token in only one pricing category.

Tool-generated content, including retrieved search results, can introduce additional billable input tokens. Account for these wherever they fall outside the input already counted.

## 2. Output tokens

OpenAI defines [`max_output_tokens`](https://developers.openai.com/api/reference/python/resources/responses/methods/create) as an upper bound that includes reasoning tokens.

For [GPT-6.3 Astra](https://developers.openai.com/api/docs/models/gpt-6.3-astra), Standard long-context pricing gives a maximum output expense of $7.68.

```text
128,000 × $60 / 1,000,000 = $7.68
```

We can also reduce this maximum dynamically according to the remaining judgment budget.

| Component | Maximum expense |
|---|---:|
| Input tokens | $36.88 |
| Output tokens | $7.68 |
| **Total** | **$44.56** |

This is a deliberately pessimistic token-only calculation for a single request at the specified tier, excluding tools and additional processing premiums.

## 3. Tool calls

For tools with fixed invocation fees, multiply the maximum number of calls by the highest applicable invocation price among the enabled tools.

| Tool | Invocation price |
|---|---:|
| Web search | $0.0100 |
| File search | $0.0025 |

With `max_tool_calls = 20`, the maximum invocation expense is $0.20.

```text
maximum_tool_cost = 20 × $0.01
                  = $0.20
```

OpenAI confirms that [`max_tool_calls` applies across all built-in tools](https://developers.openai.com/api/docs/guides/tools-web-search) in one response.

Some tools have additional billing mechanisms.

| Tool | Additional expense |
|---|---|
| Web search | Retrieved content tokens |
| File search | Retrieved content tokens and storage |
| Code Interpreter | Container execution |
| Hosted shell | Container execution |
| Image generation | Image input and output tokens |
| External MCP tools | Potential third-party charges |

[OpenAI hosted tool pricing](https://developers.openai.com/api/docs/pricing)

We need independent upper bounds for these components. Taking the most expensive invocation fee cannot cover a tool whose actual billing unit is time, storage or generated tokens.

## 4. Containers

Assuming a brand-new container runs throughout the entire request is a reasonable starting point for an estimate. There are four additional considerations.

### A. Minimum billing duration

A request that completes in 30 seconds could still incur five minutes of container expenses under eligible minute billing.

### B. Multiple containers

We need to account for every distinct container spawned during execution, including replacements. [Count a shared session once](./LLM.md#accounting-for-shared-container-sessions-across-judgment-requests) across the requests that reuse it.

### C. Container lifetime beyond response completion

OpenAI containers expire after 20 minutes of inactivity. The documentation doesn't establish that billable execution necessarily ends when the model finishes generating its response.

[OpenAI container lifecycle](https://developers.openai.com/api/docs/guides/tools-code-interpreter)

### D. Generation time is unknown before execution

Even if we limit output to 128,000 tokens, we cannot guarantee how long generation will take. Tokens per second is a performance estimate. We can [estimate duration with a configurable multiplier](#8-estimating-generation-time-with-a-safety-margin).

To establish a hard maximum, we need an enforceable limit on billable duration or another verified provider rule that caps the charge.

For example, assume a 4 GB container, a verified maximum billable duration of 60 minutes and the published rate of $0.12 per 20 minutes.

```text
maximum_container_cost = 60 / 20 × $0.12
                       = $0.36
```

The arithmetic is straightforward. Establishing that 60-minute maximum is the difficult part.

## 5. Other considerations

| Consideration | Conservative assumption |
|---|---|
| Cache misses | All eligible input incurs the highest applicable write rate |
| Long-context threshold | Apply long-context pricing whenever the threshold could be exceeded |
| Reasoning tokens | Included within the output allowance |
| Tool-generated input | Include maximum additional billable content |
| Container memory | Highest permitted memory tier |
| Container replacements | Maximum permitted number of sessions |
| Automatic retries | Every dispatched attempt could incur expenses |
| Request timeouts | Assume the provider continued execution |
| Service tier | Highest tier permitted by our configuration |
| Free allowances | Assume they have already been exhausted |
| Regional pricing premiums | Include all applicable premiums |

Automatic retries are particularly relevant because the [OpenAI Go SDK](https://developers.openai.com/api/reference/go) retries certain failures twice by default. I would disable automatic retries and manage them ourselves through the judgment worker.

## 6. Recommended budgeting algorithm

Before submitting each request, calculate the maximum additional cost.

```text
maximum_request_cost =
    maximum_input_cost
    + maximum_output_cost
    + maximum_tool_invocation_cost
    + maximum_additional_tool_cost
    + maximum_additional_container_cost
```

Only authorize the request when the remaining judgment budget covers this amount.

```text
maximum_request_cost <= remaining_judgment_budget
```

After receiving the response, replace conservative reservations with known expenses wherever possible. Retain conservative maximums for unresolved components, counting shared container sessions only once.

## 7. My recommendation for 1F91D

**Every tool enabled for an internal judge must have a computable maximum financial exposure if we intend to guarantee a strict spending ceiling.**

| Classification | Examples | Policy |
|---|---|---|
| Fixed-cost | Search invocation fees | Allow with invocation limits |
| Token-based | Model generation | Allow with token limits |
| Time-based | Containers | Allow with enforceable duration and resource limits |
| Storage-based | Vector stores | Allow with size and retention limits |
| Unbounded | Arbitrarily priced external services | Disable or explicitly accept platform risk |

**We don't need perfect cost attribution to operate profitably. We need reliable upper bounds to price and authorize operations conservatively, followed by accurate aggregate accounting to establish actual profitability.**

A pessimistic estimate becomes a hard upper bound only when the underlying assumptions are enforceable.

## 8. Estimating generation time with a safety margin

For each request, use the selected model's effective output rate, the actual `max_output_tokens` we intend to send and a configurable `duration_multiplier`. Start with **1.2** to allow 20% more time than the baseline forecast.

```text
baseline_seconds = max_output_tokens / effective_tokens_per_second
planned_seconds  = ceil(baseline_seconds × duration_multiplier)
```

Use a positive throughput estimate. If the selected model has no reliable measurement, flag the forecast as unavailable. Add any tool waits, queueing or backoff omitted from the measurement separately. The [benchmark snapshot in AI.md](./AI.md#benchmark-speeds) already includes reasoning tokens and time to first token.

### Worked example for GPT-6.3 Astra

| Input or result | Value |
|---|---:|
| Authorized output | 128,000 tokens |
| Effective output rate | 45 tokens/second |
| Baseline duration | About 47 min 24 sec |
| Duration multiplier | 1.2 |
| Planned duration, rounded up to whole seconds | **3,414 seconds (56 min 54 sec)** |
| Planned duration, rounded up to whole minutes | **57 minutes** |

If one 4 GB container is billed for that full interval under eligible minute pricing, the planning estimate is **57 × $0.12 / 20 = $0.342**. Apply the minimum and rounding once per billable session. If several pages share a session, update the estimate for the whole interval and reserve only the additional exposure.

### Choosing the multiplier

A 1.2× time allowance covers sustained throughput down to 45 / 1.2 = **37.5 tokens per second** in this example. A 20% drop in throughput would take the model to 36 tokens per second and require a **1.25×** time allowance.

Compare forecasts with observed durations for similar requests by model, reasoning effort, service tier and input size. Adjust the multiplier as measurements accumulate. Use the forecast to size pages, anticipate cache expiry and estimate container expenses. If the forecast exceeds the time available, reduce the output allowance or stop the chain.

The 57-minute forecast does not establish the 60-minute billing limit assumed in section 4. A slow request can exceed the forecast, and the container can remain available afterward. For a strict spending ceiling, apply the [authorization rule](#6-recommended-budgeting-algorithm) using an independently verified billing maximum.

# Can Measured API Request Duration Bound Container Costs?

**Yes, provided that the container's billable execution time is entirely contained within the API request's duration.** That's the one assumption we need to establish.

You're also making an important distinction between estimating the maximum expense **before** execution and calculating an upper bound **after** execution.

Once we receive the complete response, generation speed is irrelevant. We have the actual elapsed time.

## 1. Calculating the upper bound

Suppose we execute a request with the following characteristics.

| Parameter | Value |
|---|---:|
| Request sent | 12:00:00 |
| Response completed | 12:47:30 |
| Elapsed time | 47.5 minutes |
| Containers used | 1 |
| Container memory | 4 GB |
| Price per 20 minutes | $0.12 |

Assuming eligible per-minute billing, we could calculate the maximum container cost as follows.

```text
maximum_billable_minutes =
    max(5, ceil(request_duration_seconds / 60))

maximum_container_cost =
    maximum_billable_minutes × price_per_minute
```

This gives us the following amount.

```text
48 × $0.006 = $0.288
```

Even if the container was only executing code for 30 seconds, we would conservatively account for 48 minutes.

[OpenAI container pricing](https://developers.openai.com/api/docs/pricing)

## 2. The remaining uncertainty

The question is whether providers charge for container activity outside the request window.

| Scenario | Covered by your calculation? |
|---|:---:|
| Container spawned halfway through generation | Yes |
| Container used repeatedly during generation | Yes |
| Container running throughout generation | Yes |
| Minimum five-minute billing period | Yes, with minimum applied |
| Container billed between requests | No |
| Container billed after response completion | No |

OpenAI documents that containers expire after 20 minutes of inactivity. However, I couldn't find an explicit guarantee that billing stops when the API response completes. [OpenAI container lifecycle](https://developers.openai.com/api/docs/guides/tools-code-interpreter)

Importantly, I also couldn't establish that those 20 minutes of inactivity **are** billed.

## 3. Could we make the calculation even more conservative?

For OpenAI, we could incorporate the inactivity expiration period into our estimate.

```text
estimated_maximum_duration =
    request_duration + container_expiration_duration
```

Using our previous example, we get the following estimate.

```text
ceil(47.5 + 20) × $0.006 = $0.408
```

For reused containers, we could instead track the entire interval between the first associated request starting and the last associated request completing.

```text
estimated_container_duration =
    last_request_completed_at
    - first_request_started_at
    + expiration_duration
```

This would account for idle intervals between requests without repeatedly charging the same container's expiration period.

It would remain a conditional upper bound because subsequent activity can extend expiration, and the precise billing semantics are undocumented.

## 4. My recommendation for 1F91D

I would adopt your approach and distinguish two calculations.

| Timing | Calculation |
|---|---|
| Before execution | `max_output_tokens / tokens_per_second × duration_multiplier` |
| After execution | Measured request duration, adjusted for container lifecycle and applicable billing rules |

This would give us a progressively more reliable estimate without polling containers or prematurely terminating them.

I'd also record the following on `llm_containers`.

- `first_request_started_at`
- `last_request_completed_at`
- `expiration_duration_seconds`
- `estimated_cost_usd`

**I think your approach is sufficiently conservative for financial planning.** The only thing preventing me from calling it a mathematically guaranteed hard ceiling is the absence of an explicit provider billing guarantee covering the interval outside API request execution.

# Bounding OpenAI Container Costs Using the Inactivity Expiration Period

Yes. I think your reasoning is correct, provided we account for the container's entire potential lifetime and its applicable billing increments.

My earlier concern was that container billing could continue beyond the API response. **Adding the inactivity expiration period addresses that concern**, assuming no subsequent activity extends the container's lifetime.

OpenAI explicitly documents that containers expire after 20 minutes of inactivity. It also supports configurable expiration periods through [`expires_after.minutes`](https://developers.openai.com/api/reference/resources/containers/methods/create).

## 1. Calculating the maximum container lifetime

For each distinct container, we could calculate the maximum duration as follows.

```text
maximum_container_duration =
    last_request_completed_at
    - first_request_started_at
    + expiration_duration
```

This assumes the container was created during the first request and remained active continuously until expiration.

Suppose three requests reuse the same container.

| Event | Time |
|---|---|
| Request 1 started | 12:00 |
| Request 1 completed | 12:30 |
| Request 2 started | 12:35 |
| Request 2 completed | 13:00 |
| Request 3 started | 13:05 |
| Request 3 completed | 13:30 |
| Latest expected expiration | 13:50 |

Our maximum estimated container lifetime is **110 minutes**, including all idle intervals.

## 2. Calculating the maximum expense

For a 4 GB OpenAI container priced at $0.12 per 20-minute session, the two billing assumptions give the following amounts.

| Billing assumption | Calculation | Cost |
|---|---|---:|
| Per-minute billing | 110 × $0.006 | $0.66 |
| Full 20-minute increments | ceil(110 / 20) × $0.12 | $0.72 |

I would conservatively reserve **$0.72** if we cannot establish eligibility for per-minute billing.

[OpenAI container pricing](https://developers.openai.com/api/docs/pricing)

## 3. What happens when we reuse the container?

We simply recalculate its maximum cumulative expense after each request.

| After request | Maximum lifetime including expiration | Maximum cumulative cost¹ |
|---|---:|---:|
| Request 1 | 50 minutes | $0.36 |
| Request 2 | 80 minutes | $0.48 |
| Request 3 | 110 minutes | $0.72 |

¹ Assuming full 20-minute billing increments.

We update the existing container's reservation. We don't accumulate all three estimates.

## 4. Necessary assumptions

For this approach to establish a hard upper bound, we need to ensure that:

- Every container is accounted for, including replacements.
- No untracked activity extends its expiration.
- We use the actual configured expiration period.
- We account for applicable minimum charges and billing increments.
- The provider's billing duration cannot exceed the container's lifetime.

Additionally, we should avoid polling active containers because retrieval refreshes their inactivity timer. [OpenAI container lifecycle](https://developers.openai.com/api/docs/guides/tools-code-interpreter)

## 5. My recommendation

I would adopt this approach for OpenAI containers.

Before execution, estimate the duration using the model's generation speed.

```text
estimated_duration =
    max_output_tokens / tokens_per_second
    × duration_multiplier
    + expiration_duration
```

After execution, use the measured request window.

```text
maximum_duration =
    last_request_completed_at
    - first_request_started_at
    + expiration_duration
```

This gives us a conservative lifetime bound after execution under the stated assumptions, while preserving container reuse and avoiding additional API requests.

**We don't need to know exactly when the container terminated. We need to know the latest possible time it could have terminated.** That is consistent with our project's [worst-case financial design maxim](./README.md#project-maxim).

# Conservative Per-Request Budgeting for Reusable LLM Containers

Yes. I think your approach makes more sense for 1F91D, particularly given our maxim of designing for the worst-case scenario.

My previous approach was optimizing for accurate expense attribution. Your approach prioritizes conservative budgeting and considerably simplifies the implementation.

## 1. Calculate container expenses independently per request

For every request involving container execution, assume the following.

- A brand-new container was created.
- It was running throughout the entire request.
- It remained active for another 20 minutes after the response.
- No container reuse occurred.

```text
maximum_duration =
    response_received_at
    - request_sent_at
    + expiration_duration
```

Assuming a 4 GB OpenAI container, we can conservatively budget in full 20-minute increments.

```text
maximum_container_cost =
    ceil(maximum_duration_minutes / 20)
    × $0.12
```

[OpenAI pricing](https://developers.openai.com/api/docs/pricing) · [Container expiration](https://developers.openai.com/api/docs/guides/tools-code-interpreter)

## 2. Comparison with my previous approach

In our [previous example](#bounding-openai-container-costs-using-the-inactivity-expiration-period), three requests actually share one container.

| Request | Duration | Including expiration | Budgeted cost |
|---|---:|---:|---:|
| Request 1 | 30 min | 50 min | $0.36 |
| Request 2 | 25 min | 45 min | $0.36 |
| Request 3 | 25 min | 45 min | $0.36 |
| **Total** | | | **$1.08** |

My previous approach calculated $0.72 for the shared container.

Your approach budgets an additional $0.36, providing a larger safety margin.

Concurrent requests are also straightforward because each request is budgeted independently. Overlapping execution intervals simply make our estimate more conservative.

## 3. Architectural simplification

For budgeting purposes, we could potentially eliminate all three container tracking tables.

| Table | Required for your approach? |
|---|:---:|
| `llm_containers` | No |
| `llm_request_containers` | No |
| `llm_container_sessions` | No |

We could instead retain the following information per request.

| Field | Purpose |
|---|---|
| `sent_at` | Request dispatch timestamp |
| `completed_at` | Response completion timestamp |
| `container_count` | Number of containers used or conservatively assumed |
| `container_memory_limit` | Applicable memory tier |
| `container_cost_usd` | Conservatively calculated expense |

The memory tier, expiration duration and pricing rules could also come from our versioned tool configuration.

Container identifiers can remain in the original provider response evidence for troubleshooting without requiring relational lifecycle tracking.

## 4. Remaining considerations

We would still need to ensure that:

- Multiple containers or replacements within a request are accounted for.
- No untracked operations extend container expiration.
- Timed-out requests retain their reservations.
- We use the applicable provider-specific expiration and billing rules.

The 20-minute assumption is specific to OpenAI's default container lifecycle. Anthropic requires a separate calculation.

We should also distinguish these conservatively calculated expenses from actual provider invoices, particularly if contributors reimburse judgment expenses.

## My recommendation

**Adopt independent per-request container budgeting and allow providers to reuse containers automatically.**

This gives us:

- Simpler database architecture.
- No container polling workers.
- No container lifecycle synchronization.
- No special handling for concurrent container reuse.
- Conservative financial estimates.
- Potential savings from actual container reuse.

We can reconcile aggregate expenses against provider invoices separately.

I would accept the intentional overestimation in exchange for this simplicity. It is consistent with our worst-case pricing principle, subject to the provider billing assumptions being valid.

# Mapping Judge Configurations to LLM Tools and Enforcing Request Budgets

**A model defines capabilities. A judge defines how those capabilities are used.** This separation of responsibilities fits our existing [LLM catalog](./LLM.md) and [budgeting mechanism](#6-recommended-budgeting-algorithm).

## 1. Separate model specifications from judge configuration

| Property | Stored on |
|---|---|
| Maximum input tokens | `llm_models` |
| Maximum output tokens | `llm_models` |
| Context window | `llm_models` |
| Estimated tokens per second | `llm_models` |
| Reasoning capability | `llm_models` |
| Reasoning effort | `judges` |
| Available tools | `judges` |
| Container memory limit | `judges` |
| Maximum tool calls | `judges` |
| Service tier | `judges` |
| Actual authorized output tokens | `llm_requests` |
| Token pricing | `llm_model_prices` |
| Tool pricing | `llm_tool_prices` |

## 2. Store provider-native JSON on judges

Under our [immutable judge proposal](./JUDGES3.md#a-separate-internal-judge-for-each-ai-model-version), I would add the following fields to `judges`.

```sql
llm_model_id   uuid REFERENCES llm_models(id),
request_config jsonb
```

An OpenAI judge might have this configuration.

```json
{
  "reasoning": {
    "effort": "high"
  },
  "max_tool_calls": 20,
  "tools": [
    {
      "type": "web_search"
    },
    {
      "type": "code_interpreter",
      "container": {
        "type": "auto",
        "memory_limit": "4g"
      }
    }
  ]
}
```

An Anthropic judge could use the provider's native structure.

```json
{
  "tools": [
    {
      "type": "web_search_20260209",
      "name": "web_search",
      "max_uses": 20
    }
  ]
}
```

This avoids having to design a universal configuration schema every time a provider introduces a new feature.

I'd reserve dynamic fields such as the input, model identifier, continuation identifiers and authorized output limit for the judgment worker to populate at execution time.

## 3. Map the JSON to `llm_tools`

Our existing [`llm_tools` proposal](./LLM.md#5-llm_tools) already has the appropriate unique constraint.

```sql
UNIQUE (provider_id, api, tool_key)
```

Each provider adapter would interpret its native JSON and resolve the corresponding catalog entries.

| Provider | API | JSON tool type | `llm_tools.tool_key` |
|---|---|---|---|
| OpenAI | `responses` | `web_search` | `web_search` |
| OpenAI | `responses` | `code_interpreter` | `code_interpreter` |
| OpenAI | `responses` | `shell` | `shell` |
| Anthropic | `messages` | `web_search_20260209` | `web_search_20260209` |

The adapter would also identify additional billable resources. For example, OpenAI's Code Interpreter configuration above implies a potential `hosted_container` expense at the 4 GB rate.

**I would put this mapping logic in Go, inside each provider adapter.** Provider-specific billing rules are sufficiently complicated that a simple database mapping would be inadequate.

For example, [OpenAI shares its tool call limit across built-in tools](https://developers.openai.com/api/docs/guides/tools-web-search), while [Anthropic supports limits on individual search tools](https://platform.claude.com/docs/en/agents-and-tools/tool-use/web-search-tool).

## 4. Enforce the budget before dispatch

Each adapter could implement a common interface along these lines.

```go
type LLMAdapter interface {
    ValidateConfig(config json.RawMessage) error

    ResolveTools(config json.RawMessage) ([]ToolUsageLimit, error)

    PrepareRequest(
        config json.RawMessage,
        limits BudgetLimits,
    ) (*PreparedRequest, error)
}
```

The execution flow would follow these steps.

```text
Load immutable judge configuration
             ↓
Resolve model and enabled tools
             ↓
Identify all potential billable resources
             ↓
Load applicable prices
             ↓
Calculate maximum additional expense
             ↓
Adjust authorized output token limit
             ↓
Reserve funds atomically
             ↓
Dispatch approved API request
             ↓
Record usage and reconcile expenses
```

The budgeting mechanism must evaluate the **exact effective request that will be dispatched**. No subsequent configuration merge should be able to override its authorized limits.

## 5. Do we need a `judge_tools` table?

I don't think we need one initially.

The judge's JSON can remain the authoritative configuration. The adapter resolves the tools whenever it validates or executes the judge.

We already have `llm_request_tools` to record which tools were actually offered and invoked for each request.

If we eventually need to efficiently query which judges support particular tools, we could introduce a derived `judge_tools` table populated automatically during judge registration.

## 6. One important safeguard

Raw JSON introduces the possibility of enabling a billable capability that our budgeting mechanism doesn't understand.

I would enforce the following rules.

- Reject unrecognized tools and unsupported configuration fields.
- Reject tools without applicable pricing or a verified exemption.
- Reject configurations incompatible with the selected model.
- Reject unbounded expenses when enforcing a strict spending ceiling.
- Validate configurations at judge registration and revalidate pricing and limits before every request.

A recognized container configuration, for example, still requires an enforceable maximum billable duration to guarantee a hard spending ceiling.

## My recommendation

Store **provider-native, immutable request configuration as JSONB on internal judges**, use provider-specific Go adapters to translate that configuration into budgetable resources, and retain standardized pricing and accounting tables across providers.

That gives us flexibility when providers introduce new capabilities while preserving centralized, provider-independent financial controls.
