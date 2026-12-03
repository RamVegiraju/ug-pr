import pytest

from telemetry.readings import Reading, load_file, parse_line, average, median, stddev


def _rs(*values):
    return [parse_line(f"a,{i},{v}") for i, v in enumerate(values)]


def test_parse_line():
    r = parse_line("pump-1,1700000000,42.5")
    assert r.sensor_id == "pump-1" and r.timestamp == 1700000000 and r.value == 42.5


def test_average():
    rs = [parse_line("a,1,1.0"), parse_line("a,2,3.0")]
    assert average(rs) == 2.0


def test_median_odd():
    assert median(_rs(5, 1, 3)) == 3


def test_median_even():
    assert median(_rs(4, 1, 3, 2)) == 2.5


def test_stddev_population():
    assert stddev(_rs(2, 4, 4, 4, 5, 5, 7, 9)) == 2.0


def test_load_file_skips_blanks_and_comments(tmp_path):
    p = tmp_path / "readings.txt"
    p.write_text("# header\na,1,1.5\n\n   \n# note\nb,2,2.5\n")
    assert load_file(p) == [Reading("a", 1, 1.5), Reading("b", 2, 2.5)]


def test_load_file_empty(tmp_path):
    p = tmp_path / "empty.txt"
    p.write_text("# only a comment\n\n")
    assert load_file(p) == []


@pytest.mark.parametrize("fn", [average, median, stddev])
def test_empty_raises(fn):
    with pytest.raises(ValueError):
        fn([])
