"""Re-place our hand-kept map points (data/maps/<id>.json) onto the built river geometry
(data/rivermaps/<id>.json) without the raw NHD files, so access points, docks and notes can change
in the feed (no app build). Writes data/rivermaps/<id>.json and, when present, the app's bundled copy
ios/Tailwater/Resources/Rivers/<id>.json (the offline fallback).

Unchanged points and areas keep the exact coordinates build_river_maps.py gave them. New or moved ones
are placed on the simplified river line, with miles scaled to the full-resolution river length.

  python3 tools/sync_map_points.py            # all rivers
  python3 tools/sync_map_points.py norfork    # one river
"""
import json, math, pathlib, sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
POINTS = ROOT / "data" / "maps"
BUILT = ROOT / "data" / "rivermaps"
BUNDLED = ROOT / "ios" / "Tailwater" / "Resources" / "Rivers"
M_PER_MILE = 1609.344


def dist(a, b):
    k = math.cos(math.radians((a[1] + b[1]) / 2))
    return math.hypot((a[0] - b[0]) * k, a[1] - b[1]) * 111_320


def r(p):
    return [round(p[0], 5), round(p[1], 5)]


def cumulative(line, total):
    out, t = [0.0], 0.0
    for i in range(1, len(line)):
        t += dist(line[i - 1], line[i])
        out.append(t)
    scale = (total / (t / M_PER_MILE)) if t and total else 1.0
    return [c / M_PER_MILE * scale for c in out]


def at_mile(line, cum, mile):
    mile = max(0.0, min(mile, cum[-1]))
    for i in range(1, len(cum)):
        if cum[i] >= mile:
            f = (mile - cum[i - 1]) / max(cum[i] - cum[i - 1], 1e-9)
            a, b = line[i - 1], line[i]
            return [a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f]
    return line[-1]


def mile_of(line, cum, p):
    """Mile of the closest spot on the line (projected onto segments, not just vertices)."""
    best = (float("inf"), 0.0)
    for i in range(1, len(line)):
        a, b = line[i - 1], line[i]
        k = math.cos(math.radians(a[1]))
        ax, ay, bx, by, px, py = a[0] * k, a[1], b[0] * k, b[1], p[0] * k, p[1]
        L = (bx - ax) ** 2 + (by - ay) ** 2
        f = 0 if L == 0 else max(0, min(1, ((px - ax) * (bx - ax) + (py - ay) * (by - ay)) / L))
        q = [a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f]
        d = dist(q, p)
        if d < best[0]:
            best = (d, cum[i - 1] + (cum[i] - cum[i - 1]) * f)
    return best[1]


def segment(line, cum, m0, m1):
    return [at_mile(line, cum, m0)] + [line[i] for i in range(len(line)) if m0 < cum[i] < m1] + [at_mile(line, cum, m1)]


def sync(rid):
    built_path = BUILT / f"{rid}.json"
    built = json.loads(built_path.read_text())
    spec = json.loads((POINTS / f"{rid}.json").read_text())
    line = built["riverLine"]
    cum = cumulative(line, built.get("riverMiles") or 0)
    old_pts = {p["name"]: p for p in built.get("points", [])}
    pts, by_name = [], {}
    for p in spec.get("points", []):
        q = dict(p)
        old = old_pts.get(q["name"])
        if "coord" in q:
            if old and r(old["coord"]) == r(q["coord"]):
                q["mile"] = old["mile"]
            else:
                q["mile"] = round(mile_of(line, cum, q["coord"]), 2)
        elif old and old.get("mile") == q["mile"]:
            q["coord"] = old["coord"]
        else:
            q["coord"] = at_mile(line, cum, q["mile"])
        if "coord" not in p:   # known by its river mile only: the coordinate is ours, read off the river line
            q["fromMile"] = True
        q["coord"] = r(q["coord"])
        by_name[q["name"]] = q
        pts.append(q)
    pts.sort(key=lambda q: q["mile"])
    old_areas = {a["name"]: a for a in built.get("areas", []) + built.get("closures", [])}

    drawn = {a["name"]: a["line"] for a in spec.get("closures", []) if a.get("line")}

    def place(a):
        """`line`: measured by hand, drawn as it is. `starts_at`: begins where that closure's line ends."""
        res = lambda v: by_name[v]["mile"] if isinstance(v, str) else v
        m0 = res(a["from_mile"])
        m1 = res(a["to_mile"]) if a.get("to_mile") is not None else m0 + 1.0
        q = {k: v for k, v in a.items() if k not in ("from_mile", "to_mile", "starts_at")}
        old = old_areas.get(a["name"])
        if a.get("line"):
            seg = a["line"]
        elif a.get("starts_at"):
            top = drawn[a["starts_at"]][-1]
            seg = [top] + [r(x) for x in segment(line, cum, mile_of(line, cum, top), m1)[1:]]
        elif old and old.get("fromMile") == round(m0, 2) and old.get("toMile") == round(m1, 2):
            seg = old["line"]
        else:
            seg = [r(x) for x in segment(line, cum, m0, m1)]
        q.update({"fromMile": round(m0, 2), "toMile": round(m1, 2), "line": seg})
        return q

    # Closed water travels under its own key: app versions that don't know it would paint it as catch-and-release.
    areas = [place(a) for a in spec.get("areas", [])]
    closures = [place(a) for a in spec.get("closures", [])]
    built.update({
        "points": pts, "areas": areas, "closures": closures or None,
        "officialMap": spec.get("official_map", []),
        "gauges": spec.get("gauges"), "links": spec.get("links"), "reaches": spec.get("reaches"),
        "weatherAnchor": spec.get("weather_anchor"), "note": spec.get("note"),
    })
    for k in ("closures", "gauges", "links", "reaches", "weatherAnchor", "note"):
        if built.get(k) is None:
            built.pop(k, None)
    text = json.dumps(built, separators=(",", ":"))
    built_path.write_text(text)
    if BUNDLED.exists():
        (BUNDLED / f"{rid}.json").write_text(text)
    print(rid, len(pts), "points", len(areas), "areas")


if __name__ == "__main__":
    for rid in (sys.argv[1:] or sorted(p.stem for p in BUILT.glob("*.json"))):
        sync(rid)
