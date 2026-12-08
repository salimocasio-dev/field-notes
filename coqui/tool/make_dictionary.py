#!/usr/bin/env python3
"""Build Coquí's Spanish-to-English TSV from local Wiktextract and frequency files."""

import argparse
import gzip
import json
import re
import sys
import tempfile
from collections import defaultdict
from dataclasses import dataclass
from itertools import islice
from pathlib import Path

from dictionary_audit import AUDITED_GLOSSES, AUDITED_LINKS, CORE_LOOKUPS, CORE_TARGET_GLOSSES

MAX_FORMS_IN_USE = 50_000
MAX_HEADWORDS = 20_000
MAX_BYTES = 3_000_000
MAX_SENSES = 3
MAX_MEANING_LENGTH = 80

DROPPED_POS = {"name", "symbol", "character", "letter", "prefix", "suffix"}
DROPPED_TAGS = {
    "obsolete", "archaic", "dated", "rare", "vulgar", "offensive", "derogatory", "slur",
    "eye-dialect", "misspelling", "nonstandard", "non-standard", "proscribed",
}
NEAR_REGIONS = {"puerto-rico", "caribbean", "cuba", "dominican-republic", "latin-america"}
OTHER_REGIONS = {
    "spain", "canary-islands", "mexico", "central-america", "colombia",
    "venezuela", "ecuador", "peru", "bolivia", "chile", "andes", "argentina",
    "uruguay", "paraguay", "rioplatense", "us", "philippines", "equatorial-guinea",
}
FIELD_BREAK = re.compile(r"\r\n|[\t\n\r\v\f\x85\u2028\u2029]")
LETTER_GLOSS = re.compile(
    r"name of the (?:latin|greek)[- ]script letter|\bthe greek letter\b|"
    r"^greek letter\b|\bthe hebrew letter\b|\bletter \S+ in the spanish spelling alphabet",
    re.IGNORECASE,
)
FORBIDDEN_MEANING = re.compile(r"script letter|greek letter|spelling alphabet", re.IGNORECASE)
GRAMMAR_POS = {"article", "conj", "contraction", "det", "particle", "prep", "pron"}
APOCOPIC_POS = {"adj", "det", "num", "pron"}
ATTRIBUTIVE = {"my", "your", "his", "her", "its", "our", "their", "one's"}
BEFORE_NOUN = {"mine": "my", "hers": "her", "ours": "our", "theirs": "their", "yours": "your"}
META_GLOSS = re.compile(
    r"^(?:used\s+(?:as|to|in|with|when|instead|after|before|for)\b|"
    r"(?:indicates?|expresses?|denotes?|introduces?|substitutes?|makes|forms?)\s+|"
    r"said\s+when\b|dependent preposition\b|expletive\b|points out\b|"
    r"(?:there is )?no (?:direct )?translation\b|"
    r"(?:an? |the )?"
    r"(?:(?:feminine|masculine|neuter|singular|plural|definite|indefinite|"
    r"reflexive|reciprocal|personal|impersonal|disjunctive|possessive|subject|object|"
    r"non-personal|(?:first|second|third)[ -]person|"
    r"nominative|accusative|dative|prepositional|or|and)\s+)*"
    r"(?:pronoun|article|direct or indirect object)\b|"
    r"(?:accusative|dative|reflexive|nominative|declined form) of\b)",
    re.IGNORECASE,
)
BAD_VARIANT = re.compile(
    r"^(?:(?:obsolete|archaic|dated|nonstandard|non-standard|eye[- ]dialect|rare) "
    r"(?:form|spelling|variant)|(?:common )?misspelling) of\b", re.IGNORECASE,
)
RARE_VARIANT = re.compile(r"^(?:apheretic|aphetic) form of\b", re.IGNORECASE)
ABBREVIATION = re.compile(
    r"(?:\b(?:etc|vs|Mr|Mrs|Ms|Dr|St|Sr|Jr)|\b(?:[A-Za-z]\.)+[A-Za-z]|\b[A-Z])\.$"
)
IN_PARENS = re.compile(r"\s*\(((?:[^()]|\([^()]*\))*)\)\s*\.?$")
NOTE_IN_PARENS = re.compile(
    r"^(?:\+|note:|used\b|express(?:es|ing)\b|indicat(?:es|ing)\b|"
    r"with (?:the|a) (?:source|origin|subject|object|noun|verb)\b|"
    r"(?:masculine|feminine|neuter|first-person|second-person|third-person)\b|"
    r"the (?:species|genus)\b|triggers the\b|with plural possessee\b|"
    r"(?:adverbial|declined) form\b|in (?:the speaker's|certain phrases)|"
    r"of (?:good quality|a specified time)|at the present time)", re.IGNORECASE,
)
TERMINAL_QUOTE = re.compile(r'\s*(?:\(|\bliterally\s+)[“"]([^”"]+)[”"]\)?\.?$')
CLAUSE_BREAK = re.compile(r"[;:](?![^()]*\))\s*")
POSSESSIVE_SEPARATOR = re.compile(r"[,;]\s*")
SOURCES = Path(__file__).with_name("dictionary_sources.json")


