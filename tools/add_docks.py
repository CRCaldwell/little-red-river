#!/usr/bin/env python3
"""One-off (2026-12-11): add the classic trout docks and lodges that anglers use as
river reference points to the river maps, and list the ones with a website in the
Guides & Lodges directory.

Run from the repo root on the app branch:  python3 tools/add_docks.py && python3 tools/build_guides.py
Idempotent: names already present are skipped. Edits data/maps/<dam>.json,
ios/Tailwater/Resources/Rivers/<dam>.json and data/guides/directory.json.

Point types added: "dock" (trout dock / resort with a dock and boat rentals) and
"lodge" (lodging only). Positions are approximate: either an OpenStreetMap
coordinate snapped to our river line, or the river mile of the public access the
business sits beside.
"""
import json, math, pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
OSM = "OpenStreetMap location (ODbL) snapped to our river line; approximate"
NEXT = "Business's own website (sits beside the public access of the same name); position approximate"
TODAY = "2026-12-11"

# (name, type, coord or None, mile or None, note)
POINTS = {
    "greers_ferry": [
        ("Red River Trout Dock", "dock", [-91.9605, 35.518], None,
         "Boat and kayak rentals, cabins, RV sites, bait and tackle. A common river reference point."),
        ("Lobo Landing", "dock", [-91.926, 35.4576], None,
         "Cabins and boat dock off Libby Rd, by Lobo Access."),
    ],
    "bull_shoals": [
        ("State Park Trout Dock", "dock", [-92.5857, 36.3652], None,
         "Bull Shoals-White River State Park marina: boat rentals, store. Nov 1-Jan 31 the river from below the dam to the trout dock wing dike is closed to fishing."),
        ("Gaston's White River Resort", "dock", None, 4.1, "Resort, restaurant and boat dock; family-run since 1958."),
        ("White Hole Resort", "dock", None, 7.1, "Guide-owned lodge since 1972; cabins, boat rentals."),
        ("Stetson's Resort", "lodge", [-92.5323, 36.3497], None, "Riverfront cabins."),
        ("Wildcat Shoals Resort", "dock", None, 11.1, None),
        ("Rainbow Drive Resort", "dock", [-92.5513, 36.3147], None, None),
        ("Cotter Trout Dock", "dock", [-92.5434, 36.2659], None, "Guide service since 1954, beside the Cotter public access."),
        ("Rim Shoals Resort", "dock", None, 22.1, None),
        ("Norfork Trout Dock", "dock", None, 43.1, "Norfork Resort's White River dock, at the North Fork confluence."),
        ("Calico Rock Trout Dock", "dock", None, 61.1, None),
    ],
    "norfork": [
        ("McClellan's", "landmark", None, 2.2,
         "Historic McClellan's Trout Dock (closed to the public since 2007). Anglers still call the upper catch-and-release stretch \"McClellan's\"."),
        ("Rose's Trout Dock", "dock", None, 4.6, "Norfork Resort's North Fork dock, near the White River confluence."),
    ],
    "beaver": [],
}

DIRECTORY = [
    dict(name="Red River Trout Dock Resort", kind="lodge", rivers=["greers_ferry"],
         website="https://www.redrivertroutdock.com/", facebook="https://www.facebook.com/redrivertroutdock/",
         booking="https://www.redrivertroutdock.com/book-online", phone="501-362-2197", town="Heber Springs",
         note="Trout dock: boat and kayak rentals, cabins, RV sites, guided trips, bait and tackle.",
         source="https://www.redrivertroutdock.com/"),
    dict(name="Cotter Trout Dock", kind="lodge", rivers=["bull_shoals", "norfork"],
         website="http://www.cottertroutdock.com/", phone="870-435-6525", town="Cotter",
         note="Trout dock and guide service since 1954, beside the Cotter public access.",
         source="http://www.cottertroutdock.com/"),
    dict(name="White Hole Resort", kind="lodge", rivers=["bull_shoals"], website="https://whiteholeresort.com/",
         town="Flippin", note="Guide-owned lodge: riverfront cabins, guided trips, boat rentals.",
         source="https://whiteholeresort.com/"),
    dict(name="Wildcat Shoals Resort", kind="lodge", rivers=["bull_shoals"], website="https://wildcatshoalsresort.com/",
         phone="870-453-2321", town="Flippin", source="https://arkansas.mydigitalpublication.com/article/FLOAT+ADVENTURES++RIVER+OUTFITTERS/4541239/786919/article.html"),
    dict(name="Rim Shoals Resort", kind="lodge", rivers=["bull_shoals"], website="https://rimshoals.com/",
         town="Mountain Home", source="https://rimshoals.com/"),
    dict(name="Stetson's on the White", kind="lodge", rivers=["bull_shoals"], website="https://stetsons-resort.com/",
         town="Flippin", note="Riverfront log cabins and guided trips.", source="https://stetsons-resort.com/"),
    dict(name="Rainbow Drive Resort", kind="lodge", rivers=["bull_shoals"], website="https://www.rainbowdriveresort.com/",
         town="Cotter", source="https://www.rainbowdriveresort.com/"),
    dict(name="Cranor's White River Lodge", kind="lodge", rivers=["bull_shoals", "norfork"],
         website="https://cranorswhiteriverlodge.com/", town="Cotter", source="https://cranorswhiteriverlodge.com/"),
    dict(name="Norfork Resort & Trout Docks (Norfork and Rose's)", kind="lodge", rivers=["bull_shoals", "norfork"],
         website="https://norforkresort.com/", town="Norfork",
         note="Two trout docks, on the White and the North Fork: guided trips, boat rentals, riverfront lodging.",
         source="https://norforkresort.com/"),
    dict(name="PJ's White River Lodge", kind="lodge", rivers=["bull_shoals", "norfork"], website="https://www.pjslodge.com/",
         facebook="https://www.facebook.com/pjslodge/", town="Norfork",
         note="Fishing lodge and River Run restaurant.", source="https://www.pjslodge.com/"),
    dict(name="Calico Rock Trout Dock", kind="lodge", rivers=["bull_shoals"], website="https://calicorocktroutdock.com/",
         town="Calico Rock", note="Guide service, boat rentals and boat tours.", source="https://calicorocktroutdock.com/"),
    dict(name="Bull Shoals-White River State Park", kind="lodge", rivers=["bull_shoals"],
         website="https://www.arkansas.com/state-parks/explore/parks/bull-shoals-white-river-state-park",
         town="Lakeview", note="Campground and trout dock (marina, boat rentals) at the dam.",
         source="https://www.arkansas.com/state-parks/explore/parks/bull-shoals-white-river-state-park"),
]


