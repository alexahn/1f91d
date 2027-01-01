-- Reference schema for LLM.md. Install after the SQL in ARCHITECTURE5.md
-- in a disposable PostgreSQL 15+ database. No changes to existing tables.
-- signed_text, exact_value and both trigger functions come from that schema.

CREATE TABLE llm_providers (
    id      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name    signed_text NOT NULL UNIQUE,
    adapter signed_text NOT NULL UNIQUE,
    enabled boolean NOT NULL DEFAULT false
);

CREATE TABLE llm_models (
    id                      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    provider_id             uuid NOT NULL REFERENCES llm_providers,
    model_id                signed_text NOT NULL,
    name                    signed_text NOT NULL,
    context_window          bigint NOT NULL CHECK (context_window > 0),
    max_input_tokens        bigint NOT NULL CHECK (max_input_tokens BETWEEN 1 AND context_window),
    max_output_tokens       bigint NOT NULL CHECK (max_output_tokens BETWEEN 1 AND context_window),
    tokens_per_second       exact_value CHECK (tokens_per_second > 0),
    supports_reasoning      boolean NOT NULL,
    supports_tools          boolean NOT NULL,
    supports_prompt_caching boolean NOT NULL,
    enabled                 boolean NOT NULL DEFAULT false,
    retired_at              timestamptz,
    UNIQUE (provider_id, model_id),
    UNIQUE (id, provider_id),
    CHECK (NOT enabled OR retired_at IS NULL)
);

CREATE TABLE llm_model_prices (
    id                     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    model_id               uuid NOT NULL REFERENCES llm_models,
    service_tier           signed_text NOT NULL,
    min_input_tokens       bigint NOT NULL DEFAULT 0 CHECK (min_input_tokens >= 0),
    price_type             text NOT NULL CHECK (price_type IN ('input','output','cache_read','cache_write')),
    cache_ttl_seconds      integer CHECK (cache_ttl_seconds > 0),
    usd_per_million_tokens exact_value NOT NULL CHECK (usd_per_million_tokens >= 0),
    effective_at           timestamptz NOT NULL,
    source_ref             signed_text NOT NULL,
    CHECK (cache_ttl_seconds IS NULL OR price_type = 'cache_write'),
    UNIQUE (id, model_id),
    UNIQUE NULLS NOT DISTINCT
        (model_id, service_tier, effective_at, min_input_tokens, price_type, cache_ttl_seconds)
);

CREATE TABLE llm_tools (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    provider_id  uuid NOT NULL REFERENCES llm_providers,
    api          signed_text NOT NULL,
    tool_key     signed_text NOT NULL,
    name         signed_text NOT NULL,
    is_container boolean GENERATED ALWAYS AS (tool_key = 'hosted_container') STORED,
    enabled      boolean NOT NULL DEFAULT false,
    UNIQUE (provider_id, api, tool_key),
    UNIQUE (id, provider_id),
    UNIQUE (id, provider_id, is_container),
    CHECK (NOT is_container OR NOT enabled)
);

-- Quantity is expressed in the named unit. For example 0.12 USD per
-- 1,200 seconds, with a 300-second minimum and 60-second increments.
CREATE TABLE llm_tool_prices (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tool_id          uuid NOT NULL,
    provider_id      uuid NOT NULL,
    rate_key         signed_text NOT NULL,
    unit             text NOT NULL CHECK (unit IN ('call','token','gib_day','container_second')),
    unit_size        bigint NOT NULL CHECK (unit_size > 0),
    price_usd        exact_value NOT NULL CHECK (price_usd >= 0),
    minimum_quantity bigint NOT NULL DEFAULT 0 CHECK (minimum_quantity >= 0),
    increment_by     bigint CHECK (increment_by > 0),
    effective_at     timestamptz NOT NULL,
    source_ref       signed_text NOT NULL,
    is_container     boolean GENERATED ALWAYS AS (unit = 'container_second') STORED,
    FOREIGN KEY (tool_id, provider_id, is_container)
        REFERENCES llm_tools (id, provider_id, is_container),
    UNIQUE (tool_id, rate_key, effective_at),
    UNIQUE (id, provider_id, is_container),
    UNIQUE (id, tool_id, provider_id, is_container)
);

CREATE TRIGGER immutable_model_price BEFORE UPDATE OR DELETE ON llm_model_prices
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();
CREATE TRIGGER immutable_tool_price BEFORE UPDATE OR DELETE ON llm_tool_prices
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();
CREATE TRIGGER stable_llm_provider BEFORE UPDATE ON llm_providers
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity('name','enabled');
CREATE TRIGGER stable_llm_model BEFORE UPDATE ON llm_models
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity(
        'name','enabled','retired_at','tokens_per_second','context_window',
        'max_input_tokens','max_output_tokens','supports_reasoning',
        'supports_tools','supports_prompt_caching');
