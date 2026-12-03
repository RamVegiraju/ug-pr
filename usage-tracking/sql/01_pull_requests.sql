CREATE TABLE IF NOT EXISTS __CATALOG__.__SCHEMA__.pull_requests (
  repo STRING COMMENT 'owner/name, matches request_tags[repo]',
  pr_number STRING COMMENT 'matches request_tags[pr]',
  head_branch STRING COMMENT 'matches request_tags[branch]; attributes sessions that ran before the PR was opened',
  title STRING, author STRING,
  state STRING COMMENT 'OPEN | MERGED | CLOSED',
  created_at TIMESTAMP, merged_at TIMESTAMP, closed_at TIMESTAMP,
  additions INT, deletions INT, changed_files INT, url STRING,
  synced_at TIMESTAMP
) COMMENT 'GitHub pull request metadata, loaded by sync_prs.sh. Joined to system.ai_gateway.usage request_tags.'
