from __future__ import annotations

import inspect
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = ROOT / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import quality_gate as qg


def _base_question(enonce: str, choices: list[str] | None = None) -> dict:
    return {
        "id": "Q-TEST",
        "difficulte": "Moyen",
        "enonce": enonce,
        "choix": choices or ["Option A", "Option B", "Option C", "Option D"],
        "bonne_reponse_index": 0,
        "explication": "Verification rigoureuse.",
        "points_cles_pieges": "Signe de Descartes et conventions algebriques.",
        "tags": ["Optique", "MPSI"],
    }


def _call_validate(q: dict, chapitre: str, seen_hashes: set):
    fn = qg.validate_and_normalize_question
    sig = inspect.signature(fn)
    params = list(sig.parameters.values())
    if len(params) >= 3:
        return fn(q, chapitre, seen_hashes=seen_hashes) if "seen_hashes" in sig.parameters else fn(q, chapitre, seen_hashes)
    return fn(q, chapitre)


def test_descartes_plus_sign_rejected() -> None:
    q = _base_question(
        "La formule de conjugaison de Descartes pour une lentille mince est "
        "$\\frac{1}{\\overline{OA'}} + \\frac{1}{\\overline{OA}} = \\frac{1}{\\overline{OF'}}$."
    )
    audit = qg.audit_optics_rigor(q, strict_sign=True)
    assert any("ERR_DESCARTES_SIGN" in m for m in audit), f"Attendu ERR_DESCARTES_SIGN, recu: {audit}"

    res = _call_validate(q, "Optique geometrique", set())
    assert not res.ok, "La question avec signe + de Descartes doit etre rejetee"
    assert "erreur_signe_descartes" in res.reasons, f"Raisons inattendues: {res.reasons}"


def test_missing_overline_warns_but_passes() -> None:
    q = _base_question(
        "Pour une lentille mince, le grandissement transversal $\\gamma$ vaut $OA' / OA$."
    )
    audit = qg.audit_optics_rigor(q, strict_sign=True)
    assert any("WARN_MISSING_OVERLINE" in m for m in audit), f"Attendu WARN_MISSING_OVERLINE, recu: {audit}"

    res = _call_validate(q, "Optique geometrique", set())
    assert res.ok, f"WARN_MISSING_OVERLINE ne doit pas bloquer: {res.reasons}"


def test_valid_overline_and_dedup() -> None:
    q = _base_question(
        "Relation de conjugaison de Descartes : "
        "$\\frac{1}{\\overline{OA'}} - \\frac{1}{\\overline{OA}} = \\frac{1}{\\overline{OF'}}$."
    )
    audit = qg.audit_optics_rigor(q, strict_sign=True)
    assert audit == [], f"Aucun avertissement attendu, recu: {audit}"

    seen: set[str] = set()
    res1 = _call_validate(q, "Optique geometrique", seen)
    assert res1.ok, f"Premier passage invalide: {res1.reasons}"

    # validate_and_normalize_question ne mute pas seen_hashes : enregistrement explicite côté appelant
    seen.add(qg.canonical_question_hash(res1.question))

    res2 = _call_validate(q, "Optique geometrique", seen)
    assert not res2.ok, "Le doublon exact doit etre rejete par seen_hashes"
    assert "doublon_semantique_ou_exact" in res2.reasons, f"Raisons inattendues: {res2.reasons}"


def main() -> None:
    test_descartes_plus_sign_rejected()
    test_missing_overline_warns_but_passes()
    test_valid_overline_and_dedup()
    print("OK: tous les tests unitaires quality_gate optique ont passe.")


if __name__ == "__main__":
    main()

import unittest


class TestQualityGateOptics(unittest.TestCase):
    def test_descartes_plus_sign_rejected_case(self) -> None:
        test_descartes_plus_sign_rejected()

    def test_missing_overline_warns_but_passes_case(self) -> None:
        test_missing_overline_warns_but_passes()

    def test_valid_overline_and_dedup_case(self) -> None:
        test_valid_overline_and_dedup()