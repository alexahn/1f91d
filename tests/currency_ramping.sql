-- Run in a fresh session after installing ARCHITECTURE5.md on a disposable database.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

-- Isolate the gate from wallet and settlement prerequisites. The functions
-- read this session's round history and the real asset registry.
CREATE TEMP TABLE rounds AS
    SELECT id, asset_id, state, finished_at, hold_reason, cached_pool_cost_usd FROM rounds WITH NO DATA;
ALTER TABLE rounds ALTER COLUMN id SET DEFAULT gen_random_uuid();
CREATE TEMP TABLE payment_submissions AS
    SELECT id, round_id, purpose, state, exception_transfer_id FROM payment_submissions WITH NO DATA;
CREATE TEMP TABLE transaction_expenses AS
    SELECT submission_id, status, total_usd FROM transaction_expenses WITH NO DATA;
CREATE TRIGGER currency_ramp BEFORE INSERT ON rounds
    FOR EACH ROW EXECUTE FUNCTION enforce_currency_ramp();
CREATE TRIGGER derive_pool_cost BEFORE INSERT OR UPDATE OF state, cached_pool_cost_usd ON rounds
    FOR EACH ROW EXECUTE FUNCTION set_cached_pool_cost();
CREATE TRIGGER refresh_pool_cost AFTER INSERT OR UPDATE OR DELETE ON transaction_expenses
    FOR EACH ROW EXECUTE FUNCTION refresh_expense_rounds();

CREATE FUNCTION pg_temp.expect_full(target uuid) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    rejected_by text;
BEGIN
    INSERT INTO rounds (asset_id, state) VALUES (target, 'provisioning');
    RAISE EXCEPTION 'admitted another round at capacity';
EXCEPTION WHEN check_violation THEN
    GET STACKED DIAGNOSTICS rejected_by = CONSTRAINT_NAME;
    ASSERT rejected_by = 'currency_ramp_limit';
END $$;

DO $$
DECLARE
    network uuid;
    a uuid;
    b uuid;
    skipped uuid;
    paid uuid;
    unrelated uuid := gen_random_uuid();
    expected bigint;
    award_round uuid;
    refund_round uuid;
    consolidation uuid := gen_random_uuid();
    payout uuid := gen_random_uuid();
    refund uuid := gen_random_uuid();
