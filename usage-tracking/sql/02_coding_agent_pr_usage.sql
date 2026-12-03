-- One row per Unity Gateway request that carries a repo tag, enriched with PR metadata.
-- ADJUST: tag keys (request_tags['repo'|'branch'|'pr']), extra dimensions (e.g. request_tags['team']),
--         workspace scope (the WORKSPACE_FILTER placeholder below is rendered by setup.sh from WORKSPACE_ID).
CREATE OR REPLACE VIEW __CATALOG__.__SCHEMA__.coding_agent_pr_usage
COMMENT 'One row per Unity Gateway request that carries a repo tag, enriched with GitHub PR metadata.'
AS
WITH prs_by_branch AS (          -- latest PR per branch, for sessions that ran before the PR existed
  SELECT * FROM __CATALOG__.__SCHEMA__.pull_requests
  QUALIFY row_number() OVER (PARTITION BY repo, head_branch ORDER BY created_at DESC) = 1
),
tagged AS (
  SELECT u.*,
         u.request_tags['repo']   AS tag_repo,
         u.request_tags['branch'] AS tag_branch,
         u.request_tags['pr']     AS tag_pr
  FROM system.ai_gateway.usage u
  WHERE u.request_tags['repo'] IS NOT NULL          -- only requests tagged by agent-pr
    __WORKSPACE_FILTER__
)
SELECT
  t.event_time,
  date(t.event_time)                                               AS event_date,
  t.workspace_id,
  t.requester,
  coalesce(nullif(t.session_metadata.coding_agent, ''), 'unknown') AS coding_agent,
  t.session_metadata.agent_version                                 AS agent_version,
  t.session_metadata.client_session_id                             AS session_id,
  t.session_metadata.surface                                       AS surface,
  t.endpoint_name                                                  AS model_service,
  t.destination_model                                              AS model,
  t.tag_repo                                                       AS repo,
  t.tag_branch                                                     AS branch,
  coalesce(t.tag_pr, b.pr_number)                                  AS pr_number,
  CASE WHEN t.tag_pr IS NOT NULL THEN 'tag' WHEN b.pr_number IS NOT NULL THEN 'branch match' END AS pr_attribution,
  coalesce(p.title,  b.title)                                      AS pr_title,
  coalesce(p.state,  b.state)                                      AS pr_state,
  coalesce(p.author, b.author)                                     AS pr_author,
  coalesce(p.url,    b.url)                                        AS pr_url,
  t.input_tokens,
  t.output_tokens,
  t.total_tokens,
  coalesce(t.token_details.cache_read_input_tokens, 0)             AS cache_read_input_tokens,
  t.status_code,
  t.latency_ms,
  t.request_tags
FROM tagged t
LEFT JOIN __CATALOG__.__SCHEMA__.pull_requests p
  ON p.repo = t.tag_repo AND p.pr_number = t.tag_pr
LEFT JOIN prs_by_branch b
  ON t.tag_pr IS NULL AND b.repo = t.tag_repo AND b.head_branch = t.tag_branch
