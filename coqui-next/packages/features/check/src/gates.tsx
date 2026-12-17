import { useState } from 'react';
import { Outline, Primary } from './components.tsx';
import { assessmentTiming, fatalSpeechErrors, unlockAudio } from './media.ts';
import { useMedia, type MediaServices } from './use-media.ts';
import { copy } from './wording.ts';

export function SoundGate({ services, clip, speaking, ready }: {
  readonly services: MediaServices; readonly clip: string | undefined; readonly speaking: boolean; readonly ready: () => void;
}) {
  const media = useMedia(services);
  const [status, setStatus] = useState<'idle' | 'playing' | 'heard' | 'failed'>('idle');
  function sample() {
    if (clip === undefined) return;
    const turn = media.begin(() => true);
    setStatus('playing');
    const unlocked = unlockAudio(services.clipPlayer);
    void (async () => {
      const enabled = await unlocked;
      if (!turn.live()) return;
      if (!enabled) { setStatus('failed'); return; }
      do {
        const played = await turn.play([clip]);
        if (!turn.live()) return;
        if (played !== 'played') { setStatus('failed'); return; }
        setStatus('heard');
      } while (await turn.wait(assessmentTiming.soundGap));
    })();
  }
  return (
    <section className="check-card">
      <h2>{copy.soundTest}</h2>
      <p>{copy.soundBody}</p>
      <div role="status">
        {clip === undefined || status === 'failed' ? copy.audioFailed :
          status === 'playing' ? copy.samplePlaying : status === 'heard' ? copy.sampleHeard : ''}
      </div>
      <Outline label={status === 'failed' ? copy.audioRetry : copy.sample}
        onPress={clip === undefined || status === 'playing' || status === 'heard' ? undefined : sample} />
      <Primary label={speaking ? copy.soundContinue : copy.soundStart} onPress={status === 'heard' ? () => {
        media.stop();
        ready();
      } : undefined} />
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
