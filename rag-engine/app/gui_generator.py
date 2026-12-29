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
OTA_DIR = Path(r"C:\Users\younes\Desktop\QCM_MPSI\ota_release")
HISTORY_PATH = OTA_DIR / "packs_history.json"
MANIFEST_PATH = OTA_DIR / "manifest.json"
FLUTTER_PACKS = Path(r"C:\Users\younes\Desktop\QCM_MPSI\mobile-app\assets\packs")
DEFAULT_PDF_DIR = Path(r"D:\ecole\Maths_Sup\Maths\cours")
OLLAMA_URL = "http://127.0.0.1:11434"
def fetch_ollama_models(timeout: float = 2.0) -> tuple[bool, list[str], str]:
    try:
        with urllib.request.urlopen(f"{OLLAMA_URL}/api/tags", timeout=timeout) as resp:
            payload = json.loads(resp.read().decode("utf-8", errors="replace"))
        models = [m.get("name", "") for m in payload.get("models", []) if m.get("name")]
        return True, models, "Ollama fonctionnel"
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
        import pymupdf  # PyMuPDF
        engine = "pymupdf"
        doc = pymupdf.open(pdf_path)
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
def record_pack_history(pack_path: Path, *, matiere: str, chapitre: str, model: str, source_files: list[str], cmd_args: list[str]) -> None:
    import hashlib, json
    from datetime import datetime, timezone
    OTA_DIR.mkdir(parents=True, exist_ok=True)
    data = {"updated_at": "", "items": []}
    if HISTORY_PATH.exists():
        try:
            loaded = json.loads(HISTORY_PATH.read_text(encoding="utf-8"))
            if isinstance(loaded, dict) and isinstance(loaded.get("items"), list):
                data = loaded
        except Exception:
            pass
    by_id = {str(it.get("pack_id")): it for it in data["items"] if isinstance(it, dict) and it.get("pack_id")}
    manifest_files = set()
    if MANIFEST_PATH.exists():
        try:
            m = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
            for mp in m.get("packs", []):
                if isinstance(mp, dict) and mp.get("file"):
                    manifest_files.add(str(mp["file"]).strip())
        except Exception:
            pass
    raw_bytes = pack_path.read_bytes() if pack_path.exists() else b""
    sha = hashlib.sha256(raw_bytes).hexdigest() if raw_bytes else ""
    count = 0
    pack_id = pack_path.stem
    if raw_bytes:
        try:
            pj = json.loads(raw_bytes.decode("utf-8"))
            if isinstance(pj, dict):
                pack_id = str(pj.get("pack_id") or pj.get("id") or pack_path.stem)
                matiere = str(pj.get("matiere") or matiere)
                chapitre = str(pj.get("chapitre") or chapitre)
                qs = pj.get("questions")
                if isinstance(qs, list):
                    count = len(qs)
        except Exception:
            pass
    now_iso = datetime.now(timezone.utc).isoformat()
    prev = by_id.get(pack_id, {})
    by_id[pack_id] = {
        "pack_id": pack_id,
        "file": pack_path.name,
        "path": str(pack_path),
        "bytes": len(raw_bytes),
        "sha256": sha,
        "in_manifest": pack_path.name in manifest_files,
        "matiere": matiere,
        "chapitre": chapitre,
        "count": count,
        "model": model,
        "source_files": source_files,
        "source_file": ", ".join(Path(s).name for s in source_files),
        "params": {"model": model, "cmd_args": cmd_args},
        "created_at": prev.get("created_at") or now_iso,
        "updated_at": now_iso,
    }
    items = sorted(by_id.values(), key=lambda x: str(x.get("created_at", "")), reverse=True)
    HISTORY_PATH.write_text(json.dumps({"updated_at": now_iso, "items": items}, ensure_ascii=False, indent=2), encoding="utf-8")

