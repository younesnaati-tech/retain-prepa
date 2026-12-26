from __future__ import annotations

import argparse
import hashlib
import json
import subprocess
import sys
from pathlib import Path
from typing import Any, Callable

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from scripts.quality_gate import (  # noqa: E402
    GateResult,
    canonical_question_hash,
    compute_pack_sha256,
    validate_and_normalize_question,
)

RegenerateFn = Callable[[dict[str, Any], str], dict[str, Any]]


def build_validated_pack(
    pack_meta: dict[str, Any],
    draft_questions: list[dict[str, Any]],
    regenerate_fn: RegenerateFn | None,
    chapter: str,
    max_retries: int = 2,
) -> tuple[dict[str, Any], list[dict[str, Any]]]:
    seen_hashes: set[str] = set()
    accepted: list[dict[str, Any]] = []
    rejected: list[dict[str, Any]] = []

    for raw_q in draft_questions:
        current = dict(raw_q)
        gate: GateResult = validate_and_normalize_question(current, chapter, seen_hashes)
        attempts = 0

        while not gate.ok and regenerate_fn is not None and attempts < max_retries:
            attempts += 1
            feedback = ", ".join(gate.reasons)
            current = dict(regenerate_fn(current, feedback))
            gate = validate_and_normalize_question(current, chapter, seen_hashes)

        if gate.ok:
            h = canonical_question_hash(gate.question)
            seen_hashes.add(h)
            accepted.append(gate.question)
        else:
            rejected.append(
                {
                    "attempts": attempts,
                    "reasons": gate.reasons,
                    "question": current,
                }
            )

    base_meta = {k: v for k, v in pack_meta.items() if k not in {"questions", "sha256"}}
    pack = {**base_meta, "questions": accepted}
    pack["sha256"] = compute_pack_sha256(pack)
    return pack, rejected


def make_subprocess_regenerator(cmd_template: list[str]) -> RegenerateFn:
    def _regen(question: dict[str, Any], feedback: str) -> dict[str, Any]:
        payload = json.dumps({"question": question, "feedback": feedback}, ensure_ascii=False)
        proc = subprocess.run(
            cmd_template,
            input=payload.encode("utf-8"),
            capture_output=True,
            check=True,
        )
        return json.loads(proc.stdout.decode("utf-8"))

    return _regen


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--input", required=True, type=Path)
    ap.add_argument("--chapter", required=True)
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--rejected-out", type=Path)
    ap.add_argument("--max-retries", type=int, default=2)
    ap.add_argument("--regen-cmd", nargs=argparse.REMAINDER)
    args = ap.parse_args()

    raw = json.loads(args.input.read_text(encoding="utf-8"))
    if isinstance(raw, dict) and isinstance(raw.get("questions"), list):
        meta = raw
        drafts = raw["questions"]
    else:
        meta = {"pack_id": f"mpsi-{args.chapter}"}
        drafts = raw

    regen_fn = make_subprocess_regenerator(args.regen_cmd) if args.regen_cmd else None
    pack, rejected = build_validated_pack(
        pack_meta=meta,
        draft_questions=drafts,
        regenerate_fn=regen_fn,
        chapter=args.chapter,
        max_retries=args.max_retries,
    )

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(pack, ensure_ascii=False, indent=2), encoding="utf-8")

    if args.rejected_out:
        args.rejected_out.parent.mkdir(parents=True, exist_ok=True)
        args.rejected_out.write_text(
            json.dumps(rejected, ensure_ascii=False, indent=2), encoding="utf-8"
        )

    digest_check = hashlib.sha256(pack["sha256"].encode("utf-8")).hexdigest()[:12]
    print(f"accepted={len(pack['questions'])} rejected={len(rejected)} sha256={pack['sha256'][:16]}... check={digest_check}")


if __name__ == "__main__":
    main()
