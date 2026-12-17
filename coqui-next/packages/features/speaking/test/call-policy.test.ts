import { SPANISH_CALL_AGENT_ID } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import {
  CALL_TEXTS,
  clampWordList,
  DANNY_AGENT_ID,
  DANNY_DEFAULT_ALLOWED_ORIGINS,
  DANNY_RATE_LIMITS,
  FORBIDDEN_CALL_OVERRIDE_KEYS,
  isOriginAllowedForCall,
  maxCallDurationSeconds,
  softCallDurationSeconds,
  SPEAK_WORDING,
} from '../src/index.ts';

describe('Danny call policy & guardrails', () => {
  it('preserves Danny agent ID, allowlist, and rate-limit constants', () => {
    expect(DANNY_AGENT_ID).toBe(SPANISH_CALL_AGENT_ID);
    expect(DANNY_AGENT_ID).toBe('agent_3301m795q3xtfpx8c99zc0s870vm');
    expect(DANNY_DEFAULT_ALLOWED_ORIGINS).toEqual(['https://salimocasio-dev.github.io']);
    expect(DANNY_RATE_LIMITS).toEqual({
      maxCallsPerUserPerUtcDay: 3,
      maxConcurrentPerUser: 1,
      globalDailyBreaker: 12,
      elevenLabsDailyCap: 15,
      elevenLabsConcurrentCap: 2,
      hardCallCapSeconds: 420,
      softCallCapSeconds: 360,
      relayGraceSeconds: 15,
      maxWordsPerList: 80,
      maxWordsUtf8Bytes: 1200,
    });
    expect(FORBIDDEN_CALL_OVERRIDE_KEYS).toContain('conversation_config_override');
    expect(FORBIDDEN_CALL_OVERRIDE_KEYS).toContain('custom_llm_extra_body');
    expect(FORBIDDEN_CALL_OVERRIDE_KEYS).toContain('agentId');
  });

  it('enforces strict origin matching without wildcards or credential bypasses', () => {
    expect(isOriginAllowedForCall('https://salimocasio-dev.github.io')).toBe(true);
    expect(isOriginAllowedForCall('https://salimocasio-dev.github.io:443')).toBe(true);
    expect(isOriginAllowedForCall('HTTPS://SALIMOCASIO-DEV.GITHUB.IO')).toBe(true);

    expect(isOriginAllowedForCall('http://salimocasio-dev.github.io')).toBe(false);
    expect(isOriginAllowedForCall('https://evil.example.com')).toBe(false);
    expect(isOriginAllowedForCall('https://*.github.io')).toBe(false);
    expect(isOriginAllowedForCall('https://user:pass@salimocasio-dev.github.io')).toBe(false);
    expect(isOriginAllowedForCall('https://salimocasio-dev.github.io/coqui')).toBe(false);
    expect(isOriginAllowedForCall('https://salimocasio-dev.github.io/')).toBe(false);
    expect(isOriginAllowedForCall('null')).toBe(false);
    expect(isOriginAllowedForCall('')).toBe(false);

    expect(
      isOriginAllowedForCall('http://localhost:8080', ['http://localhost:8080']),
    ).toBe(true);
    expect(
      isOriginAllowedForCall('http://localhost:80', ['http://localhost']),
    ).toBe(true);
    expect(
      isOriginAllowedForCall('http://localhost:8080', ['http://localhost']),
    ).toBe(false);
  });

  it('computes hard and soft call duration ceilings accurately', () => {
    expect(maxCallDurationSeconds(0)).toBe(180);
    expect(maxCallDurationSeconds(1)).toBe(180);
    expect(maxCallDurationSeconds(2)).toBe(240);
    expect(maxCallDurationSeconds(5)).toBe(420);
    expect(maxCallDurationSeconds(10)).toBe(420);

    expect(softCallDurationSeconds(0)).toBe(120);
    expect(softCallDurationSeconds(2)).toBe(180);
    expect(softCallDurationSeconds(5)).toBe(360);
    expect(softCallDurationSeconds(10)).toBe(360);
  });

  it('clamps dynamic variable word lists to 80 words and 1200 UTF-8 bytes', () => {
    const words = Array.from({ length: 120 }, (_, i) => `palabra${String(i + 1)}`);
    const clampedCount = clampWordList(words);
    expect(clampedCount).toHaveLength(80);
    expect(clampedCount[0]).toBe('palabra1');
    expect(clampedCount[79]).toBe('palabra80');

    const longWords = Array.from({ length: 60 }, (_, i) => `canción_${String(i)}_${'á'.repeat(20)}`);
    const clampedBytes = clampWordList(longWords);
    const totalBytes = new TextEncoder().encode(clampedBytes.join(', ')).length;
    expect(totalBytes).toBeLessThanOrEqual(1200);
    expect(clampedBytes.length).toBeLessThan(60);

    expect(clampWordList(['hola', ' hola ', '', 'agua', 'hola'])).toEqual(['hola', 'agua']);
  });

  it('keeps authored wording free of forbidden pet names and honor-system phrases', () => {
    const strings: string[] = [
      SPEAK_WORDING.comingBack,
      SPEAK_WORDING.wordsYouCanSay,
      SPEAK_WORDING.town,
      SPEAK_WORDING.speaking,
      SPEAK_WORDING.listening,
      SPEAK_WORDING.review,
      SPEAK_WORDING.nextReview,
      SPEAK_WORDING.planCardTitle,
      SPEAK_WORDING.seePlans,
      SPEAK_WORDING.minutesLeft(5),
      SPEAK_WORDING.countOf(3, 20),
      SPEAK_WORDING.opensAt(20),
      SPEAK_WORDING.afterUnlock('Danny'),
      SPEAK_WORDING.noMinutes(new Date(2026, 11, 1)),
      SPEAK_WORDING.callPartner('Danny'),
      SPEAK_WORDING.callsLaterFor('Danny'),
      SPEAK_WORDING.callsDoneToday('Danny'),
      SPEAK_WORDING.partnerBusy('Danny'),
      SPEAK_WORDING.callsNotOpenForYou('Danny'),
      SPEAK_WORDING.backToSpeak('Hablar'),
      SPEAK_WORDING.voiceTestInstruction('Spanish'),
      SPEAK_WORDING.voiceTestResult(10, 12),
      CALL_TEXTS.startCall,
      CALL_TEXTS.calling,
      CALL_TEXTS.yourTurn,
      CALL_TEXTS.oneMoment,
      CALL_TEXTS.help,
      CALL_TEXTS.done,
      CALL_TEXTS.micOff,
      CALL_TEXTS.notStarted,
      CALL_TEXTS.handshakeTimedOut,
      CALL_TEXTS.noCallWords,
      CALL_TEXTS.libraryFailed,
      CALL_TEXTS.helpNoteFor('Danny'),
    ];

    const petBan = /(?<![\p{L}\p{M}\p{N}_])(?:mi\s+amor|nene|nena|cariño)(?![\p{L}\p{M}\p{N}_])/iu;
    const honorBan = /(?<![\p{L}\p{M}\p{N}])(?:i[\s_-]+said[\s_-]+it|swipe[\s_-]+to[\s_-]+rate)(?![\p{L}\p{M}\p{N}])/iu;

    for (const line of strings) {
      expect(petBan.test(line)).toBe(false);
      expect(honorBan.test(line)).toBe(false);
    }
    expect(SPEAK_WORDING.noMinutes(new Date(2026, 11, 1))).toBe('No minutes left. More on Jan 1.');
  });
});
