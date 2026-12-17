import { useEffect, useState } from 'react';
import { Outline, Primary } from './components.tsx';
import { assessmentTiming, fatalSpeechErrors, unlockAudio } from './media.ts';
import { useMedia, type MediaServices } from './use-media.ts';
import { copy } from './wording.ts';

export function SoundGate({ services, clip, speaking, ready, unlock }: {
  readonly services: MediaServices; readonly clip: string | undefined; readonly speaking: boolean;
  readonly ready: () => void; readonly unlock: Promise<boolean> | undefined;
}) {
  const media = useMedia(services);
  const [retry, setRetry] = useState<Promise<boolean>>();
  const [failed, setFailed] = useState(false);
  const player = services.clipPlayer;
  const unlocked = retry ?? unlock;
  useEffect(() => {
    const turn = media.begin(() => true);
    void (async () => {
      if (!await (unlocked ?? unlockAudio(player))) {
        if (turn.live()) setFailed(true);
        return;
      }
      while (turn.live()) {
        const played = clip?.trim() ? await turn.play([clip]) : 'unavailable';
        if (!turn.live()) return;
        if (played !== 'played') {
          try { player.tone(440, { dur: 0.25 }); }
          catch { setFailed(true); return; }
        }
        if (!await turn.wait(assessmentTiming.soundGap)) return;
      }
    })();
    return media.stop;
  }, [clip, player, unlocked]);

  return (
    <section className="check-card">
      <h2>{copy.soundTest}</h2>
      <p>{copy.soundBody}</p>
      {failed ? <>
        <p role="status">{copy.audioFailed}</p>
        <Outline label={copy.audioRetry} onPress={() => {
          setFailed(false);
          setRetry(unlockAudio(player));
        }} />
      </> : null}
      <Primary label={speaking ? copy.soundContinue : copy.soundStart} onPress={() => {
        media.stop();
        ready();
      }} />
    </section>
  );
}

export function MicGate({ services, locale, ready }: {
  readonly services: MediaServices; readonly locale: string; readonly ready: () => void;
}) {
  const media = useMedia(services);
  const [status, setStatus] = useState<'idle' | 'checking' | 'listening' | 'heard' | 'silent' | 'failed'>('idle');
  function testMic() {
    const turn = media.begin(() => true);
    setStatus('checking');
    void (async () => {
      const available = await services.speechListener.available().catch(() => false);
      if (!turn.live()) return;
      if (!available) { setStatus('failed'); return; }
      setStatus('listening');
      const result = await turn.listen(locale, assessmentTiming.micTest);
      if (!turn.live()) return;
      if (result?.error != null && fatalSpeechErrors.has(result.error)) setStatus('failed');
      else setStatus((result?.alternatives[0]?.trim() ?? '') === '' ? 'silent' : 'heard');
    })();
  }
  return (
    <section className="check-card">
      <h2>{copy.micTest}</h2>
      <p>{copy.micBody}</p>
      <div role="status">{{
        idle: '', checking: copy.checkingMic, listening: copy.micListening,
        heard: copy.micHeard, silent: copy.noSpeech, failed: copy.micUnavailable,
      }[status]}</div>
      <Outline label={status === 'silent' || status === 'failed' ? copy.retryMic : copy.testMic}
        onPress={status === 'checking' || status === 'listening' ? undefined : testMic} />
      <Primary label={copy.startSpeaking} onPress={status === 'heard' ? ready : undefined} />
    </section>
  );
}
