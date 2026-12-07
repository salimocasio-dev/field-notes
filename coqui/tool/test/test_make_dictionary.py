"""Offline tests for make_dictionary.py using readable fixtures compressed at runtime."""

import gzip
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True
TOOL = Path(__file__).resolve().parents[1]
FIXTURES = Path(__file__).parent / "fixtures" / "dictionary"
sys.path.insert(0, str(TOOL))

import make_dictionary as md


class MakeDictionaryTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.wiktionary = Path(temp.name) / "wiktionary.jsonl.gz"
        self.out = Path(temp.name) / "es-en.tsv"
        self.frequency = FIXTURES / "frequency.txt"
        with (FIXTURES / "wiktionary.jsonl").open("rb") as source:
            with gzip.open(self.wiktionary, "wb") as packed:
                shutil.copyfileobj(source, packed)

    def run_cli(self, *, hash_seed="1"):
        return subprocess.run(
            [
                sys.executable, str(TOOL / "make_dictionary.py"),
                "--wiktionary", str(self.wiktionary),
                "--frequency", str(self.frequency),
                "--out", str(self.out),
            ],
            env=dict(os.environ, PYTHONHASHSEED=hash_seed),
            capture_output=True,
            text=True,
        )

    def build(self, **kwargs):
        return md.build_rows(self.wiktionary, self.frequency, **kwargs)

    def generate(self, **kwargs):
        return md.generate(self.wiktionary, self.frequency, self.out, **kwargs)

    def test_filters_entries_and_senses_and_uses_last_english_gloss(self):
        headwords, forms = self.build()
        for word in ("nombre", "signo", "dios", "re-", "-ito", "de nada", "dos\tpalabras", "vacío"):
            with self.subTest(word=word):
                self.assertNotIn(word, headwords)
                self.assertNotIn(word, forms)
        self.assertEqual(headwords["moderado"], ["moderate"])
        self.assertNotIn("moderado", forms)
        self.assertEqual(headwords["perro"], ["dog with a tail", "hound", "doglike"])
        self.assertEqual(headwords["árbol"], ["tree"])
        self.assertEqual(headwords["niño"], ["child"])
        self.assertEqual(forms["niños"], ["niño"])
        self.assertEqual(headwords["a"], ["to", "by"])

    def test_letter_categories_tags_and_gloss_patterns(self):
        headwords, forms = self.build()
        self.assertEqual(headwords["de"], ["of", "from"])
        self.assertEqual(headwords["e"], ["and"])
        self.assertEqual(headwords["mi"], ["my", "mi (solfège)"])
        self.assertEqual(headwords["beta"], ["subject"])
        self.assertEqual(headwords["sábado"], ["Saturday"])
        for word in ("entradaetiqueta", "entradaraw", "sentidoetiqueta", "sentidoraw", "greca"):
            with self.subTest(word=word):
                self.assertNotIn(word, headwords)
                self.assertNotIn(word, forms)

    def test_form_targets_resolve_by_part_of_speech_in_either_source_order(self):
        with gzip.open(self.wiktionary, "rt", encoding="utf-8") as packed:
            source_lines = packed.readlines()
        for reverse in (False, True):
            with self.subTest(reverse=reverse):
                if reverse:
                    with gzip.open(self.wiktionary, "wt", encoding="utf-8") as packed:
                        packed.writelines(reversed(source_lines))
                headwords, forms = self.build()
                self.assertEqual(headwords["e"], ["and"])
                self.assertEqual(forms["es"], ["ser"])
                self.assertEqual(forms["ees"], ["casa"])
                self.assertEqual(forms["evar"], ["e"])
                self.assertNotIn("míes", forms)
                self.assertEqual(forms["mis"], ["mi"])
                self.assertEqual(forms["betas"], ["beta"])
                self.assertEqual(forms["sábados"], ["sábado"])

    def test_form_glosses_keep_meanings_and_independent_links(self):
        headwords, forms = self.build()
        self.assertEqual(headwords["me"], ["me", "a direct object"])
        self.assertEqual(forms["me"], ["yo"])
        self.assertEqual(headwords["mi"], ["my", "mi (solfège)"])
        self.assertEqual(forms["mi"], ["mío"])
        self.assertEqual(headwords["su"], ["his, her", "whichever; this follows", "their: formal"])
        self.assertEqual(forms["su"], ["suyo"])
        self.assertEqual(headwords["nos"], ["us"])
        self.assertNotIn("nos", forms)
        self.assertNotIn("os", headwords)
        self.assertEqual(forms["os"], ["yo"])

    def test_region_order_is_stable_across_entries(self):
        headwords, _ = self.build()
        self.assertEqual(headwords["guagua"], ["bus", "a city bus", "a trivial thing"])
        self.assertEqual(headwords["jugo"], ["near", "general", "far"])

    def test_deduplication_respects_region_and_source_order_and_backfills(self):
        headwords, _ = self.build()
        self.assertEqual(headwords["y"], ["plus, and", "and", "well"])

    def test_sense_count_and_character_limits(self):
        headwords, _ = self.build()
        self.assertEqual(len(headwords["perro"]), 3)
        self.assertEqual(headwords["cierre"], [
            "The first meaning in this example has a little room for more text.",
            "second",
        ])
        self.assertEqual(headwords["largo"], [
            "A very long definition has enough short words to wrap near the eighty…",
        ])
        self.assertEqual(headwords["pegado"], ["ñ" * 79 + "…"])
        self.assertEqual(md.shorten(["x" * 80]), ["x" * 80])
        self.assertTrue(all(len("; ".join(senses)) <= 80 for senses in headwords.values()))

    def test_rank_counts_each_other_form_once_and_keeps_at_most_two_targets(self):
        headwords, forms = self.build()
        self.assertEqual(list(headwords)[:9], [
            "ir", "ser", "rumbo", "tener", "comer", "como", "árbol", "niño", "perro",
        ])
        self.assertEqual(list(forms), [
            "fue", "tengo", "como", "niños", "casas", "comí", "suelto", "ees", "es", "evar",
            "betas", "me", "mi", "mis", "os", "su", "sábados",
        ])
        self.assertEqual(forms["fue"], ["ir", "ser"])
        self.assertEqual(forms["tengo"], ["tener"])
        self.assertEqual(headwords["como"], ["as"])
        self.assertEqual(forms["como"], ["comer"])
        self.assertEqual(forms["comí"], ["comer"])
        self.assertEqual(forms["suelto"], ["rumbo"])
        self.assertNotIn("fue", headwords)
        self.assertNotIn("cómi", forms)
        self.assertNotIn("sinfrecuencia", forms)

    def test_headword_cut_precedes_form_target_selection(self):
        headwords, forms = self.build(headword_limit=2)
        self.assertEqual(list(headwords), ["ir", "ser"])
        self.assertEqual(forms, {"fue": ["ir", "ser"], "es": ["ser"]})
        headwords, forms = self.build(headword_limit=1)
        self.assertEqual(list(headwords), ["ir"])
        self.assertEqual(forms, {"fue": ["ir"]})

    def test_required_semantic_checks(self):
        headwords, forms = self.build()
        scenarios = [
            ({**headwords, "perro": ["wolf"]}, forms, "perro"),
            (headwords, {**forms, "tengo": ["ir"]}, "tengo"),
            (headwords, {**forms, "fue": ["ir"]}, "fue"),
            ({**headwords, "guagua": ["baby", "bus"]}, forms, "guagua"),
            ({**headwords, "de": ["offer"]}, forms, "de must start"),
            ({**headwords, "a": ["toward"]}, forms, "a must start"),
            ({**headwords, "mi": ["myself"]}, forms, "mi must have"),
            ({**headwords, "me": ["them"]}, forms, "me must have"),
            ({**headwords, "casa": ["door"]}, forms, "casa must have"),
            (headwords, {**forms, "es": ["ser", "e"]}, "es must point"),
            (headwords, {**forms, "es": []}, "es must point"),
            ({**headwords, "y": ["and", "and"]}, forms, "y must have"),
            ({word: senses for word, senses in headwords.items() if word != "y"}, forms, "y must have"),
        ]
        for phrase in ("ASCII script letter", "a GrEeK LeTtEr", "a Spelling Alphabet"):
            scenarios.append(({**headwords, "example": [phrase]}, forms, "forbidden letter phrase"))
        for meanings, links, message in scenarios:
            with self.subTest(message=message), self.assertRaisesRegex(ValueError, message):
                md.validate(meanings, links, b"")
        del headwords["guagua"]
        md.validate(headwords, forms, b"")

    def test_headword_limit_failure_preserves_existing_output(self):
        self.out.write_bytes(b"existing asset")
        with mock.patch.object(md, "MAX_HEADWORDS", 4):
            with self.assertRaisesRegex(ValueError, "exceed the 4 headword limit"):
                self.generate()
        self.assertEqual(self.out.read_bytes(), b"existing asset")

    def test_byte_limit_includes_utf8_header_and_failure_preserves_existing_output(self):
        _, _, size = self.generate()
        self.assertEqual(size, len(self.out.read_bytes()))
        self.assertGreater(size, len(self.out.read_text(encoding="utf-8")))
        self.out.write_bytes(b"existing asset")
        with mock.patch.object(md, "MAX_BYTES", size - 1):
            with self.assertRaisesRegex(ValueError, f"{size} bytes exceed"):
                self.generate()
        self.assertEqual(self.out.read_bytes(), b"existing asset")
        with mock.patch.object(md, "MAX_BYTES", size):
            self.generate()

    def test_cli_writes_lf_tsv_with_notice_counts_and_repeatable_bytes(self):
        first = self.run_cli()
        self.assertEqual(first.returncode, 0, first.stderr)
        data = self.out.read_bytes()
        lines = data.decode("utf-8").splitlines()
        self.assertEqual(lines[0], "# coqui-dictionary 1")
        self.assertIn("CC BY-SA 4.0", lines[1])
        self.assertIn("shortened by Coquí", lines[2])
        self.assertIn("dump 2026-10-01", lines[3])
        self.assertIn("FrequencyWords (OpenSubtitles 2018)", lines[3])
        self.assertEqual(lines[4], "# headwords 30 forms 17")
        self.assertEqual(lines[5], f"# bytes {len(data)}")
        self.assertEqual(first.stdout, f"30 headwords, 17 forms, {len(data)} bytes\n")
        self.assertEqual(lines[6], "L\tir\tto go")
        self.assertTrue(all(line.startswith("L\t") for line in lines[6:36]))
        self.assertTrue(all(line.startswith("F\t") for line in lines[36:]))
        self.assertEqual(lines[36], "F\tfue\tir|ser")
        self.assertTrue(all(line.count("\t") == 2 for line in lines[6:]))
        self.assertNotIn(b"\r", data)
        self.assertTrue(data.endswith(b"\n"))
        second = self.run_cli(hash_seed="2")
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertEqual(second.stdout, first.stdout)
        self.assertEqual(self.out.read_bytes(), data)

    def test_cli_semantic_failure_leaves_previous_output_in_place(self):
        self.out.write_bytes(b"existing asset")
        original = (FIXTURES / "wiktionary.jsonl").read_text(encoding="utf-8")
        with gzip.open(self.wiktionary, "wt", encoding="utf-8") as packed:
            packed.write(original.replace(" dog\\r", " wolf\\r").replace("doglike", "wolflike"))
        result = self.run_cli()
        self.assertEqual(result.returncode, 1)
        self.assertIn("perro must have a meaning containing 'dog'", result.stderr)
        self.assertEqual(self.out.read_bytes(), b"existing asset")


if __name__ == "__main__":
    unittest.main()
