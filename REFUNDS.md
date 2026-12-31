# Round refunds for cancellations and missed judging deadlines

## Proposed policy

Every deposit needs a resolution, even if the round never opens for collection. If a round is cancelled for any reason, return all amounts received for that round. If both contributors fund their seats and the judge fails to deliver a valid decision by `decide_by`, refund both contributors. Charge no maintenance or judge fee on refunds.

This proposal extends the [current refund rules](ARCHITECTURE4.md#deposit-attribution-and-refunds) to cover early deposits and two-seat refunds.

| Scenario | Action | Refunds |
|---|---|---:|
| Round cancelled without deposits | Close the round | 0 |
| One seat receives funds before authorization and the round is cancelled | Return that seat’s funds | 1 |
| Both seats receive funds before authorization and the round is cancelled | Return both seats’ funds | 2 |
| Only one seat is funded at the collection cutoff | Confirm both scans have reached the cutoff and refund the funded seat | 1 |
| Both seats are funded and the judge never starts judging | Refund both seats at the decision deadline | 2 |
| Judging starts but no valid decision arrives by the deadline | Refund both seats | 2 |
| The judge delivers a valid decision on time | Settle the award and fees | 0 |
| Funds arrive after cancellation | Return the late deposit without reopening the round | As needed |

Include partial payments, overpayments and duplicate transfers in the refund policy. Verify the asset, amount and destination before sending funds. Track each transfer separately to prevent duplicate refunds.

## Refund instructions and safeguards

Contributors sign [payment preferences](ARCHITECTURE4.md#signed-mutation-fields) before they authorize the round. Extend that signed instruction to cover refunds even if the round never receives both authorizations.

- Return funds directly from each seat’s collection wallet to its signed refund destination. A sponsor or exchange may have sent the funds.
- If the destination or transfer cannot be verified, keep the funds pending reconciliation. Never infer the refund address from the sender.
- Continue monitoring retired wallets for late deposits. Record each refund until its transfer is confirmed.
- Resolve a judge’s decision and a timeout under the same round lock. Only one outcome can commit. Once an award is committed, recover any interrupted settlement and block a conflicting refund.
- On account networks, return the full amount. Apply [Bitcoin miner fee deductions](ARCHITECTURE4.md#bitcoin-miner-fees) only when covered by the signed refund terms.

## Settlement and refund costs

A successful [Circle settlement with batching](ARCHITECTURE4.md#circle-payout-batch) uses **one payout batch and two platform submissions in total**.

1. **Consolidate.** Wallet B transfers its contribution to wallet A.
2. **Pay out.** After consolidation is final, wallet A submits one atomic batch containing the winner’s award, the maintenance fee and the judge fee.

The counts below exclude contributor deposits, gas provisioning and retries.

| Circle outcome | Consolidations | Payout batches | Individual payouts or refunds | Total platform submissions |
|---|---:|---:|---:|---:|
| Successful settlement with batching | 1 | 1 | 0 | 2 |
| Successful settlement with separate payouts | 1 | 0 | 3 | 4 |
| One-seat refund | 0 | 0 | 1 | 1 |
| Two-seat refund | 0 | 0 | 2 | 2 |

The [gas service](SERVICES.md#5-gas-service) should estimate successful settlements, one-seat refunds and two-seat refunds separately. Keep different settlement methods separate within those estimates. [Reserve capacity](ARCHITECTURE4.md#reserve-before-spending) for the most expensive applicable outcome, with additional capacity for exceptional refunds and retries.
