export function questFixture() {
  return {
    questId: "fetchCup",
    startRoomId: "kitchen",
    prerequisites: ["aFirstVisit"],
    steps: [
      {
        stepId: "ask",
        hudPrompt: "Talk to Mama",
        targetRoomId: "kitchen",
        targetEntityId: "mama",
        preconditions: [{ kind: "flag", flag: "started", value: false }],
        trigger: { kind: "talkTo", npcId: "mama" },
        effects: [{ kind: "teachVocab", vocabId: "llave" }],
        onExitRoomBehavior: "keepActive",
        lines: [
          { speakerId: "mama", text: "Toma la taza.", audioClipId: "takeCup", vocabIds: ["taza"] },
          { speakerId: null, text: "Gracias.", audioClipId: null, vocabIds: [] },
        ],
      },
      {
        stepId: "arrive",
        hudPrompt: "Go to the porch",
        targetRoomId: "porch",
        targetEntityId: "papa",
        preconditions: [],
        trigger: { kind: "enterRoom", roomId: "porch" },
        effects: [],
        onExitRoomBehavior: "resetStep",
        lines: [{ speakerId: "papa", text: "Aquí está la llave.", audioClipId: "findKey", vocabIds: ["llave"] }],
      },
    ],
  };
}

export function manifestFixture() {
  return {
    rooms: ["kitchen", "porch"],
    npcs: ["mama", "papa"],
    props: [],
    doors: [],
    audioClips: ["takeCup", "findKey"],
    vocab: ["taza", "llave"],
  };
}

export function audioFixture() {
  return {
    schemaVersion: 1,
    clips: {
      takeCup: { text: "Toma la taza.", speakerId: "mama", recordedVoice: "voice-a", metadata: { wave: 1 } },
      findKey: { text: "Aquí está la llave.", speakerId: "papa", metadata: { recorded: true } },
    },
  };
}
