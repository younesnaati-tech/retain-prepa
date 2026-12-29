from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
import re
import pymupdf as fitz  # PyMuPDF


@dataclass(frozen=True)
class PageChunk:
    page: int
    chunk_index: int
    text: str
    quote: str
    density_score: float
    target_questions: int


def parse_page_ranges(spec: str | None, total_pages: int) -> list[int]:
    """Convertit '1-3, 7, 12-15' en indices 0-based triés et dédoublonnés."""
    if total_pages <= 0:
        return []
    if not spec or not spec.strip():
        return list(range(total_pages))

    selected: set[int] = set()
    for raw in re.split(r"[;,]", spec):
        part = raw.strip()
        if not part:
            continue
        if "-" in part:
            a_s, b_s = part.split("-", 1)
            a = int(a_s.strip())
            b = int(b_s.strip())
            if a > b:
                a, b = b, a
            for p in range(max(1, a), min(total_pages, b) + 1):
                selected.add(p - 1)
        else:
            p = int(part)
            if 1 <= p <= total_pages:
                selected.add(p - 1)
    return sorted(selected)


def _estimate_density(text: str) -> float:
    """Score heuristique [0.2..2.5] si DensityAnalyzer n'est pas injecté."""
    math_tokens = len(re.findall(r"[=<>±∑∫√∞∈∉∀∃→↔λμΩ]|\\[a-zA-Z]+|\b(théorème|lemme|proposition|corollaire|définition|contre-exemple)\b", text, re.I))
    length_factor = min(len(text) / 700.0, 1.5)
    return round(max(0.2, min(2.5, 0.4 + length_factor + math_tokens * 0.08)), 3)


def build_page_chunks(
    pdf_path: str | Path,
    pages_spec: str | None = None,
    *,
    chunk_size: int = 850,
    overlap: int = 120,
    questions_per_chunk_base: int = 2,
    max_questions_per_chunk: int = 5,
    density_analyzer=None,
) -> list[PageChunk]:
    path = Path(pdf_path)
    doc = fitz.open(path)
    try:
        indices = parse_page_ranges(pages_spec, len(doc))
        chunks: list[PageChunk] = []

        for idx in indices:
            page_num = idx + 1
            raw_text = re.sub(r"[ \t]+", " ", doc[idx].get_text("text") or "").strip()
            if len(raw_text) < 80:
                continue

            step = max(200, chunk_size - overlap)
            starts = range(0, len(raw_text), step)
            local_idx = 0

            for start in starts:
                piece = raw_text[start:start + chunk_size].strip()
                if len(piece) < 120:
                    continue

                if density_analyzer is not None and hasattr(density_analyzer, "score"):
                    density = float(density_analyzer.score(piece))
                else:
                    density = _estimate_density(piece)

                quota = int(round(questions_per_chunk_base * max(0.5, min(density, 2.2))))
                quota = max(1, min(max_questions_per_chunk, quota))

                chunks.append(
                    PageChunk(
                        page=page_num,
                        chunk_index=local_idx,
                        text=piece,
                        quote=piece[:180],
                        density_score=density,
                        target_questions=quota,
                    )
                )
                local_idx += 1
                if start + chunk_size >= len(raw_text):
                    break

        return chunks
    finally:
        doc.close()

