-- DuneSQL. Screen Ethereum mainnet tokens before listing, over seven complete UTC days.
-- Replace the addresses in candidates for other ERC-20s. Changing chains also
-- requires changing both source tables and verifying the chain's fee model.
-- These are ordinary direct transfers. A sponsored wallet needs its own estimates.
WITH candidates (token, address) AS (
    VALUES ('USDT', 0xdac17f958d2ee523a2206206994597c13d831ec7),
           ('USDC', 0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48)
), calls AS (
    SELECT t.hash, t."to" AS address, t."from" AS sender, t.gas_used,
           varbinary_substring(t.data, 5, 32) AS recipient_word,
           varbinary_substring(t.data, 37, 32) AS amount_word
    FROM ethereum.transactions t
    JOIN candidates c ON c.address = t."to"
    WHERE t.block_date >= current_date - INTERVAL '7' DAY
      AND t.block_date < current_date
      AND t.success AND t.value = 0
      AND length(t.data) = 68
      AND varbinary_substring(t.data, 1, 4) = 0xa9059cbb
      AND varbinary_to_uint256(varbinary_substring(t.data, 37, 32)) > 0
      AND t."from" <> varbinary_substring(t.data, 17, 20)
), transfers AS (
    -- Require the requested movement. A successful call alone can return false.
    SELECT DISTINCT t.address, t.hash, t.gas_used
    FROM calls t
    JOIN ethereum.logs l ON l.tx_hash = t.hash AND l.contract_address = t.address
    WHERE l.block_date >= current_date - INTERVAL '7' DAY
      AND l.block_date < current_date
      AND l.topic0 = 0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef
      AND varbinary_substring(l.topic1, 13, 20) = t.sender
      AND l.topic2 = t.recipient_word AND l.data = t.amount_word
)
SELECT c.token, c.address, count(t.hash) AS sample_size,
       avg(t.gas_used) AS mean_gas,
       approx_percentile(t.gas_used, 0.50) AS median_gas,
       approx_percentile(t.gas_used, 0.95) AS p95_gas,
       max(t.gas_used) AS max_gas
FROM candidates c LEFT JOIN transfers t ON c.address = t.address
GROUP BY c.token, c.address
ORDER BY c.token;
