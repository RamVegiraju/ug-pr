#!/usr/bin/env bash
# run_demo_sessions.sh — generate REAL coding-agent traffic for the PR-usage dashboard.
#
# Seeds a NEW, EMPTY GitHub repo with a tiny Python library (demo/sample-app), then runs headless
# Claude Code sessions through Unity Gateway (agent-pr -> ug claude) on feature branches, opens real
# PRs, merges some, and syncs PR metadata into Unity Catalog. Exercises every attribution path:
#   1. session BEFORE the PR exists  -> tags {repo, branch}      -> matched to PR by branch
#   2. session AFTER the PR exists   -> tags {repo, branch, pr}  -> matched by pr tag
#   3. two sessions on one PR        -> multiple sessions per PR
#   4. a PR with no agent usage      -> shows up as "No agent usage" in pr_summary
#
# Usage:   gh repo create <owner>/<name> --private      # must be empty
#          ./demo/run_demo_sessions.sh <owner>/<name>
# Needs:   ../config.env (see setup.sh), ug configured for the workspace (ug configure --workspace <url>
#          --agents claude), gh authenticated with push rights, Claude Code installed.
# Run it from your own terminal: on machines with managed Claude Code settings, ug may prompt for sudo.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
KIT="$(dirname "$HERE")"
AGENT_PR="$KIT/agent-pr"
GH_REPO="${1:?usage: run_demo_sessions.sh <owner>/<new-empty-repo>}"
[[ "$(gh repo view "$GH_REPO" --json isEmpty -q .isEmpty)" == "true" ]] \
  || { echo "$GH_REPO is not empty; create a new repo for each demo run" >&2; exit 1; }

REPO_DIR="$(mktemp -d)/$(basename "$GH_REPO")"
gh repo clone "$GH_REPO" "$REPO_DIR" -- -q
cp -R "$HERE/sample-app/." "$REPO_DIR/"
cd "$REPO_DIR"
printf '# %s\n\nSample library used to demo Unity Gateway coding-agent usage by PR.\n' "$(basename "$GH_REPO")" > README.md
git checkout -q -b main && git add -A && git commit -q -m "Initial telemetry library" && git push -q -u origin main
gh repo edit "$GH_REPO" --default-branch main >/dev/null
echo "seeded $GH_REPO in $REPO_DIR"
session() {  # session <model> <prompt>
  "$AGENT_PR" claude --model "$1" -- -p "$2 Keep changes minimal. Run the tests with python -m pytest. Do not commit." \
    --permission-mode acceptEdits --allowedTools "Read,Edit,Write,Glob,Grep,Bash(python -m pytest:*),Bash(python3 -m pytest:*),Bash(pytest:*)" | tail -5
}
branch() { git checkout -q main && git pull -q --ff-only && git checkout -q -B "$1"; }
ship()   { git add -A && git commit -q -m "$1" && git push -q -u origin HEAD --force-with-lease; }
merge_pr(){ for i in 1 2 3 4 5; do gh pr merge "$1" --squash >/dev/null 2>&1 && return 0; sleep 5; done; echo "could not merge #$1" >&2; return 1; }  # GitHub computes mergeability async
open_pr(){ gh pr create --title "$1" --body "$2" --base main --head "$(git branch --show-current)" >/dev/null; gh pr view --json number -q .number; }

echo "== 1/4 feat/median-and-stats: agent session first, PR opened afterwards (branch match)"
branch feat/median-and-stats
session system.ai.claude-sonnet-5-5 "Add median(readings) and stddev(readings) (population) to src/telemetry/readings.py with tests in tests/test_readings.py. Raise ValueError on empty input, also for average()."
ship "Add median and stddev"
pr1=$(open_pr "Add median and stddev statistics" "Agent-assisted (Claude Code via Unity Gateway).")
merge_pr "$pr1" && echo "merged #$pr1"

echo "== 2/4 feat/csv-loader: PR opened first, session tagged with pr number"
branch feat/csv-loader
git commit -q --allow-empty -m "Start CSV loader" && git push -q -u origin HEAD --force-with-lease
pr2=$(open_pr "Add CSV file loader" "Agent-assisted (Claude Code via Unity Gateway).")
session system.ai.claude-sonnet-5-5 "Add load_file(path) to src/telemetry/readings.py that returns a list of Reading from a text file, skipping blank lines and lines starting with '#'. Add tests using pytest's tmp_path."
ship "Add load_file" && merge_pr "$pr2" && echo "merged #$pr2"

echo "== 3/4 feat/anomaly-detection: two sessions on the same PR (left open)"
branch feat/anomaly-detection
session system.ai.claude-haiku-5-5 "Create src/telemetry/anomalies.py with zscore_anomalies(readings, threshold=3.0) returning readings whose z-score magnitude exceeds threshold (empty list if stddev is 0). Add tests in tests/test_anomalies.py."
ship "Add z-score anomaly detection"
pr3=$(open_pr "Add z-score anomaly detection" "Agent-assisted; follow-up session adds docs.")
session system.ai.claude-sonnet-5-5 "Add a short 'Usage' section to README.md showing parse_line, average, median and zscore_anomalies with a small example. Add docstrings to public functions in src/telemetry/anomalies.py."
ship "Document anomaly detection"
echo "left open #$pr3"

echo "== 4/4 docs/contributing: human-only PR, no agent usage (merged)"
branch docs/contributing
printf '# Contributing\n\nRun `python -m pytest` before opening a PR.\n' > CONTRIBUTING.md
ship "Add CONTRIBUTING"
pr4=$(open_pr "Add contributing guide" "Written by hand, no coding agent.")
merge_pr "$pr4" && echo "merged #$pr4"
git checkout -q main && git pull -q --ff-only

echo "== Syncing PR metadata to Unity Catalog"
"$KIT/sync_prs.sh" "$GH_REPO"
echo "Done. Usage rows land in system.ai_gateway.usage within about an hour; the dashboard picks them up automatically."
