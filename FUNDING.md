# Decoupling Contributor Identity from Round Funding

I think **decoupling contributor identity from payment is a good architectural direction for 1F91D.** I would make each contributor receive a unique deposit address per round and let the payment provider determine whether that requires a separate wallet.

## 1. Current architecture

```text
Alice (identity A)
  └── Verified wallet A ──┐
                           ├──► Round wallet
Bob (identity B)           │
  └── Verified wallet B ──┘
```

Attribution depends on the sending address.

## 2. Proposed architecture

```text
Alice (identity A)
  ├── Personal wallet ───┐
  ├── Exchange wallet ───┼──► Round 101 / Seat 1 address
  └── Business wallet ───┘

Bob (identity B)
  ├── Personal wallet ───┐
  └── Exchange wallet ───┴──► Round 101 / Seat 2 address
```

Attribution depends on the receiving address.

## 3. Comparison

| Capability | Current | Proposed |
|---|---|---|
| Pay from any supported wallet | No | Yes |
| Pay from an exchange | Generally no | Yes, subject to transfer compatibility |
| Change funding wallet after authorization | No | Yes |
| Third-party sponsorship | No, except Bitcoin | Yes |
| Require source ownership proof | Yes, except Bitcoin | No |
| Consistent attribution across networks | No | Yes |
| Establish control of the funding source | Yes, except Bitcoin | No |
| Settlement complexity | Lower | Potentially higher |

## 4. What becomes simpler

We could remove several requirements from `payment_instructions`.

- `source_address`
- `source_proof`
- `source_token_account`
- Source ownership verification
- Source address uniqueness
- Sender matching during deposit attribution

We would still record actual sender information in `finalized_transfers` where available.

Each contributor would explicitly authorize their deposit, refund and award addresses.

## 5. What becomes more complicated

**Settlement.** If two separate wallets each receive 25 USDC, the service must distribute a 48.50 USDC award and 1.50 USDC fee across those balances. This requires consolidation or multiple outgoing transfers, with additional operational complexity and potentially higher fees.

**Refunds.** If someone else funds Alice's seat and the round is cancelled, the refund goes to Alice's explicitly authorized refund address. That policy must be clear to anyone funding a seat.

**Independent participation.** One person could fund both seats. The system would establish two distinct consenting contributors, but could no longer establish two distinct funding sources.

**Partial deposits.** Allowing payment from any wallet is separate from allowing multiple payments toward one contribution. I would initially retain the existing requirement of one exact deposit per seat.

## 6. My recommendation

I would adopt the following model.

```text
Round
├── Seat 1
│   ├── Contributor identity
│   ├── Unique deposit address
│   ├── Refund address
│   └── Award address
└── Seat 2
    ├── Contributor identity
    ├── Unique deposit address
    ├── Refund address
    └── Award address
```

| Responsibility | Determines |
|---|---|
| Signing identity | Who participates |
| Deposit address | Which seat gets credited |
| Funding wallet | Who supplies the funds |
| Refund address | Where refunds go |
| Award address | Where winnings go |

Bitcoin already follows essentially this attribution model.

I would extend it across all supported networks, assuming independent funding sources aren't a fundamental requirement of 1F91D.

**The architectural invariant should be one unique deposit address per contributor per round.** The number of underlying wallets should be an implementation detail of the network and provider adapter.
