import json
import math
import queue
import subprocess
import sys
import threading
import tkinter as tk
import urllib.error
import urllib.request
from pathlib import Path
from tkinter import filedialog, messagebox, ttk

RAG_APP = Path(r"C:\Users\younes\Desktop\QCM_MPSI\rag-engine\app")
OUT_DIR = Path(r"C:\Users\younes\Desktop\QCM_MPSI\rag-engine\packs_out")
FLUTTER_PACKS = Path(r"C:\Users\younes\Desktop\QCM_MPSI\mobile-app\assets\packs")
DEFAULT_PDF_DIR = Path(r"D:\ecole\Maths_Sup\Maths\cours")
OLLAMA_URL = "http://127.0.0.1:11434"


def fetch_ollama_models(timeout: float = 2.0) -> tuple[bool, list[str], str]:
    try:
        with urllib.request.urlopen(f"{OLLAMA_URL}/api/tags", timeout=timeout) as resp:
            payload = json.loads(resp.read().decode("utf-8", errors="replace"))
        models = [m.get("name", "") for m in payload.get("models", []) if m.get("name")]
        return True, models, "Ollama en ligne"
    except urllib.error.URLError as exc:
        return False, [], f"Ollama indisponible ({exc.reason})"
    except Exception as exc:
        return False, [], f"Erreur Ollama : {exc}"


def scan_pdf_recommendation(pdf_path: Path) -> dict:
    pages = 0
    chars = 0
    words = 0
    image_pages = 0
    engine = "fallback"

    try:
        import fitz  # PyMuPDF

        engine = "pymupdf"
        doc = fitz.open(pdf_path)
        pages = len(doc)
        for page in doc:
            txt = page.get_text("text") or ""
            stripped = " ".join(txt.split())
            chars += len(stripped)
            words += len(stripped.split())
            if page.get_images(full=False) and len(stripped) < 250:
                image_pages += 1
        doc.close()
    except Exception:
        raw = pdf_path.read_bytes()
        pages = max(1, raw.count(b"/Type /Page"))
        chars = len(raw) // 25
        words = chars // 6

    if pages > 0 and chars < 400:
        return {
            "pages": pages,
            "chars": chars,
            "words": words,
            "image_pages": image_pages,
            "engine": engine,
            "ocr_needed": True,
            "rec_chunks": 0,
            "rec_q_per_chunk": 0,
            "total_q": 0,
            "note": "Peu ou pas de texte extractible (PDF scanne / OCR conseille).",
        }

    est_chunks = max(1, math.ceil(chars / 2200))
    page_cap = max(3, math.ceil(pages * 0.8))
    rec_chunks = max(2, min(24, round((est_chunks + page_cap) / 2)))

    if chars < 25000:
        rec_q = 2
    else:
        rec_q = 1

    note = "Couverture estimee (a decouper par partie si le cours depasse ~25 pages)."
    if image_pages > 0:
        note += f" {image_pages} page(s) riche(s) en images a verifier."

    return {
        "pages": pages,
        "chars": chars,
        "words": words,
        "image_pages": image_pages,
        "engine": engine,
        "ocr_needed": False,
        "rec_chunks": rec_chunks,
        "rec_q_per_chunk": rec_q,
        "total_q": rec_chunks * rec_q,
        "note": note,
    }


