import { useEffect, useState } from 'react';
import { PinnedLinkFooter, ScrollFooterLayout } from './chrome.tsx';
import { AudioBars, BulletLine, Card, Outline, tx } from './components.tsx';
import { assessmentTiming, fatalSpeechErrors, unlockAudio } from './media.ts';
import { useMedia, type MediaServices } from './use-media.ts';
import { copy, examCopy } from './wording.ts';

/** The sound test of the listening paper, and the first half of the speaking test: a sample that repeats. */
export function SoundGate({ services, clip, speaking, ready, unlock, leave }: {
  readonly services: MediaServices; readonly clip: string | undefined; readonly speaking: boolean;
  readonly ready: () => void; readonly unlock: Promise<boolean> | undefined; readonly leave: () => void;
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
        // The speaking test plays the sample once, then goes on to listen for the learner.
        if (speaking) { ready(); return; }
        if (!await turn.wait(assessmentTiming.soundGap)) return;
      }
    })();
    return media.stop;
  }, [clip, player, unlocked]);

  const proceed = () => { media.stop(); ready(); };
  return (
    <ScrollFooterLayout padding={[24, 16, 16]} start
      footer={<PinnedLinkFooter primaryLabel={speaking ? copy.continueSpeaking : copy.canHearStart} onPrimary={proceed}
        quietLabel={speaking ? copy.leaveForNow : copy.cantHearLeave} onQuiet={() => { media.stop(); leave(); }} />}>
      <h2 className={tx('placeTitle')}>{speaking ? copy.speakingMicTestTitle : copy.soundTest}</h2>
      <p className={tx('lessonPrompt', 'check-gap-14')}>{speaking ? copy.speakingMicTestBodyPlaying : copy.soundTestBody}</p>
      <Card className="check-status-card">
        <div className="check-status-card__row">
          <AudioBars active={!failed} />
          <p className={tx('primarySmall')} role="status">{failed ? copy.audioFailedTitle : speaking ? copy.speakingTestStatusPlaying : copy.sampleAudioPlaying}</p>
        </div>
        <p className={tx('bodySmall', 'check-label-text')}>{failed ? copy.audioFailedSub : speaking ? copy.notScored : copy.sampleRepeats}</p>
        {failed ? <Outline label={copy.audioTryAgain} expand={false} onPress={() => { setFailed(false); setRetry(unlockAudio(player)); }} /> : null}
      </Card>
      <div className="check-bullets">
        {(speaking ? copy.speakingTestBullets : copy.soundTestBullets).map((line) => <BulletLine key={line}>{line}</BulletLine>)}
      </div>
    </ScrollFooterLayout>
  );
}

type MicStatus = 'checking' | 'listening' | 'heard' | 'silent' | 'failed';

/** The microphone half of the speaking test. It starts listening by itself. */
export function MicGate({ services, locale, ready, leave, exam }: {
  readonly services: MediaServices; readonly locale: string; readonly ready: () => void; readonly leave: () => void;
  readonly exam: boolean;
}) {
  const media = useMedia(services);
  const [status, setStatus] = useState<MicStatus>('checking');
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
  useEffect(() => {
    let active = true;
    queueMicrotask(() => { if (active) testMic(); });
    return () => { active = false; media.stop(); };
  }, []);

  if (status === 'failed') {
    return (
      <ScrollFooterLayout padding={[40, 16, 16]} start
        footer={<PinnedLinkFooter primaryLabel={copy.checkMicAgain} onPrimary={testMic}
          quietLabel={exam ? examCopy.backToExamPage : copy.backToLevelCheck} onQuiet={leave} />}>
        <h2 className={tx('placeTitle')}>{exam ? examCopy.micNeededTitle : copy.micNeededTitle}</h2>
        <p className={tx('lessonPrompt', 'check-gap-14')}>{exam ? examCopy.micNeededBody : copy.micNeededBody}</p>
      </ScrollFooterLayout>
    );
  }
  const body = status === 'heard' ? copy.speakingMicTestBodyHeard : status === 'silent' ? copy.speakingMicTestBodyNothing
    : copy.speakingMicTestBodyListening;
  const line = status === 'heard' ? copy.speakingTestStatusHeard : status === 'silent' ? copy.speakingTestStatusNothing
    : status === 'checking' ? copy.checkingMicrophone : copy.speakingTestStatusListening;
  const primary = status === 'heard' ? (exam ? copy.continueLabel : copy.startSpeaking)
    : status === 'silent' ? copy.recordTestAgain : exam ? copy.speakingTestStatusListening : copy.finishRecording;
  return (
    <ScrollFooterLayout padding={[24, 16, 16]} start
      footer={<PinnedLinkFooter primaryLabel={primary}
        onPrimary={status === 'heard' ? () => { media.stop(); ready(); } : status === 'silent' ? testMic : undefined}
        quietLabel={status === 'heard' ? copy.recordTestAgain : exam && status === 'silent' ? examCopy.backToExamPage : copy.leaveForNow}
        onQuiet={status === 'heard' ? testMic : () => { media.stop(); leave(); }} />}>
      <h2 className={tx('placeTitle')}>{copy.speakingMicTestTitle}</h2>
      <p className={tx('lessonPrompt', 'check-gap-14')}>{body}</p>
      <Card className="check-status-card">
        <div className="check-status-card__row">
          <AudioBars active={status === 'listening'} />
          <p className={tx('primarySmall')} role="status">{line}</p>
        </div>
        {exam ? null : <p className={tx('bodySmall', 'check-label-text')}>{copy.notScored}</p>}
      </Card>
      {exam ? null : (
        <div className="check-bullets">
          {copy.speakingTestBullets.map((text) => <BulletLine key={text}>{text}</BulletLine>)}
        </div>
      )}
    </ScrollFooterLayout>
  );
}
