import {
  makeLanguage,
  makeSkillRecord,
  makeTownSnapshot,
  SPANISH,
  type LevelProgressStore,
  type Place,
} from "@coqui/contracts";
import { describe, expect, it } from "vitest";
import {
  activeTownMapBuildings,
  buildMeViewData,
  civilIsoDay,
  hasReadyLevelCheck,
  isCountedWord,
  jsRound,
  levelCheckActionLabel,
  levelCheckHelpText,
  readMinutesOn,
  resolveLevel,
  resolveTownPlaceProgress,
  RETIRED_TOWN_BUILDING_ID,
  townBuildingDisplayName,
} from "../src/index.ts";
import {
  FakeCourseCatalog,
  FakeProgressStore,
  FakeProgressStoreCollection,
  FakeTownEngine,
  makeBuilding,
  makeReadyCheckCatalog,
  makeTestTownPack,
  makeUnreadyCheckCatalog,
} from "./fixtures.ts";

function makePlace(id: string, n: number, stories: readonly string[] = []): Place {
  return {
    id,
    n,
    name: id,
    en: id,
    fork: null,
    stories,
    pictureStories: [],
    routines: [],
    scenes: [],
  };
}

describe("me-data & town-place-progress", () => {
  it("jsRound rounds halves up even below zero", () => {
    expect(jsRound(2.5)).toBe(3);
    expect(jsRound(2.4)).toBe(2);
    expect(jsRound(-2.5)).toBe(-2);
  });

  it("isCountedWord counts only words with etapa > 0 on any skill", () => {
    const metOnly = {
      w: "casa",
      primera: 1,
      oida: 1,
      ear: makeSkillRecord(),
      mouth: makeSkillRecord(),
      read: null,
    };
    const readProgressed = {
      w: "libro",
      primera: 1,
      oida: 0,
      ear: makeSkillRecord(),
      mouth: makeSkillRecord(),
      read: makeSkillRecord({ etapa: 2 }),
    };
    expect(isCountedWord(metOnly)).toBe(false);
    expect(isCountedWord(readProgressed)).toBe(true);
  });

  it("levelCheckHelpText handles all 5 states and combines 4-skill placement via higherCefr", () => {
    const store = new FakeProgressStore();
    expect(levelCheckHelpText(store, "A1")).toBe(
      "Four tests: reading, listening, writing and speaking, one at a time. Finds your level from A1 to C1.",
    );

    store.setLevelResult({ historias: 3, cefr: "A2" });
    expect(levelCheckHelpText(store, "A2")).toBe(
      "Four tests: reading, listening, writing and speaking, one at a time. Level: A2.",
    );

    store.setLevelResult(null);
    store.setRawChecks({
      inProgress: {
        reading: {
          skill: "reading",
          testId: "lvl-read-1",
          taskIndex: 0,
          itemIndex: 0,
          answers: {},
          elapsedSeconds: 5,
          startedAtMs: 1000,
          updatedAtMs: 2000,
        },
      },
    });
    expect(levelCheckHelpText(store, "A1")).toBe(
      "Four tests: reading, listening, writing and speaking, one at a time. In progress.",
    );

    store.setRawChecks({
      skills: {
        reading: { skill: "reading", points: 40, level: "a2", completedAtMs: 1000 },
        listening: { skill: "listening", points: 45, level: "b1", completedAtMs: 2000 },
      },
    });
    expect(levelCheckHelpText(store, "A1")).toBe(
      "Four tests: reading, listening, writing and speaking, one at a time. 2 of 4 skills done.",
    );

    store.setRawChecks({
      skills: {
        reading: { skill: "reading", points: 40, level: "a2", completedAtMs: 1000 },
        listening: { skill: "listening", points: 45, level: "b1", completedAtMs: 2000 },
        writing: { skill: "writing", points: 42, level: "a2", completedAtMs: 3000 },
        speaking: { skill: "speaking", points: 48, level: "b1", completedAtMs: 4000 },
      },
    });
    expect(levelCheckHelpText(store, "A1")).toBe(
      "Four tests: reading, listening, writing and speaking, one at a time. Level: B1.",
    );
  });

  it("readMinutesOn prefers progressStores, then store.minutesOn, then raw minutosDia", () => {
    const store = new FakeProgressStore();
    const collection = new FakeProgressStoreCollection();
    store.setRawMinutosDia({ "2026-12-15": 11 });
    expect(readMinutesOn(store, "2026-12-15")).toBe(11);

    store.setMinutesOn("2026-12-15", 22);
    expect(readMinutesOn(store, "2026-12-15")).toBe(22);

    collection.setSharedMinutesOn("2026-12-15", 33);
    expect(readMinutesOn(store, "2026-12-15", collection)).toBe(33);
  });

  it("buildMeViewData builds 7-day rolling civil calendar window and resolves place dashes", () => {
    const store = new FakeProgressStore();
    store.totalMinutes = 48.6;
    store.currentStreak = 4;
    store.setSetting("min", 60);
    store.setWord({
      w: "hola",
      primera: 1,
      oida: 1,
      ear: makeSkillRecord({ etapa: 4 }),
      mouth: makeSkillRecord({ etapa: 2 }),
      read: null,
    });
    store.setWord({
      w: "pan",
      primera: 1,
      oida: 1,
      ear: makeSkillRecord({ etapa: 1 }),
      mouth: makeSkillRecord({ etapa: 4 }),
      read: null,
    });
    // Dec 16, 2026 is Wednesday -> prior 6 days are Thu..Tue: T, F, S, S, M, T, Today
    const nowMs = Date.UTC(2026, 11, 16, 12, 0, 0);
    store.setMinutesOn("2026-12-10", 10);
    store.setMinutesOn("2026-12-16", 25);

    const course = new FakeCourseCatalog(undefined, [
      makePlace("p1", 1, ["s1"]),
      makePlace("p2", 2, ["s2"]),
      makePlace("p3", 3, ["s3"]),
    ]);
    store.setPlayed("s1", true);

    const data = buildMeViewData({
      progress: store,
      course,
      nowMs,
      utcOffsetMinutes: 0,
    });

    expect(data.totalMinutes).toBe(49);
    expect(data.streak).toBe(4);
    expect(data.streakLabel).toBe("4 days");
    expect(data.goalMinutes).toBe(60);
    expect(data.selectedMinutePill).toBe(60);
    expect(data.weekBars.map((b) => b.label)).toEqual(["T", "F", "S", "S", "M", "T", "Today"]);
    expect(data.weekBars[0]?.minutes).toBe(10);
    expect(data.weekBars[6]?.minutes).toBe(25);
    expect(data.weekBars[6]?.isToday).toBe(true);
    expect(data.totalWords).toBe(2);
    expect(data.listeningGood).toBe(1);
    expect(data.speakingGood).toBe(1);
    expect(data.tracksReading).toBe(false);
    expect(data.placeTotal).toBe(3);
    expect(data.placeDashes).toEqual(["done", "current", "notYet"]);
    expect(data.placeDashesSemanticLabel).toBe("Places: 1 done, on place 2, 1 to go");
  });

  it("resolveTownPlaceProgress excludes town_fort and orders family_house for A1-kid vs home for A2+", () => {
    const pack = makeTestTownPack({
      buildings: [
        makeBuilding("bakery", "a1"),
        makeBuilding(RETIRED_TOWN_BUILDING_ID, "a1"),
        makeBuilding("home", "a2"),
        makeBuilding("family_house", "a1"),
      ],
      signs: {
        sign_family_house: "Casa familiar",
        sign_bakery: "Panadería",
        sign_home: "Hogar",
      },
    });
    expect(activeTownMapBuildings(pack.layout).map((b) => b.id)).not.toContain(
      RETIRED_TOWN_BUILDING_ID,
    );

    const store = new FakeProgressStore();
    const engine = new FakeTownEngine({
      currentBuildingId: "family_house",
      unlockedBuildingIds: new Set(["family_house", "bakery"]),
    });

    const a1Progress = resolveTownPlaceProgress({
      townPack: pack,
      townEngine: engine,
      progress: store,
      resolvedLevel: "A1",
      courseLanguageCode: "es",
    });
    expect(a1Progress?.placeTotal).toBe(3);
    expect(a1Progress?.currentPlace.id).toBe("family_house");
    expect(a1Progress?.currentPlace.n).toBe(1);
    expect(a1Progress?.currentPlace.name).toBe("Casa familiar");
    expect(a1Progress?.placeDashes).toEqual(["current", "done", "notYet"]);
    expect(a1Progress?.placeDashesSemanticLabel).toBe(
      "Places: 2 of 3 open, on place 1, 1 locked",
    );

    // Adult (A2) starts at home first
    store.setLevelResult({ cefr: "A2", a1Done: 1 });
    engine.setState(
      makeTownSnapshot({
        currentBuildingId: "home",
        timeBlock: "morning",
        townDay: 2,
        money: 10,
        appearance: engine.state.appearance,
        unlockedBuildingIds: new Set(["home"]),
      }),
    );
    const adultProgress = resolveTownPlaceProgress({
      townPack: pack,
      townEngine: engine,
      progress: store,
      resolvedLevel: "A2",
      courseLanguageCode: "es-PR",
    });
    expect(adultProgress?.currentPlace.id).toBe("home");
    expect(adultProgress?.currentPlace.n).toBe(1);
    expect(townBuildingDisplayName(makeBuilding("market_square", "a1"), pack)).toBe(
      "Market square",
    );
    expect(civilIsoDay({ year: 2026, month: 1, day: 5 })).toBe("2026-01-05");
  });

  it("rejects numeric testId on stageExams and treats LevelProgressStore.cefrLevel as authoritative", () => {
    const c1ExamNumericTestId = {
      stage: "c1",
      completedAtMs: 1_700_000_000_000,
      groupPassThreshold: 30,
      testId: 7,
      reading: { skill: "reading", points: 22, maxPoints: 25 },
      writing: { skill: "writing", points: 22, maxPoints: 25 },
      listening: { skill: "listening", points: 22, maxPoints: 25 },
      speaking: { skill: "speaking", points: 22, maxPoints: 25 },
    };

    // 1. Without LevelProgressStore: invalid numeric testId must NOT promote A1 -> C2
    const legacyStore = new FakeProgressStore();
    legacyStore.setRawChecks({ stageExams: [c1ExamNumericTestId] });
    expect(resolveLevel(legacyStore)).toBe("A1");

    // 2. With LevelProgressStore: progress.cefrLevel is authoritative regardless of raw.checks
    class LevelAwareStore extends FakeProgressStore implements LevelProgressStore {
      cefrLevel = "A1";
      a1Done = false;
      markA1Done(): void {
        this.a1Done = true;
      }
    }

    const levelStore = new LevelAwareStore();
    levelStore.setRawChecks({ stageExams: [c1ExamNumericTestId] });
    expect(resolveLevel(levelStore)).toBe("A1");

    // Even a valid string-testId stageExam in raw.checks must not override authoritative cefrLevel
    levelStore.setRawChecks({
      stageExams: [{ ...c1ExamNumericTestId, testId: "exam-c1-1" }],
    });
    expect(resolveLevel(levelStore)).toBe("A1");

    levelStore.cefrLevel = "B2";
    const view = buildMeViewData({
      progress: levelStore,
      course: new FakeCourseCatalog(),
      nowMs: Date.UTC(2026, 11, 16, 12, 0, 0),
    });
    expect(resolveLevel(levelStore)).toBe("B2");
    expect(view.level).toBe("B2");
  });

  it("levelCheckActionLabel covers all 5 states", () => {
    const store = new FakeProgressStore();
    expect(levelCheckActionLabel(store)).toBe("Start");

    store.setLevelResult({ historias: 2, cefr: "A2" });
    expect(levelCheckActionLabel(store)).toBe("View");

    store.setLevelResult(null);
    store.setRawChecks({
      inProgress: {
        reading: {
          skill: "reading",
          testId: "lvl-read-1",
          taskIndex: 0,
          itemIndex: 0,
          answers: {},
          elapsedSeconds: 5,
          startedAtMs: 1000,
          updatedAtMs: 2000,
        },
      },
    });
    expect(levelCheckActionLabel(store)).toBe("Continue");

    store.setRawChecks({
      skills: {
        reading: { skill: "reading", points: 40, level: "a2", completedAtMs: 1000 },
      },
    });
    expect(levelCheckActionLabel(store)).toBe("Continue");

    store.setRawChecks({
      skills: {
        reading: { skill: "reading", points: 40, level: "a2", completedAtMs: 1000 },
        listening: { skill: "listening", points: 45, level: "b1", completedAtMs: 2000 },
        writing: { skill: "writing", points: 42, level: "a2", completedAtMs: 3000 },
        speaking: { skill: "speaking", points: 48, level: "b1", completedAtMs: 4000 },
      },
    });
    expect(levelCheckActionLabel(store)).toBe("View");
  });

  it("hasReadyLevelCheck follows explicit flag -> CheckCatalog -> levelItems fallback precedence", () => {
    const french = makeLanguage({
      code: "fr",
      englishName: "French",
      nativeName: "Français",
      recognitionLocale: "fr-FR",
      direction: "ltr",
      script: "Latn",
      partnerName: "Camille",
      callAgentId: "agent_fr",
      micWords: {
        ready: "Parle",
        listening: "J'écoute",
        thinking: "Un instant",
        theySpeak: "Écoute",
        right: "Bien !",
        notYet: "Encore",
      },
      tabNames: {
        library: "Bibliothèque",
        words: "Mots",
        map: "Carte",
        speak: "Parler",
        me: "Moi",
      },
    });

    const readyEs = makeReadyCheckCatalog(SPANISH);
    const unreadyEs = makeUnreadyCheckCatalog(SPANISH);
    const nonCheckEmpty = new FakeCourseCatalog(SPANISH, [], []);
    const nonCheckWithItems = new FakeCourseCatalog(SPANISH, [], [
      { word: "hola", step: 1, pictures: [["pic1"]] },
    ]);

    // Explicit flag wins over catalog inspection
    expect(hasReadyLevelCheck(unreadyEs, SPANISH, true)).toBe(true);
    expect(hasReadyLevelCheck(readyEs, SPANISH, false)).toBe(false);

    // CheckCatalog matching language vs null vs wrong language
    expect(hasReadyLevelCheck(readyEs, SPANISH)).toBe(true);
    expect(hasReadyLevelCheck(unreadyEs, SPANISH)).toBe(false);
    expect(hasReadyLevelCheck(readyEs, french)).toBe(false);

    // Non-CheckCatalog fallback to levelItems.length > 0
    expect(hasReadyLevelCheck(nonCheckEmpty, SPANISH)).toBe(false);
    expect(hasReadyLevelCheck(nonCheckWithItems, SPANISH)).toBe(true);
  });
});
