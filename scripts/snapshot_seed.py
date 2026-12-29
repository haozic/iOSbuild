"""Export catalog-only seed assets from the app public-metadata snapshot. Never read article body shards."""
import json
import pathlib
import sys
from collections import defaultdict

if len(sys.argv) != 2:
    raise SystemExit("Usage: python scripts/snapshot_seed.py /path/to/metadata-snapshot")
SOURCE_ROOT = pathlib.Path(sys.argv[1])
STARTER = pathlib.Path("ios/Seed")
STARTER.mkdir(parents=True, exist_ok=True)
SOURCES = {
    "qs": ("data/qs/meta.json", "assets/img/cover_qs.jpg"),
    "studytimes": ("data/studytimes/catalog.json", "data/studytimes/cover.jpg"),
    "hqwg": ("data/hqwg/meta.json", "assets/img/cover_hqwg.jpg"),
    "djyj": ("data/meta.json", "assets/img/cover_djyj.jpg"),
    "policy": ("data/policy/meta.json", "assets/img/cover_policy.jpg"),
}

def fetch(path):
    data = (SOURCE_ROOT / path).read_bytes()
    if len(data) > 8 * 1024 * 1024:
        raise RuntimeError("Metadata exceeds limit")
    return data

def put(name, value):
    (STARTER / name).write_text(json.dumps(value, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")

manifest = json.loads(fetch("data/reader/sources-v2.json"))
cache = json.loads(fetch("data/reader/cache.json"))
assert manifest["schema"] == 2 and cache["schema"] == 1
allowed = {"id", "name", "publisher", "desc", "kind", "enabled", "platforms", "adapter", "hosts", "root", "catalog", "cover", "revision", "issueDates"}
rows = [{k: v for k, v in row.items() if k in allowed} for row in manifest["sources"] if row["id"] in SOURCES or row["id"] == "speeches"]
for row in rows:
    row["platforms"] = {"ios": row["id"] in SOURCES}
    if row["id"] == "speeches":
        row["platforms"]["ios"] = False
put("sources-v2.json", {"schema": 2, "version": manifest["version"], "sources": rows})
put("cache.json", {"schema": 1, "versions": {k:v for k,v in cache["versions"].items() if k in SOURCES}, "files": {path:cache["files"][path] for path,_ in SOURCES.values()}})
for source, (path, cover) in SOURCES.items():
    metadata = json.loads(fetch(path))
    if source == "studytimes":
        issues = []
        for month in metadata["months"].values():
            for day in month:
                year, m, d = map(int, day["date"].split("-"))
                issues.append(dict(source=source, year=year, number=m*100+d, count=day["count"], articles=[]))
    else:
        buckets = defaultdict(list)
        for item in metadata:
            row = {key: item[key] for key in ("h", "t", "u", "s", "a", "subtitle", "also", "y", "i") if key in item}
            assert isinstance(row["t"], str) and isinstance(row["u"], str)
            buckets[(row["y"], row["i"])].append(row)
        issues = [dict(source=source,year=y,number=n,count=len(rows),articles=rows) for (y,n),rows in buckets.items()]
    issues.sort(key=lambda row:(row["year"],row["number"]),reverse=True)
    assert issues, source
    put(source+".json", issues)
    image = fetch(cover)
    assert image[:2] == b"\xff\xd8", source
    (STARTER / (source+".jpg")).write_bytes(image)
    print(f"{source}: {len(issues)} catalog issues; no article bodies")
