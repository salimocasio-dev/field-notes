// These Natural modules are pinned by the workspace. The top-level entry point also
// loads its storage adapters and reads .env, neither of which the offline linter needs.
import tokenizerModule from "natural/lib/natural/tokenizers/regexp_tokenizer.js";
import stemmer from "natural/lib/natural/stemmers/porter_stemmer_es.js";
import { formatQuestPath, QuestInputError } from "./quest-input.mjs";

const tokenizer = new tokenizerModule.RegexpTokenizer({ pattern: /\p{L}[\p{L}\p{M}]*/gu, gaps: false });
const normalize = (text) => text.toLowerCase().normalize("NFC");
const repeatThreshold = 0.8;

/** Index the best FrequencyWords-derived lemma rank for each exact spelling. */
export function readLexicon({ file, text }) {
  const lemmas = new Map();
  const forms = new Map();
  text.split(/\r\n|\r|\n/u).forEach((row, i) => {
    if (!row.trim() || row.startsWith("#")) return;
    const [kind, spelling, value, extra] = row.split("\t");
    if (extra !== undefined || !spelling?.trim() || !value?.trim() || !["L", "F"].includes(kind)) {
      throw new QuestInputError(file, "Expected a dictionary lemma or form TSV row.", i + 1);
    }
    const token = normalize(spelling);
    const index = kind === "L" ? lemmas : forms;
    if (index.has(token)) throw new QuestInputError(file, "Duplicate dictionary " + kind + " row.", i + 1);
    index.set(token, kind === "L" ? { lemma: token, rank: lemmas.size + 1 } : { targets: value.split("|"), line: i + 1 });
  });
  if (!lemmas.size) throw new QuestInputError(file, "The dictionary has no lemma rows.");

  const lexicon = new Map(lemmas);
  for (const [form, { targets, line }] of forms) {
    let best = lexicon.get(form);
    for (const target of targets) {
      const entry = lemmas.get(normalize(target));
      if (!entry) throw new QuestInputError(file, "Unknown dictionary lemma " + JSON.stringify(target) + ".", line);
      if (!best || entry.rank < best.rank) best = entry;
    }
    lexicon.set(form, best);
  }
  return lexicon;
}

function stemmedBigrams(tokens) {
  const stems = tokens.map((token) => stemmer.stem(token));
  return new Set(stems.slice(1).map((stem, i) => stems[i] + " " + stem));
}

function jaccard(left, right) {
  const intersection = left.intersection(right).size;
  return intersection / (left.size + right.size - intersection || 1);
}

export function lintQuestLanguage(lines, questDoc, lexicon, maxLemmaRank, diagnostics) {
  const previousNpcLines = [];
  for (const { line, path } of lines) {
    const textPath = [...path, "text"];
    const tokens = tokenizer.tokenize(normalize(line.text)) ?? [];
    for (const token of new Set(tokens)) {
      const entry = lexicon.get(token);
      if (!entry) {
        diagnostics.push(questDoc.diagnostic(textPath, "quest.glossary",
          "No dictionary lemma or form for " + JSON.stringify(token) + "."));
      } else if (entry.rank > maxLemmaRank) {
        diagnostics.push(questDoc.diagnostic(textPath, "quest.frequency",
          JSON.stringify(token) + " resolves to " + JSON.stringify(entry.lemma)
          + " at lemma rank " + entry.rank + " (maximum " + maxLemmaRank + ")."));
      }
    }

    if (line.speakerId === null || tokens.length === 0) continue;
    const normalized = tokens.join(" ");
    const bigrams = stemmedBigrams(tokens);
    for (const previous of previousNpcLines) {
      const exact = normalized === previous.normalized;
      const similarity = exact ? 1 : jaccard(bigrams, previous.bigrams);
      if (similarity < repeatThreshold) continue;
      const earlier = questDoc.diagnostic(previous.path, "", "");
      const location = earlier.file + ":" + earlier.line + " " + formatQuestPath(previous.path);
      const reason = exact ? "Duplicates NPC dialogue" : "Stemmed bigram Jaccard " + similarity.toFixed(3);
      diagnostics.push(questDoc.diagnostic(textPath, "quest.repetition", reason + " against " + location + "."));
      break;
    }
    previousNpcLines.push({ normalized, bigrams, path: textPath });
  }
}
