"""R-02: a slow or failing source never holds back the readings of the others. Simulated; the only server is a local one."""
import http.client
import json
import socket
import sys
import threading
import time
import urllib.request
from pathlib import Path

import pandas as pd
import pytest

sys.path.insert(0, str(Path(__file__).parents[1]))
import collect  # noqa: E402
import cwms  # noqa: E402
import gauges  # noqa: E402
import net  # noqa: E402
import reports  # noqa: E402
import seal  # noqa: E402

NOW = pd.Timestamp("2026-12-26T04:11:00Z")
DAMS = json.loads((Path(__file__).parents[1] / "dams.json").read_text())["dams"]
GF = next(d for d in DAMS if d["id"] == "greers_ferry")


def hours(value, last, n=24 * 45):
    return pd.Series(float(value), index=pd.date_range(end=last, periods=n, freq="h", tz="UTC"))


def series(**change):
    """What the Corps gives for one dam: everything current to 9 PM Central (3:00Z)."""
    end = "2026-12-26T03:00Z"
    out = {"gen": hours(0, end), "plant": hours(20, end), "spill": hours(0, end), "out": hours(20, end), "elev": hours(455.2, end), "tw": hours(266, end),
           "precip": hours(0, end)[::24], "inflow": hours(500, end)[::24], "fcout": None}
    return {**out, **change}


def published_file(rows, at="2026-12-26T03:41:00+00:00", dam="greers_ferry"):
    return seal.seal({"generated_at": at, "dam": {"id": dam}, "hourly": {"columns": ["hour_start", *collect.OBSERVED.values()], "rows": rows}})


@pytest.fixture
def drip():
    """A server that answers at once and then sends one byte every 50 ms, for ever."""
    s = socket.create_server(("127.0.0.1", 0))

    def serve():
        try:
            c, _ = s.accept()
            c.recv(4096)
            c.sendall(b"HTTP/1.1 200 OK\r\n\r\n")
            while True:
                c.sendall(b"x")
                time.sleep(0.05)
        except OSError:
            pass
    threading.Thread(target=serve, daemon=True).start()
    yield f"http://127.0.0.1:{s.getsockname()[1]}/"
    s.close()


def test_a_dripping_answer_ends_with_the_time_for_its_source(drip, monkeypatch):
    monkeypatch.setenv("no_proxy", "127.0.0.1")
    within, t = net.Deadline("slow", 0.4), time.monotonic()
    with pytest.raises(TimeoutError):
        net.fetch(urllib.request.Request(drip), 5, within)
    assert time.monotonic() - t < 2
    with pytest.raises(TimeoutError):  # and nothing more is asked of it
        net.fetch(urllib.request.Request("http://127.0.0.1:1/"), 5, within)


def test_headers_that_never_end_are_left_behind(monkeypatch):
    """No wait inside the request ever gets as long as its timeout, and the headers are read in one go (R2-03)."""
    monkeypatch.setenv("no_proxy", "127.0.0.1")
    with socket.create_server(("127.0.0.1", 0)) as s:
        def serve():
            try:
                c, _ = s.accept()
                c.recv(4096)
                c.sendall(b"HTTP/1.1 200 OK\r\nX-Slow: ")
                for _ in range(100):
                    c.sendall(b"x")
                    time.sleep(0.05)
            except OSError:
                pass
        threading.Thread(target=serve, daemon=True).start()
        t = time.monotonic()
        with pytest.raises(TimeoutError):
            net.fetch(urllib.request.Request(f"http://127.0.0.1:{s.getsockname()[1]}/"), 5, net.Deadline("slow", 0.4))
        assert time.monotonic() - t < 2


def test_an_answer_cut_short_is_refused(monkeypatch):
    monkeypatch.setenv("no_proxy", "127.0.0.1")
    with socket.create_server(("127.0.0.1", 0)) as s:
        def serve():
            c, _ = s.accept()
            c.recv(4096)
            c.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: 9\r\n\r\nhalf")
            c.close()
        threading.Thread(target=serve, daemon=True).start()
        with pytest.raises(http.client.IncompleteRead):
            net.fetch(urllib.request.Request(f"http://127.0.0.1:{s.getsockname()[1]}/"), 5)


