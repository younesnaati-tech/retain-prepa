import hashlib
import json
import re
import sys
from pathlib import Path

MOJIBAKE_MARKERS = ("Ã", "Â", "â", "ï¿½")

def repair_mojibake(text: str) -> str:
    if not isinstance(text, str) or not text:
        return text
    cur = text
    for _ in range(3):
        if not any(m in cur for m in MOJIBAKE_MARKERS):
            break
        try:
            fixed = cur.encode("latin-1").decode("utf-8")
        except Exception:
            break
        if fixed == cur:
            break
        cur = fixed
    return cur

def walk_repair(obj):
    changed = False
    if isinstance(obj, dict):
        for k, v in list(obj.items()):
            if isinstance(v, str):
                nv = repair_mojibake(v)
                if nv != v:
                    obj[k] = nv
                    changed = True
            elif walk_repair(v):
                changed = True
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            if isinstance(v, str):
                nv = repair_mojibake(v)
                if nv != v:
                    obj[i] = nv
                    changed = True
            elif walk_repair(v):
                changed = True
    return changed

def validate_and_fix_pack(data: dict, filename: str):
    issues = []
    questions = data.get("questions")
    if not isinstance(questions, list):
        return [f"{filename}: 'questions' absent ou invalide"], 0

    for idx, q in enumerate(questions):
        if not isinstance(q, dict):
            issues.append(f"{filename} q[{idx}]: objet invalide")
            continue

        choix = q.get("choix")
        if not isinstance(choix, list) or len(choix) != 4:
            issues.append(f"{filename} q[{idx}]: 'choix' doit contenir 4 elements")
            continue

        if len({str(o).strip().lower() for o in choix}) < 4:
            issues.append(f"{filename} q[{idx}]: doublons dans 'choix'")

        ans_idx = q.get("bonne_reponse_index")
        if not isinstance(ans_idx, int) or not (0 <= ans_idx < 4):
            issues.append(f"{filename} q[{idx}]: bonne_reponse_index invalide ({ans_idx})")

        enonce = str(q.get("enonce", ""))
        # Cas 1 : |A U B| disjoints
        if "disjoint" in enonce.lower():
            ma = re.search(r"\|A\|\s*=\s*(\d+)", enonce)
            mb = re.search(r"\|B\|\s*=\s*(\d+)", enonce)
            if ma and mb:
                target = str(int(ma.group(1)) + int(mb.group(1)))
                match_idx = next((i for i, o in enumerate(choix) if str(o).strip() == target), None)
                if match_idx is not None and ans_idx != match_idx:
                    q["bonne_reponse_index"] = match_idx
                    issues.append(f"{filename} q[{idx}]: bonne_reponse_index corrige -> {match_idx} ({target})")

        # Cas 2 : couples (A, B) tels que A c B -> 3^n
        if "couples (a, b)" in enonce.lower() and "3^n" in [str(o).strip() for o in choix]:
            idx_3n = next(i for i, o in enumerate(choix) if str(o).strip() == "3^n")
            if ans_idx != idx_3n:
                q["bonne_reponse_index"] = idx_3n
                issues.append(f"{filename} q[{idx}]: bonne_reponse_index corrige -> {idx_3n} (3^n)")

        # Cas 3 : triplets (A, B, C) disjoints d'union E -> 3^n
        if "triplets (a, b, c)" in enonce.lower() and "3^n" in [str(o).strip() for o in choix]:
            idx_3n = next(i for i, o in enumerate(choix) if str(o).strip() == "3^n")
            if ans_idx != idx_3n:
                q["bonne_reponse_index"] = idx_3n
                issues.append(f"{filename} q[{idx}]: bonne_reponse_index corrige -> {idx_3n} (3^n)")

        for field in ("enonce", "explication", "points_cles_pieges"):
            val = str(q.get(field, ""))
            if any(m in val for m in MOJIBAKE_MARKERS):
                issues.append(f"{filename} q[{idx}].{field}: mojibake persistant")

    return issues, len(questions)

def main():
    packs_dir = Path(sys.argv[1])
    manifest_path = packs_dir / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8-sig")) if manifest_path.exists() else None
    counts = {}
    all_issues = []

    for p in sorted(packs_dir.glob("*.json")):
        if p.name == "manifest.json":
            continue
        raw = p.read_bytes()
        text = raw.decode("utf-8-sig")
        data = json.loads(text)

        changed = walk_repair(data)
        issues, q_count = validate_and_fix_pack(data, p.name)
        all_issues.extend(issues)
        counts[p.name] = q_count

        if changed or any("corrige" in x for x in issues):
            bak = p.with_suffix(".json.bak")
            if not bak.exists():
                bak.write_bytes(raw)
            data.pop("sha256", None)
            payload = json.dumps(data, ensure_ascii=False, indent=2) + "\n"
            data["sha256"] = hashlib.sha256(payload.encode("utf-8")).hexdigest()
            p.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            print(f"UPDATED {p.name} ({q_count} Q)")
        else:
            print(f"OK      {p.name} ({q_count} Q)")

    if isinstance(manifest, dict) and isinstance(manifest.get("packs"), list):
        updated_manifest = False
        for entry in manifest["packs"]:
            if isinstance(entry, dict):
                fname = str(entry.get("file", "")).strip()
                if fname in counts and entry.get("count") != counts[fname]:
                    entry["count"] = counts[fname]
                    updated_manifest = True
        if updated_manifest:
            manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            print("UPDATED manifest.json")

    if all_issues:
        print("\n--- ALERTES VALIDATION ---")
        for item in all_issues:
            print(" -", item)

if __name__ == "__main__":
    main()