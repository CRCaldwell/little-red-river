"""Build docs/app/basemap.json: the radar's own dark basemap (state lines, highways, lakes, towns) for the
Arkansas tailwater region. No map tiles and no API key: everything is drawn by the app from this small file.

Sources (public domain): Natural Earth 10m (state lines, roads, lakes, big cities) and U.S. Census place
coordinates (via github.com/kelvins/US-Cities-Database) for the river towns listed below.
Run: python3 tools/build_basemap.py <dir with the downloaded files>
"""
import csv, json, sys
from pathlib import Path

SRC = Path(sys.argv[1] if len(sys.argv) > 1 else "/tmp/ne")
BBOX = (-96.5, 32.5, -87.5, 38.5)
# Towns anglers orient by, per river (state, name). Big cities come from Natural Earth.
TOWNS = [("AR", n) for n in (
    "Heber Springs", "Greers Ferry", "Pangburn", "Searcy", "Judsonia", "Bald Knob", "Clinton", "Conway",
    "Bull Shoals", "Lakeview", "Cotter", "Mountain Home", "Flippin", "Yellville", "Calico Rock", "Norfork",
    "Mountain View", "Batesville", "Harrison", "Eureka Springs", "Rogers", "Bentonville", "Berryville",
    "Springdale", "Mammoth Spring", "Hardy", "Ash Flat", "Pocahontas", "Salem", "Malvern", "Arkadelphia",
    "Mount Ida", "Russellville", "Jonesboro", "Newport", "Melbourne", "Marshall", "Jasper")] + [
    ("MO", "Branson"), ("MO", "West Plains"), ("MO", "Springfield"), ("MO", "Gainesville"), ("TN", "Memphis")]


def inb(x, y, pad=0.0):
    return BBOX[0] - pad <= x <= BBOX[2] + pad and BBOX[1] - pad <= y <= BBOX[3] + pad


def lines(geom):
    return [geom["coordinates"]] if geom["type"] == "LineString" else geom["coordinates"]


def clip(line):
    """Keep runs of points inside the box (plus one point beyond, so lines reach the edge)."""
    out, run = [], []
    for i, (x, y, *_) in enumerate(line):
        if inb(x, y, 0.3):
            run.append([round(x, 3), round(y, 3)])
        elif run:
            out.append(run); run = []
    if run:
        out.append(run)
    return [r for r in out if len(r) > 1]


def thin(line, tol=0.004):
    keep = [line[0]]
    for p in line[1:-1]:
        if abs(p[0] - keep[-1][0]) + abs(p[1] - keep[-1][1]) >= tol:
            keep.append(p)
    return keep + [line[-1]]


def load(name):
    return json.load(open(SRC / f"{name}.json"))["features"]


states = [thin(r) for f in load("ne_10m_admin_1_states_provinces_lines")
          if f["properties"].get("adm0_name", f["properties"].get("ADM0_NAME")) in (None, "United States of America")
          for l in lines(f["geometry"]) for r in clip(l)]
roads = {"major": [], "minor": []}
for f in load("ne_10m_roads"):
    p = f["properties"]
    if p.get("country") not in (None, "United States") or p.get("type") not in ("Major Highway", "Secondary Highway", "Beltway"):
        continue
    kind = "major" if p.get("expressway") == 1 or p.get("type") == "Beltway" else "minor"
    roads[kind] += [thin(r) for l in lines(f["geometry"]) for r in clip(l)]
lakes = []
for f in load("ne_10m_lakes"):
    g = f["geometry"]
    polys = [g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]
    for poly in polys:
        ring = poly[0]
        if any(inb(x, y) for x, y, *_ in ring):
            lakes.append(thin([[round(x, 3), round(y, 3)] for x, y, *_ in ring], 0.002))
cities = []
for f in load("ne_10m_populated_places_simple"):
    x, y = f["geometry"]["coordinates"][:2]
    if inb(x, y) and f["properties"].get("adm0name") == "United States of America":
        cities.append({"name": f["properties"]["name"], "lon": round(x, 3), "lat": round(y, 3), "rank": 1})
have = {c["name"] for c in cities}
rows = list(csv.DictReader(open(SRC / "uscities.csv")))
for st, name in TOWNS:
    if name in have:
        continue
    hit = next((r for r in rows if r["STATE_CODE"] == st and r["CITY"] == name), None)
    if not hit:
        print(f"skipped (not in the place list): {name}, {st}")
        continue
    cities.append({"name": name, "lon": round(float(hit["LONGITUDE"]), 3), "lat": round(float(hit["LATITUDE"]), 3), "rank": 2})
    have.add(name)
out = {"bbox": BBOX, "states": states, "roads": roads, "lakes": lakes, "towns": cities,
       "sources": "Natural Earth; U.S. Census place locations"}
dst = Path(__file__).resolve().parent.parent / "docs" / "app" / "basemap.json"
dst.write_text(json.dumps(out, separators=(",", ":")))
print(dst, dst.stat().st_size, "bytes;", len(states), "state lines,", len(roads["major"]), "+", len(roads["minor"]), "roads,",
      len(lakes), "lakes,", len(cities), "towns")
