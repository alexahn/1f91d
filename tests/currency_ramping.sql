-- Run in a fresh session after installing ARCHITECTURE5.md on a disposable database.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

-- Isolate the gate from wallet and settlement prerequisites. The functions
-- read this session's round history and the real asset registry.
CREATE TEMP TABLE rounds AS
    SELECT id, asset_id, state, finished_at, hold_reason, finalized, cached_pool_cost_usd FROM rounds WITH NO DATA;
ALTER TABLE rounds ALTER COLUMN id SET DEFAULT gen_random_uuid(),
    ALTER COLUMN finalized SET DEFAULT false;
CREATE TRIGGER currency_ramp BEFORE INSERT ON rounds
    FOR EACH ROW EXECUTE FUNCTION enforce_currency_ramp();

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
    expected bigint;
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
    UPDATE rounds SET state = 'finalizing', hold_reason = NULL WHERE asset_id = a;
    ASSERT currency_ramp_limit(a) = 1;
    PERFORM pg_temp.expect_full(a);
    -- Timeout frees the only slot without qualifying. The first late actual then raises the limit.
    UPDATE rounds SET state = 'refunded', finished_at = now() WHERE asset_id = a;
    ASSERT currency_ramp_limit(a) = 1;
    INSERT INTO rounds (asset_id, state) VALUES (a, 'collecting');
    PERFORM pg_temp.expect_full(a);
    UPDATE rounds SET finalized = true, cached_pool_cost_usd = 1 WHERE asset_id = a AND state = 'refunded';
    DELETE FROM pg_temp.rounds WHERE asset_id = a AND finished_at IS NULL;
    ASSERT currency_ramp_limit(a) = 2;
    INSERT INTO rounds (asset_id, state, finished_at, finalized, cached_pool_cost_usd)
    VALUES (a, 'settled_with_skips', now(), true, 0);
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
        INSERT INTO rounds (asset_id, state, finished_at, finalized, cached_pool_cost_usd)
        VALUES (a, CASE WHEN c % 2 = 1 THEN 'completed' ELSE 'refunded' END, now(), true, 1);
    END LOOP;
    PERFORM pg_temp.expect_full(b);

    UPDATE assets SET ramping_enabled = false WHERE id = b;
    ASSERT currency_ramp_limit(b) IS NULL;
    INSERT INTO rounds (asset_id, state) VALUES (b, 'collecting'), (b, 'settling');
    UPDATE assets SET ramping_enabled = true WHERE id = b;
    PERFORM pg_temp.expect_full(b);
    ASSERT (SELECT count(*) = 3 FROM rounds WHERE asset_id = b AND finished_at IS NULL);

    UPDATE assets SET ramping_enabled = false, ramping_max_n = 0 WHERE id = b;
    UPDATE rounds SET state = 'completed', finalized = true, cached_pool_cost_usd = 1, finished_at = now() WHERE asset_id = b AND state = 'settling';
    UPDATE assets SET ramping_enabled = true WHERE id = b;
    ASSERT currency_ramp_limit(b) = 2;
    PERFORM pg_temp.expect_full(b);
    UPDATE rounds SET state = 'refunded', finalized = true, cached_pool_cost_usd = 1, finished_at = now() WHERE asset_id = b AND state = 'collecting';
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
    INSERT INTO rounds (asset_id, state) VALUES (b, 'finalizing') RETURNING id INTO skipped;
    ASSERT currency_ramp_limit(b) = 4;
    UPDATE rounds SET state = 'settled_with_skips', finished_at = now() WHERE id = skipped;
    ASSERT currency_ramp_limit(b) = 4;
    UPDATE rounds SET finalized = true, cached_pool_cost_usd = 2.01 WHERE id = skipped;
    ASSERT currency_ramp_limit(b) = 6;
    INSERT INTO rounds (asset_id, state, finished_at, finalized, cached_pool_cost_usd)
    VALUES (b, 'settled_with_skips', now(), true, 2) RETURNING id INTO skipped;
    ASSERT currency_ramp_limit(b) IS NULL;
    INSERT INTO rounds (asset_id, state) SELECT b, 'provisioning' FROM generate_series(1, 6);
    UPDATE rounds SET cached_pool_cost_usd = 0 WHERE id = skipped;
    ASSERT currency_ramp_limit(b) = 6;
    PERFORM pg_temp.expect_full(b);
    ASSERT (SELECT count(*) = 7 FROM rounds WHERE asset_id = b AND finished_at IS NULL);

    -- A paid refund alongside a skip qualifies even if recorded while disabled.
    UPDATE assets SET ramping_enabled = false WHERE id = b;
    INSERT INTO rounds (asset_id, state, finished_at, finalized, cached_pool_cost_usd)
    VALUES (b, 'settled_with_skips', now(), true, 1);
    UPDATE assets SET ramping_enabled = true WHERE id = b;
    ASSERT currency_ramp_limit(b) IS NULL;
    UPDATE assets SET ramping_max_n = 5 WHERE id = b;
    ASSERT currency_ramp_limit(b) = 8;
    INSERT INTO rounds (asset_id, state) VALUES (b, 'provisioning');
    PERFORM pg_temp.expect_full(b);
END $$;
ROLLBACK;
