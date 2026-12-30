-- PostgreSQL, ARCHITECTURE4.md. Diagnostic only. No eligibility writes.
-- Mainnet EVM rounds opened in the past 30 days that have settled or refunded.
-- One observation per round. Sum all reconciled charges attached to each
-- submission, including charged retries. Keep refund costs separate.
-- A missing or unreconciled submission makes the round incomplete.
-- The report cannot detect wholly unrecorded charges. Reconcile invoices.
-- Budget setup, top-ups, conversion and any other unlinked costs separately.
WITH per_round AS (
    SELECT n.identifier, a.id AS asset_id, a.symbol, a.token_address,
           r.route_policy_id, d.share_units, r.state, r.id,
           count(DISTINCT s.purpose) FILTER (WHERE s.purpose IN
               ('consolidate','award','maintenance_fee','judge_fee')) AS award_legs,
           count(DISTINCT s.purpose) FILTER (WHERE s.purpose = 'refund') AS refund_legs,
           bool_and(s.state = 'verified' AND e.status = 'reconciled'
                    AND e.total_usd IS NOT NULL AND e.network_id = a.network_id
                    AND e.id IS NOT NULL) AS costs_known,
           sum(e.total_usd) AS payment_usd,
           CASE WHEN count(e.gas_used) = count(*) THEN sum(e.gas_used) END AS gas
    FROM rounds r
    JOIN assets a ON a.id = r.asset_id
    JOIN networks n ON n.id = a.network_id
    JOIN denomination_eligibility d ON d.id = r.collection_assessment_id
    LEFT JOIN payment_submissions s ON s.round_id = r.id
    LEFT JOIN transaction_expenses e ON e.submission_id = s.id
    WHERE n.environment = 'mainnet' AND n.family = 'evm'
      AND r.collect_from >= current_timestamp - interval '30 days'
      AND r.collect_from <= current_timestamp
      AND r.state IN ('completed','refunded') AND r.settlement_method = 'consolidate'
    GROUP BY n.identifier, a.id, a.symbol, a.token_address, a.network_id,
             r.route_policy_id, d.share_units, r.state, r.id
), samples AS (
    SELECT *, costs_known AND
        CASE WHEN state = 'completed' THEN award_legs = 4 AND refund_legs = 0
             ELSE refund_legs = 1 AND award_legs = 0 END AS ready
    FROM per_round
)
SELECT identifier, asset_id, symbol, token_address, route_policy_id, share_units, state,
       count(*) AS rounds_seen,
       count(*) FILTER (WHERE ready) AS priced_rounds,
       count(*) FILTER (WHERE ready IS NOT TRUE) AS incomplete_rounds,
       count(gas) FILTER (WHERE ready) AS gas_samples,
       avg(gas) FILTER (WHERE ready) AS mean_gas_per_round,
       avg(payment_usd) FILTER (WHERE ready) AS mean_payment_usd,
       percentile_disc(0.95) WITHIN GROUP (ORDER BY payment_usd)
           FILTER (WHERE ready) AS p95_payment_usd,
       max(payment_usd) FILTER (WHERE ready) AS max_payment_usd
FROM samples
GROUP BY identifier, asset_id, symbol, token_address, route_policy_id, share_units, state
ORDER BY identifier, asset_id, route_policy_id, share_units, state;
