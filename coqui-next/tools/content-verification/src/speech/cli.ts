import { existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import process from 'node:process';
import { readJson, trim } from '../json.ts';
import { parseSessions, parseSuite, SpeechInputError } from './models.ts';
import { reportDestination, writeReport } from './output.ts';
import { renderChecklist, renderMarkdown } from './reporter.ts';
import { score } from './scorer.ts';

const usage = `Usage: node dist/score.mjs [options] <session.json> [...]

Options:
  --suite <path>               Suite JSON (default: suites/es_pr_gate3.json)
  --format markdown|json|both  Output format (default: markdown)
  --out-md <path>              Write Markdown scorecard to file
  --out-json <path>            Write JSON scorecard to file
  --max-false-accept <double>  Max false accept rate in 0..1 (default: 0.05)
  --min-true-accept <double>   Min true accept rate in 0..1 (default: 0.85)
  --min-confidence <double>    Min confidence gate in 0..1 (default: suite)
  --required-platforms <csv>   Required platforms or "none" (default: android,ios)
  --allow-partial-coverage     Allow partial suite coverage when issuing a GO verdict
  --print-checklist            Print live device capture checklist and exit 0
  --exit-on-fail               Exit 1 when verdict is NO-GO
  -h, --help                   Show this help message
`;

function unitDouble(value: string, flag: string): number {
  const text = trim(value);
  const number = /^[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?$/i.test(text) ? Number(text) : NaN;
  if (!Number.isFinite(number) || number < 0 || number > 1) {
    throw new SpeechInputError(`${flag} must be a finite number between 0.0 and 1.0 (got "${value}").`);
  }
  return number;
}

function input(path: string, label: string): unknown {
  if (!existsSync(path)) throw new SpeechInputError(`${label} file does not exist: ${path}`);
  return readJson(path);
}

function main(args: readonly string[]): number {
  let suitePath = fileURLToPath(new URL('../suites/es_pr_gate3.json', import.meta.url));
  let format = 'markdown';
  let outMd: string | undefined;
  let outJson: string | undefined;
  let maxFalseAcceptRate = 0.05;
  let minTrueAcceptRate = 0.85;
  let minConfidence: number | undefined;
  let requiredPlatforms = ['android', 'ios'];
  let requireFullSuiteCoverage = true;
  let checklist = false;
  let exitOnFail = false;
  const sessionPaths: string[] = [];
  const flags = args.entries();
  try {
    for (const [, flag] of flags) {
      const value = (): string => {
        const next = flags.next();
        if (next.done === true) throw new SpeechInputError(`Missing value after ${flag}.`);
        return next.value[1];
      };
      switch (flag) {
        case '-h':
        case '--help':
          process.stdout.write(usage);
          return 0;
        case '--print-checklist': checklist = true; break;
        case '--exit-on-fail': exitOnFail = true; break;
        case '--allow-partial-coverage': requireFullSuiteCoverage = false; break;
        case '--suite': suitePath = value(); break;
        case '--format':
          format = trim(value()).toLowerCase();
          if (!['markdown', 'json', 'both'].includes(format)) {
            throw new SpeechInputError('--format must be one of: markdown, json, both.');
          }
          break;
        case '--out-md': outMd = value(); break;
        case '--out-json': outJson = value(); break;
        case '--max-false-accept': maxFalseAcceptRate = unitDouble(value(), flag); break;
        case '--min-true-accept': minTrueAcceptRate = unitDouble(value(), flag); break;
        case '--min-confidence': minConfidence = unitDouble(value(), flag); break;
        case '--required-platforms': {
          const raw = trim(value()).toLowerCase();
          requiredPlatforms = raw === 'none' ? [] : raw.split(',').map(trim).filter(Boolean);
          break;
        }
        default:
          if (flag.startsWith('-')) throw new SpeechInputError(`Unknown flag "${flag}".`);
          sessionPaths.push(flag);
      }
    }

    const suite = parseSuite(input(suitePath, 'Suite'));
    if (checklist) {
      process.stdout.write(`${renderChecklist(suite)}\n`);
      return 0;
    }
    if (sessionPaths.length === 0) {
      throw new SpeechInputError('At least one <session.json> path is required (or pass --print-checklist).');
    }
    const sessions = sessionPaths.flatMap((path) => parseSessions(input(path, 'Session')));
    const card = score(suite, sessions, {
      maxFalseAcceptRate, minTrueAcceptRate, minConfidence: minConfidence ?? suite.defaultMinConfidence,
      requiredPlatforms, requireFullSuiteCoverage,
    });
    const markdown = `${renderMarkdown(card, suite)}\n`;
    const json = `${JSON.stringify(card, null, 2)}\n`;
    const mdDestination = outMd === undefined ? undefined : reportDestination(outMd);
    const jsonDestination = outJson === undefined ? undefined : reportDestination(outJson);
    if (mdDestination !== undefined) writeReport(mdDestination, markdown);
    if (jsonDestination !== undefined) writeReport(jsonDestination, json);
    if (format === 'markdown' || format === 'both') process.stdout.write(markdown);
    if (format === 'both') process.stdout.write('\n');
    if (format === 'json' || format === 'both') process.stdout.write(json);
    return exitOnFail && card.recommendation === 'no_go_switch_to_on_device' ? 1 : 0;
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    process.stderr.write(`Error: ${message}\n`);
    if (error instanceof SpeechInputError || error instanceof SyntaxError) process.stderr.write(usage);
    return 2;
  }
}

process.exitCode = main(process.argv.slice(2));
