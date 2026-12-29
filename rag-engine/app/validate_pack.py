import hashlib
import json
import sys
from pathlib import Path


import re

_CONTRADICTION_RE = re.compile(
    r"\bnon\s+vide\b.*\b(ensemble\s+vide|vide\s*\?)|\bensemble\s+vide\b.*\bnon\s+vide\b",
    re.IGNORECASE | re.DOTALL,
)
_FLATTENED_SUM_RE = re.compile(r"(?<!\w)[XY]\s+[a-zA-Z0-9_]+\s*∈\s*[a-zA-Z0-9_]+")

def _canon_q(text: str) -> str:
    return re.sub(r"\s+", " ", (text or "").replace("\u00a0", " ").strip().lower())

# --- OCR_ARTIFACT_GATE_START ---
def check_ocr_and_latex_artifacts(pack: dict) -> list:
    issues = []
    bad_tokens = ("Ø\\", "υ(", "Ø\\mathbb")
    for qi, q in enumerate(pack.get("questions", [])):
        for field in ("enonce", "explication", "points_cles_pieges"):
            val = q.get(field) or ""
            if any(tok in val for tok in bad_tokens):
                issues.append({
                    "level": "ERROR",
                    "code": "OCR_ARTIFACT",
                    "question_index": qi,
                    "message": f"{field}: artefact OCR detecte",
                })
            if val.count("$") % 2 != 0:
                issues.append({
                    "level": "WARN",
                    "code": "LATEX_UNBALANCED_DOLLAR",
                    "question_index": qi,
                    "message": f"{field}: nombre impair de '$'",
                })
    return issues
# --- OCR_ARTIFACT_GATE_END ---

def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    check_hash = "--check-hash" in sys.argv[1:]
    if not args:
        print("Usage: python validate_pack.py <pack.json> [--check-hash]")
        return 1

    path = Path(args[0])
    data = json.loads(path.read_text(encoding="utf-8"))

    for key in ("pack_id", "matiere", "chapitre", "questions"):
        if key not in data:
            print(f"[ERR] Champ manquant: {key}")
            return 1

    questions = data["questions"]
    if not isinstance(questions, list) or len(questions) == 0:
        print("[ERR] 'questions' doit etre une liste non vide.")
        return 1

    for idx, q in enumerate(questions):
        choix = q.get("choix", [])
        ans = q.get("bonne_reponse_index", -1)
        if not isinstance(choix, list) or len(choix) != 4:
            print(f"[ERR] Q#{idx}: 4 choix attendus, recu {len(choix)}")
            return 1
        if not isinstance(ans, int) or not (0 <= ans <= 3):
            print(f"[ERR] Q#{idx}: bonne_reponse_index invalide ({ans})")
            return 1
        if not str(q.get("explication", "")).strip():
            print(f"[ERR] Q#{idx}: explication vide")
            return 1

    if check_hash and "sha256" in data:
        canonical = json.dumps(questions, ensure_ascii=False, sort_keys=True).encode("utf-8")
        digest = hashlib.sha256(canonical).hexdigest()
        if data["sha256"] not in ("fixture-sha256", digest):
            print(f"[WARN] sha256 different (attendu={digest[:12]}..., present={str(data['sha256'])[:12]}...)")

    seen_q = set()
    for idx, q in enumerate(questions):
        en = str(q.get("enonce", "")).strip()
        if _CONTRADICTION_RE.search(en) or _FLATTENED_SUM_RE.search(en):
            print(f"[ERR] Q#{idx}: corruption mathematique ou contradiction detectee")
            return 1
        key = _canon_q(en)
        if key in seen_q:
            print(f"[ERR] Q#{idx}: doublon intra-pack detecte")
            return 1
        seen_q.add(key)

    artifact_issues = check_ocr_and_latex_artifacts(data)
    has_artifact_error = False
    for issue in artifact_issues:
        lvl = issue.get("level", "WARN")
        qi = issue.get("question_index", "?")
        code = issue.get("code", "ARTIFACT")
        msg = issue.get("message", "")
        if lvl == "ERROR":
            has_artifact_error = True
            print(f"[ERR] Q#{qi} [{code}]: {msg}")
        else:
            print(f"[WARN] Q#{qi} [{code}]: {msg}")
    if has_artifact_error:
        return 1

    print(f"[OK] {path.name} valide ({len(questions)} questions).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

