"""Named places (USGS GNIS via The National Map geonames service, public domain) near each tailwater.

Writes data/maps/raw/<dam>_gnis.json: [{name, class, lat, lon, dist_m}] within 1.5 km of the mapped river.
Used to place shoals, creek mouths, bridges and parks on our own maps.
"""
import json, math, pathlib, urllib.parse, urllib.request

B = "https://carto.nationalmap.gov/arcgis/rest/services/geonames/MapServer"
ROOT = pathlib.Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "maps" / "raw"
LAYERS = [3, 5, 6, 7, 10]


def d(a, b):
    kx = 111320 * math.cos(math.radians(a[1]))
    return math.hypot((a[0] - b[0]) * kx, (a[1] - b[1]) * 110540)


def main():
    for f in sorted(RAW.glob("*.json")):
        if f.stem.endswith("_gnis"):
            continue
        raw = json.loads(f.read_text())
        line = [p for feat in raw["river"] for path in feat for p in path]
        xs, ys = [p[0] for p in line], [p[1] for p in line]
        box = (min(xs) - .02, min(ys) - .02, max(xs) + .02, max(ys) + .02)
        out = []
        for layer in LAYERS:
            q = urllib.parse.urlencode({"f": "json", "where": "1=1", "geometry": ",".join(map(str, box)),
                                        "geometryType": "esriGeometryEnvelope", "inSR": 4326, "outSR": 4326,
                                        "outFields": "gaz_name,gaz_featureclass", "returnGeometry": "true"})
            data = json.load(urllib.request.urlopen(f"{B}/{layer}/query?{q}", timeout=120))
            for ft in data.get("features", []):
                g = ft.get("geometry", {})
                pts = g.get("points") or ([[g["x"], g["y"]]] if "x" in g else [])
                for p in pts:
                    dm = min(d(p, q) for q in line[::3])
                    if dm < 1500:
                        a = ft["attributes"]
                        out.append({"name": a["gaz_name"], "class": a["gaz_featureclass"], "lat": round(p[1], 5),
                                    "lon": round(p[0], 5), "dist_m": round(dm)})
        out.sort(key=lambda x: x["dist_m"])
        (RAW / f"{f.stem}_gnis.json").write_text(json.dumps(out, indent=1))
        print("##", f.stem, len(out))
        for o in out:
            print(f"  {o['name']} [{o['class']}] {o['lat']},{o['lon']} {o['dist_m']}m")


if __name__ == "__main__":
    main()