@dataclass(frozen=True)
class Meaning:
    text: str
    pos: str
    region: int
    note: bool = False
    grammatical_form: bool = False


@dataclass(frozen=True)
class Reference:
    target: str
    tags: frozenset
    region: int
    alternative: bool

    @property
    def apocopic(self):
        return "apocopic" in self.tags

    @property
    def plural(self):
        return "plural" in self.tags


def word_key(word):
    if not isinstance(word, str) or not word or "|" in word or any(map(str.isspace, word)):
        return None
    return word.lower()


def read_frequency(path):
    counts = {}
    with path.open(encoding="utf-8") as source:
        for line in islice((line for line in source if line.strip()), MAX_FORMS_IN_USE):
            form, count = line.rsplit(maxsplit=1)
            key = word_key(form)
            if key is not None:
                counts[key] = int(count)
    return counts


def read_tags(record):
    # Wiktextract keeps recognized tags in tags and unconverted labels in raw_tags.
    return {
        "-".join(tag.lower().split())
        for field in ("tags", "raw_tags")
        for tag in record.get(field) or ()
    }


def is_letter_sense(sense, tags, gloss):
    return (
        "letter" in tags
        or any(category.lower().endswith("letter names") for category in sense.get("categories") or ())
        or LETTER_GLOSS.search(gloss) is not None
    )


def source_region(tags):
    if tags & {"dialectal", "dialect"}:
        return 4 if tags & NEAR_REGIONS else None
    if (tags & {"childish", "historical", "internet", "literary", "neologism", "regional"}
            or ("slang" in tags and tags & OTHER_REGIONS)):
        return 3
    if tags & NEAR_REGIONS:
        return 0
    return 2 if tags & OTHER_REGIONS else 1


def clean_gloss(gloss):
    gloss = gloss.strip()
    while (note := IN_PARENS.search(gloss)) and NOTE_IN_PARENS.match(note[1]):
        gloss = gloss[:note.start()].rstrip(", ")
    if ", " in gloss and "(" not in gloss and not META_GLOSS.match(gloss):
        parts = gloss.split(", ")
        gloss = ", ".join(part for part in parts if not META_GLOSS.match(part)) or gloss
    if (
        gloss.endswith(".") and not gloss.endswith("...") and len(gloss.split()) <= 8
        and not ABBREVIATION.search(gloss)
    ):
        gloss = gloss[:-1]
    return gloss.rstrip(", ")


def form_gloss(gloss, references, apocopic):
    if match := TERMINAL_QUOTE.search(gloss):
        return match[1]
    for ref in references:
        # Wiktextract includes the translation in "extra" for unquoted
        # parentheticals such as "apocopic form of primero (first)".
        if (extra := ref.get("extra")) and gloss.endswith(f" ({extra})"):
            return extra
    parts = CLAUSE_BREAK.split(gloss, maxsplit=1)
    if len(parts) == 2:
        return parts[1]
    if apocopic:
        _, separator, translation = gloss.partition(", ")
        if separator:
            return translation
    return ""


def gloss_meanings(gloss, pos, region, grammatical_form=False):
    # A colon can introduce the translation after a grammatical definition.
    # Keep lexical colons intact (e.g. a definition followed by an example).
    clauses = []
    for part in re.split(r";(?![^()]*\))\s*", gloss):
        label, separator, remainder = part.partition(":")
        if separator and META_GLOSS.match(label.strip()):
            part = remainder
        if cleaned := clean_gloss(part):
            clauses.append(Meaning(cleaned, pos, region, bool(META_GLOSS.match(cleaned)),
                                   grammatical_form))
    return clauses


