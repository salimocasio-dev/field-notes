"""Offline tests for make_dictionary.py using readable fixtures compressed at runtime."""

import gzip
import os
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
        self.use_fixture()

    def use_fixture(self, name=None):
        prefix = f"{name}-" if name else ""
        self.frequency = FIXTURES / f"{prefix}frequency.txt"
        source = FIXTURES / (f"{name}.jsonl" if name else "wiktionary.jsonl")
        self.wiktionary.write_bytes(gzip.compress(source.read_bytes()))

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
        self.assertEqual(headwords["de"][0], "of")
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
        self.assertEqual(headwords["su"], ["his, her", "their", "your (formal)"])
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
            "ir", "ser", "tener", "comer", "como", "árbol", "niño", "perro", "casa",
        ])
        self.assertEqual(list(forms), [
            "fue", "tengo", "como", "niños", "casas", "comí", "suelto", "ees", "es", "evar",
            "betas", "me", "mi", "mis", "os", "su", "sábados",
        ])
        self.assertEqual(forms["fue"], ["ir", "ser"])
        self.assertEqual(forms["tengo"], ["tener"])
        self.assertEqual(headwords["como"][0], "as")
        self.assertEqual(forms["como"], ["comer"])
        self.assertEqual(forms["comí"], ["comer"])
        self.assertEqual(forms["suelto"], ["perro", "casa"])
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

    def test_inherits_same_part_of_speech_and_keeps_inline_apocopic_gloss(self):
        self.use_fixture("quality")
        headwords, forms = self.build()
        for word, gloss, target in (
            ("buen", "good", "bueno"),
            ("gran", "great, grand", "grande"),
            ("primer", "first", "primero"),
            ("míoz", "my", "mío"),
            ("mis", "my", "mi"),
            ("tus", "your", "tu"),
        ):
            with self.subTest(word=word):
                self.assertEqual(headwords[word], [gloss])
                self.assertEqual(forms[word], [target])
        self.assertEqual(headwords["mal"][:2], ["bad", "evil"])
        self.assertEqual(forms["mal"], ["malo"])
        for word in ("ciclo", "ciclado", "sinraíz"):
            with self.subTest(word=word):
                self.assertNotIn(word, headwords)
                self.assertNotIn(word, forms)

    def test_filters_unsuitable_variants_but_preserves_local_fallbacks(self):
        self.use_fixture("quality")
        headwords, forms = self.build()
        for word in ("sucio", "lejano"):
            with self.subTest(word=word):
                self.assertNotIn(word, headwords)
                self.assertNotIn(word, forms)
        self.assertEqual(headwords["común"], ["common"])
        self.assertNotIn("común", forms)
        self.assertEqual(headwords["cercano"], ["close"])
        self.assertEqual(headwords["chin"], ["small amount"])
        self.assertEqual(headwords["ahorita"], ["right now"])
        self.assertEqual(forms["localito"], ["cercano"])
        self.assertEqual(forms["vias"], ["vía"])
        self.assertEqual(headwords["hay"], ["there is, there are"])
        self.assertEqual(forms["hay"], ["haber"])

    def test_usage_notes_and_short_periods_leave_readable_senses(self):
        self.use_fixture("quality")
        headwords, _ = self.build()
        self.assertEqual(headwords["apunte"][:2], ["note", "short note"])
        self.assertEqual(headwords["abreviatura"], ["Mr.", "U.S.", "vs."])

    def test_audited_spellings_have_distinct_or_normalized_lookup_keys(self):
        self.use_fixture("quality")
        headwords, forms = self.build()
        self.assertEqual(headwords["solo"][0], "alone")
        self.assertEqual(headwords["sólo"], ["only, just"])
        for spelling in ("sr.", "sr"):
            with self.subTest(spelling=spelling):
                self.assertEqual(headwords[spelling], ["Mr."])
                self.assertEqual(forms[spelling], ["señor"])

    def test_core_lookups_reject_unhelpful_first_meanings(self):
        self.use_fixture("core")
        headwords, forms = self.build()
        md.validate(headwords, forms, b"")
        direct = (
            "de", "la", "que", "el", "en", "y", "a", "los", "se", "del", "las", "un",
            "por", "con", "no", "una", "su", "para", "al", "lo", "como", "más",
            "pero", "sus", "le", "ya", "o", "me", "te", "mi", "tu", "nos", "os", "perro",
            "casa", "guagua",
        )
        for word in direct:
            with self.subTest(word=word), self.assertRaisesRegex(ValueError, rf"^{word} must start"):
                md.validate({**headwords, word: ["wrong meaning", *headwords[word]]}, forms, b"")
        # Put ir first for fue so corrupting it leaves the other ser lookup intact.
        links = {**forms, "fue": ["ir", "ser"]}
        for word in ("es", "fue", "tengo"):
            target = word if word in headwords else links[word][0]
            with self.subTest(word=word), self.assertRaisesRegex(ValueError, rf"^{word} must start"):
                md.validate({**headwords, target: ["wrong meaning"]}, links, b"")

    def test_core_lookups_reject_missing_meanings_and_misleading_forms(self):
        self.use_fixture("core")
        headwords, forms = self.build()
        scenarios = [
            ({k: v for k, v in headwords.items() if k != "guagua"}, forms, "guagua must start"),
            (headwords, {**forms, "a": ["ah"]}, "a must point"),
            (headwords, {**forms, "os": ["vosotros", "ox"]}, "os must point"),
            (headwords, {**forms, "nos": ["no", "nosotros"]}, "nos must point"),
            (headwords, {**forms, "tengo": ["ir"]}, "tengo must point"),
            (headwords, {**forms, "fue": ["ir"]}, "fue must point"),
            (headwords, {**forms, "es": ["ser", "e"]}, "es must point"),
            (headwords, {**forms, "es": []}, "es must point"),
            ({**headwords, "ello": ["incorrect"]}, forms, "la points to ello"),
            ({**headwords, "y": ["and", "and"]}, forms, "y must have"),
        ]
        for phrase in ("ASCII script letter", "a GrEeK LeTtEr", "a Spelling Alphabet"):
            scenarios.append(({**headwords, "example": [phrase]}, forms, "forbidden letter phrase"))
        for meanings, links, message in scenarios:
            with self.subTest(message=message), self.assertRaisesRegex(ValueError, message):
                md.validate(meanings, links, b"")

    def test_headword_limit_failure_preserves_existing_output(self):
        self.use_fixture("core")
        self.out.write_bytes(b"existing asset")
        with mock.patch.object(md, "MAX_HEADWORDS", 4):
            with self.assertRaisesRegex(ValueError, "exceed the 4 headword limit"):
                self.generate()
        self.assertEqual(self.out.read_bytes(), b"existing asset")

    def test_byte_limit_includes_utf8_header_and_failure_preserves_existing_output(self):
        self.use_fixture("core")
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
        self.use_fixture("core")
        first = self.run_cli()
        self.assertEqual(first.returncode, 0, first.stderr)
        data = self.out.read_bytes()
        lines = data.decode("utf-8").splitlines()
        self.assertEqual(lines[0], "# coqui-dictionary 1")
        self.assertIn("CC BY-SA 4.0", lines[1])
        self.assertIn("shortened by Coquí", lines[2])
        self.assertIn("dump 2026-10-01", lines[3])
        self.assertIn("FrequencyWords (OpenSubtitles 2018)", lines[3])
        lexical = [line for line in lines[6:] if line.startswith("L\t")]
        inflections = [line for line in lines[6:] if line.startswith("F\t")]
        self.assertEqual(lines[6:], lexical + inflections)
        self.assertEqual(lines[4], f"# headwords {len(lexical)} forms {len(inflections)}")
        self.assertEqual(lines[5], f"# bytes {len(data)}")
        self.assertEqual(
            first.stdout, f"{len(lexical)} headwords, {len(inflections)} forms, {len(data)} bytes\n",
        )
        self.assertTrue(all(line.count("\t") == 2 for line in lines[6:]))
        headwords = {word: gloss for _, word, gloss in (line.split("\t") for line in lexical)}
        forms = {
            word: targets.split("|") for _, word, targets in (line.split("\t") for line in inflections)
        }
        self.assertEqual(headwords["su"].split("; ")[0], "his, her, its, their, your")
        self.assertEqual(headwords["me"].split("; ")[:2], ["me", "to me, for me"])
        self.assertEqual(headwords["perro"], "dog")
        self.assertEqual(headwords["guagua"].split("; ")[0], "bus")
        self.assertNotIn("a", forms)
        self.assertEqual(forms["es"], ["ser"])
        self.assertEqual(forms["os"], ["vosotros"])
        self.assertEqual(forms["nos"], ["nosotros"])
        self.assertEqual(set(forms["fue"]), {"ir", "ser"})
        self.assertEqual(forms["tengo"], ["tener"])
        self.assertNotIn(b"\r", data)
        self.assertTrue(data.endswith(b"\n"))
        second = self.run_cli(hash_seed="2")
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertEqual(second.stdout, first.stdout)
        self.assertEqual(self.out.read_bytes(), data)

    def test_cli_semantic_failure_leaves_previous_output_in_place(self):
        self.use_fixture("core")
        self.out.write_bytes(b"existing asset")
        original = (FIXTURES / "core.jsonl").read_bytes()
        broken = original.replace(b'"dog."', b'"wolf."')
        self.assertNotEqual(broken, original)
        self.wiktionary.write_bytes(gzip.compress(broken))
        directory_contents = set(self.out.parent.iterdir())
        result = self.run_cli()
        self.assertEqual(result.returncode, 1)
        self.assertIn("perro must start", result.stderr)
        self.assertEqual(result.stdout, "")
        self.assertEqual(self.out.read_bytes(), b"existing asset")
        self.assertEqual(set(self.out.parent.iterdir()), directory_contents)
        self.out.unlink()
        result = self.run_cli()
        self.assertEqual(result.returncode, 1)
        self.assertFalse(self.out.exists())

    def test_cli_replacement_failure_removes_temporary_output(self):
        self.use_fixture("core")
        self.out.mkdir()
        directory_contents = set(self.out.parent.iterdir())
        result = self.run_cli()
        self.assertEqual(result.returncode, 1)
        self.assertIn("Dictionary build failed:", result.stderr)
        self.assertEqual(result.stdout, "")
        self.assertTrue(self.out.is_dir())
        self.assertEqual(set(self.out.parent.iterdir()), directory_contents)


if __name__ == "__main__":
    unittest.main()