def river_tools(r):
    L = r["riverLine"]
    kx = 111320 * math.cos(math.radians(L[0][1]))
    d = lambda a, b: math.hypot((a[0] - b[0]) * kx, (a[1] - b[1]) * 110540)
    cum = [0.0]
    for i in range(1, len(L)):
        cum.append(cum[-1] + d(L[i - 1], L[i]) / 1609.344)
    sc = r["riverMiles"] / cum[-1]
    cum = [c * sc for c in cum]

    def at(m):
        for i in range(1, len(L)):
            if cum[i] >= m:
                f = (m - cum[i - 1]) / (cum[i] - cum[i - 1])
                return [round(L[i - 1][0] + f * (L[i][0] - L[i - 1][0]), 5), round(L[i - 1][1] + f * (L[i][1] - L[i - 1][1]), 5)]
        return L[-1]

    def mile_of(p):  # project a coordinate onto the line
        best = (1e18, 0.0)
        for i in range(1, len(L)):
            ax, ay = L[i - 1][0] * kx, L[i - 1][1] * 110540
            bx, by = L[i][0] * kx, L[i][1] * 110540
            px, py = p[0] * kx, p[1] * 110540
            vx, vy = bx - ax, by - ay
            t = max(0.0, min(1.0, ((px - ax) * vx + (py - ay) * vy) / ((vx * vx + vy * vy) or 1)))
            dist = math.hypot(ax + t * vx - px, ay + t * vy - py)
            if dist < best[0]:
                best = (dist, cum[i - 1] + t * (cum[i] - cum[i - 1]))
        return round(best[1], 2), best[0]

    return at, mile_of


for dam, pts in POINTS.items():
    R = ROOT / f"ios/Tailwater/Resources/Rivers/{dam}.json"
    D = ROOT / f"data/maps/{dam}.json"
    r, d = json.loads(R.read_text()), json.loads(D.read_text())
    at, mile_of = river_tools(r)
    have = {p["name"] for p in d["points"]}
    for name, typ, coord, mile, note in pts:
        if name in have:
            continue
        if coord:
            mile, off = mile_of(coord)
            if off > 800:
                print(f"  WARNING {name}: {off:.0f} m from the river line")
        src = OSM if coord else NEXT
        q = {"name": name, "type": typ, "source": src, "mile": mile, "approx": True}
        if note:
            q["note"] = note
        d["points"].append(dict(q))
        q["coord"] = at(mile)
        r["points"].append(q)
        print(dam, mile, name, q["coord"])
    r["points"].sort(key=lambda q: q.get("mile") if q.get("mile") is not None else 1e9)
    D.write_text(json.dumps(d, indent=1, ensure_ascii=False) + "\n")
    R.write_text(json.dumps(r, ensure_ascii=False) + "\n")

F = ROOT / "data/guides/directory.json"
g = json.loads(F.read_text())
names = {e["name"] for e in g["entries"]}
for e in DIRECTORY:
    if e["name"] in names:
        continue
    full = {k: None for k in ["name", "kind", "rivers", "website", "facebook", "instagram", "booking", "phone",
                              "town", "note", "verified", "source", "checked"]}
    full.update(e, verified=False, checked=TODAY)
    g["entries"].append(full)
    print("directory +", e["name"])
g["updated"] = TODAY
F.write_text(json.dumps(g, indent=2, ensure_ascii=False) + "\n")
