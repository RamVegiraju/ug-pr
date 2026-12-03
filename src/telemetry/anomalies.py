"""Flag sensor readings that deviate sharply from the group mean."""
from telemetry.readings import Reading, average, stddev


def zscore_anomalies(readings: list[Reading], threshold: float = 3.0) -> list[Reading]:
    """Return readings whose |z-score| exceeds ``threshold``.

    Returns an empty list when the population standard deviation is 0.
    Raises ValueError for empty input, matching ``average``/``stddev``.
    """
    sd = stddev(readings)
    if sd == 0:
        return []
    mean = average(readings)
    return [r for r in readings if abs(r.value - mean) / sd > threshold]
