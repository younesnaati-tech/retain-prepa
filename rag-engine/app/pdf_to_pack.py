import argparse
import hashlib
import json
import re
import urllib.request
from pathlib import Path
import pymupdf
import sys as _sys
if str(Path(__file__).resolve().parents[2]) not in _sys.path:
    _sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from pc_generator.core.pdf_page_selector import parse_page_ranges

# === TOPIC_FILTER_START ===
import unicodedata as _unicodedata

def _topic_norm(text: str) -> str:
    decomposed = _unicodedata.normalize("NFKD", (text or "").lower())
    no_accents = "".join(ch for ch in decomposed if not _unicodedata.combining(ch))
    return re.sub(r"\s+", " ", no_accents).strip()

def _extract_topic_terms(topic: str | None) -> list[str]:
    if not topic:
        return []
    terms: list[str] = []
    for part in re.split(r"[,;/|]+", topic):
        norm = _topic_norm(part)
        if norm and norm not in terms:
            terms.append(norm)
        for tok in re.findall(r"[a-z0-9]{3,}", norm):
            if tok not in terms:
                terms.append(tok)
    return terms

def _score_chunk_topic(chunk, terms: list[str]) -> float:
    if not terms:
        return 0.0
    if isinstance(chunk, tuple) and len(chunk) == 2:
        _, text = chunk
        head = ""
    elif isinstance(chunk, dict):
        text = str(chunk.get("text") or chunk.get("content") or "")
        head = str(chunk.get("heading") or chunk.get("title") or "")
    else:
        text, head = str(chunk), ""
    nt, nh = _topic_norm(text), _topic_norm(head)
    score = 0.0
    for t in terms:
        w = 3.0 if " " in t else 1.0
        score += nt.count(t) * w + nh.count(t) * w * 2.5
    first_lines = "\n".join(nt.splitlines()[:3])
    for t in terms:
        if t in first_lines:
            score += 1.5
    return score

def _select_chunks_by_topic(chunks: list, topic: str | None, mode: str = "rerank", min_score: float = 1.0, max_chunks: int | None = None) -> list:
    terms = _extract_topic_terms(topic)
    if not terms:
        return chunks[:max_chunks] if max_chunks else chunks
    scored = sorted(((_score_chunk_topic(c, terms), i, c) for i, c in enumerate(chunks)), key=lambda x: (-x[0], x[1]))
    if mode == "strict":
        matched = [c for s, _, c in scored if s >= min_score]
        chosen = matched if matched else [c for _, _, c in scored[: max_chunks or len(scored)]]
    else:
        chosen = [c for _, _, c in scored]
    return chosen[:max_chunks] if max_chunks else chosen
# === TOPIC_FILTER_END ===



def extract_pdf_chunks(pdf_path: Path, max_chars: int = 4500, pages_spec: str | None = None) -> list[tuple[int, str]]:
    doc = pymupdf.open(pdf_path)
    chunks: list[tuple[int, str]] = []
    buf = ""
    start_page = 1

    selected_indices = parse_page_ranges(pages_spec, len(doc))
    for idx in selected_indices:
        i = idx + 1
        page = doc[idx]
        text = re.sub(r"\s+", " ", page.get_text("text")).strip()
        if not text:
            continue
        if not buf:
            start_page = i
        if len(buf) + len(text) > max_chars and buf:
            chunks.append((start_page, buf))
            buf = text
            start_page = i
        else:
            buf = f"{buf}\n[p.{i}] {text}" if buf else f"[p.{i}] {text}"

    if buf:
        chunks.append((start_page, buf))
    return chunks



def compute_pdf_timeout(pdf_path: Path, base_timeout: float = 180.0, per_mb: float = 30.0, min_timeout: float = 180.0, max_timeout: float = 1800.0) -> float:
    try:
        size_mb = pdf_path.stat().st_size / (1024 * 1024)
    except OSError:
        size_mb = 0.0
    computed = max(float(base_timeout), float(min_timeout)) + max(0.0, size_mb) * float(per_mb)
    return min(float(max_timeout), max(float(min_timeout), computed))

