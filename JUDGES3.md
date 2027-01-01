# A Separate Internal Judge for Each AI Model Version

Yes. I would favor **creating a distinct internal judge for each model version**.

The current architecture treats the judge as a persistent identity whose underlying model can change. That makes sense operationally, but I think contributors will care considerably more about the model they're choosing.

## Why separate judges make sense

| Consideration | Shared judge across models | Separate judge per model |
|---|---|---|
| Select older models | Requires additional functionality | Supported naturally |
| Reputation | Combined across models | Specific to each model |
| Decision history | Mixes different models | Consistent model identity |
| Model comparisons | Requires filtering by configuration | Direct comparison |
| Retirement | Requires configuration management | Mark judge unavailable |
| Implementation | Versioned configurations | Simpler immutable identities |

Reputation is particularly important. A new model could have substantially different judgment characteristics from its predecessor. It seems inappropriate for it to automatically inherit the predecessor's reputation.

## How I would structure it

Move the following fields directly into `judges` and make them immutable for internal judges.

```sql
ai_provider    text,
model_id       text,
prompt_version text
```

Each internal judge would have its own:

- Signing key pair
- AI provider and exact model ID
- Prompt version
- Public profile
- Decision history and statistics
- Availability and suspension settings

We could then eliminate `internal_judge_configs`, its revision history and `lobbies.internal_judge_config_id`. The judge's existing signing identity would uniquely identify its configuration.

## What about prompt changes?

I would go one step further and define an internal judge by the combination of **AI provider, model ID and judging instructions**.

Two judges using the same model but different instructions could exhibit substantially different behavior. Contributors might reasonably want to choose between them.

A material change to judging instructions would therefore create a new judge as well.

## What happens to older judges?

Keep them available for selection as long as the underlying provider supports the exact model and operating it remains feasible.

When a model is discontinued:

- Set `available = false`.
- Preserve its profile, statistics and historical decisions.
- Prevent new assignments.
- Resolve existing obligations under their original agreements.
- Never silently substitute another model.

We should also prefer immutable, versioned provider model identifiers wherever available. A floating model alias could undermine the entire identity guarantee.

## My recommendation

**Treat each internal judge as an immutable judging configuration with its own identity and reputation.**

This simplifies the schema, gives contributors more meaningful choices and makes historical performance easier to interpret. It would also allow 1F91D to develop a particularly interesting feature over time — a public directory where contributors can compare the actual judging histories of different AI models.

# Setting Judge Compensation at Lobby Creation

## Problem statement

1F91D currently allocates 2% of each successful round's pool to the judge. The cost of evaluating two proposals depends on their length, the model and its output, the tools it uses, and the number of requests it needs to reach a decision. Two detailed proposals competing for a small award can cost more to evaluate than two short proposals competing for a large one.

When a lobby opens, the second proposal may still be unknown. Even after both contributors join, actual output length and tool usage remain uncertain. How can contributors agree on their potential award before funding while giving judges enough information to decide whether they can afford to take the assignment?

**I recommend letting the lobby creator set a `judge_budget` and letting each judge publish a minimum acceptable budget.** The budget is the total compensation offered for a successful judgment. Both contributors sign that amount before funding.

## Comparing the two approaches

A judge could publish a mathematical expression for its fee. For example, with a pool denominated in USDC and illustrative rates of 8 USDC per million input tokens and 40 USDC per million output tokens, a judge could charge for both proposals, the full output allowance and 2% of the pool.

```text
(proposal_1_token_count + proposal_2_token_count) / 1000000 * 8
+ max_output_tokens / 1000000 * 40
+ total_pool_value * 0.02
```

| Consideration | Judge-defined expression | Lobby-defined budget |
|---|---|---|
| Predictable payout at lobby creation | Depends on which inputs are known | Exact amount known |
| Variable proposal lengths | Can price each input directly | Requires an eligibility check |
| Unpredictable tool usage | Requires estimates or limits | Fixed compensation caps the pool's exposure |
| Multiple chained AI requests | Requires additional pricing rules | Judge manages the available funds |
| Human judges | Supported | Supported |
| Implementation complexity | Higher | Lower |
| Contributor control over spending | Limited by the formula | Direct |
| New AI billing models | May require new variables | Judge can update its own cost estimates |

