# ug-pr

Sample repo used to demo **Unity Gateway coding-agent usage tracking by pull request**.
Every coding-agent session on a branch is tagged with `repo`, `branch`, and `pr` via the
`Databricks-Ai-Gateway-Request-Tags` header, so usage can be attributed to PRs in
`system.ai_gateway.usage`.

## Project
`src/telemetry` is a tiny library for parsing and summarizing industrial sensor readings.
