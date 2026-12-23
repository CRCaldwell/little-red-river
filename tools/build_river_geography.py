"""Build the river maps' background (docs/app/rivers/<id>.json): the river at its true width with its islands, the
lakes, named creeks, highways, access roads and towns around each tailwater.

Everything comes from USGS National Map downloads (public domain; roads are the Census Bureau's TIGER data):
  StagedProducts/Hydrography/NHD/State/Shape/NHD_H_Arkansas_State_Shape.zip
  StagedProducts/Tran/Shape/TRAN_Arkansas_State_Shape.zip
  StagedProducts/GeographicNames/DomesticNames/DomesticNames_AR_Text.zip   (all at https://prd-tnm.s3.amazonaws.com/)
and the Missouri copies of the last two, because three of the maps reach over the state line.

  pip install pyshp shapely
  python3 tools/build_river_geography.py <folder with the unzipped files> [river ...]

It only draws the setting. Access points, shoals, docks, notes and regulation areas stay in data/rivermaps/<id>.json
(the feed), so those can still change without rebuilding this. Re-run after moving a creek mouth or adding a river.

Coordinates are written as whole numbers, 1e-5 degree each: [lon, lat, dlon, dlat, dlon, dlat, ...].
"""
import csv, heapq, json, math, pathlib, re, sys

import shapefile
from shapely.geometry import LineString, MultiLineString, Point, Polygon, box, shape
from shapely.ops import linemerge, unary_union

ROOT = pathlib.Path(__file__).resolve().parents[1]
MAPS = ROOT / "data" / "rivermaps"
OUT = ROOT / "docs" / "app" / "rivers"
M_LAT = 110_540.0
RIVER = {"greers_ferry": "Little Red River", "bull_shoals": "White River", "norfork": "North Fork River",
         "beaver": "White River", "ouachita": "Ouachita River", "spring_river": "Spring River"}
# USGS's "Dry Creek" below Norfork Dam is the hatchery outflow that AGFC's rules call Dry Run Creek: the map says what the rules say.
CALLED = {("norfork", "Dry Creek"): "Dry Run Creek"}
STREAM_AREA, LAKE = 460, 390
# The long rivers are read a stretch at a time: name, first mile, last mile.
SECTIONS = {
    "bull_shoals": [("Dam to Cotter", 0, 18.2), ("Cotter to Buffalo City", 16.6, 31.6), ("Buffalo City to Norfork", 30.6, 43.6),
                    ("Norfork to Calico Rock", 42.6, 61.6), ("Calico Rock to Sylamore", 60.6, 78.8), ("Sylamore to Guion", 77.4, 91)],
    "greers_ferry": [("Dam to Barnett", 0, 10.4), ("Barnett to Lobo", 9.6, 16.3), ("Lobo to Pangburn", 15.5, 23), ("Below Pangburn", 21.9, 31)],
    "ouachita": [("Below Blakely Dam", 0, 2), ("Below Carpenter Dam", 18.6, 21), ("Below Remmel Dam", 30.6, 36.9)],
    "spring_river": [("Mammoth Spring to Bayou", 0, 6.4), ("Bayou to Hardy", 5.6, 18.9)],
}


class Frame:
    """Metres around the middle of one river's map, so distances and simplification are the same in both directions."""
    def __init__(self, bbox):
        self.x0, self.y0 = (bbox[0] + bbox[2]) / 2, (bbox[1] + bbox[3]) / 2
        self.kx = 111_320 * math.cos(math.radians(self.y0))

    def m(self, p): return ((p[0] - self.x0) * self.kx, (p[1] - self.y0) * M_LAT)
    def deg(self, p): return (p[0] / self.kx + self.x0, p[1] / M_LAT + self.y0)

    def pack(self, coords):
        out, px, py = [], 0, 0
        for c in coords:
            lon, lat = self.deg(c)
            x, y = round(lon * 1e5), round(lat * 1e5)
            if out and x == px and y == py:
                continue
            out += [x - px, y - py]
            px, py = x, y
        return out


def read(path, bbox, keep):
    sf = shapefile.Reader(str(path))
    for s in sf.iterShapes(bbox=bbox):
        rec = sf.record(s.oid)
        if keep(rec):
            yield rec, s


def parts(s):
    ends = list(s.parts[1:]) + [len(s.points)]
    return [s.points[a:b] for a, b in zip(s.parts, ends)]


def polygon(s, fr):
    """Shapefile rings: clockwise = outside, counter-clockwise = hole (an island)."""
    shells, holes = [], []
    for ring in parts(s):
        g = Polygon([fr.m(p) for p in ring])
        area = sum((b[0] - a[0]) * (b[1] + a[1]) for a, b in zip(ring, ring[1:]))
        (shells if area > 0 else holes).append(g.buffer(0))
    g = unary_union(shells)
    return g.difference(unary_union(holes)) if holes else g