CREATE TRIGGER stable_llm_tool BEFORE UPDATE ON llm_tools
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity('name','enabled');

CREATE TABLE llm_requests (
    id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    round_id             uuid NOT NULL REFERENCES internal_judging_jobs (round_id),
    generation           bigint NOT NULL CHECK (generation > 0),
    page_no              integer NOT NULL CHECK (page_no > 0),
    attempt_no           integer NOT NULL CHECK (attempt_no > 0),
    provider_id          uuid NOT NULL,
    account_alias        signed_text NOT NULL,
    model_id             uuid NOT NULL,
    requested_tier       signed_text NOT NULL,
    served_tier          signed_text,
    reasoning_effort     signed_text,
    max_output_tokens    bigint NOT NULL CHECK (max_output_tokens > 0),
    provider_request_id  signed_text,
    response_id          signed_text,
    returned_model_id    signed_text,
    replay_of            uuid,
    state                text NOT NULL DEFAULT 'prepared' CHECK (state IN
        ('prepared','sent','completed','incomplete','failed','timed_out','cancelled')),
    pricing_status       text NOT NULL DEFAULT 'pending'
                         CHECK (pricing_status IN ('pending','priced','no_charge')),
    pricing_evidence_ref signed_text,
    created_at           timestamptz NOT NULL DEFAULT clock_timestamp(),
    sent_at              timestamptz,
    completed_at         timestamptz,
    input_tokens         bigint CHECK (input_tokens >= 0),
    cache_read_tokens    bigint CHECK (cache_read_tokens >= 0),
    cache_write_tokens   bigint CHECK (cache_write_tokens >= 0),
    output_tokens        bigint CHECK (output_tokens >= 0),
    reasoning_tokens     bigint CHECK (reasoning_tokens >= 0),
    usage_data           jsonb CHECK (jsonb_typeof(usage_data) = 'object'),
    projected_usd        exact_value NOT NULL CHECK (projected_usd >= 0),
    reserved_usd         exact_value NOT NULL CHECK (reserved_usd >= 0),
    FOREIGN KEY (model_id, provider_id) REFERENCES llm_models (id, provider_id),
    UNIQUE (round_id, page_no, attempt_no),
    UNIQUE (provider_id, account_alias, response_id),
    UNIQUE (id, provider_id),
    UNIQUE (id, model_id, provider_id),
    UNIQUE (id, round_id, provider_id, account_alias),
    FOREIGN KEY (replay_of, round_id, provider_id, account_alias)
        REFERENCES llm_requests (id, round_id, provider_id, account_alias),
    CHECK (replay_of IS NULL OR (replay_of <> id AND response_id IS NULL)),
    CHECK (pricing_status <> 'no_charge' OR pricing_evidence_ref IS NOT NULL),
    CHECK (completed_at IS NULL OR completed_at >= sent_at),
    CHECK (coalesce(cache_read_tokens,0) + coalesce(cache_write_tokens,0) <= input_tokens),
    CHECK (reasoning_tokens <= output_tokens)
);
CREATE INDEX llm_pending_requests ON llm_requests (created_at)
    WHERE pricing_status = 'pending' OR reserved_usd > 0;
CREATE INDEX llm_request_lookup ON llm_requests (provider_id, account_alias, provider_request_id)
    WHERE provider_request_id IS NOT NULL;
CREATE TRIGGER stable_llm_request BEFORE UPDATE ON llm_requests
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity(
        'state','sent_at','completed_at','provider_request_id','response_id','returned_model_id',
        'served_tier','replay_of','pricing_status','pricing_evidence_ref','reserved_usd','usage_data',
        'input_tokens','cache_read_tokens','cache_write_tokens','output_tokens','reasoning_tokens');

-- Record enabled tools even when no call occurs. Preserve reduced evidence
-- such as output item IDs and provider counters, never code or tool arguments.
CREATE TABLE llm_request_tools (
    request_id     uuid NOT NULL,
    provider_id    uuid NOT NULL,
    tool_id        uuid NOT NULL,
    is_container   boolean GENERATED ALWAYS AS (false) STORED,
    offered        boolean NOT NULL,
    observed_calls bigint CHECK (observed_calls >= 0),
    billable_calls bigint CHECK (billable_calls >= 0),
    evidence       jsonb CHECK (jsonb_typeof(evidence) = 'object'),
    PRIMARY KEY (request_id, tool_id),
    FOREIGN KEY (request_id, provider_id) REFERENCES llm_requests (id, provider_id),
    FOREIGN KEY (tool_id, provider_id, is_container)
        REFERENCES llm_tools (id, provider_id, is_container)
);

