import { Buffer } from 'node:buffer';
import { displayDouble, PlanError } from './json.ts';
import { day1 } from './plan.ts';
import type { ClipSpec, Plan } from './plan.ts';

const cap = 1;
const maxOutputTokens = 1024;
const audioTokensPerSecond = 25;

interface Price {
  readonly inputPerM: number;
  readonly outputPerM: number;
}

const standard2026: Price = { inputPerM: 0.5, outputPerM: 9 };
const standard2027: Price = { inputPerM: 1, outputPerM: 18 };
const batch2026: Price = { inputPerM: 0.25, outputPerM: 4.5 };
const batch2027: Price = standard2026;

function estimatedUsd(clips: readonly ClipSpec[], price: Price): number {
  return clips.reduce((total, clip) => total + (
    clip.inputTokens * price.inputPerM / 1e6 +
    clip.seconds * audioTokensPerSecond * price.outputPerM / 1e6
  ), 0);
}

// This measures the Dart recorder's serialized input for the cost bound.
// The result is a byte count used only in the printed estimate.
function requestBytes(clip: ClipSpec, voiceName: string): number {
  return Buffer.byteLength(JSON.stringify({
    contents: [{ role: 'user', parts: [{ text: clip.text, speechMetadata: { style: clip.style } }] }],
    generationConfig: {
      maxOutputTokens, responseModalities: ['AUDIO'],
      speechConfig: { voiceConfig: { prebuiltVoiceConfig: { voiceName } } },
    },
  }));
}

function worstCaseUsd(bytes: number, price: Price): number {
  return bytes * price.inputPerM / 1e6 + maxOutputTokens * price.outputPerM / 1e6;
}

function usd(value: number): string {
  return '$' + value.toFixed(4);
}

function batchEstimate(value: unknown): string {
  if (value == null) return usd(0);
  if (typeof value !== 'number') throw new PlanError('Wave 1 batch estimate must be a number');
  return usd(value);
}

export function describePlan(plan: Plan, packArg: string): string {
  const { clips, retakeBuffer: buffer, speakerName, silentRuleIds } = plan;
  const taps = clips.filter((clip) => clip.source === 'wordTap').length;
  const s = day1;
  const lines = [
    `Town audio plan: slice ${s.id} (${s.buildingId}, ${s.timeBlock}, speaker ${s.speakerId}, level ${s.level})`,
    `pack: ${packArg} (${plan.dialect}, model ${plan.model})`,
    `rooms: ${s.rooms.join(', ')}`,
    `events: ${[...s.events].sort().join(', ')}`, '',
    `clips: ${String(clips.length)} (${String(taps)} word taps, ${String(clips.length - taps)} lines from ${speakerName})`,
    `seconds: ${clips.reduce((total, clip) => total + clip.seconds, 0).toFixed(2)}`,
    'voices:',
  ];
  const byVoice = new Map<string, { clip: ClipSpec; count: number }>();
  for (const clip of clips) {
    byVoice.set(clip.voiceId, { clip, count: (byVoice.get(clip.voiceId)?.count ?? 0) + 1 });
  }
  for (const slot of [...byVoice.keys()].sort()) {
    const entry = byVoice.get(slot);
    if (entry === undefined) continue;
    const { clip: { voice, castSpeed }, count } = entry;
    const suffix = castSpeed === undefined
      ? (voice === null ? '' : ` | ${voice}`)
      : ` | ${voice ?? 'unassigned'} | ${castSpeed.name} (${castSpeed.displayMultiplier}x)`;
    lines.push(`  ${slot}: ${String(count)}${suffix}`);
  }
  const std26 = estimatedUsd(clips, standard2026);
  const std27 = estimatedUsd(clips, standard2027);
  const w1 = plan.manifestWave1;
  const silent = silentRuleIds.length === 0 ? '' : `: ${silentRuleIds.join(', ')}`;
  lines.push(
    '', 'id | voice | seconds | text',
    ...clips.map((clip) => `${clip.id} | ${clip.voiceId} | ${clip.seconds.toFixed(2)} | ${clip.text}`), '',
    `${String(silentRuleIds.length)} of ${speakerName}'s matching lines have no clip yet (rendered from a template); they stay silent${silent}`, '',
    `Cost (page 31 section 6.1; ${String(audioTokensPerSecond)} audio tokens per second; the manifest tok is the input tokens of a clip)`,
    `The recorder uses synchronous generateContent, billed at the Standard price (retake buffer x${displayDouble(buffer)}):`,
    `  2026: ${usd(std26)}  with retake buffer ${usd(std26 * buffer)}`,
    `  2027: ${usd(std27)}  with retake buffer ${usd(std27 * buffer)}`,
    'Batch price, for comparison only (this tool does not use it): ' +
      `2026 ${usd(estimatedUsd(clips, batch2026))}, 2027 ${usd(estimatedUsd(clips, batch2027))}`,
    `The manifest's estimate for the whole of Wave 1 (batch): 2026 ${batchEstimate(w1['batchUsd2026'])}, ` +
      `with buffer ${batchEstimate(w1['batchWithRetakeBufferUsd2026'])}`,
  );
  let largest = 0;
  for (const clip of clips) {
    if (!plan.hasCastRegistry || clip.voice !== null) {
      largest = Math.max(largest, requestBytes(clip, clip.voice ?? 'voice_000000000000'));
    }
  }
  if (largest > 0) {
    lines.push(
      `Per-call output limit: ${String(maxOutputTokens)} tokens (about ${String(Math.trunc(maxOutputTokens / audioTokensPerSecond))} seconds of audio). ` +
        `Most one call can cost (largest request of the slice, ${String(largest)} bytes):`,
      `  2026: ${usd(worstCaseUsd(largest, standard2026))}  2027: ${usd(worstCaseUsd(largest, standard2027))}`,
      'Before every call (retries too) the run stops if the ledger total plus that would pass the cap.',
    );
  }
  lines.push('', `Cap: ${usd(cap)} (Salim, Dec 3, 2026, for the whole of Wave 1)`);
  for (const [year, estimate] of [[2026, std26], [2027, std27]] as const) {
    const cost = estimate * buffer;
    lines.push(`  ${String(year)}: ${usd(cost)} of ${usd(cap)}, ${cost <= cap ? 'fits' : 'DOES NOT FIT'}`);
  }
  return `${lines.join('\n')}\n`;
}
