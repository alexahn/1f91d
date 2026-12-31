# Account-Wide Transaction Webhooks for Circle Wallets

Yes. **Circle provides account-wide transaction webhooks for developer-controlled wallets.** We can register a single webhook subscription to receive transaction notifications across our Circle wallets.

We do not need to register a webhook for every wallet, wallet set, round or contributor.

## 1. Creating a webhook subscription

Circle provides the [Create a notification subscription API](https://developers.circle.com/api-reference/wallets/common/create-subscription).

```http
POST https://api.circle.com/v2/notifications/subscriptions
```

```json
{
  "endpoint": "https://api.1f91d.com/webhooks/circle",
  "notificationTypes": [
    "transactions.*"
  ]
}
```

The subscription is configured by notification type. There is no wallet ID, wallet set ID or blockchain parameter required.

| Notification type | Purpose |
|---|---|
| `transactions.inbound` | Incoming deposits |
| `transactions.outbound` | Outgoing transactions |
| `transactions.*` | Both incoming and outgoing transactions |

Newly provisioned wallets would fall under the existing subscription.

## 2. What does a webhook notification look like?

For example, suppose a contributor deposits 5 USDC into their assigned round wallet on Base.

A simplified [inbound transaction notification](https://developers.circle.com/api-reference/wallets/common/transactions-inbound) would look like this.

```json
{
  "subscriptionId": "subscription-uuid",
  "notificationId": "notification-uuid",
  "notificationType": "transactions.inbound",
  "notification": {
    "id": "transaction-uuid",
    "walletId": "wallet-uuid",
    "blockchain": "BASE",
    "tokenId": "token-uuid",
    "amounts": ["5"],
    "sourceAddress": "0xContributor",
    "destinationAddress": "0xRoundWallet",
    "txHash": "0xTransactionHash",
    "state": "COMPLETE"
  }
}
```

Importantly, Circle supplies the `walletId`, which we can use to identify the corresponding wallet in our database.

## 3. How this fits our architecture

Our existing schema in `ARCHITECTURE4.md` already supports this lookup.

```text
          Circle Webhook
                 │
                 ▼
       notification.walletId
                 │
                 ▼
  wallet_provisioning.provider_ref
                 │
                 ▼
              wallets
                 │
       ┌─────────┼──────────┐
       │         │          │
       ▼         ▼          ▼
     Round    Judge      Treasury
     Wallet   Subscription Wallet
              Wallet
```

A single webhook endpoint could handle all of these operations.

| Operation | Notification |
|---|---|
| Contributor funding | Inbound |
| Judge subscription payment | Inbound |
| Contributor award | Outbound |
| Contributor refund | Outbound |
| Judge compensation | Outbound |
| Maintenance fee collection | Inbound and outbound between managed wallets |
| Treasury exchange transactions | Outbound |

## 4. Could this eliminate polling?

It could significantly reduce polling.

Currently, our architecture describes workers periodically scanning collecting rounds and checking both contributor wallets.

Consider 10,000 simultaneous collecting rounds, assuming one API request per wallet.

| Polling interval | Requests per hour |
|---|---:|
| 5 seconds | 14,400,000 |
| 30 seconds | 2,400,000 |
| 1 minute | 1,200,000 |
| 5 minutes | 240,000 |
| 1 hour | 20,000 |

With webhooks, transaction detection becomes event-driven.

```text
Contributor sends funds
          │
          ▼
Circle detects transaction
          │
          ▼
Circle sends webhook
          │
          ▼
Verify webhook signature
          │
          ▼
Queue transaction verification
          │
          ▼
Verify transaction and finality
          │
          ▼
Update round funding status
```

I would retain periodic reconciliation as a recovery mechanism for missed notifications, provider outages and inconsistent transaction states.

Circle documents [at-least-once delivery and potentially out-of-order notifications](https://developers.circle.com/api-reference/webhooks), so our processing must be idempotent.

## 5. Webhook security

Circle provides [cryptographically signed webhook notifications](https://developers.circle.com/api-reference/verify-webhook-signatures) using two HTTP headers.

```http
X-Circle-Signature
X-Circle-Key-Id
```

We can retrieve and cache Circle's public verification keys.

Our webhook handler should:

1. Verify Circle's signature.
2. Validate the subscription and environment.
3. Deduplicate using `notificationId`.
4. Persist the notification and enqueue verification.
5. Return HTTP `200`.
6. Independently verify the transaction before crediting funds.

We would maintain separate development and production webhook subscriptions.

## 6. My recommendation

I would update our architecture to make **webhooks the primary transaction discovery mechanism**, with periodic reconciliation as a fallback.

| Responsibility | Mechanism |
|---|---|
| Transaction discovery | Account-wide Circle webhook |
| Transaction authentication | Circle webhook signature |
| Wallet identification | Existing provider wallet mapping |
| Transaction verification | Provider API and blockchain evidence |
| Missed transaction recovery | Periodic reconciliation |
| Transaction deduplication | Database uniqueness constraints |

This is particularly beneficial given our decision to provision two independent wallets per round. We can create millions of wallets without needing to manage millions of webhook subscriptions.

We would still need to verify notification coverage for each supported network and token type during asset registration. Bitcoin would continue to use BitGo's separate notification infrastructure.

---

# Circle Webhook Acknowledgments, Retries, and Recovery After Server Outages

Yes. **Circle automatically retries failed webhook deliveries**, including when our servers are unavailable during a reboot.

## 1. How acknowledgment works

Circle expects our webhook endpoint to return an HTTP `2xx` status code to acknowledge successful receipt.

| Server response | Circle behavior |
|---|---|
| `200 OK` | Acknowledged |
| `204 No Content` | Acknowledged |
| `500 Internal Server Error` | Retry |
| `503 Service Unavailable` | Retry |
| Connection refused | Retry |
| Connection timeout | Retry |
| Server offline | Retry |

Circle documents this in its [webhook endpoint guide](https://developers.circle.com/api-reference/webhook-endpoints).

## 2. How long does Circle retry?

Circle documents [at-least-once delivery](https://developers.circle.com/api-reference/webhooks) for its webhooks.

However, I couldn't find a published retry interval, maximum attempt count or expiration period specifically for Circle Wallets. I wouldn't assume retries continue indefinitely.

Circle also supports manually resending notifications through the Webhook Logs section of the Circle Console.

## 3. When should we acknowledge a webhook?

I would acknowledge a webhook **immediately after successfully persisting it to PostgreSQL.**

```text
Circle sends webhook
         │
         ▼
Verify signature
         │
         ▼
Insert notification into PostgreSQL
         │
         ▼
Commit transaction
         │
         ▼
Return HTTP 200
         │
         ▼
Worker processes notification asynchronously
```

This protects us against several failure scenarios.

| Failure scenario | Recovery |
|---|---|
| Server rebooting during delivery | Circle retries |
| PostgreSQL unavailable | Return `503`, Circle retries |
| Server crashes before database commit | Circle retries |
| Server crashes after commit but before acknowledgment | Circle retries, database deduplicates |
| Server crashes after acknowledgment | Worker resumes from PostgreSQL |
| Circle exhausts its retries | Periodic reconciliation discovers transaction |

## 4. Handling duplicate notifications

Circle provides a `notificationId` that remains consistent across retries.

We could introduce a generic `webhook_notifications` table with a uniqueness constraint.

```sql
UNIQUE (provider_id, notification_id)
```

This would allow us to safely accept duplicate deliveries using `ON CONFLICT DO NOTHING`.

We would separately enforce transaction-level uniqueness because multiple distinct notifications can describe the same blockchain transaction as it progresses through its lifecycle.

## 5. What happens if a contribution deadline expires during a reboot?

Our existing architecture already accounts for this.

Suppose the following occurs.

| Time | Event |
|---|---|
| 12:00:00 | Server begins rebooting |
| 12:00:15 | Contributor's transaction is included on-chain |
| 12:00:16 | Circle webhook delivery fails |
| 12:00:30 | Contribution deadline expires |
| 12:01:00 | Server comes back online |
| 12:01:15 | Circle redelivers notification |

The contribution would still qualify, assuming all other verification requirements pass.

Our [deposit attribution and refund rules](ARCHITECTURE4.md#deposit-attribution-and-refunds) determine eligibility using blockchain evidence and require complete scans through the contribution deadline before cancellation or refund.

The webhook delivery time has no bearing on contribution eligibility.

## 6. My recommendation

I would implement three layers of reliability.

| Layer | Responsibility |
|---|---|
| Circle automatic retries | Temporary server and network outages |
| PostgreSQL-backed notification queue | Application crashes and processing failures |
| Periodic blockchain reconciliation | Missing notifications and prolonged outages |

This would allow us to reboot servers, perform deployments and conduct database maintenance without depending on continuous webhook availability. It would also substantially reduce the need for frequent wallet polling.
