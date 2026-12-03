import pytest

from telemetry.anomalies import zscore_anomalies
from telemetry.readings import parse_line


def _rs(*values):
    return [parse_line(f"a,{i},{v}") for i, v in enumerate(values)]


def test_flags_outlier_above_threshold():
    # ten 10s and one 20: mean ~10.9, z of 20 is ~3.2, z of each 10 is ~-0.3
    rs = _rs(*([10] * 10 + [20]))
    assert [r.value for r in zscore_anomalies(rs, threshold=2.0)] == [20.0]


def test_flags_negative_outliers_by_magnitude():
    rs = _rs(*([10] * 10 + [-10]))
    assert [r.value for r in zscore_anomalies(rs, threshold=2.0)] == [-10.0]


def test_no_anomalies_when_within_threshold():
    # mean 5, stddev 2; the largest |z| is 2.0 (for the 9)
    rs = _rs(2, 4, 4, 4, 5, 5, 7, 9)
    assert zscore_anomalies(rs) == []


def test_threshold_is_strict():
    # values -1,-1,1,1 -> mean 0, stddev 1, every |z| is exactly 1.0
    rs = _rs(-1, -1, 1, 1)
    assert zscore_anomalies(rs, threshold=1.0) == []
    assert len(zscore_anomalies(rs, threshold=0.99)) == 4


def test_zero_stddev_returns_empty():
    assert zscore_anomalies(_rs(5, 5, 5, 5)) == []


def test_single_reading_returns_empty():
    assert zscore_anomalies(_rs(42)) == []


def test_empty_input_raises():
    with pytest.raises(ValueError):
        zscore_anomalies([])
