import { FakeAudioCoordinator } from "./audio-coordinator.ts";
import { FakeClipPlayer } from "./clip-player.ts";
import { FakeHttpFetcher } from "./http-fetcher.ts";
import { FakePhoneVoice } from "./phone-voice.ts";
import { FakeClock, FakeKeyValueStore } from "./platform.ts";
import { FakeSpeechListener } from "./speech-listener.ts";
import { FakeTownStage, FakeTownStageFactory } from "./town-stage.ts";

export {
  FakeAudioCoordinator,
  FakeClipPlayer,
  FakeClock,
  FakeHttpFetcher,
  FakeKeyValueStore,
  FakePhoneVoice,
  FakeSpeechListener,
  FakeTownStage,
  FakeTownStageFactory,
};

export function createFakeHost() {
  const audioCoordinator = new FakeAudioCoordinator();
  return {
    clock: new FakeClock(),
    keyValueStore: new FakeKeyValueStore(),
    clipPlayer: new FakeClipPlayer(audioCoordinator),
    speechListener: new FakeSpeechListener(audioCoordinator),
    phoneVoice: new FakePhoneVoice(audioCoordinator),
    townStageFactory: new FakeTownStageFactory(),
    httpFetcher: new FakeHttpFetcher(),
    audioCoordinator,
  };
}

export { createQuestHarness, type QuestHarness, type QuestHarnessInput, type QuestQaCheckpoint,
  type QuestQaPortal, type QuestQaPose, type QuestSession } from './quest-session.ts';
export { playQuest, type QuestBotOptions } from './quest-bot.ts';
export { fuzzQuest, replayQuestFuzz, QUEST_FUZZ_COMMANDS, QuestFuzzFailure,
  type QuestFuzzCommand, type QuestFuzzCommandName, type QuestFuzzOptions } from './quest-fuzz.ts';
export type { QuestPoint } from './quest-navigation.ts';
