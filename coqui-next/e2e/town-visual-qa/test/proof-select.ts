// Pure parsing of the debug filters. COQUI_PROOF_ONLY narrows scenarios, modes, profiles and rooms;
// COQUI_PROOF_CASES narrows the S6 cases. Either one makes the run `narrowed` (never evidence).
export interface Selection<M extends string, P extends string, R extends string> {
  readonly narrowed: boolean;
  readonly scenarios: readonly string[];
  readonly modes: readonly M[];
  readonly profiles: readonly P[];
  readonly rooms: readonly R[];
  readonly cases: readonly string[] | null;
  /** Tokens that name no scenario, mode, profile or room (a typo must not silently widen the run). */
  readonly unknown: readonly string[];
  /** Case ids that name no S6 case (a typo must not leave an empty run that exits 0). */
  readonly unknownCases: readonly string[];
}

const split = (value: string | undefined) => (value ?? '').split(',').map((token) => token.trim()).filter(Boolean);

export function parseSelection<M extends string, P extends string, R extends string>(
  only: string | undefined, cases: string | undefined,
  all: { scenarios: readonly string[]; modes: readonly M[]; profiles: readonly P[]; rooms: readonly R[]; cases: readonly string[] },
): Selection<M, P, R> {
  const tokens = new Set(split(only));
  const caseList = split(cases);
  const pickFrom = <T extends string>(list: readonly T[]) => {
    const chosen = list.filter((entry) => tokens.has(entry));
    return chosen.length ? chosen : list;
  };
  return {
    narrowed: tokens.size > 0 || caseList.length > 0,
    scenarios: pickFrom(all.scenarios), modes: pickFrom(all.modes), profiles: pickFrom(all.profiles), rooms: pickFrom(all.rooms),
    cases: caseList.length ? caseList : null,
    unknownCases: caseList.filter((id) => !all.cases.includes(id)),
    unknown: [...tokens].filter((token) => ![...all.scenarios, ...all.modes, ...all.profiles, ...all.rooms].some((known) => known === token)),
  };
}
