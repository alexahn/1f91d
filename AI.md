# OpenAI and Anthropic API Pricing for Hosted Tools

[Download the complete pricing spreadsheet (CSV)](./work/provider-hosted-tool-pricing.csv)

The spreadsheet includes 35 pricing entries, billing units, applicable conditions and links to official documentation.

The following covers OpenAI's Responses API and Anthropic's Messages API as of December 31, 2026. All prices are in USD and exclude ordinary model token charges unless otherwise indicated.

## 1. Complete pricing comparison

| Provider-hosted tool | OpenAI | Anthropic |
|---|---:|---:|
| Web search | $0.01/search | $0.01/search |
| Webpage retrieval | Part of web search | Token costs only |
| Python execution | Container pricing | Container pricing |
| Shell/Bash execution | Container pricing | Container pricing |
| File creation | Container pricing | Container pricing |
| File editing | Container pricing | Container pricing |
| File conversion | Container pricing | Container pricing |
| File search | $0.0025/call | — |
| File search storage | $0.10/GB/day | — |
| Image generation | Image token pricing | — |
| Image editing | Image token pricing | — |
| Video understanding | Input token pricing | — |
| Tool search | Token costs only | Token costs only |
| Programmatic tool calling | Tokens + invoked tools | Container + invoked tools |
| Skills | Container pricing | Container pricing |
| Advisor | — | Advisor model token rates |
| MCP connectivity | Token costs only* | Token costs only* |

\* External MCP servers may charge independently.

A dash indicates that the provider doesn't offer a directly equivalent hosted tool in the standard API.

