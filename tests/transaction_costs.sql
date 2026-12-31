-- Run after installing ARCHITECTURE5.md in a disposable database.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $$
DECLARE
    result record;
    case_row record;
    invalid numeric[];
BEGIN
    -- Units are cents here. Each seat deposited 500, so M = 30 and J = 20.
    -- A null carry on a payout means B's consolidation was skipped.
    FOR case_row IN SELECT * FROM (VALUES
        ('refund',      3.99, NULL, 500,   0,  0,    0),
        ('refund',      4.00, NULL, 500,   0,  0,    0),
        ('refund',      4.01, NULL, 499,   0,  0,    1),
        ('refund',      8.99, NULL,   1,   0,  0,  499),
        ('refund',      9.00, NULL,   0,   0,  0,  500),
        ('refund',     20.00, NULL,   0,   0,  0,  500),
        ('consolidate', 5.00, NULL, 500,   0,  0,    0),
        ('consolidate', 9.00, NULL,   0,   0,  0,  500),
        ('payout',      4.00,    0, 950,  30, 20,    0),
        ('payout',      6.00,  100, 650, 330, 20,    0),
        ('payout',     12.50,  100,   0,   0,  0, 1000),
        ('payout',      5.00, NULL, 350, 130, 20,    0),
        ('payout',      8.49, NULL,   1, 479, 20,    0),
        ('payout',      8.50, NULL,   0,   0,  0,  500),
        ('payout',     30.00, NULL,   0,   0,  0,  500)
    ) AS cases(step, fee, carry, recipient, treasury, judge, retained)
    LOOP
        SELECT * INTO STRICT result FROM settlement_amounts(
            case_row.step, 500, 1, 2, ARRAY[case_row.fee], case_row.carry);
        ASSERT (result.send_units, result.treasury_units, result.judge_units, result.retained_units)
             = (case_row.recipient, case_row.treasury, case_row.judge, case_row.retained),
            format('unexpected result %s for %s', result, case_row);
    END LOOP;

    -- A $1 excess at $3 per token rounds up to 333,334 millionths.
    SELECT * INTO STRICT result FROM settlement_amounts('refund',1000000,3,6,ARRAY[5]);
    ASSERT result.excess_units = 333334 AND result.send_units = 666666;
    SELECT * INTO STRICT result FROM settlement_amounts('consolidate',500,1,2,ARRAY[5]);
    ASSERT result.excess_units = 100 AND result.send_units = 500;
    -- Three distinct transactions get three independent allowances.
    SELECT * INTO STRICT result FROM settlement_amounts('payout',500,1,2,ARRAY[6,1,5],100);
    ASSERT result.excess_units = 300 AND result.send_units = 550 AND result.treasury_units = 430;
    SELECT * INTO STRICT result FROM settlement_amounts('refund',10^30::numeric,1,18,
        ARRAY[5.00000000000000000001]);
    ASSERT result.excess_units = 1000000000000000001;

    -- Feed the consolidation result into the payout and reconcile both wallets.
    -- A skipped share is retained once, and never incurs an outgoing fee.
    FOR case_row IN
        SELECT c.retained_units AS in_b, p.*
        FROM unnest(ARRAY[0,4,5,8.99,9,25]) AS c_fee
        CROSS JOIN unnest(ARRAY[0,4,5,8.49,8.50,12.50,25]) AS p_fee
        CROSS JOIN LATERAL settlement_amounts('consolidate',500,1,2,ARRAY[c_fee]) c
        CROSS JOIN LATERAL settlement_amounts('payout',500,1,2,ARRAY[p_fee],
            CASE WHEN c.send_units > 0 THEN c.excess_units END) p
    LOOP
        ASSERT case_row.in_b + case_row.retained_units + case_row.send_units
             + case_row.treasury_units + case_row.judge_units = 1000;
        IF case_row.send_units > 0 THEN
            ASSERT case_row.judge_units = 20 AND case_row.treasury_units >= 30;
        ELSE
            ASSERT case_row.in_b + case_row.retained_units = 1000;
        END IF;
    END LOOP;

    FOREACH invalid SLICE 1 IN ARRAY ARRAY[[-1::numeric],[NULL::numeric],['NaN'::numeric],['Infinity'::numeric]]
    LOOP
        BEGIN
            PERFORM settlement_amounts('refund',500,1,2,invalid);
            ASSERT false, 'accepted invalid estimate';
        EXCEPTION WHEN raise_exception THEN NULL;
        END;
    END LOOP;