def read_entries(path, counts):
    meanings = defaultdict(list)
    references = defaultdict(list)
    letter_forms = defaultdict(set)
    lexical_forms = defaultdict(set)
    with gzip.open(path, "rt", encoding="utf-8") as source:
        for line in source:
            if line.isspace():
                continue
            entry = json.loads(line)
            pos = entry.get("pos")
            if entry.get("lang_code") != "es" or pos in DROPPED_POS:
                continue
            spelling = entry.get("word")
            word = word_key(spelling)
            if word is None or (word != spelling and spelling != "Sr."):
                continue

            entry_tags = read_tags(entry)
            inventory = entry.get("forms") or ()
            has_letter = False
            accepted_regions = set()
            for sense in entry.get("senses", ()):
                tags = entry_tags | read_tags(sense)
                glosses = sense.get("glosses")
                gloss = FIELD_BREAK.sub(" ", glosses[-1]).strip() if glosses else ""
                if is_letter_sense(sense, tags, gloss) or FORBIDDEN_MEANING.search(gloss):
                    has_letter = True
                    continue
                region = source_region(tags)
                if not gloss or region is None or tags & DROPPED_TAGS or BAD_VARIANT.match(gloss):
                    continue
                if RARE_VARIANT.match(gloss):
                    continue

                form_of = sense.get("form_of") or []
                alt_of = sense.get("alt_of") or []
                source_refs = form_of + alt_of
                if source_refs:
                    if gloss.startswith("plural of "):
                        tags.add("plural")
                    apocopic = "apocopic" in tags
                    inline = form_gloss(gloss, source_refs, apocopic)
                    if word in counts or apocopic or "plural" in tags:
                        for ref in source_refs:
                            raw_target = ref.get("word", "")
                            # Some case forms name two pronouns in one link.
                            targets = raw_target.split(" and ") if pos == "pron" else [raw_target]
                            if apocopic and word_key(raw_target) is None:
                                # Wiktextract occasionally incorporates the gloss into the link.
                                targets = [
                                    form["form"] for form in inventory
                                    if "standard" in read_tags(form)
                                    and raw_target.startswith(form.get("form", "") + " ")
                                ]
                                if targets:
                                    _, _, first = raw_target.partition(" ")
                                    inline = "; ".join(filter(None, (first, inline)))
                            for target in map(word_key, targets):
                                if target is not None and target != word:
                                    references[word, pos].append(
                                        Reference(target, frozenset(tags), region, ref in alt_of)
                                    )
                    gloss = inline

                if gloss:
                    cleaned = gloss_meanings(gloss, pos, region, bool(source_refs) and (
                        "apocopic" in tags or pos in GRAMMAR_POS
                    ))
                    meanings[word].extend(cleaned)
                    if any(not meaning.note for meaning in cleaned):
                        accepted_regions.add(region)

            # Entry inventories distinguish homographs sharing a spelling and POS.
            if has_letter or accepted_regions:
                listed_forms = {
                    form for record in inventory
                    if (form := word_key(record.get("form"))) in counts
                    and not read_tags(record) & DROPPED_TAGS
                }
                if has_letter:
                    letter_forms[word, pos].update(listed_forms)
                for region in accepted_regions:
                    lexical_forms[word, pos, region].update(listed_forms)
    return meanings, references, letter_forms, lexical_forms


def target_positions(pos, ref):
    if ref.apocopic and pos in APOCOPIC_POS:
        return (pos, *sorted(APOCOPIC_POS - {pos}))
    return (pos,)


def select_region(records):
    # A dialectal analysis is a last resort. A country label alone describes
    # where a standard usage occurs, e.g. Spain's vosotros and Caribbean guagua.
    if any(record.region < 4 for record in records):
        return [record for record in records if record.region < 4]
    return records


