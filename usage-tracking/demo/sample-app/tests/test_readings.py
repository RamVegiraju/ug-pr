from telemetry.readings import parse_line, average


def test_parse_line():
    r = parse_line("pump-1,1700000000,42.5")
    assert r.sensor_id == "pump-1" and r.timestamp == 1700000000 and r.value == 42.5


def test_average():
    rs = [parse_line("a,1,1.0"), parse_line("a,2,3.0")]
    assert average(rs) == 2.0