def _sanitize_latex_artifacts(text: str) -> str:
    if not text:
        return text
    s = text
    # Nettoie uniquement les corruptions connues de \infty sans toucher aux accolades
    s = re.sub(r"\\{1,2}f\\{1,2}frac\{1\}\{1\}\s*o?", lambda _m: r"\infty", s)
    s = re.sub(r"\\{1,2}frac\{1\}\{1\}\s*o\b", lambda _m: r"\infty", s)
    for bad in (
        "\\\\f\\\\frac{1}{x} o",
        "\\\\f\\\\frac{1}{x}o",
        "\\f\\frac{1}{x} o",
        "\\f\\frac{1}{x}o",
    ):
        s = s.replace(bad, r"\infty")
    return s



def _clean_final_question_latex(q: dict) -> dict:
    if not isinstance(q, dict):
        return q
    def _fix(s: str) -> str:
        s = _sanitize_latex_artifacts(s)
        s = re.sub(r"\\text\{\s*\\?in\s*fty\s*\}", r"\\infty", s)
        s = re.sub(r"\+\s*\\text\{\s*\\?in\s*fty\s*\}", lambda _m: "+\\infty", s)
        s = re.sub(r"\\text\{ln\}\(x\)", r"\\ln(x)", s)
        s = re.sub(r"([A-Za-zÀ-ÿ])\$", r"\1 $", s)
        s = re.sub(r"\$([A-Za-zÀ-ÿ]{2,})", lambda _m: "$ " + _m.group(1), s)
        return re.sub(r"\s+", " ", s).strip()
    for k in ("enonce", "explication"):
        if isinstance(q.get(k), str):
            q[k] = _fix(q[k])
    if isinstance(q.get("choix"), list):
        q["choix"] = [_fix(c) if isinstance(c, str) else c for c in q["choix"]]
    return q

