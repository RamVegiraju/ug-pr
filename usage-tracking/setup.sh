#!/usr/bin/env bash
# setup.sh — deploy the coding-agent-usage-by-PR kit to a Databricks workspace. Idempotent.
#   1. SQL warehouse (created if WAREHOUSE_ID is empty)
#   2. schema + pull_requests table + views  (sql/*.sql, rendered with config.env values)
#   3. AI/BI dashboard (created if DASHBOARD_ID is empty, else updated) and published
# Requires: databricks CLI (tested with v1.20.0), jq, python3. Run: ./setup.sh   (reads ./config.env)
set -euo pipefail
cd "$(dirname "$0")"
[[ -f config.env ]] || { echo "copy config.env.example to config.env and edit it first" >&2; exit 1; }
# shellcheck disable=SC1091
source config.env
P=(--profile "$DATABRICKS_PROFILE")
set_config() { sed -i.bak "s|^$1=.*|$1=$2|" config.env && rm -f config.env.bak; }

# ---- 1. warehouse -------------------------------------------------------------------------
if [[ -z "${WAREHOUSE_ID:-}" ]]; then
  WAREHOUSE_ID=$(databricks warehouses create "${P[@]}" -o json --json '{
    "name": "ug-coding-agent-dashboards", "cluster_size": "2X-Small",
    "min_num_clusters": 1, "max_num_clusters": 1, "auto_stop_mins": 10,
    "enable_serverless_compute": true, "warehouse_type": "PRO"}' | jq -r .id)
  set_config WAREHOUSE_ID "$WAREHOUSE_ID"
  echo "created warehouse $WAREHOUSE_ID"
fi
sql() { printf "%s\n" "$1" | databricks experimental aitools tools query "${P[@]}" --warehouse "$WAREHOUSE_ID" >/dev/null; }  # stdin: SQL may start with --

# ---- 2. schema, table, views ----------------------------------------------------------------
sql "CREATE SCHEMA IF NOT EXISTS \`$CATALOG\`.\`$SCHEMA\` COMMENT 'Unity Gateway coding-agent usage by PR'"
ws_filter=""; [[ -n "${WORKSPACE_ID:-}" ]] && ws_filter="AND u.workspace_id = '$WORKSPACE_ID'"
for f in sql/*.sql; do     # one statement per file (the statement API runs one at a time)
  sql "$(sed -e "s|__CATALOG__|$CATALOG|g" -e "s|__SCHEMA__|$SCHEMA|g" -e "s|__WORKSPACE_FILTER__|$ws_filter|g" "$f")"
  echo "applied $f"
done

# ---- 3. dashboard -------------------------------------------------------------------------------
python3 dashboard/build_dashboard.py >/dev/null
json="$(cat dashboard/coding_agent_pr_dashboard.lvdash.json)"
common=(--dataset-catalog "$CATALOG" --dataset-schema "$SCHEMA" --serialized-dashboard "$json")
if [[ -z "${DASHBOARD_ID:-}" ]]; then
  me=$(databricks current-user me "${P[@]}" -o json | jq -r .userName)
  parent="${DASHBOARD_PARENT:-/Workspace/Users/$me/ug-coding-agents}"
  databricks workspace mkdirs "$parent" "${P[@]}"
  DASHBOARD_ID=$(databricks lakeview create "${P[@]}" --display-name "Coding-agent usage by PR (Unity Gateway)" \
    --warehouse-id "$WAREHOUSE_ID" "${common[@]}" --json "{\"parent_path\": \"$parent\"}" -o json | jq -r .dashboard_id)
  set_config DASHBOARD_ID "$DASHBOARD_ID"
  echo "created dashboard $DASHBOARD_ID"
else
  databricks lakeview update "$DASHBOARD_ID" "${P[@]}" --warehouse-id "$WAREHOUSE_ID" "${common[@]}" >/dev/null
  echo "updated dashboard $DASHBOARD_ID"
fi
# EMBED_CREDENTIALS=true: viewers' queries run as the publisher, so they don't need their own grants
# on system.ai_gateway.usage (admin-only by default). Set false to make each viewer use their own access.
databricks lakeview publish "$DASHBOARD_ID" "${P[@]}" --warehouse-id "$WAREHOUSE_ID" \
  --embed-credentials="${EMBED_CREDENTIALS:-true}" >/dev/null
host=$(databricks auth describe "${P[@]}" -o json | jq -r '.details.host // .host')
echo "published: ${host%/}/sql/dashboardsv3/$DASHBOARD_ID/published"
