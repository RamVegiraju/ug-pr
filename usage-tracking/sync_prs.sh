#!/usr/bin/env bash
# sync_prs.sh — upsert GitHub PR metadata into a Unity Catalog table so coding-agent usage
# (system.ai_gateway.usage.request_tags) can be joined to PR outcomes (merged? size? time-to-merge?).
#
# Usage:  sync_prs.sh [<owner/repo> ...]       (default: GH_REPOS from config.env)
# Config: config.env next to this script (DATABRICKS_PROFILE, WAREHOUSE_ID, CATALOG, SCHEMA, GH_REPOS).
#         Without config.env, set them in the environment.
#         PR_TABLE  default <CATALOG>.<SCHEMA>.pull_requests
#         PR_LIMIT  PRs per repo, most recent first (default 200)
# Needs:  gh (authenticated: gh auth login), jq, databricks CLI.
#
# Production options: run this on a schedule (cron / Databricks job / GitHub Action on
# pull_request events) or replace it with any GitHub ingestion you already have — the
# dashboard only needs the columns of PR_TABLE.
set -euo pipefail
cfg="$(dirname "$0")/config.env"
# shellcheck disable=SC1090
[[ -f "$cfg" ]] && source "$cfg"
: "${DATABRICKS_PROFILE:?}" "${WAREHOUSE_ID:?}"
PR_TABLE="${PR_TABLE:-${CATALOG:?}.${SCHEMA:?}.pull_requests}"
PR_LIMIT="${PR_LIMIT:-200}"
[[ $# -gt 0 ]] || { read -r -a repos <<<"${GH_REPOS:?pass repos or set GH_REPOS}"; set -- "${repos[@]}"; }

for repo in "$@"; do
  # Build a VALUES list from gh output; jq's @json gives safely-escaped string literals
  # (SQL string literals accept the same escapes as JSON for quotes/backslashes).
  values="$(gh pr list --repo "$repo" --state all --limit "$PR_LIMIT" \
    --json number,headRefName,title,author,state,createdAt,mergedAt,closedAt,additions,deletions,changedFiles,url |
    jq -r --arg repo "$repo" '
      def s: if . == null then "NULL" else (tostring | @json) end;
      def ts: if . == null then "NULL" else "TIMESTAMP " + (. | @json) end;
      map("(\($repo|s), \(.number|s), \(.headRefName|s), \(.title|s), \(.author.login|s), \(.state|s), " +
          "\(.createdAt|ts), \(.mergedAt|ts), \(.closedAt|ts), \(.additions), \(.deletions), \(.changedFiles), \(.url|s))")
      | join(",\n")')"
  [[ -n "$values" ]] || { echo "sync_prs: no PRs in $repo"; continue; }

  databricks experimental aitools tools query --profile "$DATABRICKS_PROFILE" --warehouse "$WAREHOUSE_ID" "
    MERGE INTO $PR_TABLE t
    USING (SELECT *, current_timestamp() AS synced_at FROM VALUES
      $values
      AS v(repo, pr_number, head_branch, title, author, state, created_at, merged_at, closed_at,
           additions, deletions, changed_files, url)) s
    ON t.repo = s.repo AND t.pr_number = s.pr_number
    WHEN MATCHED THEN UPDATE SET *
    WHEN NOT MATCHED THEN INSERT *" >/dev/null
  echo "sync_prs: upserted $(jq -n --arg v "$values" '$v | split("\n") | length') PRs from $repo into $PR_TABLE"
done
