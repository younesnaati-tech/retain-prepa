from __future__ import annotations

import json
import os
from datetime import datetime, timezone

import re
import unicodedata
from dataclasses import dataclass
from typing import Any

REPLACEMENT_RE = re.compile(r"\uFFFD")
MOJIBAKE_SIMPLE_RE = re.compile(r"Ã[©¨ª«§´²¹·°»‰]|Â[·°»«]|â[€-™]")
CONTRADICTION_PHRASES_RE = re.compile(
    r"\b(mais en r[ée]alit[ée]|en fait,?\s+la\s+bonne\s+r[ée]ponse|au\s+lieu\s+de|contrairement\s+[àa])\b",
    re.IGNORECASE,
)


@dataclass
class DraftValidationResult:
    ok: bool
    reasons: list[str]
    warnings: list[str]


def _normalize_text(value: str) -> str:
    return " ".join(unicodedata.normalize("NFC", value).lower().split())


def validate_draft_question(draft: dict[str, Any]) -> DraftValidationResult:
    reasons: list[str] = []
    warnings: list[str] = []

    enonce = str(draft.get("enonce") or "").strip()
    explication = str(draft.get("explication") or "").strip()
    choices = draft.get("choix")
    if not isinstance(choices, list):
        choices = draft.get("choices")

    if not enonce:
        reasons.append("missing_enonce")
    if not isinstance(choices, list) or len(choices) < 2:
        reasons.append("invalid_choices")
        return DraftValidationResult(False, reasons, warnings)

    norm_choices = [_normalize_text(str(c)) for c in choices]
    if any(not c for c in norm_choices):
        reasons.append("empty_choice")
    if len(set(norm_choices)) != len(norm_choices):
        reasons.append("duplicate_choices")

    idx = draft.get("bonne_reponse_index")
    if not isinstance(idx, int) or isinstance(idx, bool) or not (0 <= idx < len(choices)):
        reasons.append("invalid_answer_index")
        return DraftValidationResult(False, reasons, warnings)

    joined_text = "\n".join([enonce, explication, *(str(c) for c in choices)])
    if REPLACEMENT_RE.search(joined_text):
        reasons.append("unicode_replacement_char")

    if MOJIBAKE_SIMPLE_RE.search(joined_text):
        warnings.append("possible_mojibake")

    dollar_count = joined_text.count("$") - joined_text.count(r"\$")
    if dollar_count % 2 != 0:
        warnings.append("unbalanced_latex_dollar")

    if explication and CONTRADICTION_PHRASES_RE.search(explication):
        warnings.append("self_correction_phrase_in_explanation")

    target_choice = norm_choices[idx]
    norm_expl = _normalize_text(explication)
    for other_i, other_choice in enumerate(norm_choices):
        if other_i == idx or len(other_choice) < 4:
            continue
        if other_choice in norm_expl and target_choice not in norm_expl:
            reasons.append(f"explanation_cites_other_choice_{other_i}")
            break

    return DraftValidationResult(ok=len(reasons) == 0, reasons=reasons, warnings=warnings)
def write_rejected_drafts(
    quarantine_path: Path,
    rejected_entries: list[dict[str, Any]],
    *,
    source_pack: str | None = None,
) -> Path:
    quarantine_path.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "source_pack": source_pack,
        "count": len(rejected_entries),
        "items": rejected_entries,
    }
    tmp_path = quarantine_path.with_suffix(f"{quarantine_path.suffix}.tmp")
    raw = json.dumps(payload, ensure_ascii=False, indent=2).encode("utf-8")
    with open(tmp_path, "wb") as fh:
        fh.write(raw)
        fh.flush()
        os.fsync(fh.fileno())
    os.replace(tmp_path, quarantine_path)
    return quarantine_path
def filter_drafts(
    drafts: list[dict[str, Any]],
    *,
    source_pages: list[int] | None = None,
) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    valid_drafts: list[dict[str, Any]] = []
    rejected_entries: list[dict[str, Any]] = []
    for idx, draft in enumerate(drafts):
        res = validate_draft_question(draft)
        if res.ok:
            valid_drafts.append(draft)
        else:
            rejected_entries.append(
                {
                    "index": idx,
                    "reasons": res.reasons,
                    "warnings": res.warnings,
                    "source_pages": source_pages or [],
                    "draft": draft,
                }
            )
    return valid_drafts, rejected_entries
