import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "rag-engine" / "app"))
import math_verifier as mv

# Q08-like: exp(-x) order 3
q_exp = {
    "enonce": "Développement limité à l'ordre 3 en 0 de $e^{-x}$.",
    "choix": [r"$1 - x + \frac{x^2}{2} - \frac{x^3}{6} + o(x^3)$", "x", "0", "1"],
    "bonne_reponse_index": 0,
}
assert mv.check_dl_question(q_exp) is None, "exp(-x) should pass"

# Q11-like: error term excluded
q_err = {
    "enonce": "Quel est le terme d'erreur dans le développement limité de $e^{-x}$ ?",
    "choix": [r"$o(x^3)$", "1", "x", "0"],
    "bonne_reponse_index": 0,
}
assert mv.check_dl_question(q_err) is None, "error term question should be skipped"

# Q10-like: wrong expansion caught
q_bad = {
    "enonce": "Soit $h(x) = \\ln(1 + e^x)$. Quel est le développement limité à l'ordre 3 en $0$ de $h(x)$ ?",
    "choix": [r"$\ln 2 + x - \frac{x^2}{2} + \frac{x^3}{3} + o(x^3)$", "x", "0", "1"],
    "bonne_reponse_index": 0,
}
res_bad = mv.check_dl_question(q_bad)
assert res_bad and res_bad.startswith("dl_sympy_mismatch:"), f"expected mismatch, got {res_bad}"

# Q10 fixed: valid expansion passes
q_ok = {
    "enonce": "Soit $h(x) = \\ln(1 + e^x)$. Quel est le développement limité à l'ordre 3 en $0$ de $h(x)$ ?",
    "choix": [r"$\ln 2 + \frac{x}{2} + \frac{x^2}{8} + o(x^3)$", "x", "0", "1"],
    "bonne_reponse_index": 0,
}
assert mv.check_dl_question(q_ok) is None, "fixed ln(1+exp(x)) should pass"

# Canonical stem deduplication
s1 = mv.canonical_stem("Développement limité à l'ordre 3 en 0 de $f(x)$.")
s2 = mv.canonical_stem("Développement limité à l'ordre 4 en 0 de $g(x)$.")
assert s1 == s2, f"expected same stem, got {s1!r} vs {s2!r}"

print("ALL_MATH_VERIFIER_TESTS_OK")
