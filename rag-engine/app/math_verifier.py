import re
import sympy as sp

_X = sp.Symbol("x", real=True)
_LOCALS = {
    "x": _X,
    "E": sp.E,
    "exp": sp.exp,
    "sin": sp.sin,
    "cos": sp.cos,
    "tan": sp.tan,
    "ln": sp.log,
    "log": sp.log,
    "sqrt": sp.sqrt,
}

def _latex_to_sympy(expr: str) -> str:
    s = expr.strip().strip("$")
    s = re.sub(r"\\text\{[^}]*\}", "", s)
    s = re.sub(r"\\left|\\right", "", s)
    s = re.sub(r"\\ln\s+([0-9]+)", r"log(\1)", s)
    s = re.sub(r"\bln\s+([0-9]+)", r"log(\1)", s)
    s = s.replace("\\ln", "log").replace("\\exp", "exp")
    s = s.replace("\\sin", "sin").replace("\\cos", "cos").replace("\\tan", "tan")
    # Fractions LaTeX avant conversion des accolades
    while True:
        s_new = re.sub(r"\\frac\{([^{}]+)\}\{([^{}]+)\}", r"((\1)/(\2))", s)
        if s_new == s:
            break
        s = s_new
    # Puissances e^{...} -> exp(...)
    s = re.sub(r"\be\s*\^\s*\{([^{}]+)\}", r"exp(\1)", s)
    s = re.sub(r"\be\s*\^\s*([+-]?[a-zA-Z0-9_]+)", r"exp(\1)", s)
    s = s.replace("{", "(").replace("}", ")").replace("^", "**")
    # Multiplication implicite sans casser les noms de fonctions
    s = re.sub(r"(?<=[0-9\)])(?=\s*(?:x|E|exp|sin|cos|tan|log|sqrt|\())", "*", s)
    s = re.sub(r"\b(?<!_)e\b", "E", s)
    return s

def _strip_o_term(expr: str) -> str:
    s = re.sub(r"[+\-]?\s*o\s*\([^)]*\)", "", expr, flags=re.IGNORECASE)
    s = re.sub(r"[+\-]?\s*\\varepsilon\s*\([^)]*\)", "", s, flags=re.IGNORECASE)
    return s.strip().strip("+").strip()

def check_dl_question(q: dict) -> str | None:
    enonce = q.get("enonce", "")
    low = enonce.lower()
    if "développement limité" not in low:
        return None
    if any(k in low for k in ("terme d'erreur", "terme d’erreur", "reste", "partie régulière")):
        return None
    m_ord = re.search(r"ordre\s*\$?(\d+)\$?", enonce, re.IGNORECASE)
    m_fn  = re.search(r"=\s*([^,.;?\n]+)", enonce)
    if not m_ord or not m_fn:
        return None
    order = int(m_ord.group(1))
    choices = q.get("choix", [])
    idx = q.get("bonne_reponse_index")
    if not isinstance(idx, int) or not (0 <= idx < len(choices)):
        return "invalid_answer_index"
    try:
        target = sp.sympify(_latex_to_sympy(m_fn.group(1)), locals=_LOCALS)
        expected = sp.series(target, _X, 0, order + 1).removeO()
        ans_expr = _strip_o_term(choices[idx])
        got = sp.sympify(_latex_to_sympy(ans_expr), locals=_LOCALS)
        diff = sp.expand(sp.series(got - expected, _X, 0, order + 1).removeO())
        if diff != 0:
            return f"dl_sympy_mismatch:{diff}"
    except Exception:
        return None
    return None

def canonical_stem(enonce: str) -> str:
    s = enonce.lower()
    s = re.sub(r"\$[^$]*\$", "<math>", s)
    s = re.sub(r"\b(f|g|h)\s*\(\s*x\s*\)", "<fn>", s)
    s = re.sub(r"\b(ordre|indice)\s+\d+", r"\1 <n>", s)
    s = re.sub(r"\s+", " ", s).strip()
    return s
