"""Turn raw NHD geometry (fetch_nhd.py) plus our hand-placed points (data/maps/<dam>.json)
into small bundled map files for the apps: ios/Tailwater/Resources/Rivers/<dam>.json.

Geometry: USGS National Hydrography Dataset (public domain), simplified with Douglas-Peucker.
"""
import json, math, pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from smooth_lake import smooth_lake

ROOT = pathlib.Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "maps" / "raw"
POINTS = ROOT / "data" / "maps"
OUT = ROOT / "ios" / "Tailwater" / "Resources" / "Rivers"

# Dam locations (USACE National Inventory of Dams, rounded; Greers Ferry and Norfork where the USGS river
# line leaves the dam outline, because the rounded point was up to 240 m off) and the downstream end of the mapped stretch.
DAMS = {
    "greers_ferry": {"name": "Greers Ferry", "river": "Little Red River", "dam": (-91.99386, 35.52066)},
    "bull_shoals": {"name": "Bull Shoals", "river": "White River", "dam": (-92.5753, 36.3653)},
    "norfork": {"name": "Norfork", "river": "North Fork River", "dam": (-92.23792, 36.24803)},
    "beaver": {"name": "Beaver", "river": "White River", "dam": (-93.8472, 36.4214)},
    "ouachita": {"name": "Blakely Mountain", "river": "Ouachita River", "dam": (-93.19501, 34.57301),
                 "damLabel": "Blakely Mountain Dam", "tail": 3.0, "allLakes": True},
    "spring_river": {"name": "Mammoth Spring", "river": "Spring River", "dam": (-91.535, 36.495),
                     "damLabel": "Mammoth Spring", "tail": 0.5},
}


def dist(a, b):
    # equirectangular metres, good enough at this scale
    kx = 111320 * math.cos(math.radians((a[1] + b[1]) / 2))
    return math.hypot((a[0] - b[0]) * kx, (a[1] - b[1]) * 110540)


def dp(points, tol):
    """Douglas-Peucker simplification (tolerance in metres)."""
    if len(points) < 3:
        return points
    a, b = points[0], points[-1]
    kx = 111320 * math.cos(math.radians(a[1]))
    ax, ay, bx, by = a[0] * kx, a[1] * 110540, b[0] * kx, b[1] * 110540
    best, idx = -1, 0
    for i in range(1, len(points) - 1):
        px, py = points[i][0] * kx, points[i][1] * 110540
        dx, dy = bx - ax, by - ay
        if dx == dy == 0:
            d = math.hypot(px - ax, py - ay)
        else:
            t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)))
            d = math.hypot(px - (ax + t * dx), py - (ay + t * dy))
        if d > best:
            best, idx = d, i
    if best <= tol:
        return [a, b]
    return dp(points[: idx + 1], tol)[:-1] + dp(points[idx:], tol)


def chain(features, start):
    """Stitch digitized-downstream NHD paths into one line starting nearest `start`."""
    segs = [p for f in features for p in f if len(p) > 1]
    if not segs:
        return []
    first = min(segs, key=lambda s: dist(s[0], start))
    line, used = list(first), {id(first)}
    while True:
        end = line[-1]
        nxt = [s for s in segs if id(s) not in used and dist(s[0], end) < 30]
        if not nxt:
            break
        s = max(nxt, key=len)
        used.add(id(s))
        line.extend(s[1:])
    # trim anything upstream of the dam
    i = min(range(len(line)), key=lambda k: dist(line[k], start))
    return line[i:]


def simplify_to(points, target, closed=False):
    tol = 5.0
    out = dp(points, tol)
    while len(out) > target and tol < 5000:
        tol *= 1.4
        out = dp(points, tol)
    return out


def r(p):
    return [round(p[0], 5), round(p[1], 5)]


M_PER_MILE = 1609.344


def cumulative(line):
    out, t = [0.0], 0.0
    for i in range(1, len(line)):
        t += dist(line[i - 1], line[i])
        out.append(t / M_PER_MILE)
    return out