def inherit_meanings(meanings, references):
    # Walk short forms before their plurals, independent of dump order. A
    # target can itself be a short form with an unrelated direct sense (su).
    resolved = set()
    visiting = set()

    def inherit(word, pos):
        key = word, pos
        if key in resolved or key in visiting:
            return
        visiting.add(key)
        existing = [meaning for meaning in meanings.get(word, ())
                    if meaning.pos == pos and meaning.grammatical_form and not meaning.note]
        if not existing:
            inherited = []
            for ref in select_region(references.get(key, ())):
                same_article = pos == "article" and {"feminine", "singular"} <= ref.tags
                if not (ref.apocopic or (pos == "det" and ref.plural) or same_article):
                    continue
                for target_pos in target_positions(pos, ref):
                    if (ref.target, target_pos) in visiting:
                        continue
                    inherit(ref.target, target_pos)
                    core = [meaning for meaning in meanings.get(ref.target, ())
                            if meaning.pos == target_pos and not meaning.note]
                    core = select_region(core)
                    # Prefer a derived determiner to another sense of its lemma.
                    core = [meaning for meaning in core if meaning.grammatical_form] or core
                    core.sort(key=lambda meaning: meaning.region)
                    if not core:
                        continue
                    if pos == "det" and ref.apocopic and target_pos in {"det", "pron"}:
                        possessive = [
                            BEFORE_NOUN.get(item, item)
                            for meaning in core for item in POSSESSIVE_SEPARATOR.split(meaning.text)
                            if item in ATTRIBUTIVE or item in BEFORE_NOUN
                        ]
                        if possessive:
                            core = [Meaning(", ".join(dict.fromkeys(possessive)), pos, core[0].region)]
                    inherited.extend(
                        Meaning(meaning.text, pos, max(ref.region, meaning.region), grammatical_form=True)
                        for meaning in core[:MAX_SENSES]
                    )
                    break
            if inherited:
                meanings[word].extend(inherited)
        visiting.remove(key)
        resolved.add(key)

    for word, pos in references:
        inherit(word, pos)


def resolve_links(counts, meanings, references, letter_forms, lexical_forms):
    supported = defaultdict(dict)
    for (word, pos), analyses in references.items():
        if word not in counts:
            continue
        direct = select_region([meaning for meaning in meanings.get(word, ()) if not meaning.note])
        grammatical = any(meaning.pos in GRAMMAR_POS and meaning.region < 3 for meaning in direct)
        for ref in analyses:
            if ref.region == 4 and any(meaning.region < 4 for meaning in direct):
                continue
            if ref.region == 3 or (
                grammatical and pos not in GRAMMAR_POS and not ref.apocopic
                and (ref.alternative or pos != "verb")
            ):
                continue
            if "abbreviation" in ref.tags and not (ref.apocopic or "." in word):
                if any(meaning.pos != pos and meaning.region < 3 for meaning in direct):
                    continue
            pending = [(ref.target, target_pos) for target_pos in target_positions(pos, ref)]
            seen = {(word, pos)}
            while pending:
                target, target_pos = pending.pop(0)
                key = target, target_pos
                if key in seen:
                    continue
                seen.add(key)
                target_meanings = select_region([
                    meaning for meaning in meanings.get(target, ())
                    if meaning.pos == target_pos and not meaning.note
                ])
                inventory = set().union(*(
                    lexical_forms.get((*key, meaning.region), ()) for meaning in target_meanings
                ))
                if key in letter_forms and (
                    not target_meanings or (word in letter_forms[key] and word not in inventory)
                ):
                    continue
                if target_meanings:
                    rank = (
                        ref.region >= 4 or all(meaning.region >= 4 for meaning in target_meanings),
                        min(meaning.region for meaning in target_meanings) >= 3,
                        grammatical and pos not in GRAMMAR_POS,
                        ref.alternative and not ref.apocopic,
                        "subjunctive" in ref.tags, word not in inventory,
                    )
                    supported[word][target] = min(rank, supported[word].get(target, rank))
                    break
                if ref.plural or ref.apocopic:
                    pending[0:0] = [
                        (edge.target, next_pos)
                        for edge in select_region(references.get(key, ()))
                        if edge.apocopic or edge.plural
                        for next_pos in target_positions(target_pos, edge)
                    ]

    for word, targets in supported.items():
        standard = {target: rank for target, rank in targets.items() if not rank[0]}
        if standard or any(not m.note and m.region < 4 for m in meanings.get(word, ())):
            supported[word] = standard
    return supported


