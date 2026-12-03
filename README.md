# Coding-agent usage by pull request with Databricks Unity Gateway

Track how much coding-agent usage (Claude Code, Codex, and other agents run through
[Unity Gateway](https://docs.databricks.com/aws/en/ai-gateway/index)) goes into each pull request,
and relate it to PR outcomes: merged or not, lines changed, time to merge, PRs with no agent usage.

The built-in Unity Gateway usage dashboard covers users, agents, models, sessions, and spend, but it
can't show usage by PR. This kit adds that using two documented building blocks:
[request tags](https://docs.databricks.com/aws/en/ai-gateway/request-tagging) and the
[`system.ai_gateway.usage`](https://docs.databricks.com/aws/en/ai-gateway/usage-tracking) system table.

All data shown is real: Claude Code sessions run through Unity Gateway on real PRs in this repo
(PRs #1–#4). Nothing is synthetic.

## TL;DR: who does what

| Who | Once | Ongoing |
|---|---|---|
| **Platform admin** | `cd usage-tracking && cp config.env.example config.env`, edit it, then `./setup.sh` ([step 1](#1-deploy-the-tables-views-and-dashboard)) | Schedule `./sync_prs.sh` ([step 3](#3-sync-pr-metadata-schedule-this)) |
| **Each developer** | `ug configure --workspace <url> --agents claude` ([step 2](#2-point-your-coding-agents-at-the-workspace-and-launch-them-through-agent-pr)) | Start agents with `agent-pr claude` instead of `claude` |
| **Anyone** | | Open the dashboard URL printed by `setup.sh` (data arrives within about an hour) |

```
 developer / CI                         Unity Gateway                       Unity Catalog
┌──────────────────┐  header:          ┌──────────────┐               ┌────────────────────────────┐
│ agent-pr claude  │  Databricks-Ai-   │ model        │  logs to      │ system.ai_gateway.usage    │
│  (git + gh →     │──Gateway-Request──▶ services     │──────────────▶│   .request_tags{repo,      │
│  repo/branch/pr) │  -Tags: {...}     │ (system.ai.*)│               │    branch, pr}             │
└──────────────────┘                   └──────────────┘               └─────────────┬──────────────┘
┌──────────────────┐       MERGE                                                    │ join
│ sync_prs.sh      │──────────────────────────────────────────────▶ pull_requests ──┤
│ (GitHub API)     │                                                                ▼
└──────────────────┘                     views: coding_agent_pr_usage, pr_summary → AI/BI dashboard
```

## Repository layout

| Path | What it is |
|---|---|
| `usage-tracking/agent-pr` | Launcher. Reads `repo`, `branch`, and `pr` from `git` + `gh` and starts the agent with the request-tags header. |
| `usage-tracking/sync_prs.sh` | Upserts GitHub PR metadata into `<catalog>.<schema>.pull_requests`. Idempotent. |
| `usage-tracking/setup.sh` | One-command deploy: warehouse, schema, table, views, dashboard (create or update, then publish). Idempotent. |
| `usage-tracking/config.env.example` | All settings in one place. Copy it to `config.env` (gitignored). |
| `usage-tracking/sql/` | Table and view definitions, one statement per file, with `__CATALOG__`, `__SCHEMA__`, and `__WORKSPACE_FILTER__` placeholders. |
| `usage-tracking/dashboard/build_dashboard.py` | Generates the AI/BI dashboard JSON. Edit it here, then re-run `setup.sh`. |
| `usage-tracking/demo/run_demo_sessions.sh` | Generates real demo traffic on a new GitHub repo: seeds it, runs Claude Code sessions, opens and merges PRs, syncs. |
| `usage-tracking/demo/sample-app/` | The starting point of the tiny Python library the demo agents work on. |
| `src/`, `tests/` | That library as changed by the demo PRs in this repo. |

## Reproduce end to end

### Prerequisites
- A workspace in a [Unity Gateway supported region](https://docs.databricks.com/aws/en/resources/feature-region-support#model-serving-features-availability) with Unity Catalog.
- Read access to `system.ai_gateway.usage`. By default only users who are both account admin and metastore admin can read it; others need a [grant](https://docs.databricks.com/aws/en/admin/system-tables/index#grant-access).
- `CREATE SCHEMA` on the target catalog, and permission to create a SQL warehouse (or an existing warehouse id).
- Local tools: [Databricks CLI](https://docs.databricks.com/aws/en/dev-tools/cli/install) (tested with v1.20.0; uses `experimental aitools`), `jq`, `python3`, `git`, [`gh`](https://cli.github.com/) (`gh auth login`), [`ug`](https://docs.databricks.com/aws/en/ai-gateway/coding-agent-quickstart) and Claude Code for the demo.

### 1. Deploy the tables, views, and dashboard
```bash
databricks auth login --host https://<workspace-url> --profile my-workspace
cd usage-tracking
cp config.env.example config.env     # set DATABRICKS_PROFILE, CATALOG, SCHEMA, WORKSPACE_ID, GH_REPOS
./setup.sh                           # prints the published dashboard URL; writes new ids back to config.env
```
Re-run `./setup.sh` any time you change `sql/` or `dashboard/`. It updates the same dashboard in place, so links keep working.

### 2. Point your coding agents at the workspace and launch them through `agent-pr`
```bash
uv tool install git+https://github.com/databricks/unity-gateway      # ug, see the quickstart doc
ug configure --workspace https://<workspace-url> --agents claude      # add codex, opencode, ... as needed
cd /path/to/your/repo && /path/to/usage-tracking/agent-pr claude      # or: agent-pr codex
```
`agent-pr` prints the tags it sends, for example
`{"repo":"my-org/my-repo","branch":"feat/x","pr":"42"}`. Put it on your `PATH` or alias `claude=agent-pr claude`.

### 3. Sync PR metadata (schedule this)
```bash
./sync_prs.sh                       # repos from GH_REPOS in config.env, or pass owner/repo args
```

### 4. Open the dashboard
Usage records typically arrive within an hour ([docs](https://docs.databricks.com/aws/en/ai-gateway/usage-tracking#query-the-usage-table)).
The dashboard reads the views live, so new data shows up on refresh.

### Optional: generate real demo traffic in about 10 minutes
```bash
gh repo create <owner>/ug-pr-demo-2 --private        # must be a NEW, empty repo
./demo/run_demo_sessions.sh <owner>/ug-pr-demo-2      # run in your own terminal (see the sudo caveat)
# then add the repo to GH_REPOS in config.env
```
It runs 5 headless Claude Code sessions and opens 4 PRs, merging 3. It covers each attribution path:
a session before its PR exists, a session tagged with a PR number, two sessions on one PR, and a
human-only PR.

## How it works

### Tagging (the only change on developer machines)
Unity Gateway logs the JSON in the `Databricks-Ai-Gateway-Request-Tags` HTTP header into
`system.ai_gateway.usage.request_tags` ([Request tagging](https://docs.databricks.com/aws/en/ai-gateway/request-tagging)).
`agent-pr` sets that header in one of two ways:

| Mode | How the header is set | When |
|---|---|---|
| `ug` (default if installed) | exports `AI_GATEWAY_REQUEST_TAGS='{"repo":...}'`; `ug` adds the header for claude, codex, opencode, copilot, pi, kilo, antigravity | Recommended |
| `direct` (Claude Code only) | `ANTHROPIC_CUSTOM_HEADERS` with the tags header, per [Configure Claude Code manually](https://docs.databricks.com/aws/en/ai-gateway/coding-agent-claude) | No `ug` |

Any other client can send the same header itself. The request-tagging docs show the REST, OpenAI SDK,
and Anthropic SDK forms.

### Attribution rules (`coding_agent_pr_usage`)
1. The request has a `pr` tag: it's attributed to that PR (`pr_attribution = 'tag'`).
2. There's no `pr` tag, which happens when the agent ran before the PR was opened: it's matched to the latest PR whose head branch equals the `branch` tag (`'branch match'`).
3. Neither applies: it shows as `(no PR) <branch>` on the dashboard.

### Data model
| Object | Grain | Key columns |
|---|---|---|
| `system.ai_gateway.usage` | one row per gateway request | `request_tags`, `session_metadata.coding_agent`, `session_metadata.client_session_id`, `requester`, tokens |
| `pull_requests` (table) | one row per PR | `repo`, `pr_number`, `head_branch`, `state`, `merged_at`, `additions`, `deletions` |
| `coding_agent_pr_usage` (view) | one row per tagged request | plus `pr_number`, `pr_attribution`, `pr_title`, `pr_state` |
| `pr_summary` (view) | one row per PR, including PRs with no agent usage | `agent_assisted`, `agent_sessions`, `total_tokens`, `tokens_per_line_changed`, `hours_to_merge` |

### Dashboard
KPIs (tagged requests, tokens, PRs with agent usage, agent-assisted PR rate), tokens by PR and agent,
tokens over time by repo, tokens by developer and model, average tokens per PR by state, and a PR
table linking to GitHub. Global filters: date, repo, coding agent.

## How to adjust

| Want | Change |
|---|---|
| More dimensions (team, ticket, cost center) | `AGENT_PR_EXTRA_TAGS='{"team":"controls"}' agent-pr claude`. Add `t.request_tags['team'] AS team` to `sql/02_...sql` and a filter in `build_dashboard.py`, then `./setup.sh`. |
| Different tag key names | Edit the `request_tags[...]` lookups at the top of `sql/02_coding_agent_pr_usage.sql`. |
| Account-wide instead of one workspace | Leave `WORKSPACE_ID` empty in `config.env`, then `./setup.sh`. |
| GitHub Enterprise, GitLab, Azure DevOps | Fill `pull_requests` with the same columns from any source. `sync_prs.sh` is one loader; `gh` supports GHES via `GH_HOST`. |
| Keep PRs fresh | Schedule `sync_prs.sh` (cron, a Databricks job, or a GitHub Action on `pull_request` events). |
| CI agents (for example PR review bots) | Set `AGENT_PR_NUMBER=${{ github.event.pull_request.number }}` and `AGENT_PR_BRANCH=${{ github.head_ref }}` before calling `agent-pr`. |
| Enforce tagging | A [service policy](https://docs.databricks.com/aws/en/data-governance/unity-catalog/service-policies/policy-function-reference#request-tags) can require a tag before a request is allowed. |
| Dollars instead of tokens | Use the built-in dashboard's Spend tab next to this one, or join to `system.billing.usage`. |

## Built-in dashboard vs. this one, and why it isn't on the Unity Gateway page

- **Govern > Usage Dashboard** on the Unity Gateway page opens the built-in dashboard. Only account admins can create it (**Govern > Create Usage Dashboard**). It has Overview, Spend, Coding Agents, Smart Routing, MCPs, Skills, and Performance tabs, and its Spend tab can attribute spend through request tags ([docs](https://docs.databricks.com/aws/en/ai-gateway/usage-tracking#built-in-usage-dashboard)).
- The Unity Gateway page links only to that built-in dashboard. There's no documented way to add a custom dashboard there, so this one lives under **Dashboards** and in the workspace folder.
- You can add a "By PR" page to the built-in dashboard, since it's a normal AI/BI dashboard. But updating it "replaces the dashboard content with the latest template and can overwrite customizations", and **Automatic updates** applies new templates when an admin visits the page. Turn that off or keep a copy.
- Suggested demo: the built-in dashboard for adoption and spend, this one for PR attribution. Both read `system.ai_gateway.usage`.

## Caveats and troubleshooting

- **Delay:** usage records typically arrive within an hour. Expect an empty dashboard right after the first run.
- **Tags are reported by the client**, like `coding_agent` itself ([docs](https://docs.databricks.com/aws/en/ai-gateway/usage-tracking#session-metadata)). Use them for attribution; use service policies for enforcement.
- **`AI_GATEWAY_REQUEST_TAGS`** is read by `ug` (`src/ucode/agents/request_tags.py` in [databricks/unity-gateway](https://github.com/databricks/unity-gateway)) but isn't in the public docs yet. The header itself is documented.
- **Machines with managed Claude Code or Codex settings** (`/Library/Application Support/ClaudeCode/managed-settings.json`, `/etc/codex/managed_config.toml`, usually pushed by MDM): `ug` must rewrite these with sudo whenever the tags change, which means on each tagged launch. `ug configure --user` is refused while managed settings exist. Run tagged launches from an interactive terminal (one sudo approval lasts about 5 minutes), or work with the `ug` and MDM owners. Machines without managed settings use per-user settings and need no sudo.
- **`direct` mode on managed machines:** managed `env` overrides the process environment, so `ANTHROPIC_AUTH_TOKEN` and `ANTHROPIC_BASE_URL` from managed settings win. If they point at another workspace, you get `400 Invalid Token`. Use `ug` mode there.
- **`gh pr merge` saying "not mergeable"** right after a push is GitHub still computing mergeability. The demo script retries.
- **Access for viewers:** `setup.sh` publishes with embedded credentials (`EMBED_CREDENTIALS=true`), so viewers' queries run as the publisher and viewers only need access to the dashboard itself. Set `EMBED_CREDENTIALS=false` if each viewer should see only what their own grants allow; they then need `USE CATALOG`, `USE SCHEMA`, and `SELECT` on the two views and `pull_requests`. Unity Catalog views read `system.ai_gateway.usage` with the view owner's rights, so viewers don't need direct grants on the system table.
- **Workspace id:** the `?o=<id>` value in your workspace URL.

## Cleanup
```bash
databricks lakeview trash <DASHBOARD_ID> --profile <p>
databricks warehouses delete <WAREHOUSE_ID> --profile <p>
databricks schemas delete <catalog>.<schema> --force --profile <p>
ug configure    # re-point ug at your usual workspace if you switched it for the demo
```

## References
- Track model usage (usage table, built-in dashboard, schema): https://docs.databricks.com/aws/en/ai-gateway/usage-tracking
- Request tagging: https://docs.databricks.com/aws/en/ai-gateway/request-tagging
- Get started with coding agents (`ug`): https://docs.databricks.com/aws/en/ai-gateway/coding-agent-quickstart
- `ug` CLI reference: https://docs.databricks.com/aws/en/ai-gateway/coding-agent-ug-cli
- Claude Code via Unity Gateway: https://docs.databricks.com/aws/en/ai-gateway/coding-agent-claude
- Codex via Unity Gateway: https://docs.databricks.com/aws/en/ai-gateway/coding-agent-codex
- Supported coding agents: https://docs.databricks.com/aws/en/ai-gateway/coding-agent-supported-agents
- System tables access: https://docs.databricks.com/aws/en/admin/system-tables/index#grant-access
- AI/BI dashboards: https://docs.databricks.com/aws/en/dashboards/
- Unity Gateway source (`ug`): https://github.com/databricks/unity-gateway
