import { describe, expect, it } from "vitest";
import { createFakeHost, FakeClock, FakeKeyValueStore } from "@coqui/testing";
import type { SpeechResult } from "@coqui/contracts";
import { deleteKey, playAtRate } from "@coqui/contracts";

const listenOptions = { locale: "es-PR", limitMs: 250, maxAlternatives: 1 };
const spoken: SpeechResult = {
  alternatives: ["first", "second"],
  confidence: 0.8,
  msToSound: 42,
  error: null,
};

describe("fake host", () => {
  it("isolates storage, time, scripts, logs and audio ownership across hosts", async () => {
    const first = createFakeHost();
    const second = createFakeHost();

    first.clock.set(100);
    first.clock.advance(20);
    await first.keyValueStore.write("key", "value");
    first.clipPlayer.outcomes.push("pending");
    const playback = first.clipPlayer.play("line");

    expect(first.clock.nowMs()).toBe(120);
    expect(second.clock.nowMs()).toBe(0);
    expect(second.keyValueStore.read("key")).toBeNull();
    expect(second.clipPlayer.calls).toEqual([]);
    expect(second.townStageFactory.creations).not.toBe(first.townStageFactory.creations);
    expect(second.httpFetcher.requests).not.toBe(first.httpFetcher.requests);
    expect(second.audioCoordinator.owner).toBeNull();
    await expect(second.clipPlayer.play("line")).resolves.toBe(true);
    expect(first.audioCoordinator.owner).toBe("clip");

    await first.clipPlayer.stop();
    await expect(playback).resolves.toBe(false);
    expect(first.audioCoordinator.owner).toBeNull();
  });

  it("seeds storage by value, accepts empty strings and deletes missing keys", async () => {
    const clock = new FakeClock(10);
    clock.advance(-2);
    expect(clock.nowMs()).toBe(8);

    const seed = new Map([["key", "old"]]);
    const store = new FakeKeyValueStore(seed);
    seed.set("key", "changed");
    expect(store.read("key")).toBe("old");

    await store.write("key", "");
    expect(store.read("key")).toBe("");
    await deleteKey(store, "key");
    await deleteKey(store, "missing");
    expect(store.read("key")).toBeNull();
  });
});

