import sys
import unittest
from pathlib import Path

APP_DIR = Path(__file__).resolve().parents[1] / "app"
if str(APP_DIR) not in sys.path:
    sys.path.insert(0, str(APP_DIR))

import pdf_to_pack  # noqa: E402
import validate_pack  # noqa: E402


class TestPipelineGates(unittest.TestCase):
    def test_sanitize_pdf_text_removes_control_chars_and_fixes_ocr(self) -> None:
        raw = "Soit\x00  x\u00a0\u00a0\u2208 \u00d8\\mathbb{R} et \u03c5(x)"
        cleaned = pdf_to_pack.sanitize_pdf_text(raw)

        self.assertNotIn("\x00", cleaned)
        self.assertNotIn("\u00d8\\", cleaned)
        self.assertNotIn("\u03c5(", cleaned)
        self.assertIn("\\mathbb{R}", cleaned)
        self.assertIn("\\lfloor ", cleaned)

    def test_clean_page_text_applies_sanitization_and_filters_rules(self) -> None:
        raw = (
            "Chapitre 11\x01\r\n"
            "Soit  x\u00a0\u00a0un \u00e9l\u00e9ment de \u00d8\\mathbb{R}  et  \u03c5(x) = 3.\r\n"
            "----------------------------------------\r\n"
            "Fin de page."
        )
        cleaned = pdf_to_pack._clean_page_text(raw)

        self.assertNotIn("\x01", cleaned)
        self.assertNotIn("\u00d8\\", cleaned)
        self.assertNotIn("\u03c5(", cleaned)
        self.assertNotIn("---", cleaned)
        self.assertIn("\\mathbb{R}", cleaned)
        self.assertIn("\u00e9l\u00e9ment", cleaned)

    def test_check_ocr_and_latex_artifacts_clean_pack(self) -> None:
        pack = {
            "questions": [
                {
                    "enonce": "Soit $x \\in \\mathbb{R}$ et $\\lfloor x \\rfloor = 3$.",
                    "explication": "Par d\u00e9finition de la partie enti\u00e8re.",
                    "points_cles_pieges": "Attention aux bornes.",
                }
            ]
        }
        issues = validate_pack.check_ocr_and_latex_artifacts(pack)
        self.assertEqual(issues, [])

    def test_check_ocr_and_latex_artifacts_flags_error_and_warn(self) -> None:
        pack = {
            "questions": [
                {
                    "enonce": "Soit \u00d8\\mathbb{R} et $x$",
                    "explication": "Partie enti\u00e8re \u03c5(x) mal lue $y.",
                    "points_cles_pieges": "",
                }
            ]
        }
        issues = validate_pack.check_ocr_and_latex_artifacts(pack)

        errors = [i for i in issues if i.get("level") == "ERROR"]
        warns = [i for i in issues if i.get("level") == "WARN"]

        self.assertTrue(any(i.get("code") == "OCR_ARTIFACT" for i in errors))
        self.assertTrue(any(i.get("code") == "LATEX_UNBALANCED_DOLLAR" for i in warns))

    def test_sanitize_pdf_text_handles_empty_and_none(self) -> None:
        self.assertEqual(pdf_to_pack.sanitize_pdf_text(""), "")
        self.assertEqual(pdf_to_pack.sanitize_pdf_text(None), "")  # type: ignore[arg-type]


if __name__ == "__main__":
    unittest.main()