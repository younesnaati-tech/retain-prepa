import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from core.draft_validator import filter_drafts, validate_draft_question, write_rejected_drafts


class TestDraftValidator(unittest.TestCase):
    def test_valid_question(self):
        draft = {
            "enonce": "Que vaut $\\prod_{k=0}^{n} a$ pour $a \\in \\mathbb{R}$ ?",
            "choix": ["$a^{n+1}$", "$a^n$", "$na$", "$a^{n-1}$"],
            "bonne_reponse_index": 0,
            "explication": "Il y a $n+1$ facteurs égaux à $a$, donc $\\prod_{k=0}^{n} a = a^{n+1}$.",
        }
        res = validate_draft_question(draft)
        self.assertTrue(res.ok)
        self.assertEqual(res.reasons, [])

    def test_rejects_contradictory_explanation(self):
        draft = {
            "enonce": "Que vaut $\\prod_{k=0}^{n} a$ ?",
            "choix": ["$a^{n+1}$", "$a^n$", "$na$"],
            "bonne_reponse_index": 0,
            "explication": "Le produit vaut $a^n$ d'après la formule standard.",
        }
        res = validate_draft_question(draft)
        self.assertFalse(res.ok)
        self.assertTrue(any(r.startswith("explanation_cites_other_choice_") for r in res.reasons))

    def test_rejects_replacement_char(self):
        draft = {
            "enonce": "Définir la limite \ufffd",
            "choix": ["0", "1"],
            "bonne_reponse_index": 0,
            "explication": "Limite nulle.",
        }
        res = validate_draft_question(draft)
        self.assertFalse(res.ok)
        self.assertIn("unicode_replacement_char", res.reasons)

    def test_rejects_invalid_index_and_duplicates(self):
        draft = {
            "enonce": "Question test",
            "choix": ["A", "a"],
            "bonne_reponse_index": 2,
            "explication": "Test.",
        }
        res = validate_draft_question(draft)
        self.assertFalse(res.ok)
        self.assertIn("duplicate_choices", res.reasons)
        self.assertIn("invalid_answer_index", res.reasons)

    def test_filter_drafts_separates_valid_and_rejected(self):
        drafts = [
            {
                "enonce": "Question valide",
                "choix": ["Option 1", "Option 2"],
                "bonne_reponse_index": 0,
                "explication": "Option 1 est exacte.",
            },
            {
                "enonce": "Question invalide",
                "choix": ["Même choix", "même choix"],
                "bonne_reponse_index": 0,
                "explication": "Doublon.",
            },
        ]
        valid, rejected = filter_drafts(drafts, source_pages=[7, 8])
        self.assertEqual(len(valid), 1)
        self.assertEqual(len(rejected), 1)
        self.assertEqual(rejected[0]["index"], 1)
        self.assertEqual(rejected[0]["source_pages"], [7, 8])
        self.assertIn("duplicate_choices", rejected[0]["reasons"])

    def test_write_rejected_drafts_atomic_utf8_no_bom(self):
        with tempfile.TemporaryDirectory() as tmp:
            qpath = Path(tmp) / "quarantine" / "rejected_drafts.json"
            entries = [
                {
                    "reason": "explanation_cites_other_choice_1",
                    "source_pages": [12, 13],
                    "draft": {"enonce": "Test", "bonne_reponse_index": 0},
                }
            ]
            out = write_rejected_drafts(qpath, entries, source_pack="chap2_test.json")
            self.assertEqual(out, qpath)
            self.assertTrue(qpath.exists())
            raw = qpath.read_bytes()
            self.assertFalse(raw.startswith(b"\xef\xbb\xbf"))
            self.assertFalse((qpath.parent / "rejected_drafts.json.tmp").exists())
            payload = json.loads(raw.decode("utf-8"))
            self.assertEqual(payload["count"], 1)
            self.assertEqual(payload["source_pack"], "chap2_test.json")
            self.assertEqual(payload["items"], entries)


if __name__ == "__main__":
    unittest.main()