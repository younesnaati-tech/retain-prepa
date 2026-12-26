from __future__ import annotations

import hashlib
import json
import re
import unicodedata
from dataclasses import dataclass, field
from typing import Any


BROKEN_PATTERNS = [
    re.compile(r"[\uFFFD\U000F0000-\U0010FFFF]"),              # PUA / remplacement
    re.compile(r"\}[A-Za-zÀ-ÿ]"),                             # accolade collée au texte
    re.compile(r"\b2\}\s*[\u2212\-–—]\s*j\b"),                 # 2}-j cassé
    re.compile(r"\?1,n\?|\bJ1,nK\b"),                          # intervalles entiers cassés
    re.compile(r"\\sum_\{[^}\n]{1,40}(?:$|(?=\s+[A-Za-zÀ-ÿ]{3,}))"),  # borne \sum non fermée
    re.compile(r"\b(hors.?programme|todo|tbd)\b", re.I),
]

CONTRADICTION_PATTERNS = [
    re.compile(r"erreur dans l['’]énoncé", re.I),
    re.compile(r"cependant[,\s]+la réponse correcte", re.I),
]


@dataclass
class GateResult:
    ok: bool
    reasons: list[str] = field(default_factory=list)
    question: dict[str, Any] = field(default_factory=dict)


def normalize_math_text(text: str) -> str:
    if not isinstance(text, str):
        return ""
    s = unicodedata.normalize("NFC", text)
    s = s.replace("\u00a0", " ").replace("\u202f", " ")
    s = s.replace("\u2212", "-").replace("\u2013", "-").replace("\u2014", "-")
    s = re.sub(r"\s+", " ", s).strip()
    return s


def braces_balanced(text: str) -> bool:
    depth = 0
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        if ch == "\\":
            i += 2
            continue
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth < 0:
                return False
        i += 1
    return depth == 0


def canonical_question_hash(q: dict[str, Any]) -> str:
    prompt = normalize_math_text(q.get("enonce") or "").lower()
    choices = [normalize_math_text(c).lower() for c in (q.get("choix") or [])]
    payload = f"{prompt}||{'|'.join(choices)}"
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def compute_pack_sha256(pack_obj: dict[str, Any]) -> str:
    canonical = json.dumps(
        {k: v for k, v in pack_obj.items() if k != "sha256"},
        ensure_ascii=False,
        sort_keys=True,
    ).encode("utf-8")
    return hashlib.sha256(canonical).hexdigest()


def validate_and_normalize_question(
    q: dict[str, Any],
    chapter: str,
    seen_hashes: set[str] | None = None,
) -> GateResult:
    reasons: list[str] = []
    q2 = dict(q)

    enonce = normalize_math_text(q2.get("enonce") or "")
    explication = normalize_math_text(q2.get("explication") or "")
    choix_raw = q2.get("choix")
    choix = [normalize_math_text(c) for c in choix_raw] if isinstance(choix_raw, list) else []
    idx = q2.get("bonne_reponse_index")

    q2["enonce"] = enonce
    q2["explication"] = explication
    q2["choix"] = choix

    if len(enonce) < 15:
        reasons.append("enonce_trop_court")
    if len(explication) < 15:
        reasons.append("explication_trop_courte")
    if len(choix) < 2:
        reasons.append("options_insuffisantes")
    else:
        if len({c.lower() for c in choix}) != len(choix):
            reasons.append("options_en_double")
        if not isinstance(idx, int) or not (0 <= idx < len(choix)):
            reasons.append("index_reponse_invalide")

    blob = " ".join([enonce, explication, *choix])
    for pat in BROKEN_PATTERNS:
        if pat.search(blob):
            reasons.append(f"latex_ou_encodage_casse:{pat.pattern}")
            break

    for pat in CONTRADICTION_PATTERNS:
        if pat.search(explication):
            reasons.append("contradiction_enonce_explication")
            break

    for field_name, val in (
        ("enonce", enonce),
        ("explication", explication),
        *[(f"choix[{i}]", c) for i, c in enumerate(choix)],
    ):
        if not braces_balanced(val):
            reasons.append(f"accolades_desequilibrees:{field_name}")
            break

    for field_name, val in (
        ("enonce", enonce),
        ("explication", explication),
        *[("choix[" + str(i) + "]", c) for i, c in enumerate(choix)],
    ):
        if val.count("$") % 2 == 1:
            reasons.append(f"dollars_impairs:{field_name}")
            break
        if " imes " in val or " eq " in val or " neq " in val:
            reasons.append(f"commande_latex_mangee:{field_name}")
            break

    enonce_low = enonce.lower()
    expl_low = explication.lower()
    if "racine double" in enonce_low and ("delta" in expl_low or "discriminant" in expl_low):
        if "0" not in explication and "nul" not in expl_low:
            reasons.append("incoherence_racine_double_discriminant")

    h = canonical_question_hash(q2)
    if seen_hashes is not None:
        if h in seen_hashes:
            reasons.append("doublon_semantique_ou_exact")
    q2["id"] = f"{chapter}-{h[:10]}"

    return GateResult(ok=len(reasons) == 0, reasons=reasons, question=q2)
