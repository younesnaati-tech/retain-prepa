from __future__ import annotations

import argparse
import hashlib
import re
import json
from datetime import datetime, timezone
from pathlib import Path
from urllib import request


SYSTEM_PROMPT = """Tu es un professeur de prépa MPSI.
Génère un pack QCM strictement en JSON valide (sans markdown), avec cette structure :
{
  "matiere": "Physique | Maths | SII",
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
"""


def call_local_llm(endpoint: str, model: str, prompt: str) -> str:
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
    with request.urlopen(req, timeout=180) as resp:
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
    args = parser.parse_args()

    notes_text = Path(args.notes).read_text(encoding="utf-8")
    user_prompt = (
        f"Matière: {args.matiere}\nChapitre: {args.chapitre}\n"
        f"Génère 5 QCM rigoureux à partir de ces notes :\n{notes_text[:8000]}"
    )

    raw_json = call_local_llm(args.endpoint, args.model, user_prompt)
    parsed = json.loads(raw_json)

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

    out_file = out_dir / f"{pack_id}.json"
    ok, issues = publish_pack_if_valid(pack, out_file)
    for it in issues:
        print(f"[{it.level}] q={it.question_index} {it.code}: {it.message}")
    if not ok:
        raise SystemExit(2)
    print(f"Pack validé et publié : {out_file} ({len(questions)} questions)")


if __name__ == "__main__":
    main()