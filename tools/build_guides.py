#!/usr/bin/env python3
"""Guides & lodges directory.

Edit data/guides/directory.json (one entry per business), then run this script.
It writes data/guides/<dam_id>.json for the feed and a bundled copy in
ios/Tailwater/Resources/Guides/guides_<dam_id>.json so the app works offline.

Rules: fill fields only from the business's own website; leave a field blank
when unsure; keep "verified": false until the business confirms its listing.
Links only: never embed or scrape Facebook or Instagram content.

Order: fly shops, then guides, then lodges, by name. An entry with "top_on": [dam_id, ...]
is listed first on those rivers (Charles' call: Fin & Feather heads the Little Red list
as its fly shop and main source of gear and river information).
"""
import json, pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
DAMS = ["greers_ferry", "bull_shoals", "norfork", "beaver"]
FIELDS = ["name", "kind", "rivers", "website", "facebook", "instagram", "booking", "phone",
          "town", "note", "verified", "source", "checked"]

src = json.loads((ROOT / "data/guides/directory.json").read_text())
out_dirs = [ROOT / "data/guides", ROOT / "ios/Tailwater/Resources/Guides"]
for d in out_dirs:
    d.mkdir(parents=True, exist_ok=True)
for dam in DAMS:
    picked = [e for e in src["entries"] if dam in e["rivers"]]
    picked.sort(key=lambda e: (dam not in e.get("top_on", []),
                               {"shop": 0, "guide": 1, "lodge": 2}.get(e["kind"], 3), e["name"]))
    entries = [{k: e.get(k) for k in FIELDS} for e in picked]
    doc = {"dam_id": dam, "updated": src["updated"], "disclaimer": src["disclaimer"], "entries": entries}
    text = json.dumps(doc, indent=2, ensure_ascii=False) + "\n"
    (out_dirs[0] / f"{dam}.json").write_text(text)
    # bundled copies get a prefix: the app bundle flattens resources, and the
    # river maps already use <dam>.json
    (out_dirs[1] / f"guides_{dam}.json").write_text(text)
    print(dam, len(entries))
