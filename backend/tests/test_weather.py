from datetime import datetime, timezone

import weather


def fake_get(url):
    if "/points/" in url:
        return {"properties": {"forecast": "F", "forecastHourly": "H", "observationStations": "S", "radarStation": "KLZK"}}
    if url in ("F", "H"):
        return {"properties": {"periods": [{"number": i, "name": "", "startTime": "t", "isDaytime": True,
                                            "temperature": 40, "windSpeed": "5 mph", "windDirection": "N",
                                            "shortForecast": "Sunny", "extra": 1} for i in range(30)]}}
    if url == "S":
        return {"features": [
            {"geometry": {"coordinates": [-90.0, 35.5]}, "properties": {"stationIdentifier": "FAR", "name": "Far"}},
            {"geometry": {"coordinates": [-92.0, 35.5]}, "properties": {"stationIdentifier": "NEAR", "name": "Near"}},
        ]}
    if "NEAR" in url:  # nearest station is stale, so the next one is used
        return {"properties": {"timestamp": "2026-12-13T08:00:00Z", "temperature": {"value": 5}}}
    return {"properties": {"timestamp": "2026-12-13T13:50:00Z", "temperature": {"value": 6}, "textDescription": "Cloudy"}}


def test_fetch_picks_fresh_station_and_trims():
    now = datetime(2026, 12, 13, 14, 0, tzinfo=timezone.utc)
    d = weather.fetch([-92.0, 35.52], now, fake_get)
    assert d["station"]["id"] == "FAR"
    assert d["observation"]["textDescription"] == "Cloudy"
    assert len(d["hourly"]) == 24 and len(d["daily"]) == 14
    assert "extra" not in d["hourly"][0]
    assert d["radar_station"] == "KLZK"


def test_site_prefers_weather_anchor():
    assert weather.site_for({"dam": [-92.0, 35.5]}) == [-92.0, 35.5]
    assert weather.site_for({"dam": [-92.0, 35.5], "weatherAnchor": {"lat": 36.5, "lon": -91.5}}) == [-91.5, 36.5]
