from __future__ import annotations

import json
import re
from dataclasses import dataclass
from pathlib import Path
from typing import Any

MOJIBAKE_RE = re.compile(r"Ã[©¨«ª§´²¹]|Â[·°»«]|├.|Ôê|ï¿½")


@dataclass
class ValidationReport:
    ok: bool
    errors: list[str]
    warnings: list[str]
    question_count: int
    unique_enonces: int
    mojibake_hits: int


def validate_pack(
    pack_path: Path,
    *,
    min_questions: int = 1,
    expected_questions: int | None = None,
    max_duplicate_ratio: float = 0.05,
    strict_mojibake: bool = True,
) -> ValidationReport:
    errors: list[str] = []
    warnings: list[str] = []

    raw = pack_path.read_bytes()
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError as exc:
        return ValidationReport(False, [f"UTF-8 invalide: {exc}"], [], 0, 0, 0)

    try:
        data: Any = json.loads(text)
    except json.JSONDecodeError as exc:
        return ValidationReport(False, [f"JSON invalide: {exc}"], [], 0, 0, 0)

    if isinstance(data, dict):
        questions = data.get("questions", [])
        matiere = data.get("matiere")
        chapitre = data.get("chapitre")
        if not matiere or not chapitre:
            warnings.append("Champs 'matiere' ou 'chapitre' manquants/vides.")
    elif isinstance(data, list):
        questions = data
        warnings.append("Format liste racine (pas d'objet pack).")
    else:
        return ValidationReport(False, ["Structure JSON inattendue."], [], 0, 0, 0)

    if not isinstance(questions, list):
        return ValidationReport(False, ["'questions' n'est pas une liste."], [], 0, 0, 0)

    q_count = len(questions)
    if q_count < min_questions:
        errors.append(f"Trop peu de questions ({q_count} < {min_questions}).")
    if expected_questions is not None and q_count != expected_questions:
        errors.append(f"Quota non respecte ({q_count} != {expected_questions}).")

    enonces: list[str] = []
    for idx, q in enumerate(questions):
        if not isinstance(q, dict):
            errors.append(f"Question #{idx} invalide.")
            continue
        enonce = str(q.get("enonce", "")).strip()
        choices = q.get("choix") or q.get("choices") or []
        if not enonce:
            errors.append(f"Question #{idx} sans enonce.")
        if not isinstance(choices, list) or len(choices) < 2:
            errors.append(f"Question #{idx} sans choix valides.")
        enonces.append(enonce)

    unique_count = len({e for e in enonces if e})
    dup_count = max(0, len(enonces) - unique_count)
    dup_ratio = (dup_count / q_count) if q_count else 0.0
    if dup_ratio > max_duplicate_ratio:
        errors.append(
            f"Trop de doublons d'enonces ({dup_count}/{q_count} = {dup_ratio:.1%} > {max_duplicate_ratio:.1%})."
        )

    serialized = json.dumps(data, ensure_ascii=False)
    if re.search(r"\\+['\u2019][a-zA-Zà-öø-ÿ]|[\x00-\x08\x0b\x0c\x0e-\x1f]", serialized):
        errors.append("Echappement ou caractere de controle invalide detecte dans le pack.")
    mojibake_hits = len(MOJIBAKE_RE.findall(serialized))
    if mojibake_hits > 0:
        msg = f"Mojibake detecte ({mojibake_hits} occurrence(s))."
        if strict_mojibake:
            errors.append(msg)
        else:
            warnings.append(msg)

    return ValidationReport(
        ok=len(errors) == 0,
        errors=errors,
        warnings=warnings,
        question_count=q_count,
        unique_enonces=unique_count,
        mojibake_hits=mojibake_hits,
    )
def _cli_main() -> int:
    import argparse
    import sys

    parser = argparse.ArgumentParser(description="Validate a QCM pack JSON file.")
    parser.add_argument("pack_path", help="Path to the pack JSON file")
    parser.add_argument("--min-questions", type=int, default=1)
    parser.add_argument("--expected-questions", type=int, default=None)
    args = parser.parse_args()

    raw = Path(args.pack_path).read_bytes()
    if raw.startswith(b"\xef\xbb\xbf"):
        print("ERROR: UTF-8 BOM detected", file=sys.stderr)
        return 2
    report = validate_pack(
        Path(args.pack_path),
        min_questions=args.min_questions,
        expected_questions=args.expected_questions,
    )
    print(f"valid={report.ok} questions={report.question_count} errors={len(report.errors)} warnings={len(report.warnings)}")
    for err in report.errors:
        print(f"ERR: {err}", file=sys.stderr)
    for warn in report.warnings:
        print(f"WARN: {warn}")
    return 0 if report.ok else 1


if __name__ == "__main__":
    raise SystemExit(_cli_main())
