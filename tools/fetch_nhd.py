"""Download lake and tailwater geometry from the USGS National Hydrography Dataset (public domain).

Writes raw GeoJSON-ish JSON to data/maps/raw/<dam>.json. Run build_river_maps.py afterwards.
"""
import json, pathlib, sys, urllib.parse, urllib.request

NHD = "https://hydro.nationalmap.gov/arcgis/rest/services/nhd/MapServer"
ROOT = pathlib.Path(__file__).resolve().parents[1]

# lake name, river name, bounding box (lon/lat) that covers the tailwater stretch we map
RIVERS = {
    "greers_ferry": {"lake": "Greers Ferry Lake", "river": "Little Red River", "bbox": (-92.03, 35.28, -91.62, 35.53),
                     "lake_bbox": (-92.40, 35.45, -91.95, 35.70), "creeks": ["Collins Creek", "Canoe Creek"]},
    "bull_shoals": {"lake": "Bull Shoals Lake", "river": "White River", "bbox": (-92.60, 35.88, -91.90, 36.38),
                    "lake_bbox": (-93.10, 36.33, -92.55, 36.62), "creeks": ["Jenkins Creek"]},
    "norfork": {"lake": "Norfork Lake", "river": "North Fork River", "bbox": (-92.30, 36.19, -92.22, 36.26),
                "lake_bbox": (-92.35, 36.24, -92.05, 36.52), "creeks": ["Dry Run Creek"]},
    "beaver": {"lake": "Beaver Lake", "river": "White River", "bbox": (-93.87, 36.40, -93.70, 36.53),
               "lake_bbox": (-94.15, 36.10, -93.83, 36.43), "creeks": []},
    # Trout waters without generation data: Blakely -> Lake Hamilton -> Carpenter -> Lake Catherine -> Remmel.
    "ouachita": {"river": "Ouachita River", "bbox": (-93.23, 34.36, -92.84, 34.59),
                 "lakes": [(-93.17, 34.44, -93.04, 34.56, 10), (-93.00, 34.38, -92.90, 34.44, 3)], "creeks": []},
    "spring_river": {"river": "Spring River", "bbox": (-91.60, 36.28, -91.40, 36.51), "lakes": [], "creeks": []},
}


def query(layer, where, bbox):
    q = urllib.parse.urlencode({
        "f": "json", "where": where, "geometry": ",".join(map(str, bbox)), "geometryType": "esriGeometryEnvelope",
        "inSR": 4326, "outSR": 4326, "outFields": "*",
        "returnGeometry": "true", "spatialRel": "esriSpatialRelIntersects"})
    with urllib.request.urlopen(f"{NHD}/{layer}/query?{q}", timeout=180) as r:
        return json.load(r)


def main(only=None):
    out_dir = ROOT / "data" / "maps" / "raw"
    out_dir.mkdir(parents=True, exist_ok=True)
    for dam, cfg in RIVERS.items():
        if only and dam not in only:
            continue
        # Small-scale NHD lakes are not always named, so take the largest waterbody in the lake's box.
        if "lake_bbox" in cfg:
            lake = query(10, "AREASQKM > 20", cfg["lake_bbox"])
            lake["features"] = sorted(lake.get("features", []), key=lambda f: -f["attributes"].get("AREASQKM", 0))[:1]
        else:
            lake = {"features": []}
            for *bb, min_km2 in cfg.get("lakes", []):
                got = query(10, f"AREASQKM > {min_km2}", tuple(bb))
                lake["features"] += sorted(got.get("features", []), key=lambda f: -f["attributes"].get("AREASQKM", 0))[:1]
        river = query(6, f"gnis_name = '{cfg['river']}'", cfg["bbox"])
        creeks = {c: query(6, f"gnis_name = '{c}'", cfg["bbox"]) for c in cfg["creeks"]}
        raw = {"dam": dam, "lake": [f["geometry"]["rings"] for f in lake.get("features", [])],
               "river": [f["geometry"]["paths"] for f in river.get("features", [])],
               "creeks": {c: [f["geometry"]["paths"] for f in d.get("features", [])] for c, d in creeks.items()},
               "source": "USGS National Hydrography Dataset (public domain), " + NHD}
        (out_dir / f"{dam}.json").write_text(json.dumps(raw))
        print(dam, "lake features", len(raw["lake"]), "river features", len(raw["river"]),
              {c: len(v) for c, v in raw["creeks"].items()})


if __name__ == "__main__":
    main(sys.argv[1:] or None)