def test_the_corps_gets_a_limited_number_of_requests_and_time(monkeypatch):
    busy, most, lock = [0], [0], threading.Lock()

    def slow(req, timeout, within):
        with lock:
            busy[0] += 1
            most[0] = max(most[0], busy[0])
        try:
            time.sleep(min(0.05, within.left()))
            raise OSError("503")
        finally:
            with lock:
                busy[0] -= 1
    monkeypatch.setattr(cwms.net, "fetch", slow)
    t = time.monotonic()
    got = cwms.live({(d["id"], k): (d["cwms_prefix"], k, NOW - pd.Timedelta(days=1), NOW) for d in DAMS for k in cwms.SERIES}, net.Deadline("Corps", 0.5))
    assert time.monotonic() - t < 3
    assert most[0] <= 4 and len(got) == len(DAMS) * len(cwms.SERIES) and set(got.values()) == {None}


def test_a_series_that_failed_keeps_the_readings_published_last(monkeypatch):
    old = [["2026-12-25T19:00:00-06:00", 40.0, 3100.0, 0.0, 3100.0, 455.1, 268.0], ["2026-12-25T20:00:00-06:00", None, None, None, None, 455.2, 267.0]]
    full = {(GF["id"], k): v for k, v in series(gen=None, out=None).items()}
    monkeypatch.setattr(cwms, "live", lambda wanted, within: full)
    monkeypatch.setattr(collect, "get", lambda url, *a, **k: json.dumps(published_file(old)).encode())
    raw = collect.corps([GF], NOW)[GF["id"]]
    assert dict(raw["gen"]) == {pd.Timestamp("2026-12-26T02:00Z"): 40.0}  # the hour's end, as the Corps stamps it
    assert raw["elev"] is full[GF["id"], "elev"]
    monkeypatch.setattr(collect, "nws_rain", lambda *a: [])
    monkeypatch.setattr(collect, "river_report", lambda *a: None)
    c = collect.build(GF, {}, NOW, raw)["current"]
    assert (c["hour_start"], c["gen_mwh"], c["release_cfs"], c["release_source"]) == ("2026-12-25T19:00:00-06:00", 40.0, 3100.0, "reported")


@pytest.mark.parametrize("doc", [b"no", b"[]", json.dumps({**published_file([]), "parts": 3}).encode(), json.dumps(published_file([], dam="norfork")).encode()])
def test_a_damaged_last_file_or_another_rivers_is_not_used(monkeypatch, doc):
    monkeypatch.setattr(cwms, "live", lambda wanted, within: {(GF["id"], k): v for k, v in series(gen=None).items()})
    monkeypatch.setattr(collect, "get", lambda *a, **k: doc)
    raw = collect.corps([GF], NOW)[GF["id"]]
    assert raw["gen"] is None
    monkeypatch.setattr(collect, "nws_rain", lambda *a: [])
    monkeypatch.setattr(collect, "river_report", lambda *a: None)
    made = collect.build(GF, {}, NOW, raw)
    assert made["current"]["gen_mwh"] is None and made["current"]["hour_start"] is None and made["current"]["lake_ft"] == 455.2


def test_no_forecast_when_an_input_was_not_read(monkeypatch, tmp_path, capsys):
    """Generation and lake level must be known. Rain and inflow may be missing: see test_missing_input.py."""
    monkeypatch.setattr(collect, "nws_rain", lambda *a: [])
    monkeypatch.setattr(collect, "river_report", lambda *a: None)
    monkeypatch.setattr(collect.pickle, "loads", lambda b: {"trained_through": "2026-12-20", "version": collect.model.VERSION})
    monkeypatch.setattr(collect.model, "predict", lambda *a: [{"date": "2026-12-26"}])
    monkeypatch.setattr(collect, "ROOT", tmp_path)
    monkeypatch.setattr(collect, "FORECASTS", tmp_path / "forecasts")
    (tmp_path / "backend" / "models").mkdir(parents=True)
    (tmp_path / "backend" / "models" / "greers_ferry.pkl").write_bytes(b"")
    assert collect.build(GF, {}, NOW, series())["forecast"] == [{"date": "2026-12-26", "basis": "model"}]
    assert collect.build(GF, {}, NOW, series(precip=None))["forecast"] == [{"date": "2026-12-26", "basis": "model"}]
    assert collect.build(GF, {}, NOW, series(inflow=None))["forecast"] == [{"date": "2026-12-26", "basis": "model"}]
    assert collect.build(GF, {}, NOW, series(elev=None))["forecast"] == []
    assert "no elev" in capsys.readouterr().out
    assert collect.build(GF, {}, NOW, series(gen=hours(0, "2026-12-24T20:00Z")))["forecast"] == []  # kept from an earlier run
    assert "over a day old" in capsys.readouterr().out


