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


def load_file(path) -> list[Reading]:
    """Read Readings from a text file, skipping blank lines and '#' comments."""
    with open(path, encoding="utf-8") as f:
        return [
            parse_line(line)
            for line in f
            if line.strip() and not line.lstrip().startswith("#")
        ]


def _values(readings: list[Reading]) -> list[float]:
    if not readings:
        raise ValueError("readings must not be empty")
    return [r.value for r in readings]


def average(readings: list[Reading]) -> float:
    values = _values(readings)
    return sum(values) / len(values)


def median(readings: list[Reading]) -> float:
    values = sorted(_values(readings))
    mid = len(values) // 2
    if len(values) % 2:
        return values[mid]
    return (values[mid - 1] + values[mid]) / 2


def stddev(readings: list[Reading]) -> float:
    """Population standard deviation."""
    values = _values(readings)
    mean = sum(values) / len(values)
    return (sum((v - mean) ** 2 for v in values) / len(values)) ** 0.5
