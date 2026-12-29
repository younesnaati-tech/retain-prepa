from pathlib import Path
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from pc_generator.core.pdf_page_selector import build_page_chunks

def select_pdf_notes(pdf_path: str, pages_spec: str | None, questions_per_chunk: int = 2) -> tuple[Path, int, int]:
    chunks = build_page_chunks(
        pdf_path,
        pages_spec=pages_spec,
        questions_per_chunk_base=max(1, questions_per_chunk),
    )
    tmp = Path(tempfile.mkdtemp(prefix="qcm_pages_")) / "selected_notes.txt"
    parts = [f"[Page {c.page} | densité={c.density_score} | quota={c.target_questions}]\n{c.text}" for c in chunks]
    tmp.write_text("\n\n---\n\n".join(parts), encoding="utf-8")
    total_q = sum(c.target_questions for c in chunks)
    return tmp, len(chunks), total_q
