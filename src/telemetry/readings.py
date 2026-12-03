"""Parse and summarize sensor readings of the form 'sensor_id,timestamp,value'."""
from dataclasses import dataclass


@dataclass
class Reading:
    sensor_id: str
    timestamp: int
    value: float


def parse_line(line: str) -> Reading:
    sensor_id, ts, value = line.strip().split(",")
    return Reading(sensor_id, int(ts), float(value))


def average(readings: list[Reading]) -> float:
    return sum(r.value for r in readings) / len(readings)
