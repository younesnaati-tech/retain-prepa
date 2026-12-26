import argparse, hashlib, json, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from pack_validator import compute_canonical_sha256, validate_pack

def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--packs-dir", default=str(ROOT / "mobile-app/assets/packs"))
    parser.add_argument("--file", default="mpsi-chap2-merged.json")
    parser.add_argument("--pack-id", default=None)
    args = parser.parse_args()

    packs_dir = Path(args.packs_dir)
    manifest_path = packs_dir / "manifest.json"
    target_path = packs_dir / args.file
    quarantine_rejected = packs_dir / "_quarantine" / f"{target_path.stem}.rejected.json"

    if quarantine_rejected.exists():
        print(f"REFUS: pack en quarantaine ({quarantine_rejected})")
        return 2
    if not target_path.exists():
        print(f"REFUS: fichier introuvable ({target_path})")
        return 2

    raw = target_path.read_bytes()
    data = json.loads(raw.decode("utf-8"))
    if isinstance(data, dict):
        ok, issues = validate_pack(data)
        if not ok:
            print(f"REFUS: pack invalide ({len(issues)} issues)")
            return 2
        expected = compute_canonical_sha256(data)
        if data.get("sha256") and data.get("sha256") != expected:
            print("REFUS: sha256 interne incoherent avec le contenu canonique")
            return 2
        questions = data.get("questions", [])
        pack_id = args.pack_id or data.get("pack_id") or target_path.stem
        matiere = data.get("matiere", "Maths")
        chapitre = data.get("chapitre", pack_id)
    else:
        questions = data if isinstance(data, list) else []
        pack_id = args.pack_id or target_path.stem
        matiere, chapitre = "Maths", pack_id

    entry = {
        "file": target_path.name,
        "pack_id": pack_id,
        "matiere": matiere,
        "chapitre": chapitre,
        "count": len(questions),
        "bytes": len(raw),
        "sha256": hashlib.sha256(raw).hexdigest(),
    }

    manifest = json.loads(manifest_path.read_text(encoding="utf-8")) if manifest_path.exists() else {"packs": []}
    packs = [p for p in manifest.setdefault("packs", []) if p.get("file") != target_path.name]
    packs.append(entry)
    packs.sort(key=lambda p: p.get("file", ""))
    manifest["packs"] = packs

    tmp = manifest_path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    tmp.replace(manifest_path)
    print("OK:", entry["file"], "| count:", entry["count"], "| bytes:", entry["bytes"])
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
