from __future__ import annotations

import argparse
import hashlib
import re
import json
import os
from datetime import datetime, timezone
from pathlib import Path
from urllib import request


SYSTEM_PROMPT = """Tu es un professeur de CPGE MPSI rigoureux.
Génère un pack QCM strictement en JSON valide (sans markdown), avec cette structure :
{
  "matiere": "Maths | Physique | SII",
  "chapitre": "...",
  "questions": [
    {
      "id": 1,
      "question_hash": "...",
      "difficulte": "Standard | Piège | Concours",
      "enonce": "...",
      "choix": ["...", "...", "...", "..."],
      "bonne_reponse_index": 0,
      "explication": "...",
      "points_cles_pieges": "...",
      "source_pages": [1],
      "tags": ["..."]
    }
  ]
}
Règles strictes :
- Toutes les expressions mathématiques, variables, ensembles, quantificateurs, fractions, sommes et intégrales DOIVENT être en LaTeX valide ($...$ inline ou $$...$$ en bloc).
- Interdiction d'utiliser des symboles maths Unicode bruts (∈, ∉, ∀, ∃, ≤, ≥, ≠, →, ⇒, ⇔, ∑, ∏, ∫, ∞, √) en dehors de $...$ / $$...$$.
- Varie les types : hypothèses/définitions, calculs/démonstrations courtes, contre-exemples et pièges classiques de concours.
- Chaque distracteur doit être plausible et mathématiquement distinct.
"""

_INVALID_JSON_ESC_RE = re.compile(r'(?<!\\)\\(?![\\"/bfnrtu])')
_BROKEN_FR_ESC_RE = re.compile(r"\\+['\u2019]([a-zA-Zà-öø-ÿ])")

def _repair_json_escapes(raw: str) -> str:
    cleaned = _BROKEN_FR_ESC_RE.sub(r"'\1", raw)
    cleaned = cleaned.replace("\x08", r"\b").replace("\x0c", r"\f")
    return _INVALID_JSON_ESC_RE.sub(r"\\\\", cleaned)

def parse_llm_json(raw_json: str) -> dict:
    try:
        return json.loads(raw_json)
    except json.JSONDecodeError:
        return json.loads(_repair_json_escapes(raw_json))