def call_ollama_json(model: str, prompt: str, timeout: int = 300) -> dict:
    payload = {
        "model": model,
        "prompt": prompt,
        "stream": False,
        "format": "json",
        "options": {"temperature": 0.2},
    }
    req = urllib.request.Request(
        "http://127.0.0.1:11434/api/generate",
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = json.loads(resp.read().decode("utf-8"))
    return json.loads(raw["response"])



_CONTRADICTION_RE = re.compile(
    r"\bnon\s+vide\b.*\b(ensemble\s+vide|vide\s*\?)|\bensemble\s+vide\b.*\bnon\s+vide\b",
    re.IGNORECASE | re.DOTALL,
)
_FLATTENED_SUM_RE = re.compile(r"(?<!\w)[XY]\s+[a-zA-Z0-9_]+\s*∈\s*[a-zA-Z0-9_]+")

def canonicalize_text(text: str) -> str:
    s = (text or "").replace("\u00a0", " ")
    s = re.sub(r"\s+", " ", s).strip().lower()
    return s

def has_math_corruption(text: str) -> bool:
    s = (text or "").strip()
    if not s:
        return True
    if _CONTRADICTION_RE.search(s):
        return True
    if _FLATTENED_SUM_RE.search(s):
        return True
    return False

def is_valid_question(q: object) -> bool:
    if not isinstance(q, dict):
        return False
    choix = q.get("choix")
    ans = q.get("bonne_reponse_index")
    enonce = str(q.get("enonce", "")).strip()
    explication = str(q.get("explication", "")).strip()
    if not (
        isinstance(choix, list)
        and len(choix) == 4
        and isinstance(ans, int)
        and not isinstance(ans, bool)
        and 0 <= ans <= 3
        and bool(explication)
        and bool(enonce)
    ):
        return False
    norm_choices = [canonicalize_text(str(c)) for c in choix]
    if any(not c for c in norm_choices) or len(set(norm_choices)) < 4:
        return False
    if has_math_corruption(enonce):
        return False
    return True



_MATH_SCORE_RE = re.compile(
    r"(\\sum|\\prod|\\int|\\frac|\\binom|[∑∏∫∈⊂∀∃≤≥≠]|\b(th[eé]or[eè]me|proposition|lemme|d[eé]finition|famille|suite|s[eé]rie|matrice|espace)\b)",
    re.IGNORECASE,
)


_REL_OP = r"(?:\u2208|=|\u2264|\u2265)"
_BOUND_EXPR = rf"[A-Za-z0-9_]+(?:\s*{_REL_OP}\s*[A-Za-z0-9_\u301a\u301bJ K,]+)*"

def repair_pdf_ops(text: str) -> str:
    if not text:
        return text
    text = re.sub(
        r"(?m)^([^\n\r]{1,20})\r?\n[ \t]*X[ \t]*\r?\n([^\n\r]{1,35})$",
        r"\\sum_{\2}^{\1}",
        text,
    )
    text = re.sub(
        r"(?m)^([^\n\r]{1,20})\r?\n[ \t]*Y[ \t]*\r?\n([^\n\r]{1,35})$",
        r"\\prod_{\2}^{\1}",
        text,
    )
    text = re.sub(r"(?m)^[ \t]*X[ \t]*$", r"\\sum", text)
    text = re.sub(r"(?m)^[ \t]*Y[ \t]*$", r"\\prod", text)
    text = re.sub(rf"(?<!\w)X\s+({_BOUND_EXPR})", r"\\sum_{\1}", text)
    text = re.sub(rf"(?<!\w)Y\s+({_BOUND_EXPR})", r"\\prod_{\1}", text)

    text = re.sub(
        r"(?<!\\)(?<!\w)X\s+(\([^\n)]+\)\s*(?:∈|\bin\b)\s*[A-Za-z0-9_⟦⟧\[\],×x^\s-]+?)(?=\s+[A-Za-z0-9_\\(]|[.!?]|$)",
        r"\\sum_{\1}",
        text,
    )
    text = re.sub(
        r"(?<!\\)(?<!\w)Y\s+(\([^\n)]+\)\s*(?:∈|\bin\b)\s*[A-Za-z0-9_⟦⟧\[\],×x^\s-]+?)(?=\s+[A-Za-z0-9_\\(]|[.!?]|$)",
        r"\\prod_{\1}",
        text,
    )

    return text

_LATEX_CMDS = (
    "sum",
    "prod",
    "frac",
    "dfrac",
    "tfrac",
    "binom",
    "displaystyle",
    "text",
    "mathrm",
    "mathbb",
)
_MISSING_SLASH_RE = re.compile(
    r"(?<!\\)(?<!\w)(" + "|".join(_LATEX_CMDS) + r")(?=\b|[_^{])"
)

def repair_latex_commands(text: str) -> str:
    if not text:
        return text
    # R?pare les s?quences tronqu?es issues d'?chappements JSON/LLM mang?s
    text = re.sub(r"(?<!\\)\brac\{", r"\\frac{", text)
    text = re.sub(r"(?<!\\)\bext\{", r"\\text{", text)
    text = re.sub(r"(?<!\\)\bhicksim\b", r"\\thicksim", text)
    text = re.sub(r"\\\\+['\u2019]([a-zA-Zà-öø-ÿ])", r"'\1", text)
    text = text.replace("\x08", r"\b").replace("\x0c", r"\f")
    text = _MISSING_SLASH_RE.sub(r"\\\1", text)
    text = re.sub(r"\\displaystyle\s+", r"\\displaystyle ", text)
    return text


def normalize_question_schema(q: object) -> object:
    if not isinstance(q, dict):
        return q
    out = dict(q)

    if "enonce" not in out and isinstance(out.get("question"), str):
        out["enonce"] = out["question"]

    if "choix" not in out:
        raw_choices = out.get("reponses") or out.get("options") or out.get("propositions")
        if isinstance(raw_choices, list):
            if raw_choices and isinstance(raw_choices[0], dict):
                texts = []
                correct_idx = None
                for i, item in enumerate(raw_choices):
                    if isinstance(item, dict):
                        txt = item.get("texte") or item.get("text") or item.get("label") or ""
                        texts.append(str(txt))
                        if item.get("correct") is True and correct_idx is None:
                            correct_idx = i
                out["choix"] = texts
                if "bonne_reponse_index" not in out and correct_idx is not None:
                    out["bonne_reponse_index"] = correct_idx
            else:
                out["choix"] = [str(x) for x in raw_choices]

    ans = out.get("bonne_reponse_index")
    if isinstance(ans, str):
        mapping = {"a": 0, "b": 1, "c": 2, "d": 3, "0": 0, "1": 1, "2": 2, "3": 3}
        val = mapping.get(ans.strip().lower())
        if val is not None:
            out["bonne_reponse_index"] = val

    if not str(out.get("explication", "")).strip():
        fallback = out.get("explanation") or out.get("justification") or out.get("correction")
        if isinstance(fallback, str) and fallback.strip():
            out["explication"] = fallback.strip()
        elif isinstance(out.get("choix"), list) and isinstance(out.get("bonne_reponse_index"), int):
            idx = out["bonne_reponse_index"]
            if 0 <= idx < len(out["choix"]):
                out["explication"] = f"La bonne reponse est {out['choix'][idx]}."

    for k in ('enonce', 'explication'):
        if isinstance(out.get(k), str):
            out[k] = repair_latex_commands(out[k])
    if isinstance(out.get('choix'), list):
        out['choix'] = [repair_latex_commands(c) if isinstance(c, str) else c for c in out['choix']]
    return out


def reject_reason(q: object) -> str | None:
    if not isinstance(q, dict):
        return "not_dict"
    choix = q.get("choix")
    ans = q.get("bonne_reponse_index")
    enonce = repair_pdf_ops(str(q.get("enonce", "")).strip())
    explication = repair_pdf_ops(str(q.get("explication", "")).strip())
    if not (isinstance(choix, list) and len(choix) == 4):
        return "choices_len"
    if not (isinstance(ans, int) and not isinstance(ans, bool) and 0 <= ans <= 3):
        return "ans_index"
    if not enonce or not explication:
        return "empty_text"
    repaired_choices = [repair_pdf_ops(str(c)) for c in choix]
    norm_choices = [canonicalize_text(c) for c in repaired_choices]
    if any(not c for c in norm_choices):
        return "empty_choice"
    if len(set(norm_choices)) < 4:
        return "duplicate_choices"
    if has_math_corruption(enonce):
        return "math_corruption"
    if has_math_corruption(explication):
        return "math_corruption_expl"
    expl_compact = re.sub(r"\s+", "", explication.lower())
    ans_compact = re.sub(r"\s+", "", repaired_choices[ans].lower())
    if ("e^{2a}-1" in expl_compact or "e^a+1" in expl_compact) and ("frac{2}{a}" in expl_compact or "2/a" in ans_compact):
        if "tanh" not in ans_compact and "th(" not in ans_compact:
            return "contradictory_explanation"
    # 1. Fonction plate / non-DSE exp(-1/x^2) en 0 : DL nul / coeff 0 attendu
    if re.search(r"(?:1/x\^2|1/x\^\{2\}|e\^\{-1/x\^2\})", expl_compact + enonce.lower().replace(" ", "")):
        if re.search(r"(?:développementlimité|coefficient|o\(x\^n\)|o\(x\^\{n\}\))", explication.lower().replace(" ", "")):
            if ans_compact not in ("0", "$0$", "o(x^n)", "$o(x^n)$", "o(x^{n})", "$o(x^{n})$"):
                return "flat_exp_dl_mismatch"

    # 2. Coherence ordre du DL annonce vs reste o(x^m)
    m_order = re.search(r"ordre\s*\$?(\d+)\$?", explication, re.IGNORECASE)
    m_rem = re.search(r"o\s*\(\s*x\s*\^\s*\{?(\d+)\}?\s*\)", explication + " " + repaired_choices[ans], re.IGNORECASE)
    if m_order and m_rem:
        if int(m_rem.group(1)) != int(m_order.group(1)):
            return "dl_order_remainder_mismatch"

    # 3. Contradiction explicite entre valeur/coeff final annonce dans l'explication et choix[ans]
    m_coeff = re.search(r"(?:est|vaut)\s+(?:[eé]gal\s+[àa]\s+)?\$?\s*([-+]?\d+(?:[./]\d+)?)\s*\$?\s*[.?!]?\s*$", explication.strip(), re.IGNORECASE)
    if m_coeff:
        exp_val = re.sub(r"\s+", "", m_coeff.group(1))
        if ans_compact != exp_val:
            return "explanation_choice_mismatch"

    try:
        import math_verifier as _mv
        _dl_err = _mv.check_dl_question(q)
        if _dl_err:
            return _dl_err
    except Exception:
        pass
    q["enonce"] = enonce
    q["explication"] = explication
    q["choix"] = repaired_choices
    return None

# --- SANITIZE_PDF_TEXT_START ---
import unicodedata as _unicodedata

_OCR_FIXES = (
    (r"Ø\\mathbb\{R\}", r"\\mathbb{R}"),
    (r"Ø(?=\\)", ""),
    (r"υ\s*\(", r"\\lfloor "),
)

def sanitize_pdf_text(text: str) -> str:
    s = _unicodedata.normalize("NFKC", text or "")
    for pattern, repl in _OCR_FIXES:
        s = re.sub(pattern, repl, s)
    s = re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f]", "", s)
    return s