def ask_extend_timeout_gui(win, current_timeout: int, step_seconds: int = 300) -> bool:
    if win is None:
        return False
    done = threading.Event()
    decision = {"extend": False}

    def _ask():
        try:
            msg = (
                f"Le delai de {current_timeout} s a ete depasse.\n\n"
                f"Voulez-vous continuer malgre tout et rajouter {step_seconds} s "
                f"(nouveau total : {current_timeout + step_seconds} s) ?"
            )
            decision["extend"] = bool(messagebox.askyesno("Timeout depasse", msg, parent=win))
        finally:
            done.set()

    win.after(0, _ask)
    done.wait()
    return decision["extend"]
class QcmGui(tk.Tk):
    def __init__(self) -> None:
        super().__init__()
        self.title("QCM MPSI - Generateur PDF -> Pack")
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
        self.geometry("980x680")
        nb = ttk.Notebook(self)
        nb.pack(fill="both", expand=True)
        self._tab_gen = ttk.Frame(nb, padding=8)
        self._tab_hist = ttk.Frame(nb, padding=8)
        nb.add(self._tab_gen, text="Generateur")
        nb.add(self._tab_hist, text="Historique")
        pad = {"padx": 10, "pady": 6}
        top = ttk.Frame(self._tab_gen)
        top.pack(fill="x", **pad)
        ttk.Button(top, text="Choisir PDF(s)...", command=self.pick_pdfs).pack(side="left")
        self.lbl_count = ttk.Label(top, text="0 fichier selectionne")
        self.lbl_count.pack(side="left", padx=10)
        self.lbl_ollama = ttk.Label(top, text="Ollama : verification...")
        self.lbl_ollama.pack(side="left", padx=12)
        ttk.Button(top, text="Ping Ollama", command=self.refresh_ollama).pack(side="left")
        form = ttk.Frame(self._tab_gen)
        form.pack(fill="x", **pad)
        ttk.Label(form, text="Matiere :").grid(row=0, column=0, sticky="w")
        self.ent_matiere = ttk.Entry(form, width=22)
        self.ent_matiere.insert(0, "Maths")
        self.ent_matiere.grid(row=0, column=1, padx=6)
        ttk.Label(form, text="Modele Ollama :").grid(row=0, column=2, sticky="w")
        self.cmb_model = ttk.Combobox(form, width=24, values=["mpsi-qcm"])
        self.cmb_model.set("mpsi-qcm")
        self.cmb_model.grid(row=0, column=3, padx=6)
        ttk.Label(form, text="Page debut :").grid(row=1, column=0, sticky="w", pady=4)
        self.ent_page_start = ttk.Entry(form, width=10)
        self.ent_page_start.grid(row=1, column=1, sticky="w", padx=6)
        ttk.Label(form, text="Page fin :").grid(row=1, column=2, sticky="w", pady=4)
        self.ent_page_end = ttk.Entry(form, width=10)
        self.ent_page_end.grid(row=1, column=3, sticky="w", padx=6)
        rec_row = ttk.Frame(self._tab_gen)
        rec_row.pack(fill="x", padx=10, pady=(2, 6))
        self.lbl_rec = ttk.Label(rec_row, text="Recommandation : selectionne un PDF pour lancer le scan.", wraplength=690)
        self.lbl_rec.pack(side="left")
        self.btn_apply_rec = ttk.Button(rec_row, text="Appliquer reco", command=self.apply_recommendation, state="disabled")
        self.btn_apply_rec.pack(side="left", padx=(8, 0))
        params_row = ttk.Frame(self._tab_gen)
        params_row.pack(fill="x", padx=10, pady=(0, 6))
        ttk.Label(params_row, text="Q / chunk :").pack(side="left")
        self.spn_q = ttk.Spinbox(params_row, from_=1, to=10, width=6)
        self.spn_q.set("2")
        self.spn_q.pack(side="left", padx=(6, 18))
        ttk.Label(params_row, text="Max chunks :").pack(side="left")
        self.spn_c = ttk.Spinbox(params_row, from_=1, to=30, width=6)
        self.spn_c.set("3")
        self.spn_c.pack(side="left", padx=(6, 0))
        self.var_copy = tk.BooleanVar(value=True)
        ttk.Checkbutton(self._tab_gen,
            text="Valider (--check-hash) et copier uniquement les packs valides vers mobile-app/assets/packs",
            variable=self.var_copy,
        ).pack(anchor="w", padx=10)
        actions = ttk.Frame(self._tab_gen)
        actions.pack(fill="x", padx=10, pady=6)
        self.btn_run = ttk.Button(actions, text="Generer les QCM", command=self.start_job)
        self.btn_run.pack(side="left")
        self.btn_stop = ttk.Button(actions, text="Arreter", command=self.stop_job, state="disabled")
        self.btn_stop.pack(side="left", padx=8)
        self.progress = ttk.Progressbar(actions, mode="determinate", length=260)
        self.lbl_pct = ttk.Label(actions, text="0%", width=5, anchor="e")
        self.lbl_pct.pack(side="right", padx=(6, 0))
        self.progress.pack(side="right")
        self.txt_log = tk.Text(self._tab_gen, height=20, wrap="word")
        self.txt_log.pack(fill="both", expand=True, padx=10, pady=6)
        self._build_history_tab(self._tab_hist)
    def pick_pdfs(self):
        from tkinter import filedialog
        paths = filedialog.askopenfilenames(
            title="Choisir des PDF",
            filetypes=[("PDF files", "*.pdf"), ("All files", "*.*")],
        )
        if not paths:
            return
        self.selected_pdfs = [str(Path(p)) for p in paths]
        if hasattr(self, "lbl_count"):
            self.lbl_count.config(text=f"{len(self.selected_pdfs)} fichier(s) selectionne(s)")
        if hasattr(self, "log_queue"):
            self.log_queue.put("PDF selectionnes: " + ", ".join(self.selected_pdfs))
        try:
            rec = scan_pdf_recommendation(Path(self.selected_pdfs[0]))
        except Exception as exc:
            rec = {"error": str(exc)}
        self.last_rec = rec
        if hasattr(self, "lbl_rec"):
            self.lbl_rec.config(text=f"Recommandation : {rec}")
        if hasattr(self, "btn_apply_rec"):
            self.btn_apply_rec.config(state="normal")

    def get_pages_spec(self) -> str:
        s = self.ent_page_start.get().strip() if hasattr(self, "ent_page_start") else ""
        e = self.ent_page_end.get().strip() if hasattr(self, "ent_page_end") else ""
        if s and e:
            return f"{s}-{e}" if s != e else s
        return s or e

    def apply_recommendation(self):
        rec = getattr(self, "last_rec", None)
        if not isinstance(rec, dict):
            return
        if rec.get("matiere") and hasattr(self, "ent_matiere"):
            self.ent_matiere.delete(0, "end")
            self.ent_matiere.insert(0, str(rec["matiere"]))
        q_val = rec.get("rec_q_per_chunk", rec.get("questions_per_chunk"))
        c_val = rec.get("rec_chunks", rec.get("max_chunks"))
        if q_val is not None and hasattr(self, "spn_q"):
            self.spn_q.configure(from_=1, to=max(6, int(q_val)))
            self.spn_q.set(str(q_val))
        if c_val is not None and hasattr(self, "spn_c"):
            self.spn_c.configure(from_=1, to=max(30, int(c_val)))
            self.spn_c.set(str(c_val))
        if hasattr(self, "log_queue"):
            self.log_queue.put(f"[INFO] Recommandation appliquee : {rec}")
    def refresh_ollama(self):
        ok, models, info = fetch_ollama_models()
        if hasattr(self, "lbl_ollama"):
            self.lbl_ollama.config(text=info if info else ("Ollama OK" if ok else "Ollama indisponible"))
        if hasattr(self, "cmb_model") and models:
            self.cmb_model["values"] = models
            if self.cmb_model.get() not in models:
                self.cmb_model.set(models[0])
        if hasattr(self, "log_queue"):
            self.log_queue.put(f"[Ollama] ok={ok} info={info} models={models}")
    def start_job(self):
        import subprocess, threading
        pdfs = getattr(self, "selected_pdfs", None) or []
        if not pdfs:
            messagebox.showwarning("Aucun PDF", "Selectionne au moins un PDF avant de lancer la generation.")
            return
        if getattr(self, "current_proc", None) is not None:
            return
        if getattr(self, "stop_event", None) is not None:
            self.stop_event.clear()
        if hasattr(self, "btn_run"):
            self.btn_run.config(state="disabled")
        if hasattr(self, "btn_stop"):
            self.btn_stop.config(state="normal")
        self._job_active = True
        self._job_floor = 0.0
        self._job_cap = 90.0
        self._job_pct = 0.0
        self._set_progress(0, 100)
        matiere = self.ent_matiere.get().strip() if hasattr(self, "ent_matiere") else "Maths"
        model = self.cmb_model.get().strip() if hasattr(self, "cmb_model") else "mpsi-qcm:latest"
        q_chunk = self.spn_q.get().strip() if hasattr(self, "spn_q") else "2"
        max_c = self.spn_c.get().strip() if hasattr(self, "spn_c") else "3"
        pages_spec = self.get_pages_spec().strip() if hasattr(self, "get_pages_spec") else ""
        app_dir = Path(__file__).resolve().parent
        repo_root = app_dir.parents[1]
        pdf_script = app_dir / "pdf_to_pack.py"
        out_dir = repo_root / "mobile-app" / "assets" / "packs"
        out_dir.mkdir(parents=True, exist_ok=True)
        py_exe = sys.executable
        def worker():
            rc_all = 0
            try:
                total_steps = max(1, len(pdfs) * 100)
                for idx, pdf in enumerate(pdfs):
                    if getattr(self, "stop_event", None) and self.stop_event.is_set():
                        break
                    pdf_path = Path(pdf)
                    chapitre = pdf_path.stem
                    cmd = [
                        py_exe, "-u", str(pdf_script),
                        "--pdf", str(pdf_path),
                        "--matiere", matiere,
                        "--chapitre", chapitre,
                        "--model", model,
                        "--questions-per-chunk", q_chunk,
                        "--max-chunks", max_c,
                        "--out-dir", str(out_dir),
                    ] + (["--pages", pages_spec] if pages_spec else []) + [
                    ]
                    self.log_queue.put("[CMD] " + " ".join(cmd))
                    proc = subprocess.Popen(
                        cmd,
                        cwd=str(app_dir),
                        stdout=subprocess.PIPE,
                        stderr=subprocess.STDOUT,
                        text=True,
                        errors="replace",
                        env={**__import__('os').environ, 'PYTHONUNBUFFERED': '1'},
                    )
                    self.current_proc = proc
                    import time
                    timeout_limit = 300.0
                    start_ts = time.monotonic()

                    def _reader():
                        if not proc.stdout:
                            return
                        for _line in proc.stdout:
                            self.log_queue.put(_line.rstrip())

                    reader_t = threading.Thread(target=_reader, daemon=True)
                    reader_t.start()

                    while True:
                        if getattr(self, "stop_event", None) and self.stop_event.is_set():
                            proc.terminate()
                            break
                        elapsed = time.monotonic() - start_ts
                        remaining = timeout_limit - elapsed
                        if remaining <= 0:
                            used_sec = int(round(elapsed))
                            step_sec = max(300, used_sec)
                            self.log_queue.put(f"[TIMEOUT] Delai de {int(timeout_limit)} s atteint ({used_sec} s ecoules).")
                            if ask_extend_timeout_gui(self, int(timeout_limit), step_seconds=step_sec):
                                timeout_limit += step_sec
                                self.log_queue.put(f"[TIMEOUT] Prolongation acceptee : nouveau plafond {int(timeout_limit)} s.")
                                continue
                            proc.terminate()
                            self.log_queue.put("[TIMEOUT] Arret demande par l'utilisateur.")
                            break
                        try:
                            proc.wait(timeout=min(remaining, 0.5))
                            break
                        except subprocess.TimeoutExpired:
                            continue

                    reader_t.join(timeout=2.0)
                    rc = proc.returncode if proc.returncode is not None else proc.wait()
                    self.current_proc = None
                    self.log_queue.put(f"[EXIT] {pdf_path.name} -> code {rc}")
                    self._set_progress((idx + 1) * 100.0, total_steps)
                    if rc == 0:
                        try:
                            pack_path = out_dir / f"{chapitre}.json"
                            record_pack_history(
                                pack_path,
                                matiere=matiere,
                                chapitre=chapitre,
                                model=model,
                                source_files=[str(pdf_path)],
                                cmd_args=cmd[2:],
                            )
                        except Exception as hist_exc:
                            self.log_queue.put(f"[WARN] Historique non enregistre : {hist_exc}")
                    else:
                        rc_all = rc
            except Exception as exc:
                rc_all = 1
                self.log_queue.put(f"[ERR] {exc}")
            finally:
                self.current_proc = None
                self._job_active = False
                def finish_ui():
                    if hasattr(self, "progress"):
                        self.progress.stop()
                        self.progress.configure(mode="determinate", maximum=100)
                        if rc_all == 0:
                            self.progress.configure(value=100)
                            if hasattr(self, "lbl_pct"):
                                self.lbl_pct.configure(text="100%")
                    if hasattr(self, "btn_run"):
                        self.btn_run.config(state="normal")
                    if hasattr(self, "btn_stop"):
                        self.btn_stop.config(state="disabled")
                    if rc_all == 0:
                        self.log_queue.put("[DONE] Generation terminee.")
                self.after(0, finish_ui)
        threading.Thread(target=worker, daemon=True).start()
    def stop_job(self):
        if getattr(self, "stop_event", None) is not None:
            self.stop_event.set()
        proc = getattr(self, "current_proc", None)
        if proc is not None and proc.poll() is None:
            proc.terminate()
        if hasattr(self, "log_queue"):
            self.log_queue.put("[STOP] Arret demande.")
    def _packs_dir(self):
        base = Path(__file__).resolve().parents[2]
        p = base / "mobile-app" / "assets" / "packs"
        if getattr(self, "_hist_show_quarantine", False):
            q = p / "_quarantine"
            return q if q.exists() else p
        return p
    def _fmt_size(self, n):
        n = float(n)
        for unit in ("o", "Ko", "Mo"):
            if n < 1024 or unit == "Mo":
                return f"{int(n)} {unit}" if unit == "o" else f"{n:.1f} {unit}"
            n /= 1024.0
        return f"{int(n)} o"
    def _open_packs_folder(self):
        import os
        folder = self._packs_dir()
        folder.mkdir(parents=True, exist_ok=True)
        os.startfile(str(folder))
    def _get_selected_pack_path(self):
        tree = getattr(self, "hist_tree", None)
        if tree is None:
            return None
        sel = tree.selection()
        if not sel:
            return None
        fname = tree.item(sel[0], "values")[0]
        p = self._packs_dir() / fname
        return p if p.exists() else None
    def _open_selected_pack(self):
        import os
        p = self._get_selected_pack_path()
        if p:
            os.startfile(str(p))
    def _quarantine_selected_pack(self):
        import shutil
        from tkinter import messagebox
        p = self._get_selected_pack_path()
        if not p or p.parent.name == "_quarantine":
            return
        qdir = p.parent / "_quarantine"
        qdir.mkdir(parents=True, exist_ok=True)
        shutil.move(str(p), str(qdir / p.name))
        messagebox.showinfo("Quarantaine", f"{p.name} deplace vers _quarantine.")
        hist_status_bar = ttk.Frame(parent, padding=(6, 2, 6, 6))
        hist_status_bar.pack(side="bottom", fill="x")
        self.refresh_history()
    def _toggle_quarantine_view(self):
        self._hist_show_quarantine = bool(self._hist_q_var.get())
        self.refresh_history()
    def _sort_history_col(self, col, numeric=False):
        tree = getattr(self, "hist_tree", None)
        if tree is None:
            return
        rev = getattr(self, "_hist_sort_rev", {}).get(col, False)
        items = []
        for iid in tree.get_children(""):
            val = tree.set(iid, col)
            if numeric:
                key = int("".join(ch for ch in str(val) if ch.isdigit()) or "0")
            else:
                key = str(val).lower()
            items.append((key, iid))
        items.sort(key=lambda t: t[0], reverse=rev)
        for idx, (_, iid) in enumerate(items):
            tree.move(iid, "", idx)
        if not hasattr(self, "_hist_sort_rev"):
            self._hist_sort_rev = {}
        self._hist_sort_rev[col] = not rev
    def _on_history_select(self, event=None):
        import json
        preview = getattr(self, "hist_preview", None)
        if preview is None:
            return
        p = self._get_selected_pack_path()
        preview.configure(state="normal")
        preview.delete("1.0", "end")
        if not p:
            preview.configure(state="disabled")
            return
        try:
            data = json.loads(p.read_text(encoding="utf-8", errors="replace"))
            qs = data.get("questions") or data.get("items") or []
            out = [f"{p.name} | {data.get('matiere', '-')} | {data.get('chapitre', '-')} | {len(qs)} Q"]
            for i, q in enumerate(qs[:5], 1):
                stem = q.get("question") or q.get("prompt") or q.get("enonce") or str(q)
                out.append(f"Q{i}. {str(stem).strip()}")
            preview.insert("1.0", "\n".join(out))
        except Exception as e:
            preview.insert("1.0", f"Erreur: {e}")
        preview.configure(state="disabled")

    def refresh_history(self):
        import hashlib, json
        from datetime import datetime
        tree = getattr(self, "hist_tree", None)
        if tree is None:
            return
        query = self.hist_filter_var.get().strip().lower() if hasattr(self, "hist_filter_var") else ""
        for iid in tree.get_children(""):
            tree.delete(iid)
        folder = self._packs_dir()
        if not folder.exists():
            return
        rows = []
        for p in sorted(folder.glob("*.json")):
            if p.name == "manifest.json":
                continue
            raw = p.read_bytes()
            try:
                data = json.loads(raw.decode("utf-8", errors="replace"))
                qs = data.get("questions") or data.get("items") or []
                q_cnt = len(qs) if isinstance(qs, list) else 0
                mat = str(data.get("matiere") or data.get("subject") or "-")
                chap = str(data.get("chapitre") or data.get("chapter") or data.get("titre") or p.stem)
                sha = hashlib.sha256(raw).hexdigest()[:10]
            except Exception:
                q_cnt, mat, chap, sha = 0, "ERR", p.stem, "err"
            mtime = datetime.fromtimestamp(p.stat().st_mtime).strftime("%Y-%m-%d %H:%M")
            hay = f"{p.name} {mat} {chap}".lower()
            if query and query not in hay:
                continue
            rows.append((p.stat().st_mtime, (p.name, mat, chap, q_cnt, self._fmt_size(len(raw)), mtime, sha)))
        rows.sort(key=lambda t: t[0], reverse=True)
        for _, vals in rows:
            tree.insert("", "end", values=vals)
        if hasattr(self, "hist_count_lbl"):
            lbl = "Quarantaine" if getattr(self, "_hist_show_quarantine", False) else "Packs actifs"
            self.hist_count_lbl.configure(text=f"{lbl} : {len(rows)}")
        self._on_history_select()
    def _delete_selected_pack(self):
        import json
        from tkinter import messagebox
        p = self._get_selected_pack_path()
        if not p or not p.exists():
            return
        in_q = p.parent.name == '_quarantine'
        msg = (
            f"Supprimer definitivement {p.name} de _quarantine ?"
            if in_q else
            f"Supprimer definitivement {p.name} (et le retirer de manifest.json) ?"
        )
        if not messagebox.askyesno('Confirmer la suppression', msg):
            return
        fname = p.name
        p.unlink()
        manifest = p.parent / 'manifest.json'
        if not in_q and manifest.exists():
            try:
                data = json.loads(manifest.read_text(encoding='utf-8', errors='replace'))
                packs = data.get('packs')
                if isinstance(packs, list):
                    data['packs'] = [x for x in packs if x.get('file') != fname]
                    manifest.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
            except Exception:
                pass
        self.refresh_history()

    def _restore_selected_pack(self):
        import shutil
        from tkinter import messagebox
        p = self._get_selected_pack_path()
        if not p or not p.exists() or p.parent.name != '_quarantine':
            return
        dest = p.parent.parent / p.name
        if dest.exists():
            if not messagebox.askyesno('Ecraser', f'{p.name} existe deja dans les packs actifs. Ecraser ?'):
                return
            dest.unlink()
        shutil.move(str(p), str(dest))
        messagebox.showinfo('Restaure', f'{p.name} restaure dans les packs actifs.')
        self.refresh_history()

    def _clear_quarantine(self):
        from tkinter import messagebox
        base = Path(__file__).resolve().parents[2]
        qdir = base / 'mobile-app' / 'assets' / 'packs' / '_quarantine'
        if not qdir.exists():
            return
        files = [f for f in qdir.glob('*.json') if f.is_file()]
        if not files:
            messagebox.showinfo('Quarantaine', 'La quarantaine est deja vide.')
            return
        if not messagebox.askyesno('Vider la quarantaine', f'Supprimer definitivement {len(files)} fichier(s) dans _quarantine ?'):
            return
        for f in files:
            f.unlink()
        self.refresh_history()

    def _build_history_tab(self, parent=None):
        from tkinter import ttk, StringVar, BooleanVar, Text
        parent = parent or (getattr(self, "tab_history", None) or getattr(self, "_tab_hist", None)) or getattr(self, "_tab_hist", None)
        self.tab_history = parent
        if parent is None:
            return
        for w in list(parent.winfo_children()):
            w.destroy()
        self._hist_show_quarantine = getattr(self, "_hist_show_quarantine", False)
        self._hist_q_var = BooleanVar(value=self._hist_show_quarantine)
        self._hist_sort_rev = {}
        top = ttk.Frame(parent, padding=6)
        top.pack(fill="x")
        ttk.Button(top, text="Actualiser", command=self.refresh_history).pack(side="left", padx=(0, 4))
        ttk.Button(top, text="Ouvrir dossier", command=self._open_packs_folder).pack(side="left", padx=(0, 4))
        ttk.Button(top, text="Ouvrir JSON", command=self._open_selected_pack).pack(side="left", padx=(0, 4))
        ttk.Button(top, text="Quarantaine", command=self._quarantine_selected_pack).pack(side="left", padx=(0, 8))
        ttk.Button(top, text="Supprimer", command=self._delete_selected_pack).pack(side="left", padx=(0, 8))
        ttk.Button(top, text="Restaurer", command=self._restore_selected_pack).pack(side="left", padx=(0, 4))
        ttk.Button(top, text="Vider la quarantaine", command=self._clear_quarantine).pack(side="left", padx=(0, 8))
        ttk.Checkbutton(top, text="Voir _quarantine", variable=self._hist_q_var, command=self._toggle_quarantine_view).pack(side="left", padx=(0, 12))
        ttk.Label(top, text="Filtre :").pack(side="left")
        self.hist_filter_var = StringVar()
        ent = ttk.Entry(top, textvariable=self.hist_filter_var, width=24)
        ent.pack(side="left", padx=(4, 8))
        ent.bind("<KeyRelease>", lambda e: self.refresh_history())
        split = ttk.PanedWindow(parent, orient="vertical")
        split.pack(fill="both", expand=True, padx=6, pady=(0, 6))
        tree_frame = ttk.Frame(split)
        cols = ("file", "matiere", "chapitre", "questions", "size", "mtime", "sha")
        tree = ttk.Treeview(tree_frame, columns=cols, show="headings", selectmode="browse")
        headers = {"file": ("Fichier", 175, False), "matiere": ("Matiere", 95, False), "chapitre": ("Chapitre", 250, False), "questions": ("Q", 55, True), "size": ("Taille", 85, True), "mtime": ("Modifie", 125, False), "sha": ("SHA-256", 95, False)}
        for c, (title, w, num) in headers.items():
            tree.heading(c, text=title, command=lambda col=c, is_num=num: self._sort_history_col(col, is_num))
            tree.column(c, width=w, anchor="e" if num else "w")
        vsb = ttk.Scrollbar(tree_frame, orient="vertical", command=tree.yview)
        hsb = ttk.Scrollbar(tree_frame, orient="horizontal", command=tree.xview)
        tree.configure(yscrollcommand=vsb.set, xscrollcommand=hsb.set)
        tree.grid(row=0, column=0, sticky="nsew")
        vsb.grid(row=0, column=1, sticky="ns")
        hsb.grid(row=1, column=0, sticky="ew")
        tree_frame.rowconfigure(0, weight=1)
        tree_frame.columnconfigure(0, weight=1)
        tree.bind("<<TreeviewSelect>>", self._on_history_select)
        tree.bind("<Double-1>", lambda e: self._open_selected_pack())
        self.hist_tree = tree
        prev_frame = ttk.LabelFrame(split, text="Apercu du pack", padding=4)
        self.hist_preview = Text(prev_frame, height=7, wrap="word", state="disabled")
        self.hist_preview.pack(fill="both", expand=True)
        split.add(tree_frame, weight=3)
        split.add(prev_frame, weight=1)
        hist_status_bar = ttk.Frame(parent, padding=(6, 2, 6, 6))
        hist_status_bar.pack(side="bottom", fill="x")
        self.hist_count_lbl = ttk.Label(hist_status_bar, text="")
        self.hist_count_lbl.pack(side="right")
        self.refresh_history()
    def _set_progress(self, value: float, maximum: float = 100.0) -> None:
        if not hasattr(self, "progress"):
            return
        maximum = max(1.0, float(maximum))
        value = max(0.0, min(maximum, float(value)))
        pct = int(round((value / maximum) * 100))
        def _apply():
            self.progress.stop()
            self.progress.configure(mode="determinate", maximum=maximum, value=value)
            if hasattr(self, "lbl_pct"):
                self.lbl_pct.configure(text=f"{pct}%")
        if self.after is not None:
            self.after(0, _apply)
    def _drain_queue(self):
        q = getattr(self, "log_queue", None)
        if q is not None and hasattr(self, "txt_log"):
            while not q.empty():
                msg = q.get_nowait()
                self.txt_log.insert("end", f"{msg}\n")
                self.txt_log.see("end")
        if getattr(self, "_job_active", False) and hasattr(self, "progress"):
            cur = float(getattr(self, "_job_pct", 0.0))
            cap = float(getattr(self, "_job_cap", 92.0))
            if cur < cap:
                nxt = min(cap, cur + 1.0)
                self._job_pct = nxt
                self.progress.configure(mode="determinate", maximum=100, value=nxt)
                if hasattr(self, "lbl_pct"):
                    self.lbl_pct.configure(text=f"{int(nxt)}%")
        self.after(250, self._drain_queue)
if __name__ == "__main__":
    app = QcmGui()
    app.mainloop()
