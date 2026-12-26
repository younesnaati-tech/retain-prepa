from __future__ import annotations
import hashlib, json, re, unicodedata
from dataclasses import dataclass
from difflib import SequenceMatcher
from pathlib import Path
from typing import Any

MOJIBAKE_RE = re.compile(r"(?:Ãƒ|Ã¢|Ã©|Ã¨|Ã\s|Ã§|â€|ï¿½|\ufffd)")
NUM_RE = re.compile(r"(?<![A-Za-z0-9_])(-?\d+(?:[.,]\d+)?)(?![A-Za-z0-9_])")

@dataclass
class Issue:
    level: str
    code: str
    question_index: int | None
    message: str

def _norm(s: str) -> str:
    return unicodedata.normalize("NFC", s).strip()


def _norm_math(s: str) -> str:
    t = unicodedata.normalize("NFC", s).lower()
    replacements = [
        (r"\cup", "∪"),
        (r"\cap", "∩"),
        (r"\in", "∈"),
        (r"\subseteq", "⊆"),
        (r"\subset", "⊂"),
        (r"\setminus", "∖"),
        ("$", ""),
        (" ", ""),
    ]
    for a, b in replacements:
        t = t.replace(a, b)
    return t

def _tail_nums(text: str) -> list[str]:
    t = text.replace(",", ".")
    m = re.search(r"(?:donc|soit|vaut|égal|egal|=)\s*([^\n.]+)$", t, re.I)
    return NUM_RE.findall(m.group(1) if m else t)

def validate_pack(pack: dict[str, Any], *, similarity_threshold: float = 0.82, check_explanation_numbers: bool = True):
    issues: list[Issue] = []
    for k in ("pack_id", "matiere", "chapitre", "questions"):
        v = pack.get(k)
        if not v or (isinstance(v, str) and not v.strip()):
            issues.append(Issue("ERROR", "MISSING_FIELD", None, f"Champ manquant: {k}"))
    qs = pack.get("questions")
    if not isinstance(qs, list) or not qs:
        return False, issues + [Issue("ERROR", "EMPTY_QUESTIONS", None, "Aucune question.")]
    seen_ids, seen_stmts = set(), []
    for i, q in enumerate(qs):
        if not isinstance(q, dict):
            issues.append(Issue("ERROR", "BAD_Q", i, "Question invalide.")); continue
        qid = str(q.get("id", "")).strip()
        if not qid: issues.append(Issue("ERROR", "NO_ID", i, "ID manquant."))
        elif qid in seen_ids: issues.append(Issue("ERROR", "DUP_ID", i, f"ID duplique: {qid}"))
        else: seen_ids.add(qid)
        enonce, expl = _norm(str(q.get("enonce", ""))), _norm(str(q.get("explication", "")))
        pieges = _norm(str(q.get("points_cles_pieges", "")))
        if not enonce: issues.append(Issue("ERROR", "NO_ENONCE", i, "Enonce vide."))
        for fn, fv in (("enonce", enonce), ("explication", expl), ("pieges", pieges)):
            if fv and MOJIBAKE_RE.search(fv): issues.append(Issue("ERROR", "MOJIBAKE", i, f"Mojibake dans {fn}."))
        choix, idx = q.get("choix"), q.get("bonne_reponse_index")
        if not isinstance(choix, list) or len(choix) < 2:
            issues.append(Issue("ERROR", "BAD_CHOICES", i, "Choix invalides.")); continue
        nchoix = [_norm(str(c)) for c in choix]
        for ci, ct in enumerate(nchoix):
            if not ct: issues.append(Issue("ERROR", "EMPTY_CHOICE", i, f"Choix {ci} vide."))
            if MOJIBAKE_RE.search(ct): issues.append(Issue("ERROR", "MOJIBAKE_CHOICE", i, f"Mojibake choix {ci}."))
        if len(set(nchoix)) < len(nchoix) or len({_norm_math(c) for c in nchoix}) < len(nchoix): issues.append(Issue("WARN", "DUP_CHOICES", i, "Doublons (bruts ou symboliques) dans choix."))
        if not isinstance(idx, int) or isinstance(idx, bool) or not (0 <= idx < len(nchoix)):
            issues.append(Issue("ERROR", "BAD_IDX", i, f"Index invalide: {idx}")); continue
        if check_explanation_numbers and expl:
            an, en = NUM_RE.findall(nchoix[idx].replace(",", ".")), _tail_nums(expl)
            if len(an) == 1 and en and an[0] not in en:
                issues.append(Issue("ERROR", "MISMATCH", i, f"Choix[{idx}]={nchoix[idx]!r} vs {en}"))
        key = re.sub(r"\W+", " ", enonce.lower()).strip()
        for pi, pk in seen_stmts:
            if SequenceMatcher(None, key, pk).ratio() >= similarity_threshold:
                issues.append(Issue("WARN", "NEAR_DUP", i, f"Proche de Q{pi}.")); break
        seen_stmts.append((i, key))
    return not any(x.level == "ERROR" for x in issues), issues

def compute_canonical_sha256(pack: dict[str, Any]) -> str:
    payload = {k: v for k, v in pack.items() if k != "sha256"}
    raw = json.dumps(payload, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(raw).hexdigest()

def publish_pack_if_valid(pack: dict[str, Any], out_path: Path, *, quarantine_dir: Path | None = None):
    ok, issues = validate_pack(pack)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    if not ok:
        qd = quarantine_dir or (out_path.parent / "_quarantine"); qd.mkdir(parents=True, exist_ok=True)
        rep = {"pack_id": pack.get("pack_id"), "valid": False, "issues": [x.__dict__ for x in issues], "pack": pack}
        (qd / f"{out_path.stem}.rejected.json").write_text(json.dumps(rep, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        return False, issues
    p = dict(pack); p["sha256"] = compute_canonical_sha256(p)
    tmp = out_path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(p, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    tmp.replace(out_path)
    # purge stale quarantine report on valid publish
    qd = quarantine_dir or (out_path.parent / "_quarantine")
    stale = qd / f"{out_path.stem}.rejected.json"
    if stale.exists():
        stale.unlink()
    return True, issues