# --- SANITIZE_PDF_TEXT_END ---

def _clean_page_text(raw: str) -> str:
    txt = sanitize_pdf_text(raw or "").replace("\u00a0", " ").replace("\r", "\n")
    lines = [re.sub(r"[ \t]+", " ", ln).strip() for ln in txt.splitlines()]
    lines = [ln for ln in lines if ln and not re.fullmatch(r"[-–—_=*·•]{3,}", ln)]
    return "\n".join(lines)

def _chunk_score(text: str) -> int:
    hits = len(_MATH_SCORE_RE.findall(text))
    length_bonus = min(len(text) // 900, 4)
    return hits * 3 + length_bonus


def _sync_manifest_on_publish(out_file: Path, pack: dict, compute_canonical_sha256) -> None:
    import json
    manifest_path = out_file.parent / "manifest.json"
    if not manifest_path.exists():
        return
    sha = compute_canonical_sha256(pack)
    entry = {
        "file": out_file.name,
        "pack_id": pack.get("pack_id", out_file.stem),
        "matiere": pack.get("matiere", "Maths"),
        "chapitre": pack.get("chapitre", out_file.stem),
        "count": len(pack.get("questions", [])),
        "bytes": out_file.stat().st_size,
        "sha256": sha,
    }
    raw = json.loads(manifest_path.read_text(encoding="utf-8"))
    if isinstance(raw, dict):
        items = raw.get("packs") if isinstance(raw.get("packs"), list) else []
        items = [x for x in items if not (isinstance(x, dict) and x.get("file") == out_file.name)]
        items.append(entry)
        raw["packs"] = sorted(items, key=lambda x: str(x.get("file", "")))
        payload = raw
    else:
        items = [x for x in raw if not (isinstance(x, dict) and x.get("file") == out_file.name)]
        items.append(entry)
        payload = sorted(items, key=lambda x: str(x.get("file", "")))
    tmp = manifest_path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    tmp.replace(manifest_path)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--pdf", required=True)
    parser.add_argument("--matiere", required=True)
    parser.add_argument("--chapitre", required=True)
    parser.add_argument("--model", default="mpsi-qcm")
    parser.add_argument("--questions-per-chunk", type=int, default=3)
    parser.add_argument("--max-chunks", type=int, default=4)
    parser.add_argument("--topic", "--sujet", default=None, help="Sujet ou mots-cles pour filtrer/prioriser les chunks")
    parser.add_argument("--topic-mode", choices=["rerank", "strict"], default="rerank", help="Mode de filtrage par sujet")
    parser.add_argument("--min-topic-score", type=float, default=1.0, help="Score minimal en mode strict")
    parser.add_argument("--out-dir", required=True)
    parser.add_argument("--chunk-chars", type=int, default=2200, help="Taille max par chunk PDF")
    parser.add_argument("--pages", type=str, default=None, help="Plages de pages PDF, ex: 1-3, 7, 12-15")
    args = parser.parse_args()

    pdf_path = Path(args.pdf)
    effective_timeout = compute_pdf_timeout(pdf_path, base_timeout=getattr(args, 'timeout', 180.0))
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    all_chunks = extract_pdf_chunks(pdf_path, max_chars=getattr(args, 'chunk_chars', 2200), pages_spec=args.pages)
    if getattr(args, "topic", None):
        chunks = _select_chunks_by_topic(all_chunks, args.topic, mode=args.topic_mode, min_score=args.min_topic_score, max_chunks=args.max_chunks)
    else:
        ranked = sorted(enumerate(all_chunks), key=lambda kv: (-_chunk_score(kv[1][1]), kv[0]))
        picked_idx = sorted(i for i, _ in ranked[: args.max_chunks])
        chunks = [all_chunks[i] for i in picked_idx]
    if not chunks:
        raise RuntimeError("Aucun texte exploitable extrait du PDF (PDF scanne sans OCR ?).")

    all_questions: list[dict] = []
    for idx, (page_num, chunk_text) in enumerate(chunks, start=1):
        prompt = (
            f"Matiere: {args.matiere}\n"
            f"Chapitre: {args.chapitre}\n"
            f"Genere {args.questions_per_chunk} QCM MPSI rigoureux bases UNIQUEMENT sur cet extrait.\n"
            f"Contraintes strictes: LaTeX valide (accolades equilibrees, \\sum_{{...}}, \\prod_{{...}}, \\frac{{...}}{{...}}, \\cdot), "
            f"aucune accolade collee au texte, aucune contradiction entre enonce et explication, options distinctes.\n"
            f"Retourne un JSON exact: {{\"questions\":[{{\"id\":\"Q1\",\"difficulte\":\"Moyen\",\"enonce\":\"...\",\"choix\":[\"...\",\"...\",\"...\",\"...\"],\"bonne_reponse_index\":0,\"explication\":\"...\",\"source_pages\":[{page_num}]}}]}}.\n"
            f"Ajoute 'source_pages': [{page_num}] sur chaque question.\n\n"
            f"EXTRAIT:\n{chunk_text}"
        )
        if getattr(args, "topic", None):
            prompt += f"\nSujet cible: {args.topic} (priorise strictement cet axe)."
        try:
            data = call_ollama_json(args.model, prompt, timeout=effective_timeout)
        except Exception as exc:
            print(f"[WARN] Chunk #{idx} (p.{page_num}) ignore: {exc}")
            continue

        qs = data.get("questions", []) if isinstance(data, dict) else []
        for q_i, q in enumerate(qs):
            q = normalize_question_schema(q)
            if isinstance(q, dict):
                if isinstance(q.get('choix'), list):
                    q['choix'] = [_sanitize_latex_artifacts(c) if isinstance(c, str) else c for c in q['choix']]
            for _k in ('enonce', 'explication'):
                if isinstance(q, dict) and isinstance(q.get(_k), str):
                    q[_k] = _sanitize_latex_artifacts(q[_k])
            reason = reject_reason(q)
            if reason is None and is_valid_question(q):
                q.setdefault("id", f"c{idx}-q{q_i + 1}")
                q.setdefault("source_pages", [page_num])
                all_questions.append(q)
            else:
                print(f"[REJECT] Chunk #{idx} (p.{page_num}) q#{q_i + 1}: {reason}")

    try:
        import sys as _sys
        _root = str(Path(__file__).resolve().parents[2])
        if _root not in _sys.path:
            _sys.path.insert(0, _root)
        from scripts.quality_gate import canonical_question_hash, compute_pack_sha256, validate_and_normalize_question

        def _regen_question(q_bad: dict, reasons: list[str], src_pages: list[int]) -> dict:
            fix_prompt = (
                "Corrige UNIQUEMENT cette question QCM MPSI pour respecter les contraintes.\n"
                f"Defauts detectes: {', '.join(reasons)}\n"
                "Regles: conserve le sens mathematique de l'enonce, n'invente aucune erreur d'enonce, "
                "ferme toutes les accolades LaTeX, garde un nombre pair de '$', "
                "utilise un double antislash dans le JSON pour les commandes LaTeX (\\times, \\neq, \\Delta, \\mathbb), "
                "garde 4 choix distincts et un index valide.\n"
                "Retourne un JSON exact: {\"question\": {...}}\n"
                f"QUESTION: {json.dumps(q_bad, ensure_ascii=False)}"
            )
            fixed = call_ollama_json(args.model, fix_prompt, timeout=effective_timeout)
            cand = fixed.get("question", fixed) if isinstance(fixed, dict) else q_bad
            cand = normalize_question_schema(cand)
            cand.setdefault("source_pages", src_pages)
            return cand

        seen_hashes = set()
        seen_stems = set()
        gated_questions = []
        rejected_questions = []
        chapter_tag = str(getattr(args, "chapitre", None) or "chapX")
        max_retries = 2

        for q in all_questions:
            cur = normalize_question_schema(q)
            pages = cur.get("source_pages") or [1]
            res = validate_and_normalize_question(cur, chapter_tag, seen_hashes)
            attempts = 0
            while not res.ok and attempts < max_retries:
                attempts += 1
                try:
                    cur = _regen_question(res.question or cur, res.reasons, pages)
                except Exception as _exc:
                    print(f"[quality_gate] echec regen (essai {attempts}): {_exc}")
                    break
                res = validate_and_normalize_question(cur, chapter_tag, seen_hashes)

            if res.ok:
                _stem = ""
                try:
                    import math_verifier as _mv
                    _stem = _mv.canonical_stem(res.question.get("enonce", ""))
                except Exception:
                    _stem = ""
                if _stem and _stem in seen_stems:
                    rejected_questions.append({"attempts": attempts, "reasons": ["duplicate_canonical_stem"], "question": res.question})
                    continue
                if _stem:
                    seen_stems.add(_stem)
                seen_hashes.add(canonical_question_hash(res.question))
                gated_questions.append(res.question)
            else:
                rejected_questions.append({"attempts": attempts, "reasons": res.reasons, "question": cur})

        if rejected_questions:
            rej_path = Path(args.out_dir) / "rejected_drafts.json"
            rej_path.parent.mkdir(parents=True, exist_ok=True)
            rej_path.write_text(json.dumps(rejected_questions, ensure_ascii=False, indent=2), encoding="utf-8")
            print(f"[quality_gate] {len(rejected_questions)} brouillons rejetes apres retry -> {rej_path}")
        all_questions = gated_questions
    except Exception as exc:
        print(f"[quality_gate] avertissement: {exc}")

    if not all_questions:
        raise RuntimeError("Aucune question valide produite.")

    # Reequilibrage deterministe de bonne_reponse_index apres validation
    import random as _random
    _rng = _random.Random(f"{args.chapitre}:{pdf_path.name}:{len(all_questions)}")
    for _q in all_questions:
        _choix = _q.get("choix")
        _ans = _q.get("bonne_reponse_index")
        if isinstance(_choix, list) and len(_choix) == 4 and isinstance(_ans, int) and 0 <= _ans < 4:
            _paired = list(enumerate(_choix))
            _rng.shuffle(_paired)
            _q["choix"] = [txt for _, txt in _paired]
            _q["bonne_reponse_index"] = next(i for i, (orig_i, _) in enumerate(_paired) if orig_i == _ans)

    try:
        import sys as _sys
        _root = str(Path(__file__).resolve().parents[2])
        if _root not in _sys.path:
            _sys.path.insert(0, _root)
        from scripts.quality_gate import compute_pack_sha256 as _compute_pack_sha256
        _tmp_pack = {
            "pack_id": "tmp",
            "matiere": args.matiere,
            "chapitre": args.chapitre,
            "source_pdf": pdf_path.name,
            "questions": all_questions,
        }
        digest = _compute_pack_sha256(_tmp_pack)
    except Exception:
        canonical = json.dumps(all_questions, ensure_ascii=False, sort_keys=True).encode("utf-8")
        digest = hashlib.sha256(canonical).hexdigest()
    pack_id = f"mpsi-{digest[:10]}"

    pack = {
        "pack_id": pack_id,
        "matiere": args.matiere,
        "chapitre": args.chapitre,
        "source_pdf": pdf_path.name,
        "questions": all_questions,
        "sha256": digest,
    }
    try:
        from scripts.quality_gate import compute_canonical_sha256 as _compute_canonical_sha256
        pack["sha256"] = _compute_canonical_sha256(pack)
    except Exception:
        try:
            import pack_validator as _pv
            pack["sha256"] = _pv.compute_canonical_sha256(pack)
        except Exception:
            pack["sha256"] = hashlib.sha256(json.dumps({k: v for k, v in pack.items() if k != "sha256"}, ensure_ascii=False, sort_keys=True).encode("utf-8")).hexdigest()
    digest = pack["sha256"]

    if rejected_questions:
        print(f"[gate] Blocage export: {len(rejected_questions)} question(s) rejetee(s) dans rejected_drafts.json")
        return 2

    import sys
    repo_root = Path(__file__).resolve().parents[2]
    if str(repo_root) not in sys.path:
        sys.path.insert(0, str(repo_root))
    from pack_validator import publish_pack_if_valid

    out_file = out_dir / f"{pack_id}.json"
    if isinstance(pack, dict) and isinstance(pack.get("questions"), list):
        pack["questions"] = [_clean_final_question_latex(q) for q in pack["questions"]]
    ok, issues = publish_pack_if_valid(pack, out_file)
    if ok:
        try:
            from pack_validator import compute_canonical_sha256 as _canon_sha
            _sync_manifest_on_publish(out_file, pack, _canon_sha)
            print(f"[manifest] Synchronise : {out_file.name}")
        except Exception as exc:
            print(f"[manifest] WARN sync impossible : {exc}")
    for it in issues:
        print(f"[{it.level}] q={it.question_index} {it.code}: {it.message}")
    if not ok:
        print(f"[gate] Pack mis en quarantaine (non publie): {out_file}")
        return 2
    print(f"Pack valide et publie : {out_file} ({len(all_questions)} questions)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

