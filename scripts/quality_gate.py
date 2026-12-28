from __future__ import annotations

import hashlib
import json
import re
import unicodedata
from dataclasses import dataclass, field
from typing import Any


BROKEN_PATTERNS = [
    re.compile(r"[\uFFFD\U000F0000-\U0010FFFF]"),              # PUA / remplacement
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


_UNICODE_TO_LATEX = {
    "∈": r"\in",
    "∉": r"\notin",
    "∀": r"\forall",
    "∃": r"\exists",
    "≤": r"\le",
    "≥": r"\ge",
    "≠": r"\neq",
    "→": r"\to",
    "⇒": r"\Rightarrow",
    "⇔": r"\Leftrightarrow",
    "∑": r"\sum",
    "∏": r"\prod",
    "∫": r"\int",
    "∞": r"\infty",
    "√": r"\sqrt",
    "ℝ": r"\mathbb{R}",
    "ℕ": r"\mathbb{N}",
    "ℤ": r"\mathbb{Z}",
    "ℚ": r"\mathbb{Q}",
    "ℂ": r"\mathbb{C}",
}
_RAW_MATH_UNICODE_RE = re.compile("[" + "".join(re.escape(k) for k in _UNICODE_TO_LATEX) + "]")
_DBL_SLASH_CMD_RE = re.compile(r"\\\\(?=[A-Za-z]+)")


# --- OPTICS_SIGN_AND_OVERLINE_GATE ---
_DESCARTES_PLUS_RE = re.compile(
    r"\\frac\s*\{\s*1\s*\}\s*\{\s*(?:\\overline\{)?OA'?\}?\s*\}\s*\+\s*\\frac\s*\{\s*1\s*\}\s*\{\s*(?:\\overline\{)?OA'?\}?\s*\}",
    re.IGNORECASE,
)
_OPTICS_SEG_RE = re.compile(r"\b(?:OA'?|A'?B'?|OF'?)\b")

def audit_optics_rigor(question: dict, strict_sign: bool = False) -> list[str]:
    issues = []
    blob = " ".join([
        str(question.get("enonce", "")),
        str(question.get("explication", "")),
        *(str(c) for c in question.get("choix", [])),
    ])
    if _DESCARTES_PLUS_RE.search(blob):
        tag = "ERR_DESCARTES_SIGN" if strict_sign else "WARN_DESCARTES_SIGN"
        issues.append(f"{tag}: signe '+' suspect dans la conjugaison de Descartes")
    if _OPTICS_SEG_RE.search(blob) and "\\overline" not in blob:
        issues.append("WARN_MISSING_OVERLINE: grandeur algébrique d'optique sans \\overline")
    return issues


def repair_unicode_math_to_latex(text: str) -> str:
    if not text:
        return text
    s = _DBL_SLASH_CMD_RE.sub(r"\\", text)
    if not _RAW_MATH_UNICODE_RE.search(s):
        return s

    parts = re.split(r"(\$\$[\s\S]*?\$\$|(?<!\\)\$[^$\n]*?(?<!\\)\$)", s)
    out = []
    for seg in parts:
        if not seg:
            continue
        if (seg.startswith("$$") and seg.endswith("$$")) or (
            seg.startswith("$") and seg.endswith("$") and len(seg) >= 2
        ):
            inner = seg
            for ch, cmd in _UNICODE_TO_LATEX.items():
                inner = inner.replace(ch, cmd)
            inner = re.sub(r"(\\(?:in|notin|forall|exists|le|ge|neq|to|Rightarrow|Leftrightarrow|sum|prod|int))(?=[A-Za-z0-9])", r"\1 ", inner)
            inner = re.sub(r"[ \t]{2,}", " ", inner)
            out.append(inner)
        else:
            def _repl_sym(m: re.Match) -> str:
                ch = m.group(0)
                cmd = _UNICODE_TO_LATEX[ch]
                if ch in {"ℝ", "ℕ", "ℤ", "ℚ", "ℂ", "∞"}:
                    return f"${cmd}$"
                return f"${cmd}$ "
            cur = re.sub(_RAW_MATH_UNICODE_RE, _repl_sym, seg)
            # Fusionne deux balises math adjacentes séparées par un espace optionnel
            cur = re.sub(r"\$\s*\$", " ", cur)
            cur = re.sub(r"[ \t]{2,}", " ", cur).strip()
            out.append(cur)
    return "".join(out)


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

    enonce = repair_unicode_math_to_latex(normalize_math_text(q2.get("enonce") or ""))
    explication = repair_unicode_math_to_latex(normalize_math_text(q2.get("explication") or ""))
    choix_raw = q2.get("choix")
    choix = [repair_unicode_math_to_latex(normalize_math_text(c)) for c in choix_raw] if isinstance(choix_raw, list) else []
    # --- OPTICS_GATE_HOOK ---
    _optics_candidate = dict(q2)
    _optics_candidate["enonce"] = enonce
    _optics_candidate["explication"] = explication
    _optics_candidate["choix"] = choix
    for _msg in audit_optics_rigor(_optics_candidate, strict_sign=True):
        print(f"[QG] {_msg}", flush=True)
        if _msg.startswith("ERR_DESCARTES_SIGN"):
            reasons.append("erreur_signe_descartes")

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
        if _RAW_MATH_UNICODE_RE.search(val):
            reasons.append(f"unicode_math_hors_latex:{field_name}")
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