def ordered_glosses(meanings):
    concrete = select_region([meaning for meaning in meanings if not meaning.note])
    if not concrete:
        records = select_region(meanings)
        return [records[0].text] if records else []
    if any(meaning.region < 3 for meaning in concrete):
        concrete = [meaning for meaning in concrete if meaning.region < 3]

    closed_forms = {"article", "contraction", "det", "pron"}
    grammatical = any(meaning.pos in closed_forms and meaning.region < 3 for meaning in concrete)
    concrete.sort(key=lambda meaning: (
        meaning.region >= 3,
        grammatical and meaning.pos not in GRAMMAR_POS,
        not meaning.grammatical_form and (not grammatical or meaning.pos != "article"),
        meaning.region,
    ))
    # A short determiner's possessive meaning takes precedence over a separate
    # use of the same determiner, e.g. Wiktionary's approximate-number sense of su.
    if any(meaning.pos == "det" and meaning.grammatical_form for meaning in concrete):
        concrete = [meaning for meaning in concrete
                    if meaning.pos != "det" or meaning.grammatical_form or meaning.text in ATTRIBUTIVE]
    return list(dict.fromkeys(meaning.text for meaning in concrete))


def apply_audit(counts, senses, links, lexical_forms):
    for word, glosses in AUDITED_GLOSSES.items():
        if word in counts and (word in senses or word in links):
            senses[word] = glosses
    # The DPD allows the accent on adverbial solo in case of ambiguity.
    # https://www.rae.es/dpd/solo
    if "sólo" in counts and "solo" in senses:
        senses["sólo"] = ("only, just",)
    for word, targets in AUDITED_LINKS.items():
        if word not in counts:
            continue
        evidence = set(links.get(word, ()))
        if word == "las" and word in lexical_forms.get(("el", "article", 1), ()):
            evidence.add("el")
        links[word] = {target: (index,) for index, target in enumerate(targets) if target in evidence}
    if "sr" in counts and "sr." in links:
        links["sr"] = links["sr."].copy()


def shorten(senses):
    senses = list(islice(dict.fromkeys(senses), MAX_SENSES))
    while len(senses) > 1 and len("; ".join(senses)) > MAX_MEANING_LENGTH:
        senses.pop()
    if len(senses[0]) > MAX_MEANING_LENGTH:
        prefix = senses[0][:MAX_MEANING_LENGTH - 1]
        boundary = prefix.rfind(" ")
        if boundary > 0:
            prefix = prefix[:boundary]
        senses[0] = prefix.rstrip() + "…"
    return senses


def build_rows(wiktionary, frequency, headword_limit=MAX_HEADWORDS):
    counts = read_frequency(frequency)
    meanings, references, letter_forms, lexical_forms = read_entries(wiktionary, counts)
    # Lookup strips trailing punctuation. Keep the frequency spelling and allow
    # its normalized lookup key to resolve to the same source abbreviation.
    if "sr." in counts and meanings.get("sr."):
        counts.setdefault("sr", 0)
        meanings["sr"].extend(meanings["sr."])
    # The extract drops the everyday Peninsular sense under an archaic
    # Philippine regional label. The DPD documents the standard Spain form.
    # https://www.rae.es/dpd/vosotros
    if "os" in counts and any(ref.target == "vosotros" for ref in references.get(("os", "pron"), ())):
        meanings["vosotros"].append(Meaning("you (plural, Spain)", "pron", 2))
    inherit_meanings(meanings, references)
    links = resolve_links(counts, meanings, references, letter_forms, lexical_forms)
    senses = {}
    for word, records in meanings.items():
        if any(not rank[0] for rank in links.get(word, {}).values()):
            records = [meaning for meaning in records if meaning.region < 4]
        if records:
            senses[word] = ordered_glosses(records)
    apply_audit(counts, senses, links, lexical_forms)
    use = {word: counts.get(word, 0) for word in senses}
    for form, targets in links.items():
        for target in targets:
            if target in use:
                use[target] += counts[form]

    kept = sorted(use, key=lambda word: (-use[word], word))[:headword_limit]
    # Guagua is an explicit course lookup and is absent from FrequencyWords.
    # Reserve one slot in the production asset, keeping the frequency order.
    if headword_limit == MAX_HEADWORDS and "guagua" in use and "guagua" not in kept:
        kept[-1] = "guagua"
    headwords = {
        word: shorten(senses[word])
        for word in kept
    }
    rank = {word: index for index, word in enumerate(kept)}
    forms = {}
    for form in sorted(links, key=lambda word: (-counts[word], word)):
        targets = sorted(
            (target for target in links[form] if target in rank),
            key=lambda target: (links[form][target], rank[target]),
        )[:2]
        if targets:
            forms[form] = targets
    return headwords, forms


