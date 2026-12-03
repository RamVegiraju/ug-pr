"""Generate coding_agent_pr_dashboard.lvdash.json (AI/BI dashboard) from readable Python.

Edit DATASETS / widgets below, then re-run:  python3 build_dashboard.py
Queries use bare view names; catalog/schema are supplied at deploy time.
"""
import json
from pathlib import Path

DATASETS = [
    {
        "name": "ds_usage",
        "displayName": "Coding-agent requests (tagged)",
        "queryLines": [
            "SELECT event_time, event_date, requester, coding_agent, agent_version, session_id, ",
            "  model, repo, branch, pr_number, pr_state, ",
            "  coalesce(concat('#', pr_number, ' ', left(pr_title, 40)), concat('(no PR) ', branch)) AS pr_label, ",
            "  input_tokens, output_tokens, total_tokens, cache_read_input_tokens ",
            "FROM coding_agent_pr_usage",
        ],
    },
    {
        "name": "ds_prs",
        "displayName": "Pull requests with agent usage",
        "queryLines": [
            "SELECT repo, pr_number, concat('#', pr_number, ' ', title) AS pr_label, title, author, state, url, ",
            "  pr_date, created_at, merged_at, hours_to_merge, lines_changed, ",
            "  CASE WHEN agent_assisted THEN 'Agent-assisted' ELSE 'No agent usage' END AS agent_assisted_label, ",
            "  CAST(agent_assisted AS INT) AS agent_assisted_int, ",
            "  agent_requests, agent_sessions, agent_users, coding_agents, models, total_tokens, tokens_per_line_changed ",
            "FROM pr_summary ",
            "ORDER BY total_tokens DESC",
        ],
    },
]

COMPACT = {"type": "number", "abbreviation": "compact", "decimalPlaces": {"type": "max", "places": 1}}


def text(name, lines, x, y, w, h):
    return {"widget": {"name": name, "multilineTextboxSpec": {"lines": lines}},
            "position": {"x": x, "y": y, "width": w, "height": h}}


def counter(name, title, ds, field, expr, x, y, fmt=None, period=True, description=None):
    fields = [{"name": field, "expression": expr}]
    enc = {"value": {"fieldName": field, "displayName": title}}
    if fmt:
        enc["value"]["format"] = fmt
    if period:
        fields.append({"name": "daily(event_date)", "expression": 'DATE_TRUNC("DAY", `event_date`)'})
        enc["period"] = {"fieldName": "daily(event_date)"}
    frame = {"showTitle": True, "title": title}
    if description:
        frame |= {"description": description, "showDescription": True}
    return {"widget": {"name": name,
                       "queries": [{"name": "main_query", "query": {"datasetName": ds, "fields": fields, "disaggregated": False}}],
                       "spec": {"version": 2, "widgetType": "counter", "encodings": enc, "frame": frame}},
            "position": {"x": x, "y": y, "width": 3, "height": 3}}


def bar(name, title, ds, cat, cat_name, val_expr, val_field, val_name, x, y, w=6, h=6, color=None, horizontal=True):
    fields = [{"name": cat, "expression": f"`{cat}`"}, {"name": val_field, "expression": val_expr}]
    cat_enc = {"fieldName": cat, "displayName": cat_name,
               "scale": {"type": "categorical", "sort": {"by": "y-reversed" if not horizontal else "x-reversed"}}}
    val_enc = {"fieldName": val_field, "displayName": val_name, "scale": {"type": "quantitative"}, "format": COMPACT}
    enc = {"x": val_enc, "y": cat_enc} if horizontal else {"x": cat_enc, "y": val_enc}
    if color:
        fields.append({"name": color[0], "expression": f"`{color[0]}`"})
        enc["color"] = {"fieldName": color[0], "displayName": color[1], "scale": {"type": "categorical"}}
    return {"widget": {"name": name,
                       "queries": [{"name": "main_query", "query": {"datasetName": ds, "fields": fields, "disaggregated": False}}],
                       "spec": {"version": 3, "widgetType": "bar", "encodings": enc,
                                "frame": {"showTitle": True, "title": title}}},
            "position": {"x": x, "y": y, "width": w, "height": h}}


