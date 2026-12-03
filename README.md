# ug-pr

Sample repo used to demo **Unity Gateway coding-agent usage tracking by pull request**.
Every coding-agent session on a branch is tagged with `repo`, `branch`, and `pr` via the
`Databricks-Ai-Gateway-Request-Tags` header, so usage can be attributed to PRs in
`system.ai_gateway.usage`.

## Project
`src/telemetry` is a tiny library for parsing and summarizing industrial sensor readings.

## Usage
```python
from telemetry.readings import parse_line, average, median
from telemetry.anomalies import zscore_anomalies

lines = ["s1,1,10.0"] * 9 + ["s1,10,100.0"]   # "sensor_id,timestamp,value"
readings = [parse_line(line) for line in lines]

average(readings)                         # 19.0
median(readings)                          # 10.0
zscore_anomalies(readings, threshold=2)   # [Reading(sensor_id='s1', timestamp=10, value=100.0)]
```
