# Wire the audio, speech and microphone plugins into the next app

## What I need

In the Capacitor host of `coqui-next`:

- `Info.plist`: `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription`.
- Register `CoquiSpeech`, `CoquiVoice` and `CoquiAudioSession` with the other plugins of
  `@coqui/platform`. `CoquiAudioSession` also installs the rule for who gets the microphone in the
  WebView.
- Use one `createAudioCoordinator()` as the only owner of clips, speech, the offline voice and the
  microphone.
- Copy the ElevenLabs worklet byte-identical from
  `coqui/packages/core/coqui_platform/assets/elevenlabs/libsamplerate.worklet.js` (with its LICENSE
  section) into the app's own served assets, at the path `libsampleratePath()` returns, so it comes
  from the app's own origin. `@coqui/platform` holds the path and the hash, not the bytes.
- Check the copy's git blob hash against `LIBSAMPLERATE_WORKLET_GIT_BLOB`.
- Exclude that minified vendored file from ESLint, through the workspace's lint config owner
  (`next-workspace`), since it cannot be linted.
- Before cutover, run `runGateCTorture` on a physical iPhone and a physical Pixel and record the
  result.

## Why

Story #1585 builds the coordinator and the plugins in `@coqui/platform`. The host belongs to another
lane, so nothing calls them yet, and no device has run them.

## What I am using meanwhile

The automated torture run on fakes, and a simulator and release compile of the plugins in a
throwaway host.

## Order and branch

Order #1585, branch `lane/next-platform/1585`.
