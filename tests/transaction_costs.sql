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

-- Exercise the round transition guard independently of the payment adapters.
CREATE TEMP TABLE rounds AS SELECT * FROM rounds WITH NO DATA;
CREATE TEMP TABLE deposits AS SELECT * FROM deposits WITH NO DATA;
CREATE TEMP TABLE payouts AS SELECT * FROM payouts WITH NO DATA;
CREATE TEMP TABLE payment_submissions AS SELECT * FROM payment_submissions WITH NO DATA;
CREATE TRIGGER valid_round BEFORE UPDATE ON rounds
    FOR EACH ROW EXECUTE FUNCTION check_round_transition();

CREATE FUNCTION pg_temp.reject_closure(target uuid, next_state text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    UPDATE rounds SET state = next_state, finished_at = now() WHERE id = target;
    ASSERT false, 'unexpected closure as ' || next_state;
EXCEPTION WHEN raise_exception THEN NULL;
END $$;

DO $$
DECLARE
    award uuid;
    steps record;
    refunds uuid := gen_random_uuid();
    late_return uuid := gen_random_uuid();
BEGIN
    -- The same terminal state covers either single skip and both skips.
    FOR steps IN SELECT * FROM (VALUES
        ('verified', 'verified', 'completed'),
        ('verified', 'skipped',  'settled_with_skips'),
        ('skipped',  'verified', 'settled_with_skips'),
        ('skipped',  'skipped',  'settled_with_skips')
    ) AS cases(consolidation, payout, terminal)
    LOOP
        award := gen_random_uuid();
        INSERT INTO rounds (id, state) VALUES (award, 'settling');
        INSERT INTO payment_submissions (round_id, purpose, state) VALUES
            (award, 'consolidate', steps.consolidation),
            (award, 'award_and_fees', steps.payout);
        INSERT INTO payouts (round_id, kind, state)
        SELECT award, kind, CASE WHEN steps.payout = 'verified' THEN 'confirmed' ELSE 'skipped' END
        FROM unnest(ARRAY['award','maintenance_fee','judge_fee']) AS kind;
        PERFORM pg_temp.reject_closure(award,
            CASE WHEN steps.terminal = 'completed' THEN 'settled_with_skips' ELSE 'completed' END);
        UPDATE rounds SET state = steps.terminal, finished_at = now() WHERE id = award;
    END LOOP;

    INSERT INTO rounds (id, state) VALUES (refunds, 'refunding'), (late_return, 'refunding');
    INSERT INTO deposits (round_id, seat) VALUES (refunds, 1), (refunds, 2), (late_return, 1);
    INSERT INTO payment_submissions (round_id, purpose, state, exception_transfer_id) VALUES
        (refunds, 'refund', 'skipped', NULL),
        (late_return, 'refund', 'skipped', 101);
    INSERT INTO payouts (round_id, kind, state) VALUES
        (refunds, 'refund', 'skipped'), (refunds, 'refund', 'pending'),
        (late_return, 'refund', 'confirmed');

    PERFORM pg_temp.reject_closure(refunds, 'settled_with_skips');
    UPDATE payouts SET state = 'confirmed' WHERE round_id = refunds AND state = 'pending';
    PERFORM pg_temp.reject_closure(refunds, 'refunded');
    UPDATE rounds SET state = 'settled_with_skips', finished_at = now() WHERE id = refunds;

    PERFORM pg_temp.reject_closure(late_return, 'settled_with_skips');
    UPDATE rounds SET state = 'refunded', finished_at = now() WHERE id = late_return;
END $$;
ROLLBACK;
