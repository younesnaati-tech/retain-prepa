import argparse
import hashlib
import json
import re
import urllib.request
from pathlib import Path
import pymupdf


def extract_pdf_chunks(pdf_path: Path, max_chars: int = 4500) -> list[tuple[int, str]]:
    doc = pymupdf.open(pdf_path)
    chunks: list[tuple[int, str]] = []
    buf = ""
    start_page = 1

    for i, page in enumerate(doc, start=1):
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
    q["enonce"] = enonce
    q["explication"] = explication
    q["choix"] = repaired_choices
    return None

def _clean_page_text(raw: str) -> str:
    txt = (raw or "").replace("\u00a0", " ").replace("\r", "\n")
    lines = [re.sub(r"[ \t]+", " ", ln).strip() for ln in txt.splitlines()]
    lines = [ln for ln in lines if ln and not re.fullmatch(r"[-–—_=*·•]{3,}", ln)]
    return "\n".join(lines)

def _chunk_score(text: str) -> int:
    hits = len(_MATH_SCORE_RE.findall(text))
    length_bonus = min(len(text) // 900, 4)
    return hits * 3 + length_bonus

def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--pdf", required=True)
    parser.add_argument("--matiere", required=True)
    parser.add_argument("--chapitre", required=True)
    parser.add_argument("--model", default="mpsi-qcm")
    parser.add_argument("--questions-per-chunk", type=int, default=3)
    parser.add_argument("--max-chunks", type=int, default=4)
    parser.add_argument("--out-dir", required=True)
    args = parser.parse_args()

    pdf_path = Path(args.pdf)
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    all_chunks = extract_pdf_chunks(pdf_path)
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
        try:
            data = call_ollama_json(args.model, prompt)
        except Exception as exc:
            print(f"[WARN] Chunk #{idx} (p.{page_num}) ignore: {exc}")
            continue

        qs = data.get("questions", []) if isinstance(data, dict) else []
        for q_i, q in enumerate(qs):
            q = normalize_question_schema(q)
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
            fixed = call_ollama_json(args.model, fix_prompt)
            cand = fixed.get("question", fixed) if isinstance(fixed, dict) else q_bad
            cand = normalize_question_schema(cand)
            cand.setdefault("source_pages", src_pages)
            return cand

        seen_hashes = set()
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
    ok, issues = publish_pack_if_valid(pack, out_file)
    for it in issues:
        print(f"[{it.level}] q={it.question_index} {it.code}: {it.message}")
    if not ok:
        print(f"[gate] Pack mis en quarantaine (non publie): {out_file}")
        return 2
    print(f"Pack valide et publie : {out_file} ({len(all_questions)} questions)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