-- Each revision replaces the entire component. An estimate can be corrected
-- without rewriting the rate, the original evidence or an earlier calculation.
CREATE TABLE llm_request_charges (
    request_id     uuid NOT NULL,
    model_id       uuid NOT NULL,
    provider_id    uuid NOT NULL,
    component      signed_text NOT NULL,
    revision       integer NOT NULL CHECK (revision > 0),
    model_price_id uuid,
    tool_id        uuid,
    tool_price_id  uuid,
    is_container   boolean GENERATED ALWAYS AS (false) STORED,
    quantity       exact_value NOT NULL CHECK (quantity >= 0),
    basis          text NOT NULL CHECK (basis IN ('estimated','calculated')),
    evidence_ref   signed_text NOT NULL,
    recorded_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (request_id, component, revision),
    FOREIGN KEY (request_id, model_id, provider_id)
        REFERENCES llm_requests (id, model_id, provider_id),
    FOREIGN KEY (model_price_id, model_id) REFERENCES llm_model_prices (id, model_id),
    FOREIGN KEY (request_id, tool_id) REFERENCES llm_request_tools (request_id, tool_id),
    FOREIGN KEY (tool_price_id, tool_id, provider_id, is_container)
        REFERENCES llm_tool_prices (id, tool_id, provider_id, is_container),
    CHECK ((model_price_id IS NOT NULL AND tool_id IS NULL AND tool_price_id IS NULL)
        OR (model_price_id IS NULL AND tool_id IS NOT NULL AND tool_price_id IS NOT NULL)),
    CHECK (model_price_id IS NULL OR quantity = trunc(quantity))
);
CREATE TRIGGER immutable_request_charge BEFORE UPDATE OR DELETE ON llm_request_charges
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

CREATE TABLE llm_containers (
    id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    round_id              uuid NOT NULL REFERENCES internal_judging_jobs (round_id),
    provider_id           uuid NOT NULL REFERENCES llm_providers,
    account_alias         signed_text NOT NULL,
    provider_container_id signed_text NOT NULL,
    memory_limit          signed_text,
    provider_created_at   timestamptz,
    last_active_at        timestamptz,
    expires_after_minutes integer CHECK (expires_after_minutes > 0),
    expires_at            timestamptz,
    provider_status       signed_text,
    first_seen_at         timestamptz NOT NULL DEFAULT clock_timestamp(),
    last_seen_at          timestamptz NOT NULL DEFAULT clock_timestamp(),
    last_retrieved_at     timestamptz,
    delete_confirmed_at   timestamptz,
    UNIQUE (provider_id, account_alias, provider_container_id),
    UNIQUE (id, provider_id),
    UNIQUE (id, round_id, provider_id, account_alias),
    CHECK (last_seen_at >= first_seen_at)
);
CREATE INDEX llm_containers_by_round ON llm_containers (round_id);
CREATE TRIGGER stable_llm_container BEFORE UPDATE ON llm_containers
    FOR EACH ROW EXECUTE FUNCTION guard_registry_identity(
        'memory_limit','provider_created_at','last_active_at','expires_after_minutes',
        'expires_at','provider_status','last_seen_at','last_retrieved_at','delete_confirmed_at');

CREATE TABLE llm_request_containers (
    request_id    uuid NOT NULL,
    container_id  uuid NOT NULL,
    round_id      uuid NOT NULL,
    provider_id   uuid NOT NULL,
    account_alias signed_text NOT NULL,
    preloaded     boolean NOT NULL DEFAULT false,
    evidence      jsonb NOT NULL CHECK (jsonb_typeof(evidence) = 'object'),
    PRIMARY KEY (request_id, container_id),
    FOREIGN KEY (request_id, round_id, provider_id, account_alias)
        REFERENCES llm_requests (id, round_id, provider_id, account_alias),
    FOREIGN KEY (container_id, round_id, provider_id, account_alias)
        REFERENCES llm_containers (id, round_id, provider_id, account_alias)
);
CREATE INDEX llm_container_usage ON llm_request_containers (container_id, request_id);