The main drawback of expressions is that 1F91D would have to maintain a pricing language. Each new billing mechanism could require new variables, functions and validation rules. The service would also need deterministic arithmetic, versioned expressions and limits on the work required to evaluate a formula.

## How the lobby budget affects the award

Let the lobby creator choose the judge's total compensation independently of the contribution amount. With a 100 USDC pool and the existing 3% maintenance fee, contributors could choose among offers like these.

| Allocation in USDC | Economy | Standard | Premium |
|---|---:|---:|---:|
| Contribution per seat | 50 | 50 | 50 |
| Total pool | 100 | 100 | 100 |
| Maintenance | 3 | 3 | 3 |
| Judge budget | 1 | 5 | 15 |
| **Winner receives** | **96** | **92** | **82** |

These are gross allocations before any applicable network cost deductions. Contributors can see exactly how much of their potential award they would give up to fund a more extensive review.

## How judges determine eligibility

An AI judge could publish a small set of requirements.

```json
{
  "minimum_budget_usd": 1.00,
  "maximum_input_tokens": 200000,
  "minimum_output_tokens": 4000,
  "supports_tools": true
}
```

When the second contributor joins, both proposal revisions are known. Check whether the selected judge can process both proposals and still afford its minimum output allowance within the offered budget. If the budget is insufficient, reject the match before either contributor commits funds.

An external judge can apply its own pricing logic privately and accept or decline the offered compensation. This lets judges account for their individual costs without requiring 1F91D to implement every pricing model.

## Judge compensation and execution cost

Suppose an internal AI judge receives a 5 USDC allocation. For this example, assume 1 USDC is worth $1.

| Item | Amount |
|---|---:|
| Judge compensation | $5.00 |
| Input tokens | $0.80 |
| Output tokens | $1.20 |
| Tool calls | $0.35 |
| **Remaining gross margin** | **$2.65** |

