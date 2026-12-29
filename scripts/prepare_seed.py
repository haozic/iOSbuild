"""Validate and copy the committed metadata-only seed for the standalone build."""
from pathlib import Path
import json
import shutil

source=Path("ios/Seed")
dest=Path("ios/build/Starter")
dest.mkdir(parents=True, exist_ok=True)
names={"sources-v2.json","cache.json"}
for code in ("qs","studytimes","hqwg","djyj","policy"):
    names.update((code+".json", code+".jpg"))
    issues=json.loads((source/(code+".json")).read_text(encoding="utf-8"))
    assert issues and all(row["source"] == code and set(row) == {"source","year","number","count","articles"} for row in issues)
    assert all(set(article) <= {"h","t","u","s","a","subtitle","also","y","i"} for row in issues for article in row["articles"])
    assert (source/(code+".jpg")).read_bytes()[:2] == b"\xff\xd8"
assert set(f.name for f in source.iterdir()) == names
for filename in names:
    shutil.copy2(source/filename,dest/filename)
print("Verified metadata-only Starter seed, no article text bodies")
