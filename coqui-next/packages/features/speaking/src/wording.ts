const MONTHS = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
] as const;

/** Static English UI labels and semantic wording for the Speak tab (`wording.dart`: `SpeakWording`). */
export const SPEAK_WORDING = Object.freeze({
  minutesLeft: (minutes: number): string => `${String(minutes)} min left`,
  comingBack: 'Coming back soon',
  wordsYouCanSay: 'words you can say',
  countOf: (count: number, target: number): string => `${String(count)} of ${String(target)}`,
  opensAt: (count: number): string => `You can call once you can say ${String(count)} words.`,
  afterUnlock: (name: string): string => `Then you can talk with ${name}, any time.`,
  town: 'Play in the Town',
  speaking: 'Speaking words',
  listening: 'Listening words',
  review: 'Up for review',
  nextReview: 'Up for review in your next call',
  words: (n: number): string => (n === 1 ? 'word' : 'words'),
  goTo: (title: string): string => `Go to ${title}`,
  noMinutes: (date: Date): string => {
    // JS getMonth() is 0-based (0..11), so next month's index is (date.getMonth() + 1) % 12.
    const nextMonth = MONTHS[(date.getMonth() + 1) % 12] ?? 'Jan';
    return `No minutes left. More on ${nextMonth} 1.`;
  },
  planCardTitle: 'Live calls are in Course + Calls',
  seePlans: 'See plans',
  callPartner: (partnerName: string): string => `Call ${partnerName}`,
  callingPartner: (partnerName: string): string => `Calling ${partnerName}`,
  callsLaterFor: (partnerName: string): string => `Calls with ${partnerName} open later.`,
  callsDoneToday: (partnerName: string): string =>
    `You've done your calls with ${partnerName} for today. Come back tomorrow.`,
  partnerBusy: (partnerName: string): string => `${partnerName} is busy right now. Try again later.`,
  callsNotOpenForYou: (partnerName: string): string =>
    `Calls with ${partnerName} aren't open for you right now.`,
  backToSpeak: (speakTabName: string): string => `Back to ${speakTabName}`,
  closeVoiceTest: 'Close voice test',
  voiceTestInstruction: (languageName: string): string =>
    `Tap the mic and say each ${languageName} line.`,
  voiceTestResult: (right: number, total: number): string =>
    `Heard right: ${String(right)} of ${String(total)}`,
  emptyHeard: '—',
  reviewTabLabel: 'Repaso',
  reviewFallbackLabel: 'Review',
  speakTabFallback: 'Hablar',
  diagnosticsTitle: 'Audio & call readiness',
  diagnosticsRun: 'Check audio',
  diagnosticsRunning: 'Checking audio…',
  diagnosticsTortureRun: 'Run audio loop check',
  diagnosticsSpeechLabel: 'Speech recognition',
  diagnosticsVoiceLabel: 'Offline voice',
  diagnosticsClipLabel: 'Sound playback',
  diagnosticsCallsLabel: 'Live calls',
  diagnosticsReady: 'Ready',
  diagnosticsUnavailable: 'Unavailable',
  diagnosticsMuted: 'Muted',
  diagnosticsFailed: 'Failed',
  diagnosticsDisabledBuild: 'Off on this build',
  diagnosticsPlanRequired: 'Course + Calls needed',
  diagnosticsTortureResult: (cycles: number, failures: number, maxRecoveryMs: number): string =>
    `${String(cycles)} cycles · ${String(failures)} issues · ${String(Math.round(maxRecoveryMs))} ms max recovery`,
} as const);