def at_mile(line, cum, mile):
    mile = max(0.0, min(mile, cum[-1]))
    for i in range(1, len(cum)):
        if cum[i] >= mile:
            f = (mile - cum[i - 1]) / max(cum[i] - cum[i - 1], 1e-9)
            a, b = line[i - 1], line[i]
            return [a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f]
    return line[-1]


def mile_of(line, cum, p):
    i = min(range(len(line)), key=lambda k: dist(line[k], p))
    return cum[i]


def segment(line, cum, m0, m1):
    pts = [at_mile(line, cum, m0)] + [line[i] for i in range(len(line)) if m0 < cum[i] < m1] + [at_mile(line, cum, m1)]
    return simplify_to(pts, 60)


def place(full, cum, spec):
    """Resolve points (mile or coord) and areas (from/to as mile or a point name) onto the full-resolution river."""
    pts, by_name = [], {}
    for p in spec.get("points", []):
        q = dict(p)
        if "coord" in q:
            q["mile"] = round(mile_of(full, cum, q["coord"]), 2)
        else:
            q["coord"] = at_mile(full, cum, q["mile"])
        q["coord"] = r(q["coord"])
        by_name[q["name"]] = q
        pts.append(q)
    areas = []
    for a in spec.get("areas", []):
        res = lambda v: by_name[v]["mile"] if isinstance(v, str) else v
        m0 = res(a["from_mile"])
        m1 = res(a["to_mile"]) if a.get("to_mile") is not None else m0 + 1.0
        q = {k: v for k, v in a.items() if k not in ("from_mile", "to_mile", "starts_at")}
        q.update({"fromMile": round(m0, 2), "toMile": round(m1, 2), "line": [r(x) for x in segment(full, cum, m0, m1)]})
        areas.append(q)
    pts.sort(key=lambda q: q["mile"])
    return pts, areas


def build(dam):
    raw = json.loads((RAW / f"{dam}.json").read_text())
    info = DAMS[dam]
    full = chain(raw["river"], info["dam"])
    cum = cumulative(full)
    # Stop the mapped river a little below the last access point.
    pts_spec = json.loads((POINTS / f"{dam}.json").read_text()) if (POINTS / f"{dam}.json").exists() else {}
    last = max([p["mile"] for p in pts_spec.get("points", []) if "mile" in p] or [cum[-1]])
    if any("coord" in p and "mile" not in p for p in pts_spec.get("points", [])):
        last = max([last] + [mile_of(full, cum, p["coord"]) for p in pts_spec["points"] if "coord" in p])
    keep = [i for i in range(len(full)) if cum[i] <= last + info.get("tail", 1.0)]
    full, cum = [full[i] for i in keep], [cum[i] for i in keep]
    river = simplify_to(full, 400)
    rings = [ring for feat in raw["lake"] for ring in feat]
    rings.sort(key=len, reverse=True)
    if info.get("allLakes"):
        rings = [max(feat, key=len) for feat in raw["lake"] if feat]
        lake = [simplify_to(g, 300) for g in rings]
        outline = [smooth_lake(g, lambda p, n: simplify_to(p, n, closed=True)) for g in rings]
    else:
        lake = [simplify_to(rings[0], 500)] if rings else []
        # Icon outline: thin creek arms removed and corners rounded (cards, TV, Watch).
        outline = [smooth_lake(rings[0], lambda p, n: simplify_to(p, n, closed=True))] if rings else []
    creeks = {}
    for name, feats in raw.get("creeks", {}).items():
        segs = [p for f in feats for p in f]
        if segs:
            longest = max(segs, key=len)
            creeks[name] = [r(p) for p in simplify_to(longest, 40)]
    pts_file = POINTS / f"{dam}.json"
    pts = json.loads(pts_file.read_text()) if pts_file.exists() else {}
    points, areas = place(full, cum, pts)
    allp = river + [p for ring in lake for p in ring]
    xs, ys = [p[0] for p in allp], [p[1] for p in allp]
    # Detail map frame: the river plus a little of the lake around the dam.
    rx = [p[0] for p in river] + [info["dam"][0]]
    ry = [p[1] for p in river] + [info["dam"][1]]
    padx, pady = (max(rx) - min(rx)) * .08 + .01, (max(ry) - min(ry)) * .08 + .01
    out = {
        "id": dam, "name": info["name"], "river": info["river"], "dam": r(info["dam"]),
        "damLabel": info.get("damLabel"),
        "bbox": [round(min(xs), 5), round(min(ys), 5), round(max(xs), 5), round(max(ys), 5)],
        "lake": [[r(p) for p in ring] for ring in lake],
        "lakeOutline": [[r(p) for p in ring] for ring in outline],
        "riverLine": [r(p) for p in river],
        "creeks": creeks,
        "mapBbox": [round(min(rx) - padx, 5), round(min(ry) - pady, 5), round(max(rx) + padx, 5), round(max(ry) + pady, 5)],
        "riverMiles": round(cum[-1], 1),
        "points": points,
        "areas": areas,
        "officialMap": pts.get("official_map", []),
        "gauges": pts.get("gauges"),
        "links": pts.get("links"),
        "reaches": pts.get("reaches"),
        "weatherAnchor": pts.get("weather_anchor"),
        "note": pts.get("note"),
        "geometrySource": "USGS National Hydrography Dataset (public domain), simplified",
    }
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / f"{dam}.json").write_text(json.dumps(out, separators=(",", ":")))
    print(dam, "river pts", len(out["riverLine"]), "lake pts", sum(map(len, out["lake"])),
          "miles", round(cum[-1], 1),
          "end", out["riverLine"][-1] if out["riverLine"] else None)
    return out