class QcmGui(tk.Tk):
    def __init__(self) -> None:
        super().__init__()
        self.title("QCM MPSI · Generateur PDF -> Pack")
        self.geometry("860x620")
        self.selected_pdfs: list[Path] = []
        self.last_rec: tuple[int, int] | None = None
        self.log_queue: queue.Queue[tuple[str, object]] = queue.Queue()
        self.stop_event = threading.Event()
        self.current_proc: subprocess.Popen | None = None
        self._build_ui()
        self.refresh_ollama()
        self.after(120, self._drain_queue)

    def _build_ui(self) -> None:
        pad = {"padx": 10, "pady": 6}

        top = ttk.Frame(self)
        top.pack(fill="x", **pad)
        ttk.Button(top, text="Choisir PDF(s)...", command=self.pick_pdfs).pack(side="left")
        self.lbl_count = ttk.Label(top, text="0 fichier selectionne")
        self.lbl_count.pack(side="left", padx=10)

        self.lbl_ollama = ttk.Label(top, text="Ollama : verification...")
        self.lbl_ollama.pack(side="left", padx=12)
        ttk.Button(top, text="Ping Ollama", command=self.refresh_ollama).pack(side="left")

        self.btn_apply_rec = ttk.Button(top, text="Appliquer reco", command=self.apply_recommendation, state="disabled")
        self.btn_apply_rec.pack(side="right")

        self.lbl_rec = ttk.Label(self, text="Recommandation : selectionne un PDF pour lancer le scan.", wraplength=820)
        self.lbl_rec.pack(fill="x", padx=10, pady=(0, 6))

        form = ttk.Frame(self)
        form.pack(fill="x", **pad)

        ttk.Label(form, text="Matiere :").grid(row=0, column=0, sticky="w")
        self.ent_matiere = ttk.Entry(form, width=22)
        self.ent_matiere.insert(0, "Maths")
        self.ent_matiere.grid(row=0, column=1, padx=6)

        ttk.Label(form, text="Modele Ollama :").grid(row=0, column=2, sticky="w")
        self.cmb_model = ttk.Combobox(form, width=24, values=["mpsi-qcm"])
        self.cmb_model.set("mpsi-qcm")
        self.cmb_model.grid(row=0, column=3, padx=6)

        ttk.Label(form, text="Q / chunk :").grid(row=1, column=0, sticky="w", pady=4)
        self.spn_q = ttk.Spinbox(form, from_=1, to=6, width=6)
        self.spn_q.set("2")
        self.spn_q.grid(row=1, column=1, sticky="w", padx=6)

        ttk.Label(form, text="Max chunks :").grid(row=1, column=2, sticky="w", pady=4)
        self.spn_c = ttk.Spinbox(form, from_=1, to=30, width=6)
        self.spn_c.set("3")
        self.spn_c.grid(row=1, column=3, sticky="w", padx=6)

        self.var_copy = tk.BooleanVar(value=True)
        ttk.Checkbutton(
            self,
            text="Valider (--check-hash) et copier uniquement les packs valides vers mobile-app/assets/packs",
            variable=self.var_copy,
        ).pack(anchor="w", padx=10)

        actions = ttk.Frame(self)
        actions.pack(fill="x", padx=10, pady=6)
        self.btn_run = ttk.Button(actions, text="Generer les QCM", command=self.start_job)
        self.btn_run.pack(side="left")
        self.btn_stop = ttk.Button(actions, text="Arreter", command=self.stop_job, state="disabled")
        self.btn_stop.pack(side="left", padx=8)
        self.progress = ttk.Progressbar(actions, mode="determinate", length=260)
        self.progress.pack(side="right")

        self.txt_log = tk.Text(self, height=20, wrap="word")
        self.txt_log.pack(fill="both", expand=True, padx=10, pady=6)

    def log(self, msg: str) -> None:
        self.log_queue.put(("log", msg))

    def refresh_ollama(self) -> None:
        def _probe() -> None:
            ok, models, status = fetch_ollama_models()
            self.log_queue.put(("ollama", (ok, models, status)))

        threading.Thread(target=_probe, daemon=True).start()

    def _drain_queue(self) -> None:
        while not self.log_queue.empty():
            kind, payload = self.log_queue.get_nowait()
            if kind == "log":
                self.txt_log.insert("end", str(payload) + "\n")
                self.txt_log.see("end")
            elif kind == "progress":
                cur, total = payload  # type: ignore[misc]
                self.progress["maximum"] = max(1, total)
                self.progress["value"] = cur
            elif kind == "ollama":
                ok, models, status = payload  # type: ignore[misc]
                self.lbl_ollama.config(text=f"Ollama : {status}")
                if models:
                    current = self.cmb_model.get().strip()
                    self.cmb_model["values"] = models
                    if current not in models:
                        self.cmb_model.set(models[0])
                if not ok:
                    self.txt_log.insert("end", f"[WARN] {status} (lance `ollama serve` si besoin).\n")
            elif kind == "done":
                self.btn_run.config(state="normal")
                self.btn_stop.config(state="disabled")
                self.current_proc = None
        self.after(120, self._drain_queue)

    def apply_recommendation(self) -> None:
        if not self.last_rec:
            return
        chunks, q_per_chunk = self.last_rec
        self.spn_c.set(str(chunks))
        self.spn_q.set(str(q_per_chunk))
        self.log(f"[RECO APPLIQUEE] Max chunks={chunks}, Q/chunk={q_per_chunk} (~{chunks * q_per_chunk} Q)")

    def pick_pdfs(self) -> None:
        initial = str(DEFAULT_PDF_DIR if DEFAULT_PDF_DIR.exists() else Path.home())
        files = filedialog.askopenfilenames(
            initialdir=initial,
            title="Selectionner des cours PDF",
            filetypes=[("PDF files", "*.pdf")],
        )
        self.selected_pdfs = [Path(f) for f in files]
        self.lbl_count.config(text=f"{len(self.selected_pdfs)} fichier(s) selectionne(s)")

        if not self.selected_pdfs:
            self.last_rec = None
            self.btn_apply_rec.config(state="disabled")
            return

        total_pages = 0
        total_words = 0
        sum_chunks = 0
        sum_q = 0
        ocr_files = []

        self.log("--- Scan des PDF ---")
        for pdf in self.selected_pdfs:
            info = scan_pdf_recommendation(pdf)
            total_pages += info["pages"]
            total_words += info["words"]
            if info["ocr_needed"]:
                ocr_files.append(pdf.name)
                self.log(f"[SCAN] {pdf.name} : {info['pages']} p. · {info['note']}")
            else:
                sum_chunks += info["rec_chunks"]
                sum_q += info["total_q"]
                self.log(
                    f"[SCAN] {pdf.name} : {info['pages']} p., ~{info['words']} mots "
                    f"-> reco {info['rec_chunks']} chunks x {info['rec_q_per_chunk']} Q "
                    f"(~{info['total_q']} Q, {info['engine']}) · {info['note']}"
                )

        if sum_chunks > 0:
            avg_q = max(1, min(6, round(sum_q / sum_chunks)))
            capped_chunks = min(30, sum_chunks)
            self.last_rec = (capped_chunks, avg_q)
            self.btn_apply_rec.config(state="normal")
            self.lbl_rec.config(
                text=(
                    f"Scan global : {total_pages} p., ~{total_words} mots · "
                    f"Recommandation : ~{sum_q} questions ({capped_chunks} chunks x {avg_q} Q/chunk)"
                    + (f" · OCR requis sur : {', '.join(ocr_files)}" if ocr_files else "")
                )
            )
        else:
            self.last_rec = None
            self.btn_apply_rec.config(state="disabled")
            self.lbl_rec.config(text="Scan : aucun texte extractible detecte (OCR conseille).")

    def start_job(self) -> None:
        if not self.selected_pdfs:
            messagebox.showwarning("Aucun PDF", "Selectionne au moins un PDF.")
            return
        self.stop_event.clear()
        self.btn_run.config(state="disabled")
        self.btn_stop.config(state="normal")
        self.log_queue.put(("progress", (0, len(self.selected_pdfs))))
        threading.Thread(target=self._run_worker, daemon=True).start()

    def stop_job(self) -> None:
        self.stop_event.set()
        if self.current_proc and self.current_proc.poll() is None:
            self.current_proc.terminate()
            self.log("[STOP] Arret du processus en cours demande.")

    def _run_worker(self) -> None:
        matiere = self.ent_matiere.get().strip() or "Maths"
        model = self.cmb_model.get().strip() or "mpsi-qcm"
        q_chunk = self.spn_q.get().strip() or "2"
        max_chunks = self.spn_c.get().strip() or "3"
        OUT_DIR.mkdir(parents=True, exist_ok=True)
        FLUTTER_PACKS.mkdir(parents=True, exist_ok=True)

        script = RAG_APP / "pdf_to_pack.py"
        validator = RAG_APP / "validate_pack.py"

        total = len(self.selected_pdfs)
        for idx, pdf in enumerate(self.selected_pdfs, start=1):
            if self.stop_event.is_set():
                break
            chap = pdf.stem.split("_", 1)[-1].strip() if "_" in pdf.stem else pdf.stem
            before_mtimes = {p.name: p.stat().st_mtime_ns for p in OUT_DIR.glob("mpsi-*.json")}

            self.log(f"=== [{idx}/{total}] {pdf.name} ({chap}) ===")
            cmd = [
                sys.executable,
                str(script),
                "--pdf", str(pdf),
                "--matiere", matiere,
                "--model", model,
                "--questions-per-chunk", q_chunk,
                "--max-chunks", max_chunks,
                "--out-dir", str(OUT_DIR),
            ]
            proc = subprocess.Popen(
                cmd,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                encoding="utf-8",
                errors="replace",
            )
            self.current_proc = proc
            out, err = proc.communicate()
            if out:
                self.log(out.strip())
            if proc.returncode != 0:
                self.log(f"[ERR] {err.strip() if err else f'code {proc.returncode}'}")
                self.log_queue.put(("progress", (idx, total)))
                continue

            if self.var_copy.get():
                changed = [
                    p for p in OUT_DIR.glob("mpsi-*.json")
                    if p.name not in before_mtimes or p.stat().st_mtime_ns != before_mtimes[p.name]
                ]
                target_pack = max(changed, key=lambda p: p.stat().st_mtime_ns) if changed else None
                if target_pack:
                    val = subprocess.run(
                        [sys.executable, str(validator), str(target_pack), "--check-hash"],
                        capture_output=True,
                        text=True,
                        encoding="utf-8",
                        errors="replace",
                    )
                    self.log(val.stdout.strip() or val.stderr.strip())
                    if val.returncode == 0:
                        dst = FLUTTER_PACKS / target_pack.name
                        dst.write_bytes(target_pack.read_bytes())
                        self.log(f"[COPIED] -> {dst}")
                    else:
                        self.log(f"[SKIP COPY] {target_pack.name} invalide, copie annulee.")
                else:
                    self.log("[WARN] Aucun pack modifie detecte apres generation.")

            self.log_queue.put(("progress", (idx, total)))

        self.log("Termine." if not self.stop_event.is_set() else "Interrompu.")
        self.log_queue.put(("done", None))


if __name__ == "__main__":
    QcmGui().mainloop()
