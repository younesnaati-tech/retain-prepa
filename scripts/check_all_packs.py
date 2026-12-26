import json
import sys
from pathlib import Path
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from pc_generator.core.pack_validator import validate_pack

packs_dir = Path(r"C:\Users\younes\Desktop\QCM_MPSI\mobile-app\assets\packs")
failed = False

manifest_path = packs_dir / "manifest.json"
manifest_refs: set[str] = set()

if manifest_path.exists():
    try:
        mdata = json.loads(manifest_path.read_text(encoding="utf-8"))
        print("[OK] manifest.json (index)")

        def collect_names(obj):
            if isinstance(obj, str) and obj.endswith(".json") and obj != "manifest.json":
                manifest_refs.add(Path(obj).name)
            elif isinstance(obj, dict):
                for v in obj.values():
                    collect_names(v)
            elif isinstance(obj, list):
                for item in obj:
                    collect_names(item)

        collect_names(mdata)
    except Exception as exc:
        print(f"[FAIL] manifest.json invalide: {exc}")
        failed = True
else:
    print("[FAIL] manifest.json introuvable")
    failed = True

disk_packs = {p.name for p in packs_dir.glob("*.json") if p.name != "manifest.json"}

for p in sorted(packs_dir.glob("*.json")):
    if p.name == "manifest.json":
        continue
    r = validate_pack(p, min_questions=1, strict_mojibake=True)
    status = "OK" if r.ok else "FAIL"
    print(f"[{status}] {p.name}: q={r.question_count}, uniq={r.unique_enonces}, mojibake={r.mojibake_hits}")
    for e in r.errors:
        print(f"   ERR: {e}")
    for w in r.warnings:
        print(f"   WARN: {w}")
    if not r.ok:
        failed = True

missing_in_manifest = sorted(disk_packs - manifest_refs)
missing_on_disk = sorted(manifest_refs - disk_packs)

if missing_in_manifest:
    print("[FAIL] Packs absents de manifest.json:", ", ".join(missing_in_manifest))
    failed = True
if missing_on_disk:
    print("[FAIL] Entrees manifest.json absentes du disque:", ", ".join(missing_on_disk))
    failed = True
if not missing_in_manifest and not missing_on_disk:
    print(f"[OK] Manifest synchronise ({len(disk_packs)} pack(s))")

sys.exit(1 if failed else 0)