Pay the agreed 5 USDC for a successful judgment regardless of the actual execution cost. The judge bears the execution risk and keeps any savings. For an internal judge, the platform bears that risk and can enforce a separate [execution spending ceiling across model requests and tool calls](./AI.md#enforcing-a-spending-limit-across-chained-ai-judgments-and-tool-calls).

Both contributors sign the exact judge compensation before funding. If the judge exhausts its execution budget, the agreed payout cannot increase. If no valid decision arrives by the deadline, the existing refund policy applies and the judge earns nothing.

## What happens to the 2% judge fee?

Keep **2% of the pool as the suggested default**, subject to the selected judge's minimum. The chosen `judge_budget` replaces the current mandatory 2% allocation. There is no additional percentage fee on top of it.

A $100,000 pool may require the same work as a $100 pool. Conversely, two detailed proposals competing for a small award may require substantial research. Let contributors decide how much that review is worth to them and let judges decide whether they can provide it profitably.

# Judge Payouts: Fixed Compensation, Capped Reimbursement, and a Hybrid Model

Under the [fixed compensation proposal](#setting-judge-compensation-at-lobby-creation), both contributors agree to pay the full `judge_budget` for a successful judgment. The judge signs the decision without reporting expenses. The agreed fee determines the payout.

With **capped reimbursement**, the judge includes the amount spent in the signed decision. The server checks that the claim falls within the agreed budget, and the winner receives any unused balance.

## Who keeps the unused budget?

Suppose the pool contains 100 USDC, the maintenance fee is 3 USDC, the judge budget is 5 USDC, and the judgment costs 3.50 USDC.

| Amount in USDC | Fixed compensation | Capped reimbursement |
|---|---:|---:|
| Judge budget | 5.00 | 5.00 |
| Actual judging cost | 3.50 | 3.50 |
| Judge payout | 5.00 | 3.50 |
| Judge gross margin | 1.50 | 0.00 |
| **Winner receives** | **92.00** | **93.50** |

## How the judge signs an expense claim

Under capped reimbursement, the judge signs the requested amount alongside the winner and explanation. In this abbreviated `decide` command, `3500000` represents 3.50 USDC in base units.

```json
{
  "action": "decide",
  "round_id": "...",
  "winning_seat": 1,
  "explanation": "...",
  "judge_fee_units": "3500000"
}
```

The server checks the signed claim against the budget both contributors authorized for the round.

```text
0 <= judge_fee_units <= judge_budget_units
```

## What the signature establishes

The signature establishes who made the claim and how much they claimed. It cannot establish how much the judge actually spent. An external judge could claim the entire budget on every decision. A judge reporting expenses at cost would earn no margin for operating the service.

## A hybrid model with a base fee and capped expenses

The hybrid model separates compensation into two components.

- **`judge_base_fee`** pays the judge for a successful decision. It could retain the existing 2% of the pool.
- **`judge_budget`** caps reimbursable execution expenses. In this model, the base fee is additional to the budget.

The judge signs the reported expenses alongside the decision. The server applies the following rules.

```text
0 <= reported_expenses <= judge_budget
judge_payout = judge_base_fee + reported_expenses
```

This model could work well for internal AI judges because the platform can independently track provider usage and expenses. For external judges, I would keep fixed compensation unless we establish a reliable way to verify their expenses.

# A Base Fee and Capped Expenses for All Judges

I recommend adopting the hybrid payout model for **both internal and external judges**. This revises my earlier recommendation to keep external judges on fixed compensation. A judge who charges a flat fee can set `judge_budget` to zero, so the same model supports fixed payouts and expense reimbursement.

## Preserving the maximum payout

To keep the same maximum payout when converting an existing fixed fee, divide it between the base fee and the execution budget.

```text
judge_base_fee + judge_budget = previous_fixed_payout
```

Suppose contributors were willing to pay a judge $5. They could instead agree to a $2 base fee and a $3 execution budget.

| Reported expenses | Fixed payout | Hybrid payout | Winner saves |
|---|---:|---:|---:|
| $0.00 | $5.00 | $2.00 | $3.00 |
| $0.50 | $5.00 | $2.50 | $2.50 |
| $1.00 | $5.00 | $3.00 | $2.00 |
| $2.00 | $5.00 | $4.00 | $1.00 |
| $3.00 | $5.00 | $5.00 | $0.00 |

For an equivalent judgment, the winner receives at least as much under the hybrid model. Every dollar of unused budget increases the winner's award by one dollar.

## One mechanism supports several business models

| Judge type | Base fee | Budget |
|---|---:|---:|
| Volunteer judge | $0 | $0 |
| Human judge charging a flat fee | $50 | $0 |
| AI judge operating at cost | $0 | $5 |
| Commercial AI judge | $2 | $5 |
| Premium research judge | $20 | $100 |

All five scenarios can use the same schema, API and settlement logic.

## Expense claims by external judges

An external judge could claim the entire budget on every decision. With the same maximum payout, that costs contributors exactly what they would have paid under the fixed arrangement. The cap limits their financial exposure even when they cannot independently verify the judge's expenses.

To help contributors compare judges, we could publish the following statistics on each judge's profile.

- Average budget utilization
- Median budget utilization
- Percentage of judgments exhausting the budget
- Average actual compensation
- Average savings relative to the maximum payout

External judges report their own expenses. These statistics show claiming patterns and cannot establish how much a judge actually spent.

## Trade-offs

A fixed payout gives judges an incentive to minimize expenses because they keep the savings. Reimbursement weakens that incentive. The hybrid model also adds some settlement complexity, and the winner's exact gross award remains unknown until judgment.

I would accept those trade-offs for the flexibility to support both arrangements under the same rules.

## Recommended fields and settlement rules

| Field | Purpose |
|---|---|
| `judge_base_fee` | Guaranteed compensation upon successful judgment |
| `judge_budget` | Maximum reimbursable execution expenses |
| `judge_expenses` | Expenses the judge declares in the signed decision |

For a successful judgment, the server validates the expense claim and calculates the gross payouts before any applicable network cost deductions.

```text
0 <= judge_expenses <= judge_budget

judge_payout = judge_base_fee + judge_expenses

winner_payout = total_pool - maintenance_fee - judge_payout
```

Before funding, both contributors authorize the maximum judge payout and can calculate the minimum gross award available to the winner. **A fixed payout is the special case where `judge_budget = 0`.**
