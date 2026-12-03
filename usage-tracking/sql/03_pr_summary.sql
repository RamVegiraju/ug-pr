-- One row per PR (including PRs with no agent usage) with rolled-up coding-agent usage.
CREATE OR REPLACE VIEW __CATALOG__.__SCHEMA__.pr_summary
COMMENT 'One row per GitHub PR with rolled-up coding-agent usage (0 if no agent traffic was tagged to it).'
AS
WITH agg AS (
  SELECT repo, pr_number,
         count(*)                   AS agent_requests,
         count(DISTINCT session_id) AS agent_sessions,
         count(DISTINCT requester)  AS agent_users,
         array_join(array_sort(collect_set(coding_agent)), ', ') AS coding_agents,
         array_join(array_sort(collect_set(model)), ', ')        AS models,
         sum(input_tokens)  AS input_tokens,
         sum(output_tokens) AS output_tokens,
         sum(total_tokens)  AS total_tokens,
         min(event_time)    AS first_agent_activity,
         max(event_time)    AS last_agent_activity
  FROM __CATALOG__.__SCHEMA__.coding_agent_pr_usage
  WHERE pr_number IS NOT NULL
  GROUP BY repo, pr_number
)
SELECT
  p.repo, p.pr_number, p.title, p.author, p.state, p.url, p.head_branch,
  p.created_at, p.merged_at,
  date(coalesce(p.merged_at, p.created_at))                          AS pr_date,
  round((unix_timestamp(p.merged_at) - unix_timestamp(p.created_at)) / 3600, 2) AS hours_to_merge,
  p.additions, p.deletions, p.additions + p.deletions                AS lines_changed,
  a.agent_requests IS NOT NULL                                       AS agent_assisted,
  coalesce(a.agent_requests, 0) AS agent_requests,
  coalesce(a.agent_sessions, 0) AS agent_sessions,
  coalesce(a.agent_users, 0)    AS agent_users,
  a.coding_agents, a.models,
  coalesce(a.input_tokens, 0)   AS input_tokens,
  coalesce(a.output_tokens, 0)  AS output_tokens,
  coalesce(a.total_tokens, 0)   AS total_tokens,
  round(a.total_tokens / nullif(p.additions + p.deletions, 0), 1)    AS tokens_per_line_changed,
  a.first_agent_activity, a.last_agent_activity
FROM __CATALOG__.__SCHEMA__.pull_requests p
LEFT JOIN agg a ON a.repo = p.repo AND a.pr_number = p.pr_number