-- One local session number per distinct billing interval, shared across
-- every request that uses it. Retain evidence even when duration is unknown.
CREATE TABLE llm_container_sessions (
    container_id     uuid NOT NULL,
    session_no       integer NOT NULL CHECK (session_no > 0),
    revision         integer NOT NULL CHECK (revision > 0),
    owner_request_id uuid NOT NULL,
    provider_id      uuid NOT NULL,
    tool_price_id    uuid,
    is_container     boolean GENERATED ALWAYS AS (true) STORED,
    started_at       timestamptz,
    ended_at         timestamptz,
    duration_seconds bigint CHECK (duration_seconds >= 0),
    basis            text NOT NULL CHECK (basis IN ('unknown','estimated','calculated','waived')),
    evidence_ref     signed_text NOT NULL,
    recorded_at      timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (container_id, session_no, revision),
    FOREIGN KEY (owner_request_id, container_id)
        REFERENCES llm_request_containers (request_id, container_id),
    FOREIGN KEY (container_id, provider_id) REFERENCES llm_containers (id, provider_id),
    FOREIGN KEY (tool_price_id, provider_id, is_container)
        REFERENCES llm_tool_prices (id, provider_id, is_container),
    CHECK (ended_at >= started_at),
    CHECK (basis IN ('unknown','waived') OR
           (duration_seconds IS NOT NULL AND tool_price_id IS NOT NULL))
);
CREATE TRIGGER immutable_container_session BEFORE UPDATE OR DELETE ON llm_container_sessions
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

-- Run only for an incurred charge. A minimum can apply even at zero
-- elapsed seconds. An unknown quantity must never turn into a minimum.
CREATE FUNCTION llm_tool_cost(quantity numeric, rate llm_tool_prices)
RETURNS numeric LANGUAGE sql IMMUTABLE STRICT AS $$
    SELECT greatest(rate.minimum_quantity,
               CASE WHEN rate.increment_by IS NULL THEN quantity
                    ELSE ceil(quantity / rate.increment_by) * rate.increment_by END)
           * rate.price_usd / rate.unit_size
$$;

-- owner_request_id assigns the shared cost once for reporting. Joining
-- these costs back through all request/container links would multiply it.
CREATE VIEW llm_cost_lines AS
WITH charges AS (
    SELECT DISTINCT ON (request_id, component) *
    FROM llm_request_charges ORDER BY request_id, component, revision DESC
), sessions AS (
    SELECT DISTINCT ON (container_id, session_no) *
    FROM llm_container_sessions ORDER BY container_id, session_no, revision DESC
)
SELECT r.round_id, r.id AS owner_request_id, NULL::uuid AS container_id,
       NULL::integer AS session_no, c.component, c.revision, c.basis,
       CASE WHEN c.model_price_id IS NOT NULL
            THEN c.quantity * m.usd_per_million_tokens / 1000000
            ELSE llm_tool_cost(c.quantity, t) END AS amount_usd
FROM charges c JOIN llm_requests r ON r.id = c.request_id
LEFT JOIN llm_model_prices m ON m.id = c.model_price_id
LEFT JOIN llm_tool_prices t ON t.id = c.tool_price_id
UNION ALL
SELECT k.round_id, s.owner_request_id, k.id, s.session_no,
       'hosted_container', s.revision, coalesce(s.basis, 'unknown'),
       CASE WHEN s.basis = 'waived' THEN 0::numeric
            WHEN s.basis <> 'unknown' THEN llm_tool_cost(s.duration_seconds, t) END
FROM llm_containers k LEFT JOIN sessions s ON k.id = s.container_id
LEFT JOIN llm_tool_prices t ON t.id = s.tool_price_id;

-- Aggregate reservations independently of cost lines. Missing usage remains
-- visible even for a timed-out request that produced no charge records.
CREATE VIEW llm_round_costs AS
WITH requests AS (
    SELECT round_id, sum(reserved_usd) AS reserved_usd,
           count(*) FILTER (WHERE pricing_status = 'pending' OR
               (pricing_status = 'priced' AND NOT EXISTS
                (SELECT FROM llm_request_charges c WHERE c.request_id = r.id))) AS pending_requests
    FROM llm_requests r GROUP BY round_id
), costs AS (
    SELECT round_id,
           sum(amount_usd) FILTER (WHERE basis IN ('calculated','waived')) AS calculated_usd,
           sum(amount_usd) FILTER (WHERE basis = 'estimated') AS estimated_usd,
           count(*) FILTER (WHERE basis = 'unknown') AS unknown_sessions,
           bool_or(basis = 'estimated') AS has_estimate
    FROM llm_cost_lines GROUP BY round_id
)
SELECT r.round_id, coalesce(c.calculated_usd, 0) AS calculated_usd,
       coalesce(c.estimated_usd, 0) AS estimated_usd, r.reserved_usd,
       r.pending_requests, coalesce(c.unknown_sessions, 0) AS unknown_sessions,
       CASE WHEN r.pending_requests = 0 AND r.reserved_usd = 0 AND
                 coalesce(c.unknown_sessions, 0) = 0 AND NOT coalesce(c.has_estimate, false)
            THEN coalesce(c.calculated_usd, 0) END AS complete_calculated_usd
FROM requests r LEFT JOIN costs c USING (round_id);
