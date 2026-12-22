// Pure judgement of one page's asset coverage (no browser). `missing` (the mode has no file for an id
// the stage asked for) and `failed` (a file that did not decode) are separate counts. Procedural is the
// explicit fallback pass and is never judged here.
import type { AssetMode } from './proof-cases.ts';

export interface PageAssets {
  readonly requestedModels: readonly string[];
  readonly decodedModels: readonly string[];
  readonly missing: readonly string[];
  readonly failed: readonly string[];
  readonly notDecodedExpected: readonly string[];
  readonly notMeshopt: readonly string[];
}

export interface CoverageGap { readonly code: string; readonly message: string }
export interface Coverage {
  readonly state: 'complete' | 'incomplete' | 'not judged';
  readonly requested: number;
  readonly decoded: number;
  readonly missing: number;
  readonly failed: number;
  readonly neverDecoded: number;
  readonly gaps: readonly CoverageGap[];
}

export function judgeCoverage(assets: PageAssets, mode: AssetMode): Coverage {
  const requested = [...new Set(assets.requestedModels)];
  const decoded = new Set(assets.decodedModels);
  const neverDecoded = requested.filter((id) => !decoded.has(id) && !assets.missing.includes(id) && !assets.failed.includes(id));
  const base = { requested: requested.length, decoded: requested.filter((id) => decoded.has(id)).length, missing: assets.missing.length, failed: assets.failed.length, neverDecoded: neverDecoded.length };
  if (mode === 'procedural') return { state: 'not judged', ...base, gaps: [] };
  const gaps: CoverageGap[] = [];
  const incomplete = mode === 'starter' ? 'E_STARTER_INCOMPLETE' : 'E_ENHANCED_FALLBACK';
  // An empty expected set proves nothing: a starter inventory of unrelated files would otherwise look complete.
  if (requested.length === 0) gaps.push({ code: incomplete, message: `${mode}: the page requested no models, so nothing was proven` });
  if (assets.missing.length) gaps.push({ code: incomplete, message: `${mode}: ${String(assets.missing.length)} requested models have no file (procedural fallback): ${assets.missing.join(', ')}` });
  if (assets.failed.length) gaps.push({ code: 'E_DECODE_FAILED', message: `${mode}: ${String(assets.failed.length)} models failed to decode: ${assets.failed.join(', ')}` });
  if (neverDecoded.length) gaps.push({ code: mode === 'starter' ? 'E_STARTER_INCOMPLETE' : 'E_EXPECTED_NOT_DECODED', message: `${mode}: ${String(neverDecoded.length)} requested models never decoded: ${neverDecoded.join(', ')}` });
  if (mode === 'enhanced') {
    if (assets.notDecodedExpected.length) gaps.push({ code: 'E_EXPECTED_NOT_DECODED', message: `enhanced: expected models never decoded: ${assets.notDecodedExpected.join(', ')}` });
    if (assets.notMeshopt.length) gaps.push({ code: 'E_NOT_MESHOPT', message: `enhanced: decoded without Meshopt: ${assets.notMeshopt.join(', ')}` });
  }
  return { state: gaps.length ? 'incomplete' : 'complete', ...base, gaps };
}
