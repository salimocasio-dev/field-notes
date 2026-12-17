import { NocheNextButton, NocheOutlineButton } from '@coqui/ui';
import { wording } from './wording';

export function NextButton({ onPress }: { readonly onPress: () => void }) {
  return <NocheNextButton label={wording.next} onPress={onPress} />;
}

/** "Can't speak now" stands where Next will: a skip, never a right answer. */
export function SkipSpeaking({ onPress }: { readonly onPress: () => void }) {
  return <NocheOutlineButton label={wording.cantSpeak} expand={false} onPress={onPress} />;
}
