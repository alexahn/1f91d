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

---

# BitGo Webhooks for Bitcoin Deposits, Payouts, and Reconciliation

Yes. **BitGo supports event-driven webhooks**, which should substantially reduce our Bitcoin API consumption.

See [BitGo's Webhooks Overview](https://developers.bitgo.com/docs/webhooks-overview).

## 1. Available webhook events

| Event | Trigger | Useful for 1F91D |
|---|---|---|
| `transfer` | Incoming or outgoing funds | Yes |
| `block` | New blockchain block | Yes |
| `pendingapproval` | Transaction awaiting approval | Yes |
| `transactionRemoved` | Transaction removed from the blockchain | Yes |
| `stuckTx` | Transaction becomes stuck | Yes |

The most important event for us is `transfer`.

## 2. Can we subscribe to all wallets?

**Yes, BitGo provides an organization-level transfer webhook.** This is particularly attractive given our architecture of creating two independent wallets per round.

[Create Organization Webhook](https://developers.bitgo.com/reference/v2organizationwebhookadd)

```http
POST /api/v2/organization/{organizationId}/webhook
```

An illustrative request:

```json
{
  "type": "transfer",
  "coin": "btc",
  "url": "https://api.example.com/webhooks/bitgo",
  "numConfirmations": 0,
  "listenToFailureStates": true
}
```

This requires organization-manager privileges. I would verify coverage of newly generated wallets on Bitcoin Testnet4 before relying on it.

Alternatively, BitGo supports [individual wallet webhooks](https://developers.bitgo.com/docs/webhooks-wallet).

## 3. Can we specify the number of confirmations?

Yes. BitGo supports the `numConfirmations` parameter.

| Value | Behavior for wallet transfer webhooks |
|---:|---|
| `0` | Notify when first observed and subsequently confirmed |
| `1` | Notify after one confirmation |
| `3` | Notify after three confirmations |
| `6` | Notify after six confirmations |

I would initially use `0` so we can immediately inform contributors that their payment has been detected. Our application would independently verify the required confirmation depth.

## 4. What happens if our server is unavailable?

BitGo automatically retries unsuccessful webhook deliveries up to seven additional times.

| Retry | Delay |
|---:|---:|
| 1 | 1 minute |
| 2 | 5 minutes |
| 3 | 10 minutes |
| 4 | 30 minutes |
| 5 | 60 minutes |
| 6 | 120 minutes |
| 7 | 240 minutes |

BitGo also supports HMAC-SHA256 webhook signatures for authentication and idempotency keys for duplicate handling. [Webhook delivery and security documentation](https://developers.bitgo.com/docs/webhooks-overview)

## 5. Another useful API for our architecture

BitGo provides an endpoint that retrieves **all transfers across all wallets in an enterprise for a specific blockchain block height**.

[Get transfers by block height](https://developers.bitgo.com/reference/v2listtransfers)

```http
GET /api/v2/btc/transfer?enterpriseId={id}&height={height}
```

This could make our reconciliation process considerably more efficient.

Instead of individually polling 2,000 wallets belonging to 1,000 active rounds, we could retrieve the relevant transfers for each new Bitcoin block, with pagination as necessary.

## 6. My recommendation for 1F91D

I would adopt the following architecture.

```text
             BitGo
               │
       ┌───────┴────────┐
       ▼                ▼
 Transfer webhook   Block webhook
       │                │
       ▼                ▼
 Detect payment    Reconcile transfers
       │                │
       └───────┬────────┘
               ▼
       Blockchain verification
               │
               ▼
       Update round state
```

We would retain a periodic background worker to recover missed notifications, verify transactions independently and handle blockchain reorganizations.

**This makes BitGo's 360-request-per-minute limit considerably less concerning for deposit monitoring.** Our API consumption could scale primarily with transaction activity and new blocks, largely independently of the number of wallets awaiting contributions.