def test_one_river_that_fails_leaves_the_others_and_its_own_last_copy(monkeypatch, tmp_path):
    real, last = collect.build, published_file([], dam="norfork")
    monkeypatch.setattr(collect, "OUT", tmp_path)
    monkeypatch.setattr(collect, "archive_swpa", lambda now: {})
    monkeypatch.setattr(collect.demand, "archive", lambda now: None)
    monkeypatch.setattr(collect, "archive_usace_forecast", lambda *a: [])
    monkeypatch.setattr(collect, "nws_rain", lambda *a: [])
    monkeypatch.setattr(collect, "river_report", lambda *a: None)
    monkeypatch.setattr(collect.weather, "publish", lambda *a: [])
    monkeypatch.setattr(collect.gauges, "publish", lambda *a: [])
    monkeypatch.setattr(cwms, "live", lambda wanted, within: {(d["id"], k): v for d in DAMS for k, v in series().items()})

    def get(url, *a, **k):
        if url.endswith("/norfork.json") and "/data/norfork" in url:
            return json.dumps({**last, "generated_at": (pd.Timestamp.now(tz="UTC") - pd.Timedelta(minutes=30)).isoformat()}).encode()
        raise OSError("404")

    def build(dam, *a):
        if dam["id"] == "norfork":
            raise RuntimeError("odd value")
        return real(dam, *a)
    monkeypatch.setattr(collect, "get", get)
    monkeypatch.setattr(collect, "build", build)
    collect.main()
    files = {d["id"]: json.loads((tmp_path / f"{d['id']}.json").read_text()) for d in DAMS if d["enabled"]}
    assert files["norfork"]["parts"] == last["parts"] and "current" not in files["norfork"]
    assert files["beaver"]["current"]["lake_ft"] == 455.2
    assert {d["id"] for d in json.loads((tmp_path / "index.json").read_text())["dams"]} == set(files)


def test_carry_over_is_unchanged_whole_and_recent(monkeypatch, tmp_path):
    monkeypatch.setattr(collect, "OUT", tmp_path)
    online = {"weather/a.json": published_file([]), "weather/old.json": published_file([], at="2026-12-24T03:00:00+00:00"), "weather/ahead.json": published_file([], at="2026-12-27T03:00:00+00:00"),
              "weather/cut.json": {**published_file([]), "parts": 1}, "weather/undated.json": seal.seal({"river": "x"})}
    monkeypatch.setattr(collect, "get", lambda url, *a, **k: json.dumps(online[url.removeprefix(collect.FEED)]).encode())
    collect.carry_over([*online, "weather/none.json"], NOW)
    assert [p.name for p in (tmp_path / "weather").iterdir()] == ["a.json"]
    assert json.loads((tmp_path / "weather" / "a.json").read_text()) == online["weather/a.json"]


def test_gauges_stop_when_their_time_is_up(monkeypatch, tmp_path):
    asked = []

    def fetch(req, timeout, within):
        asked.append(1)
        within.end = time.monotonic()  # this one used it all
        raise OSError("slow")

    def spent(req, timeout, within):
        if asked:
            within.left()
        return fetch(req, timeout, within)
    monkeypatch.setattr(gauges.net, "fetch", spent)
    monkeypatch.setattr(gauges, "sites", lambda root: ["1", "2", "3"])
    assert gauges.publish(tmp_path, tmp_path) == [] and len(asked) == 1


# ---------- fishing reports: once a day, and a source that fails is asked again the same day ----------
PAGE_FILES = Path(__file__).parent / "fixtures"
AGFC = "https://www.agfc.com/news/arkansas-wildlife-weekly-fishing-report-321/"
ORVIS = reports.ORVIS["greers_ferry"]
PAGES = {reports.ROUSE: (PAGE_FILES / "rouse_fishing_report.html").read_bytes(), ORVIS: (PAGE_FILES / "orvis_little_red.html").read_bytes(),
         reports.AGFC_INDEX: AGFC.encode(), AGFC: (PAGE_FILES / "agfc_321.html").read_bytes()}
ALL = [reports.ROUSE, ORVIS, reports.AGFC_INDEX, AGFC]


def at(central: str) -> pd.Timestamp:
    return pd.Timestamp(central, tz=collect.TZ).tz_convert("UTC")


