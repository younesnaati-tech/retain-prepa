import argparse
import hashlib
import json
import re
import shutil
from pathlib import Path


def norm_text(text: str) -> str:
    return re.sub(r"\s+", " ", (text or "").strip().lower())


def question_hash(q: dict) -> str:
    prompt = norm_text(q.get("enonce") or q.get("question") or q.get("prompt") or "")
    choices = q.get("choix") or q.get("choices") or q.get("options") or []
    joined = "|".join(norm_text(c) for c in choices)
    return hashlib.sha256(f"{prompt}::{joined}".encode("utf-8")).hexdigest()


def audit_question(q: dict) -> tuple[str, list[str]]:
    reasons = []
    prompt = (q.get("enonce") or q.get("question") or q.get("prompt") or "").strip()
    choices = q.get("choix") or q.get("choices") or q.get("options") or []
    answer_idx = q.get("bonne_reponse_index", q.get("answer"))
    explanation = (q.get("explication") or q.get("explanation") or q.get("correction") or "").strip()

    if len(prompt) < 15:
        reasons.append("enonce_trop_court")
    if not isinstance(choices, list) or len(choices) < 2:
        reasons.append("options_insuffisantes")
    else:
        if len({norm_text(c) for c in choices}) != len(choices):
            reasons.append("options_en_double")
        if not isinstance(answer_idx, int) or not (0 <= answer_idx < len(choices)):
            reasons.append("index_reponse_invalide")
    if len(explanation) < 10:
        reasons.append("explication_courte")

    combined = f"{prompt} {explanation}"
    if re.search(
        r"(\}[A-Za-zÀ-ÿ]|\b2\}\s*[−-]\s*j\b|[\uFFFD\U000F0000-\U0010FFFF]|\b(hors.?programme|todo|tbd)\b)",
        combined,
        re.I,
    ):
        reasons.append("syntaxe_ou_marqueur_a_verifier")

    if not reasons:
        return "clean", []
    if "options_insuffisantes" in reasons or "index_reponse_invalide" in reasons:
        return "quarantine", reasons
    return "review", reasons


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--input", required=True, type=Path)
    ap.add_argument("--chapter", required=True)
    ap.add_argument("--pilot", type=int, default=0)
    ap.add_argument("--out-dir", required=True, type=Path)
    ap.add_argument("--mobile-packs", type=Path)
    a = ap.parse_args()

    raw = json.loads(a.input.read_text(encoding="utf-8"))
    is_envelope = isinstance(raw, dict) and isinstance(raw.get("questions"), list)
    items = raw["questions"] if is_envelope else raw
    if a.pilot > 0:
        items = items[: a.pilot]

    seen = set()
    buckets = {"clean": [], "review": [], "quarantine": []}
    report = []

    for idx, q in enumerate(items):
        h = question_hash(q)
        status, reasons = audit_question(q)
        if h in seen:
            status = "quarantine"
            reasons.append("doublon_exact")
        else:
            seen.add(h)

        buckets[status].append(q)
        if reasons:
            report.append({"index": idx, "id": q.get("id"), "status": status, "reasons": reasons})

    a.out_dir.mkdir(parents=True, exist_ok=True)
    for name, qs in buckets.items():
        payload = {**raw, "questions": qs} if is_envelope else qs
        (a.out_dir / f"mpsi-{a.chapter}-{name}.json").write_text(
            json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8"
        )

    curated_payload = {**raw, "questions": buckets["clean"]} if is_envelope else buckets["clean"]
    curated_path = a.out_dir / f"mpsi-{a.chapter}-curated.json"
    curated_path.write_text(json.dumps(curated_payload, ensure_ascii=False, indent=2), encoding="utf-8")

    (a.out_dir / f"mpsi-{a.chapter}-audit.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8"
    )

    if a.mobile_packs:
        a.mobile_packs.mkdir(parents=True, exist_ok=True)
        shutil.copy2(curated_path, a.mobile_packs / curated_path.name)

    print(
        f"total={len(items)} clean={len(buckets['clean'])} "
        f"review={len(buckets['review'])} quarantine={len(buckets['quarantine'])}"
    )


if __name__ == "__main__":
    main()
