#!/usr/bin/env python3
"""Build Coquí's Spanish-to-English TSV from local Wiktextract and frequency files."""

import argparse
import gzip
import json
import re
import sys
import tempfile
from collections import defaultdict
from itertools import islice
from pathlib import Path

MAX_FORMS_IN_USE = 50_000
MAX_HEADWORDS = 20_000
MAX_BYTES = 3_000_000
MAX_SENSES = 3
MAX_MEANING_LENGTH = 80

DROPPED_POS = {"name", "symbol", "character", "letter", "prefix", "suffix"}
DROPPED_TAGS = {
    "obsolete", "archaic", "dated", "rare", "vulgar", "offensive", "derogatory", "slur",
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
    r"^greek letter\b|\bletter \S+ in the spanish spelling alphabet",
    re.IGNORECASE,
)
FORBIDDEN_MEANING = re.compile(r"script letter|greek letter|spelling alphabet", re.IGNORECASE)
APOCOPIC_SEPARATOR = re.compile(r"[,;] ")
SOURCES = Path(__file__).with_name("dictionary_sources.json")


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


def form_meaning(gloss, tags):
    _, separator, meaning = gloss.partition(": ")
    if separator:
        return meaning.strip()
    if "apocopic" in tags:
        parts = APOCOPIC_SEPARATOR.split(gloss, maxsplit=1)
        if len(parts) == 2:
            return parts[1].strip()
    return ""


def read_wiktionary(path, counts):
    senses_by_word = {}
    candidates = defaultdict(set)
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
            if word is None or word != spelling:
                continue

            entry_tags = read_tags(entry)
            has_letter = has_meaning = False
            for sense in entry.get("senses", ()):
                tags = entry_tags | read_tags(sense)
                glosses = sense.get("glosses")
                gloss = FIELD_BREAK.sub(" ", glosses[-1]).strip() if glosses else ""
                if is_letter_sense(sense, tags, gloss):
                    has_letter = True
                    continue
                if not gloss or tags & DROPPED_TAGS:
                    continue

                references = (sense.get("form_of") or []) + (sense.get("alt_of") or [])
                if references:
                    if word in counts:
                        for reference in references:
                            target = word_key(reference.get("word"))
                            if target is not None and target != word:
                                candidates[word].add((target, pos))
                    gloss = form_meaning(gloss, tags)
                    if not gloss:
                        continue

                has_meaning = True
                if tags & NEAR_REGIONS:
                    region = 0
                elif tags & OTHER_REGIONS:
                    region = 2
                else:
                    region = 1
                group = senses_by_word.setdefault(word, ([], [], []))[region]
                if len(group) < MAX_SENSES and gloss not in group:
                    group.append(gloss)

            if has_letter or has_meaning:
                # Entry-level inventories can distinguish readings in separate entries.
                # A shared inventory within one entry supports both readings.
                listed_forms = {
                    form for record in entry.get("forms") or ()
                    if (form := word_key(record.get("form"))) in counts
                }
                if has_letter:
                    letter_forms[word, pos].update(listed_forms)
                if has_meaning:
                    lexical_forms[word, pos].update(listed_forms)

    links = defaultdict(set)
    for form, targets in candidates.items():
        for target, pos in targets:
            key = (target, pos)
            if key in letter_forms and (
                key not in lexical_forms
                or (form in letter_forms[key] and form not in lexical_forms[key])
            ):
                continue
            links[form].add(target)
    return senses_by_word, links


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
    senses, links = read_wiktionary(wiktionary, counts)
    use = {word: counts.get(word, 0) for word in senses}
    for form, targets in links.items():
        for target in targets:
            if target in use:
                use[target] += counts[form]

    kept = sorted(use, key=lambda word: (-use[word], word))[:headword_limit]
    headwords = {
        word: shorten([gloss for group in senses[word] for gloss in group])
        for word in kept
    }
    rank = {word: index for index, word in enumerate(kept)}
    forms = {}
    for form in sorted(links, key=lambda word: (-counts[word], word)):
        targets = sorted(links[form].intersection(rank), key=rank.__getitem__)[:2]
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
    if "dog" not in "; ".join(headwords.get("perro", ())).lower():
        raise ValueError("perro must have a meaning containing 'dog'")
    if "tener" not in forms.get("tengo", ()):
        raise ValueError("tengo must point to tener")
    if set(forms.get("fue", ())) != {"ir", "ser"}:
        raise ValueError("fue must point to ir and ser")
    if "guagua" in headwords and "bus" not in headwords["guagua"][0].lower():
        raise ValueError("guagua must start with a sense containing 'bus'")
    for word, start in (("de", "of"), ("a", "to")):
        if not re.match(rf"{start}\b", "; ".join(headwords.get(word, ())), re.IGNORECASE):
            raise ValueError(f"{word} must start with '{start}'")
    for word, meaning in (("mi", "my"), ("me", "me"), ("casa", "house")):
        if not re.search(rf"\b{meaning}\b", "; ".join(headwords.get(word, ())), re.IGNORECASE):
            raise ValueError(f"{word} must have a meaning containing '{meaning}'")
    if forms.get("es") != ["ser"]:
        raise ValueError("es must point to ser only")
    if not (y_senses := headwords.get("y")) or len(y_senses) != len(set(y_senses)):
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