def lines(g):
    if g.is_empty: return []
    if g.geom_type == "LineString": return [g]
    return [x for x in getattr(g, "geoms", []) if x.geom_type == "LineString"]


def polys(g):
    if g.is_empty: return []
    if g.geom_type == "Polygon": return [g]
    return [x for x in getattr(g, "geoms", []) if x.geom_type == "Polygon"]


def graph(segs):
    g = {}
    key = lambda p: (round(p[0]), round(p[1]))
    for s in segs:
        a, b, n = key(s[0]), key(s[-1]), LineString(s).length
        g.setdefault(a, []).append((b, n, s))
        g.setdefault(b, []).append((a, n, s[::-1]))
    return g


def walk(g, start):
    """Shortest way from `start` to every node: {node: (metres, previous node, segment)}."""
    seen, todo = {start: (0.0, None, None)}, [(0.0, start)]
    while todo:
        d, n = heapq.heappop(todo)
        if d > seen[n][0]: continue
        for m, l, s in g[n]:
            if m not in seen or d + l < seen[m][0]:
                seen[m] = (d + l, n, s)
                heapq.heappush(todo, (d + l, m))
    return seen


def path_to(seen, end):
    out = []
    while seen[end][1] is not None:
        _, prev, seg = seen[end]
        out = list(seg) + out[1:] if out else list(seg)
        end = prev
    return out


def near(nodes, p): return min(nodes, key=lambda n: math.hypot(n[0] - p[0], n[1] - p[1]))


def label_spots(p, fr, river, n=36):
    """Roomy places inside a lake for its name: [lon, lat, metres to the nearest shore], best first, nearest the river
    among equals, so the name shows whichever part of the lake is on screen."""
    x0, y0, x1, y1 = p.bounds
    step = max(120, math.sqrt((x1 - x0) * (y1 - y0) / 1600))
    shore, found = p.boundary, []
    y = y0
    while y < y1:
        x = x0
        while x < x1:
            q = Point(x, y)
            if p.contains(q): found.append((shore.distance(q), q))
            x += step
        y += step
    found.sort(key=lambda t: -t[0])
    out = []
    for d, q in found:
        if all(q.distance(o) > 1100 for _, o in out): out.append((d, q))
        if len(out) == n: break
    return [[round(v, 5) for v in fr.deg((q.x, q.y))] + [round(d)] for d, q in out]


def split_routes(*fields):
    """'Bus,62' and '5,9,14' are lists; 'Bus'/'Spur'/'Alt' belongs to the number after it (we leave those out)."""
    out, skip = [], False
    for tok in ",".join(fields).split(","):
        tok = tok.strip().removeprefix("I-").removeprefix("I")
        if not tok: continue
        if not tok[0].isdigit(): skip = True; continue
        if not skip and tok not in out: out.append(tok)
        skip = False
    return out