def filt(name, title, wtype, bindings, x, w=4):
    """bindings: list of (dataset, field)."""
    queries, fields = [], []
    for ds, f in bindings:
        q = f"{ds}_{f}"
        queries.append({"name": q, "query": {"datasetName": ds, "fields": [{"name": f, "expression": f"`{f}`"}], "disaggregated": False}})
        fields.append({"fieldName": f, "displayName": title, "queryName": q})
    return {"widget": {"name": name, "queries": queries,
                       "spec": {"version": 2, "widgetType": wtype, "encodings": {"fields": fields},
                                "frame": {"showTitle": True, "title": title}}},
            "position": {"x": x, "y": 0, "width": w, "height": 2}}


layout = [
    text("title", [
        "## Coding-agent usage by pull request\n", "\n",
        "Unity Gateway requests tagged with `repo`, `branch`, `pr` via the `Databricks-Ai-Gateway-Request-Tags` header ",
        "(set automatically by the `agent-pr` launcher), joined to GitHub PR metadata. ",
        "Sessions that start before a PR exists are matched to it by repo + branch. ",
        "Source: `system.ai_gateway.usage` → views `coding_agent_pr_usage`, `pr_summary`.",
    ], 0, 0, 12, 2),
    counter("kpi_requests", "Tagged agent requests", "ds_usage", "count(event_time)", "COUNT(`event_time`)", 0, 2),
    counter("kpi_tokens", "Total tokens", "ds_usage", "sum(total_tokens)", "SUM(`total_tokens`)", 3, 2, fmt=COMPACT),
    counter("kpi_prs", "PRs with agent usage", "ds_usage", "countdistinct(pr_number)", "COUNT(DISTINCT `pr_number`)", 6, 2),
    counter("kpi_assisted", "Agent-assisted PR rate", "ds_prs", "avg(agent_assisted_int)", "AVG(`agent_assisted_int`)", 9, 2,
            fmt={"type": "number-percent", "decimalPlaces": {"type": "max", "places": 0}}, period=False,
            description="Share of synced PRs with ≥1 tagged agent request"),
    bar("bar_tokens_by_pr", "Tokens by PR (and coding agent)", "ds_usage", "pr_label", "PR",
        "SUM(`total_tokens`)", "sum(total_tokens)", "Tokens", 0, 5, color=("coding_agent", "Coding agent")),
    {"widget": {"name": "line_daily_tokens",
                "queries": [{"name": "main_query", "query": {"datasetName": "ds_usage", "disaggregated": False, "fields": [
                    {"name": "hourly(event_time)", "expression": 'DATE_TRUNC("HOUR", `event_time`)'},
                    {"name": "sum(total_tokens)", "expression": "SUM(`total_tokens`)"},
                    {"name": "repo", "expression": "`repo`"}]}}],
                "spec": {"version": 3, "widgetType": "bar", "encodings": {
                    "x": {"fieldName": "hourly(event_time)", "displayName": "Hour", "scale": {"type": "temporal"}},
                    "y": {"fieldName": "sum(total_tokens)", "displayName": "Tokens", "scale": {"type": "quantitative"}, "format": COMPACT},
                    "color": {"fieldName": "repo", "displayName": "Repo", "scale": {"type": "categorical"}}},
                    "frame": {"showTitle": True, "title": "Tokens over time by repo",
                              "description": "Switch to DAY/WEEK grain once volume grows", "showDescription": True}}},
     "position": {"x": 6, "y": 5, "width": 6, "height": 6}},
    bar("bar_tokens_by_dev", "Tokens by developer", "ds_usage", "requester", "Developer",
        "SUM(`total_tokens`)", "sum(total_tokens)", "Tokens", 0, 11, color=("model", "Model")),
    bar("bar_tokens_by_state", "Avg tokens per PR by PR state", "ds_prs", "state", "PR state",
        "AVG(`total_tokens`)", "avg(total_tokens)", "Avg tokens / PR", 6, 11, horizontal=False,
        color=("agent_assisted_label", "Agent usage")),
    {"widget": {"name": "tbl_prs",
                "queries": [{"name": "main_query", "query": {"datasetName": "ds_prs", "disaggregated": True, "fields": [
                    {"name": f, "expression": f"`{f}`"} for f in
                    ["repo", "pr_number", "title", "author", "state", "agent_sessions", "agent_requests", "agent_users",
                     "coding_agents", "models", "total_tokens", "lines_changed", "tokens_per_line_changed",
                     "hours_to_merge", "url"]]}}],
                "spec": {"version": 2, "widgetType": "table", "encodings": {"columns": [
                    {"fieldName": "repo", "displayName": "Repo"},
                    {"fieldName": "pr_number", "displayName": "PR", "link": {"templatedURL": "{{url}}"}},
                    {"fieldName": "title", "displayName": "Title"},
                    {"fieldName": "author", "displayName": "Author"},
                    {"fieldName": "state", "displayName": "State"},
                    {"fieldName": "agent_sessions", "displayName": "Agent sessions"},
                    {"fieldName": "agent_requests", "displayName": "Requests"},
                    {"fieldName": "agent_users", "displayName": "Devs"},
                    {"fieldName": "coding_agents", "displayName": "Agents"},
                    {"fieldName": "models", "displayName": "Models"},
                    {"fieldName": "total_tokens", "displayName": "Tokens", "format": COMPACT},
                    {"fieldName": "lines_changed", "displayName": "Lines changed"},
                    {"fieldName": "tokens_per_line_changed", "displayName": "Tokens / line"},
                    {"fieldName": "hours_to_merge", "displayName": "Hours to merge"}]},
                    "frame": {"showTitle": True, "title": "Pull requests: agent usage vs outcome"}}},
     "position": {"x": 0, "y": 17, "width": 12, "height": 7}},
]