END $$;

-- Exercise the settlement guards and cache without provider or wallet fixtures.
CREATE TEMP TABLE rounds AS SELECT * FROM rounds WITH NO DATA;
ALTER TABLE rounds
    ALTER COLUMN finalized SET DEFAULT false,
    ALTER COLUMN state_entered_at SET DEFAULT clock_timestamp(),
    ALTER COLUMN finalization_timeout_seconds SET DEFAULT 86400,
    ALTER COLUMN finalization_interval_seconds SET DEFAULT 60,
    ALTER COLUMN finalization_max_exponent SET DEFAULT 16,
    ALTER COLUMN finalization_generation SET DEFAULT 0;
CREATE TEMP TABLE deposits AS SELECT * FROM deposits WITH NO DATA;
CREATE TEMP TABLE payouts AS SELECT * FROM payouts WITH NO DATA;
CREATE TEMP TABLE payment_submissions AS SELECT * FROM payment_submissions WITH NO DATA;
CREATE TEMP TABLE outcomes AS SELECT * FROM outcomes WITH NO DATA;
CREATE TEMP TABLE assets AS SELECT id, family, network_id FROM assets WITH NO DATA;
CREATE TEMP TABLE asset_prices AS SELECT * FROM asset_prices WITH NO DATA;
CREATE TEMP TABLE execution_estimates AS SELECT * FROM execution_estimates WITH NO DATA;
CREATE TEMP TABLE bitcoin_fee_allocations AS SELECT * FROM bitcoin_fee_allocations WITH NO DATA;
CREATE TEMP TABLE transaction_expenses AS
    SELECT submission_id, tx_hash, status, network_fee_usd, sponsorship_fee_usd, tax_usd,
           id, bitcoin_spend_id, bitcoin_price_id, network_fee_units, incurred_at, network_id
    FROM transaction_expenses WITH NO DATA;
ALTER TABLE transaction_expenses ALTER COLUMN id SET DEFAULT gen_random_uuid();
CREATE TRIGGER valid_execution_expense BEFORE INSERT OR UPDATE ON transaction_expenses
    FOR EACH ROW EXECUTE FUNCTION check_execution_expense();

CREATE TRIGGER valid_round BEFORE UPDATE ON rounds
    FOR EACH ROW EXECUTE FUNCTION check_round_transition();
CREATE TRIGGER derive_pool_cost BEFORE INSERT OR UPDATE OF state, finalized, cached_pool_cost_usd ON rounds
    FOR EACH ROW EXECUTE FUNCTION set_cached_pool_cost();
CREATE TRIGGER refresh_pool_cost AFTER INSERT OR UPDATE OR DELETE ON transaction_expenses
    FOR EACH ROW EXECUTE FUNCTION refresh_expense_rounds();

