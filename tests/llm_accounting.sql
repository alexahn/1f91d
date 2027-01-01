-- Run with psql -v ON_ERROR_STOP=1 -f tests/llm_accounting.sql after
-- installing ARCHITECTURE5.md in the public schema of a disposable database.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
CREATE SCHEMA llm_test;
SET LOCAL search_path = llm_test, public;
-- Stand in for two funded jobs without creating wallets or signed agreements.
CREATE TABLE internal_judging_jobs (round_id uuid PRIMARY KEY);
\ir ../work/llm-accounting.sql

DO $$
DECLARE
    job uuid := gen_random_uuid();
    other_job uuid := gen_random_uuid();
    p uuid;
    m uuid;
    tool uuid;
    search uuid;
    search_rate uuid;
    input_rate uuid;
    minute_rate llm_tool_prices;
    first_page uuid;
    second_page uuid;
    other_page uuid;
    box uuid;
    result record;
BEGIN
    INSERT INTO internal_judging_jobs VALUES (job), (other_job);
    INSERT INTO llm_providers (name,adapter) VALUES ('Example','example') RETURNING id INTO p;
    INSERT INTO llm_models (provider_id,model_id,name,context_window,max_input_tokens,
        max_output_tokens,supports_reasoning,supports_tools,supports_prompt_caching)
        VALUES (p,'v1','Example',1000,900,100,true,true,true) RETURNING id INTO m;
    INSERT INTO llm_tools (provider_id,api,tool_key,name)
        VALUES (p,'responses','hosted_container','Container') RETURNING id INTO tool;
    INSERT INTO llm_tools (provider_id,api,tool_key,name)
        VALUES (p,'responses','web_search','Search') RETURNING id INTO search;
    INSERT INTO llm_tool_prices (tool_id,provider_id,rate_key,unit,unit_size,
        price_usd,minimum_quantity,increment_by,effective_at,source_ref)
        VALUES (tool,p,'4g_minute','container_second',1200,0.12,300,60,now(),'test')
        RETURNING * INTO minute_rate;
    INSERT INTO llm_tool_prices (tool_id,provider_id,rate_key,unit,unit_size,
        price_usd,effective_at,source_ref)
        VALUES (search,p,'search','call',1000,10,now(),'test') RETURNING id INTO search_rate;
    ASSERT llm_tool_cost(NULL,minute_rate) IS NULL;
    ASSERT llm_tool_cost(1,minute_rate) = 0.03;
    ASSERT llm_tool_cost(300,minute_rate) = 0.03;
    ASSERT llm_tool_cost(301,minute_rate) = 0.036;
    ASSERT llm_tool_cost(1200,minute_rate) = 0.12;

    INSERT INTO llm_requests (round_id,generation,page_no,attempt_no,provider_id,
        account_alias,model_id,requested_tier,max_output_tokens,projected_usd,reserved_usd)
        VALUES (job,1,1,1,p,'project',m,'standard',100,0.06,0.12),
               (job,1,2,1,p,'project',m,'standard',100,0.01,0),
               (other_job,1,1,1,p,'project',m,'standard',100,0.10,0.20);
    SELECT id INTO STRICT first_page FROM llm_requests WHERE round_id=job AND page_no=1;
    SELECT id INTO STRICT second_page FROM llm_requests WHERE round_id=job AND page_no=2;
    SELECT id INTO STRICT other_page FROM llm_requests WHERE round_id=other_job;
    UPDATE llm_requests SET state='timed_out' WHERE id=other_page;
    SELECT * INTO STRICT result FROM llm_round_costs WHERE round_id=other_job;
    ASSERT result.pending_requests = 1 AND result.reserved_usd = 0.20
           AND result.complete_calculated_usd IS NULL;

    -- Isolate hosted-tool fees for the example. No model tokens in this fixture.
    UPDATE llm_requests SET state='completed', pricing_status='priced' WHERE round_id=job;
    UPDATE llm_requests SET response_id='resp_first' WHERE id=first_page;
    BEGIN
        UPDATE llm_requests SET response_id='resp_first' WHERE id=second_page;
        ASSERT false, 'provider response accepted twice';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    INSERT INTO llm_request_tools (request_id,provider_id,tool_id,offered,observed_calls,billable_calls)
        VALUES (first_page,p,search,true,3,2), (second_page,p,search,true,1,1);
    INSERT INTO llm_request_charges (request_id,model_id,provider_id,component,revision,
        tool_id,tool_price_id,quantity,basis,evidence_ref) VALUES
        (first_page,m,p,'tool.web_search.calls',1,search,search_rate,3,'estimated','items'),
        (first_page,m,p,'tool.web_search.calls',2,search,search_rate,2,'calculated','counter'),
        (second_page,m,p,'tool.web_search.calls',1,search,search_rate,1,'calculated','counter');
    INSERT INTO llm_containers (round_id,provider_id,account_alias,provider_container_id)
        VALUES (job,p,'project','cntr_example') RETURNING id INTO box;
    INSERT INTO llm_request_containers (request_id,container_id,round_id,provider_id,account_alias,evidence)
        VALUES (first_page,box,job,p,'project','{}'), (second_page,box,job,p,'project','{}');
    ASSERT (SELECT unknown_sessions = 1 FROM llm_round_costs WHERE round_id=job);
    INSERT INTO llm_container_sessions (container_id,session_no,revision,owner_request_id,
        provider_id,tool_price_id,basis,evidence_ref)
        VALUES (box,1,1,first_page,p,minute_rate.id,'unknown','missing duration');
    ASSERT (SELECT amount_usd IS NULL FROM llm_cost_lines WHERE container_id=box);
    INSERT INTO llm_container_sessions (container_id,session_no,revision,owner_request_id,
        provider_id,tool_price_id,duration_seconds,basis,evidence_ref) VALUES
        (box,1,2,first_page,p,minute_rate.id,120,'estimated','page 1'),
        (box,1,3,first_page,p,minute_rate.id,370,'estimated','page 2');
    SELECT * INTO STRICT result FROM llm_round_costs WHERE round_id=job;
    ASSERT result.calculated_usd = 0.03 AND result.estimated_usd = 0.042
           AND result.reserved_usd = 0.12 AND result.complete_calculated_usd IS NULL;
    ASSERT (SELECT count(*)=3 FROM llm_cost_lines WHERE round_id=job);

    BEGIN
        INSERT INTO llm_request_containers (request_id,container_id,round_id,provider_id,account_alias,evidence)
            VALUES (other_page,box,other_job,p,'project','{}');
        ASSERT false, 'container linked to a different round';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO llm_container_sessions (container_id,session_no,revision,owner_request_id,
            provider_id,tool_price_id,duration_seconds,basis,evidence_ref)
            VALUES (box,2,1,first_page,p,search_rate,10,'estimated','wrong rate');
        ASSERT false, 'session priced as a search';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    BEGIN
        UPDATE llm_tool_prices SET price_usd=99 WHERE id=search_rate;
        ASSERT false, 'historical price edited';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    INSERT INTO llm_container_sessions (container_id,session_no,revision,owner_request_id,
        provider_id,basis,evidence_ref) VALUES (box,1,4,first_page,p,'waived','confirmed waiver');
    UPDATE llm_requests SET reserved_usd=0 WHERE id=first_page;
    ASSERT (SELECT complete_calculated_usd=0.03 FROM llm_round_costs WHERE round_id=job);

    -- The late result on the other job incurs a token charge. Future rates
    -- cannot change the cost of this saved response or the earlier searches.
    INSERT INTO llm_model_prices (model_id,service_tier,price_type,usd_per_million_tokens,
        effective_at,source_ref) VALUES (m,'standard','input',8,now(),'test') RETURNING id INTO input_rate;
    UPDATE llm_requests SET input_tokens=500,cache_read_tokens=0,cache_write_tokens=0,
        reserved_usd=0,pricing_status='priced' WHERE id=other_page;
    INSERT INTO llm_request_charges (request_id,model_id,provider_id,component,revision,
        model_price_id,quantity,basis,evidence_ref)
        VALUES (other_page,m,p,'model.input',1,input_rate,500,'calculated','usage');
    INSERT INTO llm_model_prices (model_id,service_tier,price_type,usd_per_million_tokens,
        effective_at,source_ref) VALUES (m,'standard','input',16,now()+interval '1 day','test');
    INSERT INTO llm_tool_prices (tool_id,provider_id,rate_key,unit,unit_size,
        price_usd,effective_at,source_ref)
        VALUES (search,p,'search','call',1000,15,now()+interval '1 day','test');
    ASSERT (SELECT complete_calculated_usd=0.004 FROM llm_round_costs WHERE round_id=other_job);
    ASSERT (SELECT complete_calculated_usd=0.03 FROM llm_round_costs WHERE round_id=job);
END $$;
ROLLBACK;