def render(headwords, forms, dump_date):
    notice = (
        "# coqui-dictionary 1\n"
        "# Spanish to English word meanings. CC BY-SA 4.0: https://creativecommons.org/licenses/by-sa/4.0/\n"
        "# Meanings from English Wiktionary (https://en.wiktionary.org), by its contributors, shortened by Coquí.\n"
        f"# Extracted with wiktextract (https://kaikki.org), dump {dump_date}. "
        "Word order: FrequencyWords (OpenSubtitles 2018), CC BY-SA 4.0.\n"
    ).encode("utf-8")
    rows = "".join(
        f"L\t{word}\t{'; '.join(senses)}\n" for word, senses in headwords.items()
    ) + "".join(f"F\t{word}\t{'|'.join(targets)}\n" for word, targets in forms.items())
    body = rows.encode("utf-8")

    counts = f"# headwords {len(headwords)} forms {len(forms)}\n".encode("utf-8")
    # The decimal byte count contributes to the size it reports.
    base_size = len(notice) + len(counts) + len(body)
    size = base_size
    while True:
        size_line = f"# bytes {size}\n".encode("utf-8")
        actual = base_size + len(size_line)
        if actual == size:
            return notice + counts + size_line + body
        size = actual


def validate(headwords, forms, data):
    for word, (prefix, expected) in CORE_LOOKUPS.items():
        targets = tuple(forms.get(word, ()))
        # These two preterite analyses have equal standing.
        comparable = tuple(sorted(targets)) if word == "fue" else targets
        if comparable != expected:
            raise ValueError(f"{word} must point to {expected!r}; found {targets!r}")
        first = word if word in headwords or not targets else targets[0]
        if not re.match(prefix, next(iter(headwords.get(first, ())), ""), re.IGNORECASE):
            raise ValueError(f"{word} must start with a meaning matching {prefix!r}")
        for target in targets:
            if (target_prefix := CORE_TARGET_GLOSSES.get(target)) and not re.match(
                target_prefix, next(iter(headwords.get(target, ())), ""), re.IGNORECASE
            ):
                raise ValueError(f"{word} points to {target} without its core meaning")
    if len(headwords["y"]) != len(set(headwords["y"])):
        raise ValueError("y must have a meaning without repeated senses")
    for word, senses in headwords.items():
        if any(FORBIDDEN_MEANING.search(sense) for sense in senses):
            raise ValueError(f"{word} has a meaning containing a forbidden letter phrase")
    if len(headwords) > MAX_HEADWORDS:
        raise ValueError(f"{len(headwords)} headwords exceed the {MAX_HEADWORDS} headword limit")
    if len(data) > MAX_BYTES:
        raise ValueError(f"{len(data)} bytes exceed the {MAX_BYTES} byte limit")


def generate(wiktionary, frequency, out, headword_limit=MAX_HEADWORDS):
    headwords, forms = build_rows(wiktionary, frequency, headword_limit)
    dump_date = json.loads(SOURCES.read_text(encoding="utf-8"))["wiktionary"]["date"]
    data = render(headwords, forms, dump_date)
    validate(headwords, forms, data)

    out.parent.mkdir(parents=True, exist_ok=True)
    temporary = tempfile.NamedTemporaryFile(dir=out.parent, delete=False)
    path = Path(temporary.name)
    try:
        with temporary:
            temporary.write(data)
        path.replace(out)
    finally:
        path.unlink(missing_ok=True)
    return len(headwords), len(forms), len(data)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--wiktionary", required=True, type=Path, help="raw Wiktextract JSONL gzip")
    parser.add_argument("--frequency", required=True, type=Path, help="FrequencyWords text file")
    parser.add_argument("--out", required=True, type=Path, help="destination TSV file")
    args = parser.parse_args()
    try:
        headwords, forms, size = generate(args.wiktionary, args.frequency, args.out)
    except (OSError, EOFError, ValueError) as error:
        print(f"Dictionary build failed: {error}", file=sys.stderr)
        return 1
    print(f"{headwords} headwords, {forms} forms, {size} bytes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