def build(rid, src):
    m = json.loads((MAPS / f"{rid}.json").read_text())
    b = m["mapBbox"]
    fr = Frame(b)
    # Room around the river so a wide or tall screen is never empty at the edges.
    w, h = (b[2] - b[0]) * fr.kx, (b[3] - b[1]) * M_LAT
    pad = 0.30 * max(w, h) + 1500
    ext = [b[0] - pad / fr.kx, b[1] - pad / M_LAT, b[2] + pad / fr.kx, b[3] + pad / M_LAT]
    frame = box(*fr.m(ext[:2]), *fr.m(ext[2:]))
    # Farther out, for tall phones and wide screens showing the whole river: highways and big lakes only.
    fx, fy = max(w / 2 + pad, h * 1.0), max(h / 2 + pad, w * 0.95)
    outer = [fr.x0 - fx / fr.kx, fr.y0 - fy / M_LAT, fr.x0 + fx / fr.kx, fr.y0 + fy / M_LAT]
    edges = box(-fx, -fy, fx, fy)
    big = max(w, h) > 40_000
    old_line = [fr.m(p) for p in m["riverLine"]]

    flow = [(r["gnis_name"] or "", [[fr.m(p) for p in ring] for ring in parts(s)])
            for r, s in read(src["flow"], ext, lambda r: r["gnis_name"])]
    named = {}
    for name, ps in flow: named.setdefault(CALLED.get((rid, name), name), []).extend(ps)

    # The river's own line, dam to the end of the mapped stretch.
    g = graph(named[RIVER[rid]])
    seen = walk(g, near(g, old_line[0]))
    river = LineString(path_to(seen, near(seen, old_line[-1])))
    far = max(river.distance(Point(p)) for p in old_line)
    river = river.simplify(6)

    # The river at its true width, following only this river (not its tributaries).
    along = LineString(old_line).buffer(700)
    water = []
    for r, s in read(src["area"], ext, lambda r: int(r["ftype"]) == STREAM_AREA):
        p = polygon(s, fr)
        if p.intersects(river): water.append(p)
    bank = unary_union(water).intersection(along).simplify(6) if water else Polygon()

    width = round(bank.area / river.length) if not bank.is_empty else 60

    # Other wide water on the map (the White below Norfork, the Buffalo, side channels).
    seen_area = [polygon(s, fr) for _, s in read(src["area"], ext, lambda r: int(r["ftype"]) == STREAM_AREA)]
    other = unary_union(seen_area).intersection(frame).difference(along).simplify(20 if big else 10) if seen_area else Polygon()
    wide = [fr.pack(p.exterior.coords) for p in polys(other) if p.area > (20_000 if big else 4_000)]

    lakes = []
    for r, s in read(src["wb"], outer, lambda r: int(r["ftype"]) == LAKE and float(r["areasqkm"]) > (.25 if big else .08)):
        g = polygon(s, fr)
        whole = [(q, 25 if big else 12) for q in polys(g.intersection(frame))] if float(r["areasqkm"]) < 5 else [(q, 25 if big else 12) for q in polys(g.intersection(edges))]
        for q, tol in whole:
            p = q.simplify(tol)
            if p.area > 60_000: lakes.append((r["gnis_name"] or "", float(r["areasqkm"]), p))
    lakes.sort(key=lambda t: -t[2].area)

    # Named creeks: the main stem from its mouth up, with the length USGS maps for it.
    creeks, unlisted = [], []
    mouths = {p["name"][:-6]: p for p in m["points"] if p["name"].endswith(" mouth")}
    edge = unary_union([river.buffer(60), bank]) if not bank.is_empty else river.buffer(60)
    for name, segs in named.items():
        if name == RIVER[rid] or (RIVER[rid] == "White River" and name == "White River"): continue
        cg = graph(segs)
        pt = mouths.get(name)
        nodes = [n for n in cg if edge.distance(Point(n)) < (400 if pt else 40)]
        if not nodes: continue
        at = fr.m(pt["coord"]) if pt else None
        start = near(nodes, at) if at else min(nodes, key=lambda n: river.distance(Point(n)))
        if at and math.dist(start, at) > 1500: continue
        reach = walk(cg, start)
        top = max(reach, key=lambda n: reach[n][0])
        full = path_to(reach, top)
        if len(full) < 2: continue
        line = LineString(full)
        if not pt and line.length < 2500: continue
        # Which bank it comes in on, facing downstream.
        d = river.project(Point(start)); a, c = river.interpolate(max(0, d - 150)), river.interpolate(min(river.length, d + 150))
        q = line.interpolate(min(line.length, 500))
        side = "left" if (c.x - a.x) * (q.y - a.y) - (c.y - a.y) * (q.x - a.x) > 0 else "right"
        drawn = lines(line.intersection(frame).simplify(25 if big else 10))
        if not drawn: continue
        drawn = max(drawn, key=lambda l: l.length)
        # Dry Run and the like can be cut by the frame; the length is only given when we saw the whole creek.
        whole = frame.buffer(-200).contains(line)
        # Drawn, but not said to meet the river: it joins another creek or river just before (Morton, North Sylamore).
        if not pt and river.distance(Point(start)) > max(150, width * 1.1): side = None
        creeks.append({"name": name, "side": side, "mile": pt["mile"] if pt else None if side is None else round(d / river.length * m["riverMiles"], 1),
                       "miles": round(line.length / 1609.344, 1) if whole else None, "line": fr.pack(drawn.coords)})
        if not pt: unlisted.append((name, round(d / river.length * m["riverMiles"], 1), round(line.length / 1609)))
    missing = [n for n in mouths if n not in {c["name"] for c in creeks}]
    creeks.sort(key=lambda c: (c["mile"] is None, c["mile"]))

    # Highways, one shape per route, and the small roads that reach the access points.
    routes, kind, small = {}, {}, []
    stops = [Point(fr.m(p["coord"])) for p in m["points"] if p["type"] != "landmark"]
    close = unary_union([p.buffer(900) for p in stops]) if stops else Polygon()
    def highway(r): return r["interstate"] or r["us_route"] or r["state_rout"]
    found = [x for f in src["road"] for x in read(f, outer, lambda r: int(r["tnmfrc"] or 9) <= 3 and highway(r) or int(r["tnmfrc"] or 9) == 4)]
    for r, s in found:
        us, st = split_routes(r["us_route"], r["us_route_a"]), split_routes(r["state_rout"], r["state_ro_1"])
        ps = [LineString([fr.m(p) for p in q]) for q in parts(s) if len(q) > 1]
        inter = split_routes(r["interstate"])
        rt = ("us", "I-" + inter[0]) if inter else ("us", us[0]) if us else ("ar", st[0]) if st else None
        if rt: routes.setdefault(rt, []).extend(ps)
        elif int(r["tnmfrc"]) == 4: small += [p for p in ps if p.intersects(close)]
    roads = []
    for (k, num), ps in routes.items():
        merged = linemerge(unary_union([p.simplify(1) for p in ps])).intersection(edges)
        # Divided highways are two lines; keep one of each pair at this scale.
        kept = []
        for l in sorted(lines(merged), key=lambda l: -l.length):
            if l.length < 25: continue
            if kept and l.difference(unary_union(kept).buffer(60)).length < 0.15 * l.length: continue
            kept.append(l)
        segs = [fr.pack(l.simplify((18 if big else 10) if l.intersects(frame) else 60).coords) for l in kept]
        if sum(l.length for l in kept) > 1500: roads.append({"kind": k, "no": num, "lines": segs})
    roads.sort(key=lambda r: (r["kind"] != "us", int(re.sub(r"\D", "", r["no"]) or 0)))
    lanes = [fr.pack(l.simplify(8).coords) for l in lines(linemerge(unary_union(small)).intersection(close))
             if l.length > 120] if small else []

    # Towns: populated places that are also an incorporated city or town.
    places, civil = {}, set()
    for names in src["names"]:
        for r in csv.DictReader(names.open(encoding="utf-8-sig"), delimiter="|"):
            n, c = r["feature_name"], r["feature_class"]
            if c == "Civil" and re.match(r"(City|Town|Village) of ", n): civil.add((n.split(" of ", 1)[1], r["county_name"]))
            if c == "Populated Place":
                x, y = float(r["prim_long_dec"]), float(r["prim_lat_dec"])
                if outer[0] < x < outer[2] and outer[1] < y < outer[3]: places[(n, r["county_name"])] = (x, y)
    towns = [{"name": n, "at": [round(p[0], 5), round(p[1], 5)], "off": round(river.distance(Point(fr.m(p))) / 1609.344, 1)}
             for (n, co), p in places.items() if (n, co) in civil]
    towns.sort(key=lambda t: t["off"])

    out = {"id": rid, "bbox": [round(v, 5) for v in ext],
           "river": fr.pack(river.coords),
           "banks": [[fr.pack(p.exterior.coords)] + [fr.pack(i.coords) for i in p.interiors if Polygon(i).area > 400]
                     for p in polys(bank)],
           "width": width, "wide": wide,
           "sections": [{"name": n, "from": a, "to": z} for n, a, z in SECTIONS.get(rid, [])],
           "lakes": [{"name": n, "km2": round(a, 2), "label": label_spots(p, fr, river), "rings": [fr.pack(p.exterior.coords)] + [fr.pack(i.coords) for i in p.interiors if Polygon(i).area > (40_000 if big else 8_000)]}
                     for n, a, p in lakes],
           "creeks": creeks, "roads": roads, "lanes": lanes, "towns": towns,
           "source": "USGS National Hydrography Dataset, National Transportation Dataset (Census TIGER) and GNIS, public domain"}
    OUT.mkdir(parents=True, exist_ok=True)
    text = json.dumps(out, separators=(",", ":"), ensure_ascii=False)
    (OUT / f"{rid}.json").write_text(text)
    print(f"{rid}: {len(text)//1024} KB, river {river.length/1609.344:.1f} mi (map says {m['riverMiles']}), old line off by up to {far:.0f} m, "
          f"banks {len(out['banks'])}, lakes {[(l['name'], l['km2']) for l in out['lakes']][:5]}, creeks {len(creeks)}, roads {len(roads)}, "
          f"lanes {len(lanes)}, towns {[t['name'] for t in towns][:14]}\n   mouths without a creek line: {missing}\n   creeks not in our list: {unlisted}\n   sizes "
          + str({k: len(json.dumps(v)) // 1024 for k, v in out.items() if isinstance(v, list)}))


if __name__ == "__main__":
    base = pathlib.Path(sys.argv[1])
    find = lambda pat: next(base.rglob(pat))
    src = {"flow": find("NHDFlowline.shp"), "area": find("NHDArea.shp"), "wb": find("NHDWaterbody.shp"),
           "road": list(base.rglob("Trans_RoadSegment*.shp")), "names": list(base.rglob("DomesticNames_*.txt"))}
    for rid in (sys.argv[2:] or sorted(RIVER)):
        build(rid, src)