def svg(o, path):
    x0, y0, x1, y1 = o["mapBbox"]
    W = 600
    k = math.cos(math.radians((y0 + y1) / 2))
    H = int(W * (y1 - y0) / ((x1 - x0) * k)) + 1
    f = lambda p: f"{(p[0]-x0)/(x1-x0)*W:.1f},{(y1-p[1])/(y1-y0)*H:.1f}"
    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" style="background:#111">']
    for ring in o["lake"]:
        parts.append(f'<polygon points="{" ".join(map(f, ring))}" fill="#2b6e9e" stroke="#7fc0ea"/>')
    parts.append(f'<polyline points="{" ".join(map(f, o["riverLine"]))}" fill="none" stroke="#7fc0ea" stroke-width="3"/>')
    for c in o["creeks"].values():
        parts.append(f'<polyline points="{" ".join(map(f, c))}" fill="none" stroke="#5a9" stroke-width="2"/>')
    for a in o["areas"]:
        parts.append(f'<polyline points="{" ".join(map(f, a["line"]))}" fill="none" stroke="#f55" stroke-width="7" opacity=".7"/>')
    parts.append(f'<circle cx="{f(o["dam"]).split(",")[0]}" cy="{f(o["dam"]).split(",")[1]}" r="6" fill="#f80"/>')
    for p in o["points"]:
        x, y = f(p["coord"]).split(",")
        parts.append(f'<circle cx="{x}" cy="{y}" r="4" fill="#fff"/><text x="{float(x)+6}" y="{y}" fill="#fff" font-size="10">{p["name"]} ({p["mile"]})</text>')
    parts.append("</svg>")
    pathlib.Path(path).write_text("".join(parts))


if __name__ == "__main__":
    import sys
    import sync_map_points
    prev = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else None
    for d in (sys.argv[2:] or DAMS):
        o = build(d)
        # Closures, estimated positions and areas that start at a closure are placed by sync_map_points.py, from the feed's copy.
        (sync_map_points.BUILT / f"{d}.json").write_text(json.dumps(o, separators=(",", ":")))
        sync_map_points.sync(d)
        if prev:
            prev.mkdir(parents=True, exist_ok=True)
            svg(o, prev / f"{d}.svg")
