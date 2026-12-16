// phone_voice.dart: PhoneVoice
/** The phone's own offline voice. No member throws and no promise rejects. */
export interface PhoneVoice {
  /** Whether an offline voice for the recognition locale is known right now. */
  canSpeak(locale: string): boolean;
  /**
   * Says one text at a time, stopping an earlier one. Resolves true when said to its
   * end, false when stopped, replaced or unsayable. Callers skip it when muted.
   */
  speak(text: string, locale: string): Promise<boolean>;
  stop(): Promise<void>;
}