CREATE FUNCTION pg_temp.reject_transition(target uuid, next_state text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    UPDATE rounds SET state = next_state, finalized = next_state IN
        ('completed','refunded','settled_with_skips') WHERE id = target;
    ASSERT false, 'unexpected transition to ' || next_state;
EXCEPTION WHEN raise_exception THEN NULL;
END $$;

DO $$
DECLARE
    asset uuid := gen_random_uuid();
    btc uuid := gen_random_uuid();
    award uuid;
    steps record;
    consolidation uuid;
    payout uuid;
    refunds uuid := gen_random_uuid();
    paid uuid := gen_random_uuid();
    skipped uuid := gen_random_uuid();
    unrelated uuid := gen_random_uuid();
    single_refund uuid := gen_random_uuid();
    single_payment uuid := gen_random_uuid();
    btc_network uuid := gen_random_uuid();
    spend uuid := gen_random_uuid();
    attempt uuid := gen_random_uuid();
    timed_out uuid;
    closed_at timestamptz;
    schedule timestamptz;
    test_case record;
BEGIN
    INSERT INTO assets VALUES (asset, 'evm', gen_random_uuid()), (btc, 'bitcoin', btc_network);
    FOR steps IN SELECT * FROM (VALUES
        ('verified', 'verified', 'completed',          5.25),
        ('verified', 'skipped',  'settled_with_skips', 0.75),
        ('skipped',  'verified', 'settled_with_skips', 4.50),
        ('skipped',  'skipped',  'settled_with_skips', 0.00)
    ) AS cases(consolidation, payout, terminal, cost)
    LOOP
        award := gen_random_uuid();
        consolidation := gen_random_uuid();
        payout := gen_random_uuid();
        INSERT INTO rounds (id, asset_id, state, settlement_method)
        VALUES (award, asset, 'settling', 'consolidate');
        INSERT INTO outcomes (round_id, kind) VALUES (award, 'award');
        INSERT INTO payment_submissions (id, round_id, purpose, state, tx_id) VALUES
            (consolidation, award, 'consolidate', 'submitted', NULL),
            (payout, award, 'award_and_fees', steps.payout,
             CASE WHEN steps.payout = 'verified' THEN 'tx-payout' END);
        INSERT INTO payouts (round_id, submission_id, kind, state)
        SELECT award, payout, kind, CASE WHEN steps.payout = 'verified' THEN 'confirmed' ELSE 'skipped' END
        FROM unnest(ARRAY['award','maintenance_fee','judge_fee']) AS kind;
        PERFORM pg_temp.reject_transition(award, 'finalizing');
        UPDATE payment_submissions SET state = steps.consolidation,
            tx_id = CASE WHEN steps.consolidation = 'verified' THEN 'tx-consolidation' END
        WHERE id = consolidation;
        IF steps.consolidation = 'verified' THEN
            INSERT INTO transaction_expenses VALUES (consolidation, 'tx-consolidation', 'observed', 0.70, 0.05, NULL);
        END IF;
        IF steps.payout = 'verified' AND steps.consolidation = 'skipped' THEN
            INSERT INTO transaction_expenses VALUES (payout, 'tx-payout', 'observed', 4.25, 0.25, NULL);
        END IF;
        -- Even inline settlement must pass through finalizing.
        PERFORM pg_temp.reject_transition(award, steps.terminal);
        UPDATE rounds SET state = 'finalizing' WHERE id = award;
        ASSERT (SELECT finalize_after IS NOT NULL AND finished_at IS NULL AND cached_pool_cost_usd IS NULL
                FROM rounds WHERE id = award);
        PERFORM pg_temp.reject_transition(award, 'settling');
        IF steps.terminal = 'completed' THEN
            -- A known consolidation cost cannot mask a missing payout expense.
            ASSERT calculate_pool_cost_usd(award) IS NULL;
            PERFORM pg_temp.reject_transition(award, 'completed');
            INSERT INTO execution_estimates (id, submission_id, estimated_execution_usd)
            VALUES (attempt, payout, 1.20);
            INSERT INTO transaction_expenses (id, submission_id, tx_hash, status, network_fee_usd)
            VALUES (attempt, payout, 'tx-payout', 'estimated', 1.10);
            ASSERT calculate_pool_cost_usd(award) IS NULL;
            ASSERT (SELECT sum(best_available_usd) = 1.95 AND sum(estimated_attempts) = 1
                    FROM pool_submission_costs(award));
            BEGIN
                UPDATE rounds SET state = 'completed' WHERE id = award;
                ASSERT false, 'premature expense timeout';
            EXCEPTION WHEN raise_exception THEN NULL;
            END;
            UPDATE transaction_expenses SET status = 'observed', network_fee_usd = 4.25,
                sponsorship_fee_usd = 0.25 WHERE id = attempt;
            ASSERT (SELECT cached_pool_cost_usd IS NULL FROM rounds WHERE id = award);
        END IF;
        PERFORM pg_temp.reject_transition(award, 'refunded');
        PERFORM pg_temp.reject_transition(award,
            CASE WHEN steps.terminal = 'completed' THEN 'settled_with_skips' ELSE 'completed' END);
        UPDATE rounds SET state = pool_terminal_state(id), finalized = true WHERE id = award;
        ASSERT (SELECT state = steps.terminal AND finalized AND cached_pool_cost_usd = steps.cost
                AND finalize_after IS NULL AND next_check_at IS NULL FROM rounds WHERE id = award);
    END LOOP;

    -- A refund with a skipped sibling needs the actual cost of the paid operation.
    INSERT INTO rounds (id, asset_id, state) VALUES (refunds, asset, 'refunding');
    INSERT INTO outcomes (round_id, kind) VALUES (refunds, 'refund');
    INSERT INTO deposits (round_id, seat) VALUES (refunds, 1), (refunds, 2);
    INSERT INTO payment_submissions (id, round_id, purpose, state, tx_id, exception_transfer_id) VALUES
        (paid, refunds, 'refund', 'verified', 'tx-paid', NULL),
        (skipped, refunds, 'refund', 'skipped', NULL, NULL),
        (unrelated, refunds, 'refund', 'verified', 'tx-other', 101);
    INSERT INTO payouts (round_id, submission_id, kind, state) VALUES
        (refunds, skipped, 'refund', 'skipped'), (refunds, paid, 'refund', 'pending');
    PERFORM pg_temp.reject_transition(refunds, 'finalizing');
    UPDATE payouts SET state = 'confirmed' WHERE submission_id = paid;
    UPDATE rounds SET state = 'finalizing' WHERE id = refunds;
    PERFORM pg_temp.reject_transition(refunds, 'settled_with_skips');
    INSERT INTO transaction_expenses VALUES
        (unrelated, 'tx-other', 'observed', 99, 0, NULL),
        (paid, 'tx-retry', 'observed', 0.01, 0, NULL);
    PERFORM pg_temp.reject_transition(refunds, 'settled_with_skips');
    INSERT INTO transaction_expenses VALUES (paid, 'tx-paid', 'estimated', 2, 0, NULL);
    PERFORM pg_temp.reject_transition(refunds, 'settled_with_skips');
    UPDATE transaction_expenses SET status = 'observed', network_fee_usd = NULL WHERE tx_hash = 'tx-paid';
    PERFORM pg_temp.reject_transition(refunds, 'settled_with_skips');
    UPDATE transaction_expenses SET network_fee_usd = 2, sponsorship_fee_usd = NULL WHERE tx_hash = 'tx-paid';
    PERFORM pg_temp.reject_transition(refunds, 'settled_with_skips');
    UPDATE transaction_expenses SET sponsorship_fee_usd = 0 WHERE tx_hash = 'tx-paid';
    PERFORM pg_temp.reject_transition(refunds, 'refunded');
    UPDATE rounds SET hold_reason = 'review' WHERE id = refunds;
    PERFORM pg_temp.reject_transition(refunds, 'settled_with_skips');
    UPDATE rounds SET hold_reason = NULL WHERE id = refunds;
    UPDATE rounds SET state = pool_terminal_state(id), finalized = true WHERE id = refunds;
    ASSERT (SELECT state = 'settled_with_skips' AND cached_pool_cost_usd = 2.01 FROM rounds WHERE id = refunds);

    -- Corrections can change actual cost but cannot leave a terminal round uncovered.
    BEGIN
        DELETE FROM transaction_expenses WHERE tx_hash = 'tx-paid';
        ASSERT false, 'removed the verified execution expense';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    BEGIN
        UPDATE transaction_expenses SET submission_id = unrelated WHERE tx_hash = 'tx-paid';
        ASSERT false, 'relinked the only matching charge';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    UPDATE transaction_expenses SET network_fee_usd = 0, tax_usd = 1 WHERE tx_hash = 'tx-paid';
    ASSERT (SELECT cached_pool_cost_usd = 0.01 FROM rounds WHERE id = refunds);
    DELETE FROM transaction_expenses WHERE tx_hash = 'tx-retry';
    ASSERT (SELECT cached_pool_cost_usd = 0 FROM rounds WHERE id = refunds);

    -- Bitcoin uses fee allocations. An unrelated skipped return cannot change the outcome.
    INSERT INTO rounds (id, asset_id, state) VALUES (single_refund, btc, 'refunding');
    INSERT INTO outcomes (round_id, kind) VALUES (single_refund, 'refund');
    INSERT INTO deposits (round_id, seat) VALUES (single_refund, 1);
    INSERT INTO payment_submissions (id, round_id, purpose, state, tx_id, exception_transfer_id) VALUES
        (single_payment, single_refund, 'refund', 'verified', 'tx-btc', NULL),
        (gen_random_uuid(), single_refund, 'refund', 'skipped', NULL, 102);
    INSERT INTO payouts (round_id, submission_id, kind, state)
    VALUES (single_refund, single_payment, 'refund', 'confirmed');
    PERFORM pg_temp.reject_transition(single_refund, 'refunded');
    UPDATE rounds SET state = 'finalizing' WHERE id = single_refund;
    PERFORM pg_temp.reject_transition(single_refund, 'refunded');
    INSERT INTO bitcoin_fee_allocations (submission_id, spend_id, tx_id, fee_sats)
    VALUES (single_payment, spend, 'tx-btc', 600);
    INSERT INTO transaction_expenses (submission_id, bitcoin_spend_id, tx_hash, network_id,
        network_fee_units, incurred_at, status, sponsorship_fee_usd, tax_usd)
    VALUES (single_payment, spend, 'tx-btc', btc_network, 600, now(), 'estimated', 0, 0);
    PERFORM pg_temp.reject_transition(single_refund, 'refunded');
    INSERT INTO asset_prices (id, asset_id, price_role, price_usd, observed_at, expires_at)
    VALUES (1, btc, 'primary', 100000, now(), now() + interval '1 hour');
    BEGIN
        UPDATE transaction_expenses SET bitcoin_price_id = 1, status = 'observed', network_fee_usd = 0
        WHERE bitcoin_spend_id = spend;
        ASSERT false, 'a deducted miner fee still has a cost';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    UPDATE transaction_expenses SET bitcoin_price_id = 1, status = 'observed', network_fee_usd = 0.60
    WHERE bitcoin_spend_id = spend;
    PERFORM pg_temp.reject_transition(single_refund, 'settled_with_skips');
    UPDATE rounds SET state = pool_terminal_state(id), finalized = true WHERE id = single_refund;
    ASSERT (SELECT state = 'refunded' AND cached_pool_cost_usd = 0.60 FROM rounds WHERE id = single_refund);

    -- The net maintenance output already includes both deductions. Value each spend once.
    award := gen_random_uuid();
    consolidation := gen_random_uuid();
    payout := gen_random_uuid();
    INSERT INTO rounds (id, asset_id, state, settlement_method)
    VALUES (award, btc, 'settling', 'consolidate');
    INSERT INTO outcomes (round_id, kind) VALUES (award, 'award');
    INSERT INTO payment_submissions (id, round_id, purpose, state, tx_id) VALUES
        (consolidation, award, 'consolidate', 'verified', 'btc-consolidation'),
        (payout, award, 'award_and_fees', 'verified', 'btc-batch');
    INSERT INTO payouts (round_id, submission_id, kind, state)
    SELECT award, payout, kind, 'confirmed'
    FROM unnest(ARRAY['award','maintenance_fee','judge_fee']) AS kind;
    INSERT INTO bitcoin_fee_allocations (submission_id, spend_id, tx_id, fee_sats) VALUES
        (consolidation, gen_random_uuid(), 'btc-consolidation', 500),
        (payout, gen_random_uuid(), 'btc-batch', 1000);
    INSERT INTO transaction_expenses (submission_id, bitcoin_spend_id, tx_hash, network_id,
        network_fee_units, incurred_at, status, sponsorship_fee_usd, tax_usd, bitcoin_price_id, network_fee_usd)
    SELECT submission_id, spend_id, tx_id, btc_network, fee_sats, now(), 'observed', 0, 0, 1,
           CASE WHEN submission_id = consolidation THEN 0.50 ELSE 1.00 END
    FROM bitcoin_fee_allocations WHERE submission_id IN (consolidation, payout);
    UPDATE rounds SET state = 'finalizing' WHERE id = award;
    UPDATE rounds SET state = pool_terminal_state(id), finalized = true WHERE id = award;
    ASSERT (SELECT state = 'completed' AND cached_pool_cost_usd = 1.50 FROM rounds WHERE id = award);

    -- Start just after the deadline without changing clocks or sleeping.
    FOR test_case IN SELECT * FROM (VALUES
        ('award', false, 'completed', 60, 6),
        ('refund', false, 'refunded', 64, 7),
        ('refund', true, 'settled_with_skips', 300, 9)
    ) AS cases(kind, has_skip, terminal, fixed_seconds, exponent)
    LOOP
        timed_out := gen_random_uuid();
        paid := gen_random_uuid();
        INSERT INTO rounds (id, asset_id, state, state_entered_at, finalize_after, finalization_interval_seconds)
        VALUES (timed_out, asset, 'finalizing', now() - interval '24 hours', now(), test_case.fixed_seconds);
        INSERT INTO outcomes (round_id, kind) VALUES (timed_out, test_case.kind);
        INSERT INTO payment_submissions (id, round_id, purpose, state, tx_id)
        VALUES (paid, timed_out, CASE WHEN test_case.kind = 'award' THEN 'award_and_fees' ELSE 'refund' END,
                'verified', 'late-tx');
        IF test_case.has_skip THEN
            INSERT INTO payment_submissions (id, round_id, purpose, state)
            VALUES (gen_random_uuid(), timed_out, 'refund', 'skipped');
        END IF;
        UPDATE rounds SET state = pool_terminal_state(id) WHERE id = timed_out
        RETURNING finished_at, finalize_after INTO closed_at, schedule;
        ASSERT schedule = closed_at + (1 << test_case.exponent) * interval '1 second';
        ASSERT (SELECT state = test_case.terminal AND NOT finalized AND cached_pool_cost_usd IS NULL
                   AND finalization_backoff_exponent = test_case.exponent AND next_check_at = schedule
                   AND finalization_generation = 1 FROM rounds WHERE id = timed_out);
        PERFORM pg_temp.reject_transition(timed_out, 'finalizing');
        PERFORM pg_temp.reject_transition(timed_out, test_case.terminal);
        BEGIN
            UPDATE rounds SET state_entered_at = now() - interval '1 second' WHERE id = timed_out;
            ASSERT false, 'edited state entry on a retry';
        EXCEPTION WHEN raise_exception THEN NULL;
        END;
        INSERT INTO transaction_expenses VALUES (paid, 'late-tx', 'observed', 0.45, NULL, NULL);
        ASSERT (SELECT NOT finalized AND cached_pool_cost_usd IS NULL AND finalize_after = schedule
                FROM rounds WHERE id = timed_out);
        UPDATE transaction_expenses SET sponsorship_fee_usd = 0.05 WHERE submission_id = paid;
        UPDATE rounds SET hold_reason = 'review' WHERE id = timed_out;
        PERFORM pg_temp.reject_transition(timed_out, test_case.terminal);
        ASSERT (SELECT finalization_generation = 2 AND finalize_after = schedule
                FROM rounds WHERE id = timed_out);
        UPDATE rounds SET hold_reason = NULL WHERE id = timed_out;
        UPDATE rounds SET finalized = true WHERE id = timed_out AND NOT finalized;
        ASSERT (SELECT state = test_case.terminal AND finalized AND cached_pool_cost_usd = 0.50
                   AND state_entered_at = closed_at AND finished_at = closed_at AND finalize_after IS NULL
                   AND next_check_at IS NULL AND finalization_backoff_exponent IS NULL
                FROM rounds WHERE id = timed_out);
        UPDATE rounds SET finalized = true WHERE id = timed_out AND NOT finalized;
        ASSERT NOT FOUND;
        BEGIN
            UPDATE rounds SET finalized = false WHERE id = timed_out;
            ASSERT false, 'financial finalization reversed';
        EXCEPTION WHEN raise_exception THEN NULL;
        END;
    END LOOP;

    UPDATE rounds SET cached_pool_cost_usd = 999 WHERE id = refunds;
    ASSERT (SELECT cached_pool_cost_usd = 0 FROM rounds WHERE id = refunds);
    FOR pass IN 1..2 LOOP
        UPDATE rounds SET cached_pool_cost_usd = DEFAULT;
        ASSERT NOT EXISTS (SELECT 1 FROM rounds WHERE cached_pool_cost_usd IS DISTINCT FROM calculate_pool_cost_usd(id));
    END LOOP;
END $$;
ROLLBACK;