filters = [
    filt("f_date", "Date", "filter-date-range-picker", [("ds_usage", "event_date"), ("ds_prs", "pr_date")], 0),
    filt("f_repo", "Repo", "filter-multi-select", [("ds_usage", "repo"), ("ds_prs", "repo")], 4),
    filt("f_agent", "Coding agent", "filter-multi-select", [("ds_usage", "coding_agent")], 8),
]

dashboard = {
    "datasets": DATASETS,
    "pages": [
        {"name": "pr_usage", "displayName": "Usage by PR", "pageType": "PAGE_TYPE_CANVAS",
         "layoutVersion": "GRID_V1", "layout": layout},
        {"name": "filters", "displayName": "Filters", "pageType": "PAGE_TYPE_GLOBAL_FILTERS",
         "layoutVersion": "GRID_V1", "layout": filters},
    ],
    "uiSettings": {"theme": {
        "canvasBackgroundColor": {"light": "#FCFCFC", "dark": "#1F272D"},
        "widgetBackgroundColor": {"light": "#FFFFFF", "dark": "#11171C"},
        "widgetBorderColor": {"light": "#FFFFFF", "dark": "#11171C"},
        "fontColor": {"light": "#11171C", "dark": "#E8ECF0"},
        "selectionColor": {"light": "#2272B4", "dark": "#8ACAFF"},
        "visualizationColors": ["#0072B2", "#E69F00", "#009E73", "#CC79A7", "#D55E00", "#56B4E9", "#F0E442"],
        "widgetHeaderAlignment": "LEFT"}},
}

out = Path(__file__).with_name("coding_agent_pr_dashboard.lvdash.json")
out.write_text(json.dumps(dashboard, indent=2))
print(f"wrote {out}")