BEGIN
    INSERT INTO networks (identifier, caip2, name, family, environment, native_symbol)
    VALUES ('eip155:31337', 'eip155:31337', 'Ramp fixture', 'evm', 'testnet', 'ETH')
    RETURNING id INTO network;
    INSERT INTO assets (network_id, family, symbol, name, asset_type, caip19, decimals)
    VALUES (network, 'evm', 'ETH', 'Native', 'native', 'eip155:31337/slip44:60', 18)
    RETURNING id INTO a;
    INSERT INTO assets (network_id, family, symbol, name, asset_type, token_address, caip19, decimals)
    VALUES (network, 'evm', 'ETH', 'Token', 'erc20', 'token', 'eip155:31337/erc20:token', 18)
    RETURNING id INTO b;
    ASSERT (SELECT ramping_enabled AND ramping_max_n = 5 FROM assets WHERE id = a);
    ASSERT currency_ramp_limit(a) = 1;

    INSERT INTO rounds (asset_id, state, hold_reason) VALUES (a, 'refunding', 'review');
    PERFORM pg_temp.expect_full(a);
    INSERT INTO rounds (asset_id, state) VALUES (b, 'provisioning');
    UPDATE rounds SET state = 'refunded', hold_reason = NULL, finished_at = now() WHERE asset_id = a;
    ASSERT currency_ramp_limit(a) = 2;
    INSERT INTO rounds (asset_id, state) VALUES (a, 'settling') RETURNING id INTO skipped;
    -- Neither pool step ran. An unrelated return incurred a real expense.
    INSERT INTO payment_submissions VALUES
        (gen_random_uuid(), skipped, 'consolidate', 'skipped', NULL),
        (gen_random_uuid(), skipped, 'award_and_fees', 'skipped', NULL),
        (unrelated, skipped, 'refund', 'verified', 101);
    UPDATE rounds SET state = 'settled_with_skips', finished_at = now() WHERE id = skipped;
    ASSERT (SELECT cached_pool_cost_usd = 0 FROM rounds WHERE id = skipped);
    INSERT INTO transaction_expenses VALUES (unrelated, 'reconciled', 4);
    ASSERT (SELECT cached_pool_cost_usd = 0 FROM rounds WHERE id = skipped);
    ASSERT currency_ramp_limit(a) = 2;
    INSERT INTO rounds (asset_id, state) VALUES (a, 'provisioning');
    UPDATE rounds SET state = 'cancelled', finished_at = now() WHERE asset_id = a AND finished_at IS NULL;
    ASSERT currency_ramp_limit(a) = 2;

    -- The two excluded rounds must not bring the release threshold forward.
    FOR c IN 1..65 LOOP
        expected := CASE WHEN c < 64 THEN greatest(1, 2 * c) END;
        ASSERT currency_ramp_limit(a) IS NOT DISTINCT FROM expected, format('qualifying rounds = %s', c);
        INSERT INTO rounds (asset_id, state)
        SELECT a, 'provisioning' FROM generate_series(1, coalesce(expected, 140));
        IF expected IS NOT NULL THEN PERFORM pg_temp.expect_full(a); END IF;
        DELETE FROM pg_temp.rounds WHERE asset_id = a AND finished_at IS NULL;
        INSERT INTO rounds (asset_id, state, finished_at)
        VALUES (a, CASE WHEN c % 2 = 1 THEN 'completed' ELSE 'refunded' END, now());
    END LOOP;
    PERFORM pg_temp.expect_full(b);

    UPDATE assets SET ramping_enabled = false WHERE id = b;
    ASSERT currency_ramp_limit(b) IS NULL;
    INSERT INTO rounds (asset_id, state) VALUES (b, 'collecting'), (b, 'settling');
    UPDATE assets SET ramping_enabled = true WHERE id = b;
    PERFORM pg_temp.expect_full(b);
    ASSERT (SELECT count(*) = 3 FROM rounds WHERE asset_id = b AND finished_at IS NULL);

    UPDATE assets SET ramping_enabled = false, ramping_max_n = 0 WHERE id = b;
    UPDATE rounds SET state = 'completed', finished_at = now() WHERE asset_id = b AND state = 'settling';
    UPDATE assets SET ramping_enabled = true WHERE id = b;
    ASSERT currency_ramp_limit(b) = 2;
    PERFORM pg_temp.expect_full(b);
    UPDATE rounds SET state = 'refunded', finished_at = now() WHERE asset_id = b AND state = 'collecting';
    ASSERT currency_ramp_limit(b) IS NULL;
    UPDATE assets SET ramping_max_n = 61 WHERE id = b;
    ASSERT currency_ramp_limit(b) = 4;
    BEGIN
        UPDATE assets SET ramping_max_n = 62 WHERE id = b;
        RAISE EXCEPTION 'accepted an overflowing exponent';
    EXCEPTION WHEN check_violation THEN NULL;
    END;

    -- Asset B has two qualifying rounds. Release its cap at four.
    UPDATE assets SET ramping_max_n = 1 WHERE id = b;
    INSERT INTO rounds (asset_id, state) VALUES (b, 'settling') RETURNING id INTO skipped;
    paid := gen_random_uuid();
    INSERT INTO payment_submissions VALUES
        (paid, skipped, 'consolidate', 'verified', NULL),
        (gen_random_uuid(), skipped, 'award_and_fees', 'skipped', NULL);
    UPDATE rounds SET state = 'settled_with_skips', finished_at = now() WHERE id = skipped;
    ASSERT (SELECT cached_pool_cost_usd IS NULL FROM rounds WHERE id = skipped);
    ASSERT currency_ramp_limit(b) = 4;
    INSERT INTO transaction_expenses VALUES (paid, 'estimated', 3);
    ASSERT (SELECT cached_pool_cost_usd IS NULL FROM rounds WHERE id = skipped);
    ASSERT currency_ramp_limit(b) = 4;
    UPDATE transaction_expenses SET status = 'observed', total_usd = NULL WHERE submission_id = paid;
    ASSERT (SELECT cached_pool_cost_usd IS NULL FROM rounds WHERE id = skipped);
    ASSERT currency_ramp_limit(b) = 4;
    UPDATE transaction_expenses SET total_usd = 0 WHERE submission_id = paid;
    ASSERT (SELECT cached_pool_cost_usd = 0 FROM rounds WHERE id = skipped);
    ASSERT currency_ramp_limit(b) = 4;
    UPDATE transaction_expenses SET total_usd = 0.01 WHERE submission_id = paid;
    ASSERT (SELECT cached_pool_cost_usd = 0.01 FROM rounds WHERE id = skipped);
    ASSERT currency_ramp_limit(b) = 6;
    INSERT INTO transaction_expenses VALUES (paid, 'reconciled', 2);
    ASSERT (SELECT cached_pool_cost_usd = 2.01 FROM rounds WHERE id = skipped);
    ASSERT currency_ramp_limit(b) = 6, 'a charged retry counted twice';

    -- The reverse skip can lift the limit. A correction to zero restores it.
    INSERT INTO rounds (asset_id, state) VALUES (b, 'settling') RETURNING id INTO skipped;
    paid := gen_random_uuid();
    INSERT INTO payment_submissions VALUES
        (gen_random_uuid(), skipped, 'consolidate', 'skipped', NULL),
        (paid, skipped, 'award_and_fees', 'verified', NULL);
    INSERT INTO transaction_expenses VALUES (paid, 'reconciled', 2);
    ASSERT (SELECT cached_pool_cost_usd IS NULL FROM rounds WHERE id = skipped);
    UPDATE rounds SET state = 'settled_with_skips', finished_at = now() WHERE id = skipped;
    ASSERT (SELECT cached_pool_cost_usd = 2 FROM rounds WHERE id = skipped);
    ASSERT currency_ramp_limit(b) IS NULL;
    INSERT INTO rounds (asset_id, state) SELECT b, 'provisioning' FROM generate_series(1, 6);
    UPDATE transaction_expenses SET total_usd = 0 WHERE submission_id = paid;
    ASSERT (SELECT cached_pool_cost_usd = 0 FROM rounds WHERE id = skipped);
    ASSERT currency_ramp_limit(b) = 6;
    PERFORM pg_temp.expect_full(b);
    ASSERT (SELECT count(*) = 7 FROM rounds WHERE asset_id = b AND finished_at IS NULL);

    -- A paid refund alongside a skip qualifies even if recorded while disabled.
    UPDATE assets SET ramping_enabled = false WHERE id = b;
    INSERT INTO rounds (asset_id, state) VALUES (b, 'refunding') RETURNING id INTO skipped;
    paid := gen_random_uuid();
    INSERT INTO payment_submissions VALUES
        (paid, skipped, 'refund', 'verified', NULL),
        (gen_random_uuid(), skipped, 'refund', 'skipped', NULL);
    UPDATE rounds SET state = 'settled_with_skips', finished_at = now() WHERE id = skipped;
    INSERT INTO transaction_expenses VALUES (paid, 'observed', 1);
    ASSERT (SELECT cached_pool_cost_usd = 1 FROM rounds WHERE id = skipped);
    UPDATE assets SET ramping_enabled = true WHERE id = b;
    ASSERT currency_ramp_limit(b) IS NULL;
    UPDATE assets SET ramping_max_n = 5 WHERE id = b;
    ASSERT currency_ramp_limit(b) = 8;
    INSERT INTO rounds (asset_id, state) VALUES (b, 'provisioning');
    PERFORM pg_temp.expect_full(b);

    -- A positive subtotal can be known before every charge is available.
    INSERT INTO rounds (asset_id, state) VALUES (a, 'settling') RETURNING id INTO award_round;
    INSERT INTO rounds (asset_id, state) VALUES (a, 'refunding') RETURNING id INTO refund_round;
    INSERT INTO payment_submissions VALUES
        (consolidation, award_round, 'consolidate', 'verified', NULL),
        (payout, award_round, 'award_and_fees', 'verified', NULL),
        (refund, refund_round, 'refund', 'verified', NULL);
    INSERT INTO transaction_expenses VALUES (consolidation, 'observed', 0);
    UPDATE rounds SET state = 'completed', finished_at = now() WHERE id = award_round;
    UPDATE rounds SET state = 'refunded', finished_at = now() WHERE id = refund_round;
    ASSERT (SELECT cached_pool_cost_usd IS NULL FROM rounds WHERE id = award_round);
    UPDATE transaction_expenses SET total_usd = 0.75 WHERE submission_id = consolidation;
    ASSERT (SELECT cached_pool_cost_usd = 0.75 FROM rounds WHERE id = award_round);
    INSERT INTO transaction_expenses VALUES (payout, 'estimated', 4.50);
    ASSERT (SELECT cached_pool_cost_usd = 0.75 FROM rounds WHERE id = award_round);
    UPDATE transaction_expenses SET status = 'observed' WHERE submission_id = payout;
    ASSERT (SELECT cached_pool_cost_usd = 5.25 FROM rounds WHERE id = award_round);

    -- Relinking a charge refreshes both rounds. Removing it restores unknown.
    UPDATE transaction_expenses SET submission_id = refund WHERE submission_id = payout;
    ASSERT (SELECT cached_pool_cost_usd = 0.75 FROM rounds WHERE id = award_round);
    ASSERT (SELECT cached_pool_cost_usd = 4.50 FROM rounds WHERE id = refund_round);
    DELETE FROM transaction_expenses WHERE submission_id = refund;
    ASSERT (SELECT cached_pool_cost_usd IS NULL FROM rounds WHERE id = refund_round);

    -- A manual value cannot override source charges. A rebuild is repeatable.
    UPDATE rounds SET cached_pool_cost_usd = 999 WHERE id = skipped;
    ASSERT (SELECT cached_pool_cost_usd = 1 FROM rounds WHERE id = skipped);
    FOR pass IN 1..2 LOOP
        UPDATE rounds SET cached_pool_cost_usd = DEFAULT
        WHERE state IN ('completed','refunded','settled_with_skips');
        ASSERT NOT EXISTS (SELECT 1 FROM rounds
            WHERE state IN ('completed','refunded','settled_with_skips')
              AND cached_pool_cost_usd IS DISTINCT FROM calculate_pool_cost_usd(id));
        ASSERT currency_ramp_limit(b) = 8;
    END LOOP;
END $$;
ROLLBACK;
