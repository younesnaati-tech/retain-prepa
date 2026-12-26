from __future__ import annotations
import json, re, sys
from pathlib import Path

BROKEN_CMDS = (
    "imes", "eq", "neq", "approx", "infty", "mathbb",
    "forall", "exists", "in", "sum", "prod", "frac",
    "cdot", "text", "mathrm", "lim", "ge", "subset", "setminus"
)
CMD_RE = re.compile(r"\b(" + "|".join(BROKEN_CMDS) + r")\b")

def _iter_texts(q: dict):
    for k in ("enonce", "explication"):
        v = q.get(k)
        if isinstance(v, str):
            yield k, v
    for i, c in enumerate(q.get("choix") or []):
        if isinstance(c, str):
            yield f"choix[{i}]", c

def audit_pack(pack: dict) -> dict:
    issues = []
    qs = pack.get("questions") or []
    seen_ids = set()

    for q in qs:
        qid = q.get("id", "<no-id>")
        if qid in seen_ids:
            issues.append({"id": qid, "type": "duplicate_id"})
        seen_ids.add(qid)

        for field, txt in _iter_texts(q):
            if txt.count("$") % 2 == 1:
                issues.append({"id": qid, "field": field, "type": "odd_dollar"})
            for seg in re.findall(r"\$\$.*?\$\$|\$.*?\$", txt, flags=re.S):
                for m in CMD_RE.finditer(seg):
                    cmd = m.group(1)
                    start = m.start()
                    if start == 0 or seg[start - 1] != "\\":
                        issues.append({"id": qid, "field": field, "type": "broken_latex_cmd", "cmd": cmd})
            if " imes " in txt:
                issues.append({"id": qid, "field": field, "type": "broken_latex_cmd", "cmd": "imes"})

        enonce = q.get("enonce") or ""
        expl = q.get("explication") or ""
        if "racine double" in enonce.lower() and ("\\Delta =" in expl or "discriminant" in expl.lower()):
            if "0" not in expl and "nul" not in expl.lower():
                issues.append({"id": qid, "field": "explication", "type": "check_double_root_discriminant"})

    return {
        "question_count": len(qs),
        "issue_count": len(issues),
        "issues": issues,
    }

def main() -> int:
    if len(sys.argv) < 2:
        print("Usage: python scripts/audit_pack.py <pack.json>")
        return 2
    p = Path(sys.argv[1])
    pack = json.loads(p.read_text(encoding="utf-8"))
    rep = audit_pack(pack)
    print(json.dumps(rep, ensure_ascii=False, indent=2))
    return 1 if rep["issue_count"] else 0

if __name__ == "__main__":
    raise SystemExit(main())