def call_local_llm(endpoint: str, model: str, prompt: str, timeout: int = 360) -> str:
    payload = {
        "model": model,
        "messages": [
            {"role": "system", "content": SYSTEM_PROMPT},
            {"role": "user", "content": prompt},
        ],
        "stream": False,
        "format": "json",
    }
    req = request.Request(
        endpoint,
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with request.urlopen(req, timeout=timeout) as resp:
        body = json.loads(resp.read().decode("utf-8"))
    return body["message"]["content"]


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--matiere", required=True)
    parser.add_argument("--chapitre", required=True)
    parser.add_argument("--notes", required=True, help="Chemin vers un fichier texte/cours")
    parser.add_argument("--model", default="qwen2.5:14b")
    parser.add_argument("--endpoint", default="http://127.0.0.1:11434/api/chat")
    parser.add_argument("--out-dir", default="../packs_out")
    parser.add_argument("--num-questions", type=int, default=15)
    parser.add_argument("--chunk-chars", type=int, default=6000)
    parser.add_argument("--max-chunks", type=int, default=3)
    parser.add_argument("--timeout", type=int, default=360)
    args = parser.parse_args()

    notes_text = Path(args.notes).read_text(encoding="utf-8")
    chunks = [
        notes_text[i : i + args.chunk_chars]
        for i in range(0, min(len(notes_text), args.chunk_chars * args.max_chunks), args.chunk_chars)
    ] or [notes_text]
    per_chunk = max(3, (args.num_questions + len(chunks) - 1) // len(chunks))
    questions = []
    for c_idx, chunk in enumerate(chunks, start=1):
        user_prompt = (
            f"Matière: {args.matiere}\n"
            f"Chapitre: {args.chapitre}\n"
            f"Extrait {c_idx}/{len(chunks)} :\n{chunk}\n\n"
            f"Génère {per_chunk} QCM rigoureux en LaTeX strict à partir de cet extrait."
        )
        print(f"[chunk {c_idx}/{len(chunks)}] model={args.model} timeout={args.timeout}s...", flush=True)
        raw_json = call_local_llm(args.endpoint, args.model, user_prompt, timeout=args.timeout)
        parsed = parse_llm_json(raw_json)
        questions.extend(parsed.get("questions", []))
    deduped = []
    seen_enonces = set()
    for q in questions:
        if not isinstance(q, dict):
            continue
        key = re.sub(r"\W+", " ", str(q.get("enonce", "")).lower()).strip()
        if key and key in seen_enonces:
            print(f"[WARN] doublon exact écarté: {key[:80]}", flush=True)
            continue
        seen_enonces.add(key)
        deduped.append(q)
    # --- NEAR_DUP_FILTER ---
    from difflib import SequenceMatcher
    filtered = []
    for q in deduped:
        cur_txt = re.sub(r"\W+", " ", str(q.get("enonce", "")).lower()).strip()
        if any(
            SequenceMatcher(None, cur_txt, re.sub(r"\W+", " ", str(prev.get("enonce", "")).lower()).strip()).ratio() >= 0.78
            for prev in filtered
        ):
            print(f"[WARN] NEAR_DUP écarté: {cur_txt[:80]}", flush=True)
            continue
        filtered.append(q)
    pool = filtered if len(filtered) >= min(3, len(deduped)) else deduped
    parsed = {"matiere": args.matiere, "chapitre": args.chapitre, "questions": pool[: args.num_questions]}

    questions = parsed.get("questions", [])
    for idx, q in enumerate(questions, start=1):
        q["id"] = idx
        if isinstance(q, dict) and "choix" not in q:
            for alias in ("choque", "options", "propositions", "choices"):
                if isinstance(q.get(alias), list):
                    q["choix"] = q.pop(alias)
                    break
        enonce = str(q.get("enonce", ""))
        norm_en = re.sub(r"\s+", " ", enonce.replace("\u00a0", " ").strip().lower())
        q["question_hash"] = hashlib.sha256(norm_en.encode("utf-8")).hexdigest()[:16]

    pack_id = f"mpsi-{hashlib.sha256(f'{args.matiere}:{args.chapitre}'.encode()).hexdigest()[:10]}"
    canonical = json.dumps(questions, ensure_ascii=False, sort_keys=True).encode("utf-8")
    pack = {
        "pack_id": pack_id,
        "matiere": args.matiere,
        "chapitre": args.chapitre,
        "created_at": datetime.now(timezone.utc).isoformat(),
        "sha256": hashlib.sha256(canonical).hexdigest(),
        "questions": questions,
    }

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    import sys
    repo_root = Path(__file__).resolve().parents[2]
    if str(repo_root) not in sys.path:
        sys.path.insert(0, str(repo_root))
    from pack_validator import publish_pack_if_valid

    # --- QUALITY_GATE_PRE_PUBLISH ---
    scripts_dir = repo_root / "scripts"
    if str(scripts_dir) not in sys.path:
        sys.path.insert(0, str(scripts_dir))
    from quality_gate import canonical_question_hash, validate_and_normalize_question

    seen_dir = out_dir / ".seen_hashes"
    seen_file = seen_dir / f"{pack_id}.json"
    seen_hashes: set[str] = set()
    if seen_file.exists():
        try:
            _seen_payload = json.loads(seen_file.read_text(encoding="utf-8"))
            if isinstance(_seen_payload, dict) and isinstance(_seen_payload.get("hashes"), list):
                seen_hashes = {str(h) for h in _seen_payload["hashes"] if isinstance(h, str)}
        except Exception as _exc:
            print(f"[QG WARN] Impossible de lire {seen_file}: {_exc}", flush=True)

    accepted_questions = []
    accepted_hashes: list[str] = []
    rejected_count = 0
    for q in pack["questions"]:
        gate_res = validate_and_normalize_question(q, args.chapitre, seen_hashes=seen_hashes)
        if not gate_res.ok:
            rejected_count += 1
            print(f"[QG REJECT] {gate_res.reasons} | {str(q.get('enonce', ''))[:80]}", flush=True)
            continue
        q_hash = canonical_question_hash(gate_res.question)
        accepted_questions.append(gate_res.question)
        accepted_hashes.append(q_hash)
        seen_hashes.add(q_hash)

    if not accepted_questions:
        raise SystemExit(3)

    pack["questions"] = accepted_questions
    questions = accepted_questions
    canonical = json.dumps(questions, ensure_ascii=False, sort_keys=True).encode("utf-8")
    pack["sha256"] = hashlib.sha256(canonical).hexdigest()
    if rejected_count:
        print(f"[QG] {rejected_count} question(s) écartée(s) avant publication", flush=True)

    out_file = out_dir / f"{pack_id}.json"
    ok, issues = publish_pack_if_valid(pack, out_file)
    for it in issues:
        print(f"[{it.level}] q={it.question_index} {it.code}: {it.message}")
    if not ok:
        raise SystemExit(2)

    seen_dir.mkdir(parents=True, exist_ok=True)
    merged_hashes = sorted(seen_hashes | set(accepted_hashes))
    seen_payload = {
        "pack_id": pack_id,
        "matiere": args.matiere,
        "chapitre": args.chapitre,
        "updated_at": datetime.now(timezone.utc).isoformat(),
        "hashes": merged_hashes,
    }
    seen_tmp = seen_dir / f"{pack_id}.json.tmp"
    seen_tmp.write_text(json.dumps(seen_payload, ensure_ascii=False, indent=2), encoding="utf-8")
    os.replace(seen_tmp, seen_file)

    print(f"Pack validé et publié : {out_file} ({len(questions)} questions)")


if __name__ == "__main__":
    main()