[OpenAI pricing](https://developers.openai.com/api/docs/pricing) · [Anthropic pricing](https://platform.claude.com/docs/en/about-claude/pricing)

## 2. Code execution and container pricing

These containers support Python execution, shell commands, file manipulation, data processing and hosted skills.

### OpenAI

| Container memory | 5 minutes¹ | 20 minutes | Hourly equivalent |
|---|---:|---:|---:|
| 1 GB | $0.0075 | $0.03 | $0.09 |
| 4 GB | $0.03 | $0.12 | $0.36 |
| 16 GB | $0.12 | $0.48 | $1.44 |
| 64 GB | $0.48 | $1.92 | $5.76 |

¹ Eligible sessions are billed by the minute with a five-minute minimum.

[OpenAI container pricing](https://developers.openai.com/api/docs/pricing)

### Anthropic

| Billing item | Price |
|---|---:|
| First 1,550 hours per organization per month | **Free** |
| Additional container hours | $0.05/hour |
| Minimum billable duration | 5 minutes |
| Execution with qualifying web search or fetch tools | **Free** |

Anthropic's execution fee waiver applies when the request includes `web_search_20260209`, `web_fetch_20260209` or later versions. Ordinary token and search charges still apply.

[Anthropic code execution pricing](https://platform.claude.com/docs/en/agents-and-tools/tool-use/code-execution-tool)

## 3. Web search and retrieval

| Usage | OpenAI | Anthropic |
|---|---:|---:|
| 1 search | $0.01 | $0.01 |
| 100 searches | $1.00 | $1.00 |
| 1,000 searches | $10.00 | $10.00 |
| 100,000 searches | $1,000 | $1,000 |
| Retrieved content | Input token rates | Input token rates |

Anthropic's dedicated web fetch tool has no additional retrieval fee. OpenAI provides page opening and in-page searching through its web search tool.

[OpenAI web search](https://developers.openai.com/api/docs/guides/tools-web-search) · [Anthropic web fetch](https://platform.claude.com/docs/en/agents-and-tools/tool-use/web-fetch-tool)

## 4. File search and storage

OpenAI offers hosted semantic document search using vector stores.

| Usage | Price |
|---|---:|
| First 1 GB of storage | Free |
| Additional storage | $0.10/GB/day |
| 1 search | $0.0025 |
| 1,000 searches | $2.50 |
| 100,000 searches | $250 |

Storage charges depend on the size of the indexed document chunks and embeddings.

[OpenAI file search](https://developers.openai.com/api/docs/guides/tools-file-search) · [Storage pricing](https://developers.openai.com/api/docs/guides/retrieval)

## 5. Image generation and editing

OpenAI's GPT Image 2.6 and 2.5 Sunburst and Flare models have the following standard rates.

| Token category | Price per million tokens |
|---|---:|
| Text input | $5.00 |
| Cached text input | $1.25 |
| Image input | $8.00 |
| Cached image input | $2.00 |
| Image output | $30.00 |

The actual cost per image depends on resolution, quality and token consumption.

[OpenAI image generation pricing](https://developers.openai.com/api/docs/guides/image-generation#cost-and-latency)

## 6. Managed AI agents

Both providers also offer separately managed agent environments that can coordinate tools autonomously.

| Provider | Runtime pricing |
|---|---:|
| OpenAI Agents API | Standard hosted container rates |
| Anthropic Managed Agents | $0.08 per running session-hour |

Anthropic's managed session fee replaces its ordinary code execution container fee. Model token and applicable tool charges remain separate.

[OpenAI Agents API](https://developers.openai.com/api/docs/guides/agents-api/overview) · [Anthropic Managed Agents pricing](https://platform.claude.com/docs/en/about-claude/pricing#claude-managed-agents-pricing)

## 7. Example total cost of an AI task

Suppose a reasoning model performs three web searches, retrieves documents, writes and executes a Python script, and generates a spreadsheet within five minutes.

Assume standard uncached pricing and identical illustrative token counts.

| Expense | GPT-6.3 Astra | Claude Opus 5.6 |
|---|---:|---:|
| 10,000 original input tokens | $0.0800 | $0.0400 |
| 20,000 retrieved input tokens | $0.1600 | $0.0800 |
| 3,000 reasoning tokens | $0.1200 | $0.0600 |
| 2,000 other output tokens | $0.0800 | $0.0400 |
| Three web searches | $0.0300 | $0.0300 |
| Five-minute execution¹ | $0.0075 | $0.0000 |
| Spreadsheet creation | Included | Included |
| **Total** | **$0.4775** | **$0.2500** |

¹ Assumes an eligible 1 GB OpenAI container and a qualifying Anthropic web tool.

## 8. Cost summary

For an application that needs predictable AI execution costs, I would track these six billing categories independently:

- **Input tokens** — including documents, conversation history and retrieved content.
- **Cached tokens** — including cache writes and reads.
- **Output tokens** — including hidden reasoning and generated code.
- **Tool calls** — including web searches and file searches.
- **Execution time** — including container memory and runtime.
- **Storage and generated media** — including vector stores and image generation.

The important takeaway is that **executing code and editing files can be remarkably inexpensive compared with generating the model tokens required to perform those tasks.**

# Calculating Per-Request Costs for the OpenAI and Anthropic APIs

**Both OpenAI and Anthropic return detailed usage information with every standard model response, but neither returns the total dollar cost directly.** You need to calculate it using the applicable pricing rates.

## 1. OpenAI API response

A simplified response might look like this:

```json
{
  "id": "resp_abc123",
  "model": "gpt-6.3-astra",
  "usage": {
    "input_tokens": 10000,
    "input_tokens_details": {
      "cached_tokens": 4000,
      "cache_write_tokens": 0
    },
    "output_tokens": 2000,
    "output_tokens_details": {
      "reasoning_tokens": 1500
    },
    "total_tokens": 12000
  },
  "tool_usage": {
    "web_search": {
      "num_requests": 2
    }
  }
}
```

[OpenAI response documentation](https://developers.openai.com/api/reference/resources/responses/methods/retrieve)

Using GPT-6.3 Astra's standard pricing, you could calculate:

| Component | Usage | Cost |
|---|---:|---:|
| Uncached input | 6,000 tokens | $0.0480 |
| Cached input | 4,000 tokens | $0.0016 |
| Reasoning | 1,500 tokens | $0.0600 |
| Remaining output | 500 tokens | $0.0200 |
| Web searches | 2 | $0.0200 |
| **Total estimated cost** | | **$0.1496** |

## 2. Anthropic API response

Anthropic provides similar information.

```json
{
  "id": "msg_abc123",
  "model": "claude-opus-5-6",
  "usage": {
    "input_tokens": 6000,
    "cache_creation_input_tokens": 0,
    "cache_read_input_tokens": 4000,
    "output_tokens": 2000,
    "output_tokens_details": {
      "thinking_tokens": 1500
    },
    "server_tool_use": {
      "web_search_requests": 2,
      "web_fetch_requests": 3
    }
  }
}
```

[Anthropic response documentation](https://platform.claude.com/docs/en/api/messages/create)

**An important difference:** OpenAI includes cached tokens in its `input_tokens` total, whereas Anthropic reports ordinary input, cache reads and cache writes separately.

## 3. What information is available?

| Information | OpenAI | Anthropic |
|---|:---:|:---:|
| Request/response identifier | ✅ | ✅ |
| Model used | ✅ | ✅ |
| Input tokens | ✅ | ✅ |
| Cached input tokens | ✅ | ✅ |
| Cache write tokens | ✅ | ✅ |
| Output tokens | ✅ | ✅ |
| Reasoning tokens | ✅ | ✅ |
| Web search usage | ✅¹ | ✅ |
| Complete tool expenses | ❌ | ❌ |
| Total dollar cost | ❌ | ❌ |

¹ OpenAI's `tool_usage` field can be omitted when tool usage information is unavailable.

## 4. Are there separate APIs for retrieving actual costs?

Yes. Both providers offer dedicated billing APIs.

| Provider | API | Purpose |
|---|---|---|
| OpenAI | [Costs API](https://developers.openai.com/api/reference/resources/admin/subresources/organization/subresources/usage/methods/costs) | Aggregated billing expenses |
| Anthropic | [Usage and Cost Analytics API](https://platform.claude.com/docs/en/manage-claude/usage-cost-analytics-api) | Aggregated usage and expenses |

These are useful for reconciling your calculated costs against actual provider charges. They don't provide an immediate, authoritative dollar total for an individual model response.

## 5. What I would recommend for your application

I would maintain a pricing table for each provider and model, then generate your own cost breakdown immediately after every API response.

```json
{
  "provider": "openai",
  "model": "gpt-6.3-astra",
  "response_id": "resp_abc123",
  "cost": {
    "input": 0.048,
    "cached_input": 0.0016,
    "cache_write": 0,
    "reasoning": 0.06,
    "other_output": 0.02,
    "web_search": 0.02,
    "code_execution": 0,
    "storage": 0,
    "total_usd": 0.1496
  }
}
```

I would also store the original usage object and the pricing rates applicable at the time of the request, so historical expenses remain reproducible when providers change their prices.

**For ordinary text-only requests, you can calculate costs very precisely.** For requests involving hosted tools, shared containers, storage or multiple model calls, you may need additional accounting and periodic reconciliation with the provider's billing API.

# Global and Per-Tool Call Limits in the OpenAI and Anthropic APIs

**No. OpenAI currently supports only an aggregate `max_tool_calls` limit across all built-in tools within a single Responses API response.**

Anthropic offers more granular control for certain individual tools through `max_uses`.

## 1. OpenAI — Global limit

```javascript
const response = await openai.responses.create({
  model: "gpt-6.3-astra",
  max_tool_calls: 5,
  tools: [
    { type: "web_search" },
    {
      type: "code_interpreter",
      container: { type: "auto" }
    },
    {
      type: "file_search",
      vector_store_ids: ["vs_123"]
    }
  ],
  input: "Research and analyze this topic."
});
```

All of the following combinations would be permitted:

| Web searches | Code executions | File searches | Total |
|---:|---:|---:|---:|
| 5 | 0 | 0 | 5 |
| 0 | 5 | 0 | 5 |
| 2 | 2 | 1 | 5 |
| 1 | 1 | 3 | 5 |

Once the combined limit is reached, further tool call attempts are ignored.

[OpenAI documentation](https://developers.openai.com/api/docs/guides/tools-web-search)

## 2. Anthropic — Individual limits

```javascript
tools: [
  {
    type: "web_search_20250305",
    name: "web_search",
    max_uses: 3
  },
  {
    type: "web_fetch_20250910",
    name: "web_fetch",
    max_uses: 10
  }
]
```

This allows up to three searches and ten webpage fetches independently.

However, `max_uses` is only available on supported tools, including web search, web fetch and advisor.

[Anthropic web search](https://platform.claude.com/docs/en/agents-and-tools/tool-use/web-search-tool) · [Web fetch](https://platform.claude.com/docs/en/agents-and-tools/tool-use/web-fetch-tool) · [Advisor](https://platform.claude.com/docs/en/agents-and-tools/tool-use/advisor-tool)

## 3. Comparison

| Cost-control capability | OpenAI | Anthropic |
|---|---|---|
| Maximum output tokens | ✅ | ✅ |
| Global built-in tool call limit | ✅ | — |
| Individual web search limit | — | ✅ |
| Individual web fetch limit | — | ✅ |
| Individual code execution limit | — | — |
| Individual custom function limits | Application-controlled | Application-controlled |
| Maximum dollar cost per standard request | — | — |

## 4. How to enforce individual limits with OpenAI

You have three options:

- **Separate API requests:** Enable only one built-in tool per request and assign its own `max_tool_calls` limit.
- **Custom function calling:** Implement your own tool wrappers and enforce usage limits before executing each requested operation.
- **Prompt instructions:** Tell the model how frequently it may use each tool, although this provides no hard enforcement.

## 5. Implications for cost control

The aggregate limit presents a challenge because different tools have different prices.

For example, with `max_tool_calls: 10`:

| Possible usage | Additional tool cost |
|---|---:|
| 10 web searches | $0.10 |
| 10 file searches | $0.025 |
| 5 web searches and 5 file searches | $0.0625 |

These exclude token charges.

**If you need a guaranteed spending ceiling, I would calculate the maximum possible expenditure assuming the model uses the most expensive available tool for every permitted call**, while separately accounting for retrieved input tokens, execution time and other variable charges.

Also remember that OpenAI's `max_tool_calls` resets with each new response, so your application must track cumulative usage across continuations.

# Budgeting for Chained AI Judgment Requests in 1F91D

Yes. I think your approach is more precise than my earlier suggestion of allocating arbitrary percentages of the budget to different token categories.

What you're describing is essentially **calculating the maximum affordable chain length from the actual initial input size, model pricing and cumulative context growth.**

There are a few important refinements I would make.

## 1. Calculate the initial input size

You have all the information necessary before the first request.

| Input component | Example tokens |
|---|---:|
| System prompt | 2,000 |
| Judge prompt | 2,000 |
| Proposal A | 8,000 |
| Proposal B | 8,000 |
| **Total** | **20,000** |

I would submit the entire assembled request to the token-counting API in a single call. This accounts for message formatting, roles, tool definitions and other overhead.

Both providers support this, although Anthropic describes its count as an estimate.

[OpenAI token counting](https://developers.openai.com/api/docs/guides/token-counting) · [Anthropic token counting](https://platform.claude.com/docs/en/build-with-claude/token-counting)

## 2. Calculate the first page

Let's assume an **$8.00 judgment budget** using GPT-6.3 Astra without tools.

| Token category | Price per million |
|---|---:|
| Regular input | $8.00 |
| Short-term cache write | $10.00 |
| Cached input | $0.40 |
| Output | $40.00 |

The first request would ordinarily incur a **cache write**, since the proposals haven't previously been cached.

| Component | Calculation | Cost |
|---|---|---:|
| Initial cache write | 20,000 × $10 / 1M | $0.20 |
| Available output budget | $8.00 − $0.20 | $7.80 |
| Affordable output tokens | $7.80 × 1M / $40 | 195,000 |
| Model output limit | | 128,000 |
| Maximum output cost | 128,000 × $40 / 1M | $5.12 |
| **Maximum page cost** | | **$5.32** |
| **Remaining budget** | | **$2.68** |

Therefore:

```json
{
  "max_output_tokens": 128000
}
```

## 3. Calculate the second page

> Is it correct that the previous output becomes the new input?

**Yes, to the extent that the previous output is retained in the model's context.** This can include previous reasoning tokens when preserved by the provider.

However, the previous output isn't necessarily already cached. It may incur a cache write when incorporated into the next request.

[OpenAI conversation state](https://developers.openai.com/api/docs/guides/conversation-state) · [Anthropic resumption pricing](https://platform.claude.com/docs/en/build-with-claude/resumption-pricing)

Assuming that all 128,000 previous output tokens are retained, the original input receives a cache hit, and ignoring minor continuation formatting overhead:

| Component | Calculation | Cost |
|---|---|---:|
| Cached original input | 20,000 × $0.40 / 1M | $0.008 |
| Previous output cache write | 128,000 × $10 / 1M | $1.280 |
| Total input cost | | $1.288 |
| Remaining output budget | $2.68 − $1.288 | $1.392 |
| Affordable output tokens | $1.392 × 1M / $40 | **34,800** |

Therefore, the second request would be:

```json
{
  "max_output_tokens": 34800
}
```

## 4. Complete chain calculation

Under these assumptions, our $8.00 budget produces the following execution plan.

| | Page 1 | Page 2 |
|---|---:|---:|
| Cached input tokens | 0 | 20,000 |
| Cache write tokens | 20,000 | 128,000 |
| Total input tokens | 20,000 | 148,000 |
| Maximum output tokens | 128,000 | 34,800 |
| Input cost | $0.200 | $1.288 |
| Output cost | $5.120 | $1.392 |
| **Page cost** | **$5.320** | **$2.680** |
| **Remaining budget** | **$2.680** | **$0.000** |

**Maximum projected chain length: 2 pages.**

**Maximum projected cumulative output: 162,800 tokens.**

This is substantially more precise than assigning a fixed maximum cost to every request.

## 5. The algorithm

I would implement your approach approximately as follows, assuming short-term caching, full cache reuse and no tools.

```python
remaining_budget = initial_budget
cached_tokens = 0
new_tokens = initial_input_tokens

while remaining_budget > 0:

    total_input = cached_tokens + new_tokens

    if total_input > model.max_input_tokens:
        break

    rates = get_pricing(model, total_input)

    input_cost = (
        cached_tokens * rates.cache_read
        + new_tokens * rates.cache_write
    ) / 1_000_000

    available = remaining_budget - input_cost

    if available <= 0:
        break

    affordable_output = floor(
        available * 1_000_000 / rates.output
    )

    max_output = min(
        affordable_output,
        model.max_output_tokens,
        model.context_window - total_input
    )

    if max_output < minimum_useful_output:
        break

    output_cost = (
        max_output * rates.output / 1_000_000
    )

    remaining_budget -= input_cost + output_cost

    pages.append(max_output)

    cached_tokens = total_input
    new_tokens = max_output + continuation_overhead
```

This gives you a projected execution plan before initiating inference. In production, I would use fixed-point monetary arithmetic and update the calculation after each response using actual usage.

## 6. Four important considerations

### A. Reaching 128,000 affordable output tokens doesn't guarantee a second page

You must also have sufficient remaining funds to pay for the second page's input.

For example, using the same initial request with a $6.00 budget:

- First page costs $5.32.
- Remaining budget is $0.68.
- Second page requires $1.288 for input alone.

You can afford one full page, but cannot afford a continuation under those assumptions.

### B. OpenAI's long-context pricing threshold

GPT-6.3 Astra changes pricing when total input exceeds 272,000 tokens, including cached tokens.

| Token category | Short context | Long context |
|---|---:|---:|
| Regular input | $8 | $16 |
| Cache write (30 minutes) | $10 | $20 |
| Cached input | $0.40 | $0.80 |
| Output | $40 | $60 |

With our example, the third full-sized page would have approximately 276,000 input tokens, triggering long-context pricing for the entire request.

Your algorithm must select the appropriate pricing tier on every iteration.

[OpenAI pricing documentation](https://developers.openai.com/api/docs/pricing)

### C. Cache hits cannot always be guaranteed

For a strict financial ceiling, I would calculate two projections:

- **Expected cost:** Assumes successful cache reuse.
- **Maximum cost:** Assumes cache misses at the highest applicable input rate.

Authorize each request using the maximum cost and release unused funds when actual usage becomes available.

### D. Tools introduce variable costs

If the judge can retrieve webpages, execute code or perform searches, these operations can introduce additional input tokens and execution charges.

Those expenses must also be bounded before you can guarantee a maximum financial exposure.

## 7. One additional optimization

Since you know the projected chain length, you could potentially optimize the caching strategy itself.

If a judgment can only afford a single page, and the prompt won't be reused elsewhere, there is little economic benefit to writing that prompt to cache.

Likewise, on the projected final page, you could avoid writing newly introduced context that won't be reused, provided you configure caching appropriately.

## My recommendation

I would adopt your approach and generate a preliminary execution plan for every judgment.

```json
{
  "budget_usd": 8.00,
  "initial_input_tokens": 20000,
  "projected_pages": 2,
  "projected_output_tokens": 162800,
  "pages": [
    {
      "page": 1,
      "input_tokens": 20000,
      "max_output_tokens": 128000,
      "estimated_cost_usd": 5.32
    },
    {
      "page": 2,
      "input_tokens": 148000,
      "max_output_tokens": 34800,
      "estimated_cost_usd": 2.68
    }
  ]
}
```

Then recalculate the remaining execution plan after every actual API response.

**The budget determines the affordable output tokens, the model's output limit determines the page boundaries, and cumulative context growth determines the cost of each successive page.**

That is the relationship I would use as the foundation for 1F91D's AI judgment budgeting system.

# Prompt Caching and Costs Across Four AI Judgment Requests

Let's use your proposed budgeting algorithm with **four chained requests, a $32 budget and GPT-6.3 Astra**.

We'll assume:

- **20,000 initial input tokens** covering both proposals and judging instructions.
- **128,000 maximum output tokens** per page.
- **30-minute prompt caching** with successful cache hits.
- All previous output is retained in subsequent context.
- No tool usage or additional continuation overhead.

OpenAI's [standard pricing](https://developers.openai.com/api/docs/pricing) applies, including the long-context price increase above 272,000 input tokens.

## 1. Four-page execution example

You can [adjust the budget and simulate cache misses in the interactive calculator](./work/ai-judgment-cache-calculator.html) to see how they affect the number of affordable output tokens.

### Token counts with full cache reuse

| Page | Pricing tier | Cache read | Cache write | Total input | Maximum output |
|---|---|---:|---:|---:|---:|
| 1 | Short | 0 | 20,000 | 20,000 | 128,000 |
| 2 | Short | 20,000 | 128,000 | 148,000 | 128,000 |
| 3 | Long | 148,000 | 128,000 | 276,000 | 128,000 |
| 4 | Long | 276,000 | 128,000 | 404,000 | 118,880 |
| **Total** | | **444,000** | **404,000** | **848,000** | **502,880** |

### Projected costs if each page uses its full output allowance

| Page | Cache read | Cache write | Output | Page cost | Budget remaining |
|---|---:|---:|---:|---:|---:|
| 1 | $0.0000 | $0.2000 | $5.1200 | $5.3200 | $26.6800 |
| 2 | $0.0080 | $1.2800 | $5.1200 | $6.4080 | $20.2720 |
| 3 | $0.1184 | $2.5600 | $7.6800 | $10.3584 | $9.9136 |
| 4 | $0.2208 | $2.5600 | $7.1328 | $9.9136 | $0.0000 |
| **Total** | **$0.3472** | **$6.6000** | **$25.0528** | **$32.0000** | **$0.0000** |

## 2. How the caches interact

The easiest way to understand this is to follow each piece of information through the four requests.

```text
                    Page 1    Page 2    Page 3    Page 4
                    ──────    ──────    ──────    ──────
Original prompt     WRITE     READ      READ      READ
Page 1 output       GENERATE  WRITE     READ      READ
Page 2 output         —       GENERATE  WRITE     READ
Page 3 output         —         —       GENERATE  WRITE
Page 4 output         —         —         —       GENERATE
```

Each piece of generated output potentially passes through three different billing stages:

- **Generate** — Charged at the output token rate.
- **Write** — Charged at the cache write rate when incorporated into the next request.
- **Read** — Charged at the discounted cached input rate on subsequent requests.

The cache grows cumulatively as the conversation progresses.

## 3. An important optimization

Notice that the fourth page writes the third page's output into the cache, even though we have no intention of making a fifth request.

This is potentially unnecessary expenditure.

OpenAI supports [explicit cache breakpoints](https://developers.openai.com/api/docs/guides/prompt-caching), which allow you to retain existing cached content while avoiding new cache writes for content that won't be reused.

Try selecting **Skip the page 4 write** in the example above. This saves $0.512 in input charges, making an additional 8,533 output tokens affordable under the same budget.

## 4. How accurate is this calculation?

The projection depends on how much previous reasoning is actually retained, whether cache hits succeed, and whether additional messages or formatting introduce new tokens.

For 1F91D, I would calculate this projected schedule before invoking the judge, then **recalculate it after every page using the actual reported token usage and remaining budget**.

That would give you both a preliminary cost projection and dynamic financial control throughout the judgment.

# Enforcing a Spending Limit Across Chained AI Judgments and Tool Calls

Yes. Your proposed architecture makes sense, and I think it is a good approach for 1F91D.

Higher reasoning effort generally increases total output token consumption, although the increase varies by task. Since `max_output_tokens` includes reasoning tokens, visible tokens and formatting tokens, you can control that component of expenditure precisely. [OpenAI reasoning documentation](https://developers.openai.com/api/docs/guides/reasoning)

I would maintain **two budgets and a per-request spending ceiling**.

## 1. Projected budget

Calculated before invoking the judge, assuming zero tool calls and successful cache reuse.

Using our previous $32 example:

| Page | Maximum output tokens | Projected cost | Remaining budget |
|---|---:|---:|---:|
| 1 | 128,000 | $5.3200 | $26.6800 |
| 2 | 128,000 | $6.4080 | $20.2720 |
| 3 | 128,000 | $10.3584 | $9.9136 |
| 4 | 118,880 | $9.9136 | $0.0000 |

This gives you an initial estimate of how much work the judge can perform.

## 2. Live budget

After each completed request, calculate the actual expenditure using:

- Uncached input tokens
- Cache write tokens
- Cache read tokens
- Output tokens, including reasoning
- Tool invocation charges
- Any additional tool-related charges

Then recalculate the affordable chain length and maximum output tokens for the next page.

If a page consumes fewer tokens than anticipated, the remaining budget increases relative to the projection.

## 3. Per-request spending ceiling

This is where your proposal concerning maximum tool prices becomes particularly useful.

Suppose you enable the following OpenAI tools.

| Tool | Invocation price |
|---|---:|
| Web search | $0.0100 |
| File search | $0.0025 |

With `max_tool_calls` set to 20, you can reserve:

```text
20 × max($0.0100, $0.0025) = $0.20
```

Regardless of which combination the model chooses, the invocation fees cannot exceed $0.20.

OpenAI applies `max_tool_calls` across all built-in tools within a single response. [OpenAI tool limits](https://developers.openai.com/api/docs/guides/tools-web-search)

**There is one important complication.** Some tools introduce additional costs beyond their invocation fees.

| Expense | Bounded by `max_tool_calls` alone? |
|---|---|
| Web search invocation fees | Yes |
| File search invocation fees | Yes |
| Web search content tokens | No |
| Retrieved file content tokens | No |
| Code execution container time | No |
| Image generation tokens | No |
| Persistent storage | No |

OpenAI charges separately for retrieved search content, container usage and other applicable resources. [OpenAI pricing](https://developers.openai.com/api/docs/pricing)

You would need to establish independent ceilings for these expenses or restrict the available tools to ones whose total costs you can bound.

## 4. The budgeting algorithm

Before submitting each page, I would calculate:

```text
available_output_budget =
    remaining_budget
    - maximum_input_cost
    - maximum_tool_invocation_cost
    - maximum_additional_tool_cost
```

Then:

```text
max_output_tokens = min(
    model_output_limit,
    remaining_context_capacity,
    floor(available_output_budget / output_token_price)
)
```

If the available budget is insufficient, terminate the chain.

The maximum input cost should account for possible cache misses and the applicable long-context pricing tier.

For example, in our previous four-page calculation, page 4 has $9.9136 remaining.

| Page 4 expense | Cache hit | Complete cache miss |
|---|---:|---:|
| Input cost | $2.7808 | $8.0800 |
| Available output budget | $7.1328 | $1.8336 |
| Affordable output tokens | 118,880 | 30,560 |

This assumes the same 30-minute cache-write configuration and zero tool usage.

To guarantee the financial ceiling, you would authorize only 30,560 output tokens unless you could guarantee the cache hit.

## 5. Reserve and reconcile

I would implement the entire process using a reservation mechanism.

```text
Initial budget
      │
      ▼
Calculate projected chain
      │
      ▼
Calculate maximum page cost ◄────────┐
      │                              │
      ▼                              │
Reserve maximum page cost            │
      │                              │
      ▼                              │
Execute API request                  │
      │                              │
      ▼                              │
Calculate actual cost                │
      │                              │
      ▼                              │
Release unused reservation           │
      │                              │
      ▼                              │
Continuation required? ─── Yes ──────┘
      │
      No
      ▼
Finalize judgment
```

Reservations should also cover concurrent requests and retries. If a request times out and its billing status is unknown, retain its reservation until reconciled.

## 6. Can this provide a hard financial boundary?

**Yes, provided every billable resource has an enforceable upper bound before the request is submitted.**

For 1F91D, I would expose the following configuration parameters internally.

| Parameter | Purpose |
|---|---|
| `budget` | Absolute expenditure ceiling |
| `reasoning_effort` | Desired reasoning intensity |
| `max_output_tokens` | Dynamically calculated per page |
| `max_tool_calls` | Maximum tool invocations per page |
| `allowed_tools` | Restricts available billable resources |
| `max_pages` | Additional protection against excessive continuations |
| `max_tool_budget` | Maximum cumulative tool expenditure |

This would allow you to give a judge maximum reasoning effort, freedom to use approved tools, and the ability to continue across multiple requests while retaining financial control.

The fundamental rule is that **you reserve the worst-case expenditure before each request and reconcile the actual expenditure afterward.** That is what turns your dynamic budgeting system into a hard spending limit.

# Cache Lifetimes, Pricing Eligibility, and Container Usage in Chained AI Requests

Saved your previous response to [AI.md](./AI.md#enforcing-a-spending-limit-across-chained-ai-judgments-and-tool-calls) under **Enforcing a Spending Limit Across Chained AI Judgments and Tool Calls**.

## 1. Shouldn't paying for a cache write guarantee caching?

You identified an important distinction. I was overly conservative in my previous explanation regarding cache misses.

For GPT-6.3 Astra, OpenAI documents the following minimum cache lifetimes.

| Cache setting | Minimum lifetime | Write price | Read price |
|---|---:|---:|---:|
| `30m` | 30 minutes | 1.25× | 0.05× |
| `12h` | 12 hours | 2.50× | 0.05× |

Crucially, OpenAI explicitly states:

> The minimum lifetime governs eligibility for cache-read pricing. It does not guarantee that every request reuses stored KV tensors or has lower latency.

[OpenAI prompt caching documentation](https://developers.openai.com/api/docs/guides/prompt-caching#cache-lifetime)

This distinguishes two kinds of cache hits.

- **Financial cache hit** — You qualify for the discounted input price.
- **Computational cache hit** — OpenAI actually reuses previously computed model states, reducing processing time.

Your budgeting algorithm primarily cares about the first.

## 2. Why would a cache miss occur?

There are several reasons a subsequent request might lose eligibility for cached pricing.

| Cause | Within your control? |
|---|---|
| Cache lifetime expires | Yes, subject to request duration |
| System prompt changes | Yes |
| Tool definitions or ordering change | Yes |
| Reasoning effort changes | Yes |
| Previous conversation history is modified | Yes |
| Context is compacted or truncated | Generally |
| Cache breakpoint no longer matches | Yes |
| Model changes | Yes |
| Processing region changes | Generally |

OpenAI requires an exact match of the rendered prefix through an eligible cache breakpoint.

It also documents that a 30-minute cache read refreshes the minimum lifetime for another 30 minutes.

There is no published universal cache-miss probability for these paid cache writes. I would model financial eligibility using the documented conditions, rather than assigning an arbitrary probability of failure.

## 3. Implications for our four-page example

Assuming the cache prefix remains valid and each subsequent request occurs within the minimum lifetime, our original projection becomes considerably more dependable.

| Page | Cache read | Cache write | Input cost |
|---|---:|---:|---:|
| 1 | 0 | 20,000 | $0.2000 |
| 2 | 20,000 | 128,000 | $1.2880 |
| 3 | 148,000 | 128,000 | $2.6784 |
| 4 | 276,000 | 128,000 | $2.7808 |

The particular risk I would investigate for your application is **the time required to generate 128,000 output tokens**.

For illustrative generation speeds:

| Generation speed | Time for 128,000 tokens |
|---|---:|
| 25 tokens/sec | 85.3 minutes |
| 50 tokens/sec | 42.7 minutes |
| 75 tokens/sec | 28.4 minutes |
| 100 tokens/sec | 21.3 minutes |
| 150 tokens/sec | 14.2 minutes |

A sufficiently long reasoning request could allow cache coverage to expire before the next page begins.

I would therefore track cache eligibility and elapsed time alongside your financial budget. The 12-hour cache option may be worth considering for particularly long judgments.

## 4. Does OpenAI return container and tool usage information?

**Partially.** The Responses API provides two separate usage objects, along with individual tool execution records.

An illustrative response looks like this:

```json
{
  "usage": {
    "input_tokens": 148000,
    "input_tokens_details": {
      "cached_tokens": 20000,
      "cache_write_tokens": 128000,
      "cache_write_tokens_details": {
        "ttl_30m_tokens": 128000,
        "ttl_12h_tokens": 0
      }
    },
    "output_tokens": 95000,
    "output_tokens_details": {
      "reasoning_tokens": 90000
    },
    "total_tokens": 243000
  },
  "tool_usage": {
    "web_search": {
      "num_requests": 5
    }
  }
}
```

The separate `tool_usage` field is optional. Its web search counter specifically represents billable searches.

[OpenAI Responses API reference](https://developers.openai.com/api/reference/python/resources/responses/methods/create)

### What information is available?

| Resource | Available in model response? |
|---|---|
| Input tokens | Yes |
| Cached input tokens | Yes |
| Cache write tokens | Yes |
| Cache write lifetime breakdown | Yes, when available |
| Output tokens | Yes |
| Reasoning tokens | Yes |
| Billable web searches | Yes, when reported |
| File search invocations | Yes, through output items |
| Code execution invocations | Yes, through output items |
| Container ID | Yes |
| Container memory allocation | Separate API |
| Container billable duration | No dedicated field |
| Image generation token usage | Yes, when reported |
| Persistent storage charges | No |
| Total request cost in USD | No |

## 5. Tracking container costs

When OpenAI executes Python, the response contains a `code_interpreter_call` output item with a container identifier.

```json
{
  "type": "code_interpreter_call",
  "container_id": "cntr_abc123",
  "status": "completed"
}
```

You can subsequently retrieve the container through:

```http
GET /v1/containers/{container_id}
```

This provides information including:

```json
{
  "id": "cntr_abc123",
  "created_at": 1747844794,
  "last_active_at": 1747844914,
  "memory_limit": "1g",
  "status": "active",
  "expires_after": {
    "anchor": "last_active_at",
    "minutes": 20
  }
}
```

These timestamps help track container activity, although they do not establish the exact invoiced duration.

OpenAI also provides separate administrative endpoints.

| Endpoint | Purpose |
|---|---|
| [`GET /v1/containers/{container_id}`](https://developers.openai.com/api/reference/resources/containers/methods/retrieve) | Individual container information |
| [`GET /v1/organization/usage/code_interpreter_sessions`](https://developers.openai.com/api/reference/resources/admin/subresources/organization/subresources/usage/methods/code_interpreter_sessions) | Aggregated container session usage |
| [`GET /v1/organization/costs`](https://developers.openai.com/api/reference/resources/admin/subresources/organization/subresources/usage/methods/costs) | Aggregated financial expenditure |

The latter two are useful for financial reconciliation but do not provide a complete per-request invoice.

## 6. What about Anthropic?

Anthropic similarly reports server-side tool usage through fields such as:

```json
{
  "usage": {
    "input_tokens": 20000,
    "output_tokens": 95000,
    "server_tool_use": {
      "web_search_requests": 5,
      "code_execution_requests": 3
    }
  }
}
```

It also returns a container identifier. Execution time is tracked separately for billing purposes.

Interestingly, Anthropic currently waives additional code execution charges when qualifying versions of web search or web fetch are enabled. [Anthropic pricing documentation](https://platform.claude.com/docs/en/about-claude/pricing)

## 7. My recommendation for 1F91D

I would maintain three financial figures throughout each judgment.

| Figure | Purpose |
|---|---|
| **Projected expenditure** | Expected cost of completing the judgment |
| **Reserved expenditure** | Maximum outstanding financial exposure |
| **Accounted expenditure** | Calculated cost of completed operations |

For resources where the provider does not immediately report complete billing information, keep the corresponding reservation outstanding until it can be reconciled.

This allows your system to benefit from cache discounts, unused reasoning allowances and unused tool allocations while maintaining a strict financial ceiling wherever the underlying resource limits can be enforced.

# Modeling Generation Time and Cache Expiry Across Judgment Pages

For each page, estimate **when the next request can start**. A slow response can use up the cache window before the application receives the final token. The [four-page calculator](./work/ai-judgment-cache-calculator.html) includes elapsed time, a per-page output cap, and the delay before submitting the next page.

The calculator defaults to **12-hour cache writes on every page**, starting with page 1. At the estimated 45 tokens per second, generating 128,000 tokens takes about 47 minutes 24 seconds. To use the same lifetime with GPT-6.3 Astra, set [`prompt_cache_options.ttl`](https://developers.openai.com/api/docs/guides/prompt-caching#cache-lifetime) to `"12h"` on the first Responses API request and each continuation.

With a 20,000-token prompt, full history and no tools, four full pages cost **$39.1472** if all three continuations reuse the previous input. For a pessimistic budget, keep **12 hours** and select **Assume all misses**. Four full pages would cost **$56.16**. A $40 budget covers three pages and leaves $7.68, less than the $16.16 needed for page 4 input alone.

## Benchmark speeds

The December 31, 2026 snapshot below uses the maximum-effort configurations reported by Artificial Analysis. The linked pages update over time. Opus 5.6, Sonnet 5.6, and Fable 5.2 use the benchmark's default fallback configuration.

| Model | Effective output tokens per second |
|---|---:|
| [GPT-6.3 Astra](https://artificialanalysis.ai/models/gpt-6-3-astra) | 45 |
| [GPT-6.2 Astra](https://artificialanalysis.ai/models/gpt-6-2-astra) | 63 |
| [GPT-6.2 Sol](https://artificialanalysis.ai/models/gpt-6-2-sol) | 79 |
| [GPT-6.1 Terra](https://artificialanalysis.ai/models/gpt-6-1-terra) | 71 |
| [GPT-6 Luna](https://artificialanalysis.ai/models/gpt-6-luna) | 143 |
| [Claude Fable 5.2](https://artificialanalysis.ai/models/claude-fable-5-2) | 107 |
| [Claude Opus 5.6](https://artificialanalysis.ai/models/claude-opus-5-6) | 122 |
| [Claude Sonnet 5.6](https://artificialanalysis.ai/models/claude-sonnet-5-6) | 165 |
| [Claude Haiku 5.5](https://artificialanalysis.ai/models/claude-haiku-5-5) | 255 |

[Artificial Analysis](https://artificialanalysis.ai/methodology/performance-benchmarking) averages workload results over five days. Its speed measure includes reasoning tokens and the wait for the first token. A multi-turn run excludes time spent executing tools between requests. Use these measurements as starting estimates. Input size, effort, service tier and task mix can change actual throughput.

## Forecast the next cache lookup

```text
page_seconds = planned_output_tokens / effective_tokens_per_second
next_start_seconds = current_start_seconds + page_seconds + delay_seconds
coverage_end_seconds = current_start_seconds + cache_lifetime_seconds
```

The calculator uses request start as a conservative proxy for the OpenAI cache read or write. Delay includes only time outside the measured request, such as application work and backoff. Adding time to first token again would count it twice.

For each continuation, check that the prefix still matches at an eligible breakpoint. If the next start reaches or exceeds the minimum lifetime, the timed projection assumes a miss and reprices the input. OpenAI may retain the entry longer. A qualifying 30-minute read refreshes coverage for at least another 30 minutes. A read alone does not restart a 12-hour write. In this four-page example, each full page writes a longer prefix for the next page. See [OpenAI cache lifetimes](https://developers.openai.com/api/docs/guides/prompt-caching#cache-lifetime).

For Claude, [Anthropic measures the cache lifetime from request start](https://platform.claude.com/docs/en/build-with-claude/prompt-caching). It offers a five-minute default and an optional one-hour lifetime. Use the provider's own rates and cache rules when switching models. The calculator uses [GPT-6.3 Astra Standard prices](https://developers.openai.com/api/docs/models/gpt-6.3-astra) throughout.

## What changes in the $32 example

At 45 tokens per second, 128,000 tokens take about **47 minutes 24 seconds**. Exactly 81,000 tokens would consume all 30 minutes. A 75,000-token page leaves about **2 minutes 13 seconds** for delays or slower generation. The total chain can last longer than the cache lifetime when each consecutive lookup stays within its window.

All four projections use 20,000 starting tokens, retained history, and 128,000-token page caps. They assume no tools or delay between requests.

| Cache assumption | Pages funded | Total output tokens | Budget remaining |
|---|---:|---:|---:|
| 30 minutes, full reuse assumed | 4 | 502,880 | $0.00 |
| 30 minutes, misses assumed after the window | 3 | 384,000 | $6.88 |
| 12 hours, write every page | 4 | 392,880 | $0.00 |
| 12 hours, skip the final write | 4 | 444,080 | $0.00 |

With 30-minute writes and three misses, page 4 would cost $8.08 for input alone. The $6.88 remaining cannot cover it. If page 4 is known to be the last request, skipping its write can lower the cost. Select **30 minutes** and **Assume full reuse** to reproduce the earlier 502,880-token calculation.

## Recalculate after each response

Record the send and completion times, total billed output tokens, actual cache reads and writes, and any delay before the next request. Use the full output count once, including reasoning. Keep the [median and 95th-percentile latency](https://developers.openai.com/api/docs/guides/latency-optimization) for comparable requests grouped by model, effort, service tier, and input and output size. Use slower observations to size pages when a cache miss would be costly.

Apply the timing limit only to pages that need a continuation. A final page has no future cache lookup to protect. Recalculate the budget from actual usage on each page and reserve enough for a possible miss wherever eligibility is uncertain. Timing estimates alone cannot enforce a spending limit.

# Average Token Generation Speeds and Time Limits for Chained AI Judgments

Saved your previous response to [AI.md](./AI.md#cache-lifetimes-pricing-eligibility-and-container-usage-in-chained-ai-requests) and added a separate section on [modeling generation time and cache expiry](./AI.md#modeling-generation-time-and-cache-expiry-across-judgment-pages).

## 1. Average token generation speeds

Yes. Artificial Analysis independently benchmarks API generation speeds. Here are its current measurements as of December 31, 2026, using maximum reasoning effort.

| Model | Tokens/sec |
|---|---:|
| [GPT-6.3 Astra](https://artificialanalysis.ai/models/gpt-6-3-astra) | 45 |
| [GPT-6.2 Astra](https://artificialanalysis.ai/models/gpt-6-2-astra) | 63 |
| [GPT-6.2 Sol](https://artificialanalysis.ai/models/gpt-6-2-sol) | 79 |
| [GPT-6.1 Terra](https://artificialanalysis.ai/models/gpt-6-1-terra) | 71 |
| [GPT-6 Luna](https://artificialanalysis.ai/models/gpt-6-luna) | 143 |
| [Claude Fable 5.2](https://artificialanalysis.ai/models/claude-fable-5-2) | 107 |
| [Claude Opus 5.6](https://artificialanalysis.ai/models/claude-opus-5-6) | 122 |
| [Claude Sonnet 5.6](https://artificialanalysis.ai/models/claude-sonnet-5-6) | 165 |
| [Claude Haiku 5.5](https://artificialanalysis.ai/models/claude-haiku-5-5) | 255 |

Importantly for your application, [Artificial Analysis's methodology](https://artificialanalysis.ai/methodology/performance-benchmarking) includes reasoning tokens and measures the entire request duration, including time to first token.

These are rolling benchmark averages. Actual performance will depend on workload, context size, reasoning effort and service tier.

## 2. Incorporating time into our chaining model

We can introduce three additional parameters.

- `tokens_per_second`
- `cache_lifetime_seconds`
- `inter_request_delay_seconds`

Then calculate:

```python
generation_seconds = (
    max_output_tokens / tokens_per_second
)

next_request_delay = (
    generation_seconds + inter_request_delay_seconds
)

cache_reuse_expected = (
    next_request_delay < cache_lifetime_seconds
)
```

This assumes an unchanged, eligible cache prefix.

I've incorporated these parameters into our previous four-page calculator, including both OpenAI cache lifetimes.

[Four-page judgment timing, budget and prompt cache calculator](./work/ai-judgment-cache-calculator.html)

The calculator conservatively assumes a cache miss once the minimum lifetime has elapsed. OpenAI may retain entries longer. [OpenAI cache lifetime documentation](https://developers.openai.com/api/docs/guides/prompt-caching#cache-lifetime)

## 3. An interesting optimization

We could deliberately reduce the maximum output tokens per page to preserve cache eligibility.

```python
time_limited_output = floor(
    tokens_per_second * (
        cache_lifetime_seconds
        - safety_margin_seconds
        - inter_request_delay_seconds
    )
)

max_output_tokens = min(
    model_output_limit,
    budget_limited_output,
    time_limited_output
)
```

For GPT-6.3 Astra at 45 tokens per second, assuming a two-minute safety margin and zero additional delay:

```text
45 × (1,800 − 120) = 75,600 tokens
```

This could make smaller, more frequent requests economically preferable to maximizing every request's output allowance.

The final page would be exempt from this time constraint because there is no subsequent cache lookup to protect.

## 4. What I would recommend for 1F91D

Initially, use these published benchmarks. Once you have sufficient production observations, maintain your own performance statistics per model, reasoning effort, service tier and context-size range.

| Statistic | Purpose |
|---|---|
| Average generation speed | Preliminary projections |
| Median generation speed | Typical execution estimates |
| 5th-percentile generation speed | Conservative cache planning |
| Actual elapsed time | Live budget recalculation |
| Actual cache hit rate | Validate the model |

**Your chaining algorithm now has three independent constraints — money, time and context capacity.**

You can optimize page sizes against all three while retaining conservative financial reservations for unexpected cache misses.

# How Cache Reads, Writes, and Costs Grow Across Chained AI Requests

Saved the previous response to [AI.md — Average Token Generation Speeds and Time Limits for Chained AI Judgments](./AI.md#average-token-generation-speeds-and-time-limits-for-chained-ai-judgments).

**Your understanding is correct.** Assuming successful cache reuse and an unchanged cache lifetime, page 2 only incurs a cache write for the newly added content from page 1.

OpenAI's [official caching example](https://developers.openai.com/api/docs/guides/prompt-caching) explicitly demonstrates this. A 12,000-token cached input extended to 15,000 tokens produces 12,000 cache reads and only 3,000 cache writes.

## 1. Successful cache reuse

Returning to our four-page example, assuming all previous output is retained:

| Page | Total input | Cache read | Cache write |
|---|---:|---:|---:|
| 1 | 20,000 | 0 | 20,000 |
| 2 | 148,000 | 20,000 | 128,000 |
| 3 | 276,000 | 148,000 | 128,000 |
| 4 | 404,000 | 276,000 | 128,000 |
| **Total** | **848,000** | **444,000** | **404,000** |

Each piece of content is written once and subsequently read multiple times.

```text
                     Page 1    Page 2    Page 3    Page 4
                     ──────    ──────    ──────    ──────
Original prompt      WRITE     READ      READ      READ
Page 1 output        GENERATE  WRITE     READ      READ
Page 2 output          —       GENERATE  WRITE     READ
Page 3 output          —         —       GENERATE  WRITE
Page 4 output          —         —         —       GENERATE
```

## 2. Complete cache misses

However, if every cache entry expires before the next request and we continue requesting cache writes, we get the behavior you are concerned about.

| Page | Total input | Cache read | Cache write |
|---|---:|---:|---:|
| 1 | 20,000 | 0 | 20,000 |
| 2 | 148,000 | 0 | 148,000 |
| 3 | 276,000 | 0 | 276,000 |
| 4 | 404,000 | 0 | 404,000 |
| **Total** | **848,000** | **0** | **848,000** |

This is what the calculator conservatively models when the generation duration exceeds the cache lifetime.

## 3. Computational complexity

Let:

- `n` = number of pages
- `P` = initial prompt tokens
- `O` = output tokens per full page

With successful cache reuse:

```text
Total cache writes = P + (n − 1) × O

Total cache reads  = (n − 1) × P
                   + (n − 1)(n − 2) / 2 × O
```

| Resource | Successful caching | Complete cache misses |
|---|---|---|
| Output tokens | O(n) | O(n) |
| Cache write tokens | O(n) | O(n²) |
| Cache read tokens | O(n²) | Zero |
| Total input tokens | O(n²) | O(n²) |

**There is still quadratic growth in cumulative input consumption, even with perfect caching.** Fortunately, that growth is concentrated in the cheapest token category.

## 4. Financial implications

Using [GPT-6.3 Astra Standard pricing](https://developers.openai.com/api/docs/models/gpt-6.3-astra) and our four-page example:

| Scenario | Cache read cost | Cache write cost | Total input cost |
|---|---:|---:|---:|
| 30-minute cache, all hits | $0.3472 | $6.6000 | **$6.9472** |
| 30-minute cache, all misses | $0.0000 | $15.2800 | **$15.2800** |
| 12-hour cache, all hits | $0.3472 | $13.2000 | **$13.5472** |

The 30-minute cache read price is **25 times cheaper** than the corresponding cache write price.

## 5. Implications for our chaining algorithm

This reinforces the potential benefit of dynamically sizing pages to preserve cache eligibility.

We should evaluate three strategies before initiating a judgment:

1. **Shorter pages with 30-minute caching**, maximizing discounted cache reuse.
2. **Full-sized pages with 12-hour caching**, reducing expiration risk.
3. **Full-sized pages without caching**, avoiding unnecessary cache-write premiums when reuse is unlikely.

We can simulate all three and select whichever provides the greatest cumulative reasoning allowance within the available budget.

The objective would be to **maximize total affordable output tokens across the entire chain**, even when that means deliberately reducing individual page sizes.

# Chaining OpenAI Responses API Requests with `previous_response_id`

**You only send request 2's new input**, along with `previous_response_id`. OpenAI automatically reconstructs the previous conversation context.

## Request 1

```json
{
  "model": "gpt-6.3-astra",
  "input": "Review this 10,000-token source code..."
}
```

### Simplified response

```json
{
  "id": "resp_abc123",
  "output": ["...2,000 tokens of feedback..."]
}
```

## Request 2

```json
{
  "model": "gpt-6.3-astra",
  "previous_response_id": "resp_abc123",
  "input": "Now review this additional 9,000-token source code..."
}
```

## What actually happens

| Content | You send | Model receives |
|---|---:|---:|
| Request 1 input | — | 10,000 |
| Request 1 output | — | 2,000 |
| Request 2 input | 9,000 | 9,000 |
| **Total tokens** | **9,000** | **21,000** |

## What are you billed for?

You're billed for all 21,000 input tokens, subject to caching discounts.

The following breakdown assumes a successful cache hit and default caching.

| Content | Tokens | Billing category |
|---|---:|---|
| Request 1 input | 10,000 | Cache read |
| Request 1 output | 2,000 | Cache write |
| Request 2 input | 9,000 | Cache write |

This is a simplified example excluding reasoning tokens and message overhead.

**`previous_response_id` saves you from transmitting and managing conversation history yourself. It doesn't eliminate the token costs of that history.**

One important exception is that top-level `instructions` aren't carried forward automatically. You must resend them if you want them applied to subsequent requests.

[OpenAI Conversation State documentation](https://developers.openai.com/api/docs/guides/conversation-state)

# Context Limits and Optional Compaction for AI Funding Judgments in 1F91D

**I would expect compaction to be extremely unlikely for a conventional judgment involving two proposals**, even if both proposals reach the maximum permitted length.

I wouldn't assign a precise probability without running representative judgments. The calculations below show how much room the judge has to reach a decision.

## 1. Maximum context consumption

With [GPT-6.3 Astra](https://developers.openai.com/api/docs/models/gpt-6.3-astra) and a proposed limit of 64,000 tokens per proposal, the initial context looks like this.

| Component | Tokens |
|---|---:|
| System prompt | 2,000 |
| Judge instructions | 2,000 |
| Proposal A | 64,000 |
| Proposal B | 64,000 |
| **Initial input** | **132,000** |
| Context window | 1,050,000 |
| **Remaining capacity** | **918,000** |

That accommodates **seven complete 128,000-token output pages**, assuming all previous output is retained and ignoring additional tool results and continuation instructions.

| Request | Input tokens | Output tokens | Cumulative context |
|---|---:|---:|---:|
| 1 | 132,000 | 128,000 | 260,000 |
| 2 | 260,000 | 128,000 | 388,000 |
| 3 | 388,000 | 128,000 | 516,000 |
| 4 | 516,000 | 128,000 | 644,000 |
| 5 | 644,000 | 128,000 | 772,000 |
| 6 | 772,000 | 128,000 | 900,000 |
| 7 | 900,000 | 128,000 | 1,028,000 |
| 8 | 1,028,000 | — | Exceeds input limit |

The eighth request would exceed Astra's 922,000-token maximum input limit.

## 2. How much reasoning would a judgment realistically require?

OpenAI's [reasoning documentation](https://developers.openai.com/api/docs/guides/reasoning) describes reasoning consumption ranging from hundreds to tens of thousands of tokens depending on complexity.

The following figures are **illustrative planning estimates** for different types of judgments. We haven't measured them against representative proposal pairs yet.

| Judgment complexity | Estimated output tokens, including reasoning |
|---|---:|
| Straightforward proposal comparison | 5,000–15,000 |
| Detailed comparative evaluation | 15,000–40,000 |
| Complex technical feasibility assessment | 40,000–100,000 |
| Extensive independent research and verification | 100,000–250,000 |
| Exceptionally complicated investigation | 250,000–500,000 |
| Context exhaustion without tools | Approximately 900,000 |

Even a particularly demanding 250,000-token judgment would consume approximately **36% of the available context window**, including both maximum-length proposals and excluding tool results.

## 3. The financial constraint will probably come first

Using our previous $32 judgment budget, maximum-length proposals, successful 30-minute caching and no tools, the judge could afford the following requests at [GPT-6.3 Astra Standard pricing](https://developers.openai.com/api/docs/models/gpt-6.3-astra).

| Request | Output tokens | Request cost | Remaining budget |
|---|---:|---:|---:|
| 1 | 128,000 | $6.44 | $25.56 |
| 2 | 128,000 | $6.45 | $19.11 |
| 3 | 128,000 | $10.45 | $8.66 |
| 4 | 96,480 | $8.66 | $0.00 |
| **Total** | **480,480** | **$32.00** | |

At this point, the judge would have consumed 612,480 tokens, approximately **58% of the context window**.

## 4. What could realistically cause compaction?

I would be more concerned about tool usage than reasoning alone.

- Downloading and examining entire source code repositories.
- Reading dozens of research papers.
- Performing extensive independent web research.
- Executing simulations that produce large logs.
- Repeatedly reconsidering a decision without meaningful progress.

Tool results consume context independently of the model's output allowance.

## 5. Recommended compaction policy for 1F91D

**Design the judgment system to support compaction from the start, with a configuration toggle that defaults to off.** For example, the initial application configuration could use the following setting.

```json
{
  "compaction_enabled": false
}
```

With the toggle off, keep both original proposals in context throughout the judgment. With it on, enable [server-side compaction](https://developers.openai.com/api/docs/guides/compaction) at a configured token threshold. Test both settings before launch so that enabling compaction later requires only a configuration change.

Enforce three independent limits in either mode.

| Limit | Purpose |
|---|---|
| Financial budget | Prevent excessive expenditure |
| Execution deadline | Prevent indefinitely delayed settlements |
| Context budget | Ensure sufficient capacity to deliver a final judgment |

Reserve enough context for a final decision and instruct the judge to conclude when approaching any of these limits.

There is also a fairness consideration specific to 1F91D. Compaction could disproportionately discard evidence, qualifications or arguments from one proposal. Preserving both original proposals throughout the judgment makes the decision easier to evaluate and audit.

I would enable compaction in production only if measurements demonstrate a genuine need for it and tests show that the judge retains the evidence needed to assess both proposals fairly.

**My expectation is that most judgments will finish within a single 128,000-token output allowance, some will require a second or third request, and very few will approach context exhaustion.** That is a hypothesis worth validating with representative proposal pairs.

# Financial Budgets and Model Context Limits for AI Judgments in 1F91D

A **context budget** is the maximum amount of information the model can hold while processing a judgment, including both proposals, instructions, previous responses, reasoning and tool results.

The financial budget and context budget constrain different things.

| | Financial budget | Context budget |
|---|---|---|
| Measures | Dollars | Tokens |
| Limits | How much you can spend | How much information the model can process at once |
| Determined by | Your application | Model architecture |
| Example | $32 | 1,050,000 tokens |
| Exhausted when | You run out of money | You run out of context space |
| Replenished through | Additional funding | Compaction or removing context |

## 1. Can we exhaust the context before the financial budget?

Yes, particularly with tool usage.

Suppose a judge has a $100 execution budget.

| Context component | Tokens |
|---|---:|
| System and judge instructions | 4,000 |
| Proposal A | 64,000 |
| Proposal B | 64,000 |
| Research papers retrieved | 400,000 |
| Source code retrieved | 300,000 |
| Previous reasoning and outputs | 100,000 |
| **Total** | **932,000** |

The next request would exceed GPT-6.3 Astra's [922,000-token maximum input limit](https://developers.openai.com/api/docs/models/gpt-6.3-astra), potentially with substantial funding remaining.

## 2. Why caching makes this distinction important

Caching makes consuming large amounts of context relatively inexpensive.

At Astra's long-context pricing, the cost of processing 900,000 input tokens depends on how the API bills them.

| 900,000 input tokens | Cost |
|---|---:|
| Uncached input | $14.40 |
| Cache write (30 minutes) | $18.00 |
| Cache read | $0.72 |

All three scenarios occupy exactly the same amount of context.

## 3. Do we actually need a separate context budget in 1F91D?

**I don't think we need a separate configurable context budget.** The context budget in the preceding section refers to the model's capacity.

We already know the model's context limits. Our execution algorithm can enforce them automatically alongside the financial budget.

```text
remaining_context_tokens =
    model.context_window - current_input_tokens

max_output_tokens = min(
    model.max_output_tokens,
    remaining_context_tokens,
    affordable_output_tokens
)
```

Before each request, we would also verify that the input fits within the model's maximum input limit and account for any anticipated tool results.

## 4. What I would recommend

| Parameter | Source |
|---|---|
| `financial_budget` | Lobby configuration |
| `execution_deadline` | Application configuration |
| `context_window` | Model specification |
| `max_input_tokens` | Model specification |
| `max_output_tokens` | Model specification |
| `compaction_enabled` | Application configuration |
| `compaction_threshold` | Application configuration, if enabled |

The judgment engine should dynamically monitor context consumption and reserve enough capacity to produce a final decision.

**For 1F91D, I would treat context capacity as a technical constraint that the execution engine enforces automatically.** There is little reason to expose another budget parameter to lobby creators or contributors.

# OpenAI and Anthropic API Keys for Development and Testing

Both providers offer API keys for development, but **neither offers a dedicated free sandbox key** that lets you make unlimited test requests without incurring charges.

| Feature | OpenAI | Anthropic |
|---|---|---|
| Development API keys | ✅ | ✅ |
| Separate development and production environments | ✅ Projects | ✅ Workspaces |
| Custom spending limits | ✅ | ✅ |
| Free sandbox for testing | ❌ | ❌ |
| Discounted development pricing | ❌ | ❌ |

## Where to create keys

- **OpenAI** — [API Keys Dashboard](https://platform.openai.com/api-keys) · [Documentation](https://developers.openai.com/api/docs/guides/api-keys)
- **Anthropic** — [Claude Console](https://platform.claude.com/settings/keys) · [Documentation](https://platform.claude.com/docs/en/manage-claude/workspaces)

## How I'd approach development

To build an application without accumulating significant API costs, I'd use different testing strategies at each stage.

- **Local development** — Use mock API responses for free.
- **Integration testing** — Use inexpensive models with a dedicated development key and a small spending limit.
- **Production** — Use separate keys with independent usage monitoring.

Unlike Stripe's test-mode API keys, real model inference consumes computing resources and is billed even during development.