@pytest.fixture
def web(monkeypatch, tmp_path):
    """The sources' sites: `asked` lists what was read, `down` what fails."""
    class Web:
        asked, down = [], set()

        def run(self, when, dam="greers_ferry", shared=None):
            self.asked = []
            return collect.river_report(dam, at(when), {} if shared is None else shared)

    w = Web()

    def get(url, accept="*/*", within=None):
        w.asked.append(url)
        if url in w.down:
            raise OSError("down")
        return PAGES[url]
    monkeypatch.setattr(collect, "get", get)
    monkeypatch.setattr(collect, "REPORTS", tmp_path)
    return w


def names(r):
    return [i["source"] for i in r["items"]]


def test_once_a_day_at_four_by_the_clock(web):
    first = web.run("2026-12-30 04:02")
    assert web.asked == ALL and len(first["items"]) == 3 and "missed" not in first
    for later in ("2026-12-30 04:41", "2026-12-30 16:41", "2026-12-31 03:59"):
        assert names(web.run(later)) == names(first) and web.asked == []
    web.run("2026-12-31 04:02")
    assert web.asked == ALL
    web.run("2026-12-31 09:00")          # a late check doesn't move the next one
    web.run("2027-01-01 04:02")
    assert web.asked == ALL


@pytest.mark.parametrize("now,due", [("2027-03-14 12:00", "2027-03-14 04:00"), ("2027-03-14 01:30", "2027-03-13 04:00"),
                                     ("2027-11-07 03:59", "2027-11-06 04:00"), ("2027-11-07 04:00", "2027-11-07 04:00")])
def test_four_central_when_the_clocks_change(now, due):
    assert collect.reports_due(at(now)) == at(due)


def test_a_source_that_fails_keeps_its_report_and_is_asked_again_alone(web, tmp_path):
    before = web.run("2026-12-29 04:02")
    web.down = {reports.ROUSE}
    got = web.run("2026-12-30 04:02")
    assert names(got) == names(before) and got["missed"] == [reports.ROUSE_SOURCE]
    assert "missed" not in reports.recent_report(got, at("2026-12-30").date())    # not published
    web.run("2026-12-30 05:41")
    assert web.asked == []
    web.run("2026-12-30 06:11")
    assert web.asked == [reports.ROUSE]
    web.down = set()
    got = web.run("2026-12-30 08:11")
    assert web.asked == [reports.ROUSE] and names(got) == names(before) and "missed" not in got
    web.run("2026-12-30 12:00")
    assert web.asked == []
    assert json.loads((tmp_path / "greers_ferry.json").read_text())["checked_at"] == at("2026-12-30 08:11").isoformat()


def test_all_down_on_the_first_day_ever_tries_again_next_run(web):
    web.down = set(ALL)
    assert web.run("2026-12-30 04:02") is None
    web.down = set()
    assert len(web.run("2026-12-30 04:41")["items"]) == 3


def test_a_failed_agfc_page_counts_for_every_river_of_the_run(web):
    web.run("2026-12-29 04:02")
    web.run("2026-12-29 04:02", "beaver")
    web.down, shared = {AGFC}, {}
    for dam in ("greers_ferry", "beaver"):
        got = web.run("2026-12-30 04:02", dam, shared)
        assert got["missed"] == ["AGFC weekly fishing report"] and "AGFC weekly fishing report" in names(got)
    assert web.asked == []               # the second river didn't wait for the same page again


def test_a_fly_shop_post_that_fails_is_asked_for_again(web, monkeypatch):
    listing = (PAGE_FILES / "flysandguides_reports.html").read_bytes()
    urls = [p["url"] for p in reports.parse_flys_and_guides(listing.decode())[:3]]
    post = (PAGE_FILES / "flysandguides_post_dec.html").read_bytes()
    monkeypatch.setattr(sys.modules[__name__], "PAGES", {**PAGES, reports.ORVIS["norfork"]: PAGES[ORVIS], reports.FLYS_AND_GUIDES: listing, **dict.fromkeys(urls, post)})
    shop = "Flys & Guides quick reports"
    whole = web.run("2026-12-29 04:02", "norfork")
    assert "missed" not in whole and whole["items"][-1]["post"]
    web.down = set(urls[1:])             # some posts: what was read is used
    got = web.run("2026-12-30 04:02", "norfork")
    assert got["missed"] == [shop] and got["items"][-1]["post"]
    web.down = set(urls)                 # none: yesterday's stays
    got = web.run("2026-12-30 06:11", "norfork")
    assert got["missed"] == [shop] and got["items"][-1]["post"] and set(web.asked) == {reports.FLYS_AND_GUIDES, *urls}