describe("fake audio", () => {
  it("logs clip operations, rates and options and reports ordered unique preload failures", async () => {
    const { clipPlayer } = createFakeHost();
    clipPlayer.missingClips.add("a").add("b");
    await clipPlayer.unlock();
    await expect(clipPlayer.preload(new Set(["b", "ok", "a"]))).resolves.toEqual(["b", "a"]);
    await expect(clipPlayer.preload(["b", "b", "a", "b"])).resolves.toEqual(["b", "a"]);
    await expect(clipPlayer.play("a")).resolves.toBe(false);
    clipPlayer.muted = true;
    await expect(clipPlayer.play("ok")).resolves.toBe(false);
    clipPlayer.muted = false;
    clipPlayer.outcomes.push(false);
    await expect(playAtRate(clipPlayer, "ok", { rate: 0.7, limitMs: 200 })).resolves.toBe(false);
    await expect(clipPlayer.play("ok", 150)).resolves.toBe(true);
    clipPlayer.tone(440, { dur: 0.2, vol: 0.3 });
    clipPlayer.noiseBurst(0.4);
    clipPlayer.loop("ambient", true);
    clipPlayer.loop("ambient", false);
    await clipPlayer.stop();

    expect(clipPlayer.calls).toMatchObject([
      { kind: "unlock" },
      { kind: "preload", clipIds: ["b", "ok", "a"] },
      { kind: "preload", clipIds: ["b", "b", "a", "b"] },
      { kind: "play", clipId: "a", options: { rate: 1, limitMs: null } },
      { kind: "play", clipId: "ok", options: { rate: 1, limitMs: null } },
      { kind: "playAtRate", clipId: "ok", options: { rate: 0.7, limitMs: 200 } },
      { kind: "play", clipId: "ok", options: { rate: 1, limitMs: 150 } },
      { kind: "tone", hz: 440, options: { dur: 0.2, vol: 0.3 } },
      { kind: "noiseBurst", vol: 0.4 },
      { kind: "loop", name: "ambient", on: true },
      { kind: "loop", name: "ambient", on: false },
      { kind: "stop" },
    ]);
  });

  it("plays pending clips by handle and invalidates handles when clips are replaced", async () => {
    const { clipPlayer, audioCoordinator } = createFakeHost();
    clipPlayer.outcomes.push("pending", "pending");
    const first = clipPlayer.play("first");
    const second = clipPlayer.playAtRate("second");
    const [firstCall, secondCall] = clipPlayer.calls;
    if (firstCall?.kind !== "play" || secondCall?.kind !== "playAtRate") {
      throw new Error("Expected both play calls");
    }

    await expect(first).resolves.toBe(false);
    firstCall.finish();
    expect(audioCoordinator.owner).toBe("clip");
    const stopping = clipPlayer.stop();
    clipPlayer.outcomes.push("pending");
    const third = clipPlayer.play("third");
    await stopping;
    await expect(second).resolves.toBe(false);
    secondCall.finish();
    expect(audioCoordinator.owner).toBe("clip");

    const thirdCall = clipPlayer.calls.at(-1);
    if (thirdCall?.kind !== "play") throw new Error("Expected third play call");
    thirdCall.finish();
    await expect(third).resolves.toBe(true);
    expect(audioCoordinator.owner).toBeNull();
  });

  it("observes speech options, scripts and separate speech-end and result signals", async () => {
    const { speechListener, audioCoordinator } = createFakeHost();
    speechListener.isAvailable = false;
    speechListener.outcomes.push(spoken, "pending");
    await expect(speechListener.available()).resolves.toBe(false);
    await expect(speechListener.listen(listenOptions).result).resolves.toMatchObject({
      error: "not-allowed",
    });

    speechListener.isAvailable = true;
    await expect(speechListener.available()).resolves.toBe(true);
    const scripted = speechListener.listen(listenOptions);
    expect(speechListener.calls[1]?.options).toEqual(listenOptions);
    await expect(scripted.speechEnd).resolves.toBeUndefined();
    await expect(scripted.result).resolves.toEqual({ ...spoken, alternatives: ["first"] });

    const pending = speechListener.listen(listenOptions);
    pending.endSpeech();
    await expect(pending.speechEnd).resolves.toBeUndefined();
    expect(audioCoordinator.owner).toBe("speech");
    pending.finish(spoken);
    await expect(pending.result).resolves.toEqual({ ...spoken, alternatives: ["first"] });
    expect(audioCoordinator.owner).toBeNull();
    expect(spoken.alternatives).toEqual(["first", "second"]);
    await expect(speechListener.listen(listenOptions).result).resolves.toMatchObject({
      error: "no-speech",
    });
  });

  it("settles explicit speech cancellation once and ignores cancel from a prior turn", async () => {
    const { speechListener, audioCoordinator } = createFakeHost();
    speechListener.outcomes.push("pending", "pending");
    const first = speechListener.listen(listenOptions);
    first.cancel();
    first.cancel();
    await expect(first.speechEnd).resolves.toBeUndefined();
    await expect(first.result).resolves.toEqual({
      alternatives: [], error: "aborted", msToSound: null, confidence: null,
    });

    const second = speechListener.listen(listenOptions);
    first.cancel();
    first.finish(spoken);
    expect(audioCoordinator.owner).toBe("speech");
    second.finish(spoken);
    await expect(second.result).resolves.toMatchObject({ alternatives: ["first"], error: null });
  });

  it("settles unsupported, blank, replaced and stopped voice calls without rejecting", async () => {
    const { phoneVoice, audioCoordinator } = createFakeHost();
    const locale = "es-PR";
    expect(phoneVoice.canSpeak(locale)).toBe(false);
    await expect(phoneVoice.speak("text", locale)).resolves.toBe(false);

    phoneVoice.supportedLocales.add(locale);
    expect(phoneVoice.canSpeak(locale)).toBe(true);
    phoneVoice.outcomes.push("pending", "pending", "pending", false);
    const replaced = phoneVoice.speak("text", locale);
    const stopped = phoneVoice.speak("next text", locale);
    await expect(replaced).resolves.toBe(false);
    phoneVoice.calls[1]?.finish();
    expect(audioCoordinator.owner).toBe("voice");
    await phoneVoice.stop();
    await expect(stopped).resolves.toBe(false);
    expect(phoneVoice.stops).toBe(1);

    const interruptedByBlank = phoneVoice.speak("third text", locale);
    await expect(phoneVoice.speak(" ", locale)).resolves.toBe(false);
    await expect(interruptedByBlank).resolves.toBe(false);
    await expect(phoneVoice.speak("scripted failure", locale)).resolves.toBe(false);
    await expect(phoneVoice.speak("success", locale)).resolves.toBe(true);
    expect(phoneVoice.calls.at(-1)).toMatchObject({ text: "success", locale });
  });

  it("hands audio across clips, speech and voice without letting stale calls stop the new owner", async () => {
    const { clipPlayer, speechListener, phoneVoice, audioCoordinator } = createFakeHost();
    const locale = "es-PR";
    clipPlayer.outcomes.push("pending", "pending");
    speechListener.outcomes.push("pending");
    phoneVoice.supportedLocales.add(locale);
    phoneVoice.outcomes.push("pending", "pending");

    const clip = clipPlayer.play("first");
    const turn = speechListener.listen(listenOptions);
    await expect(clip).resolves.toBe(false);
    const clipCall = clipPlayer.calls[0];
    if (clipCall?.kind !== "play") throw new Error("Expected first play call");
    clipCall.finish();
    await clipPlayer.stop();
    expect(audioCoordinator.owner).toBe("speech");

    const voice = phoneVoice.speak("text", locale);
    await expect(turn.speechEnd).resolves.toBeUndefined();
    await expect(turn.result).resolves.toMatchObject({ error: "aborted" });
    turn.cancel();
    turn.finish(spoken);
    await clipPlayer.stop();
    expect(audioCoordinator.owner).toBe("voice");

    const nextClip = clipPlayer.play("next");
    await expect(voice).resolves.toBe(false);
    phoneVoice.calls[0]?.finish();
    await phoneVoice.stop();
    expect(audioCoordinator.owner).toBe("clip");
    const nextClipCall = clipPlayer.calls.at(-1);
    if (nextClipCall?.kind !== "play") throw new Error("Expected next play call");
    nextClipCall.finish();
    await expect(nextClip).resolves.toBe(true);

    const nextVoice = phoneVoice.speak("final text", locale);
    phoneVoice.calls.at(-1)?.finish();
    await expect(nextVoice).resolves.toBe(true);
    expect(audioCoordinator.owner).toBeNull();
  });
});
