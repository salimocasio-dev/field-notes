import type { PhoneVoice } from "@coqui/contracts";
import { FakeAudioCoordinator } from "./audio-coordinator.ts";

interface SpeakCall {
  readonly text: string;
  readonly locale: string;
  finish(saidToEnd?: boolean): void;
}

export class FakePhoneVoice implements PhoneVoice {
  readonly calls: SpeakCall[] = [];
  readonly supportedLocales = new Set<string>();
  readonly outcomes: (boolean | "pending")[] = [];
  stops = 0;

  constructor(private readonly audio = new FakeAudioCoordinator()) {}

  canSpeak(locale: string): boolean {
    return this.supportedLocales.has(locale);
  }

  speak(text: string, locale: string): Promise<boolean> {
    const operation = this.audio.start("voice", false);
    this.calls.push({ text, locale, finish: (saidToEnd = true) => { operation.finish(saidToEnd); } });
    const outcome = this.canSpeak(locale) && text.trim() !== ""
      ? this.outcomes.shift() ?? true
      : false;
    if (outcome !== "pending") operation.finish(outcome);
    return operation.result;
  }

  stop(): Promise<void> {
    this.stops += 1;
    this.audio.stop("voice");
    return Promise.resolve();
  }
}
