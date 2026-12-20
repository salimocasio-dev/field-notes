import {
  makeLanguage,
  makeSkillRecord,
  SPANISH,
  type Entitlements,
  type Language,
} from "@coqui/contracts";
import { fireEvent, render, screen, within } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import {
  LanguagesSheet,
  PlansScreen,
  ProfileScreen,
  WelcomeGate,
  WelcomeSheet,
} from "../src/index.ts";
import {
  createTestServices,
  Emitter,
  FakeCourseCatalog,
  FakeProgressStore,
  FakeProgressStoreCollection,
  makeReadyCheckCatalog,
  makeTestTownPack,
  makeUnreadyCheckCatalog,
} from "./fixtures.ts";

const FRENCH: Language = makeLanguage({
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

const ARABIC: Language = makeLanguage({
  code: "ar",
  englishName: "Arabic",
  nativeName: "العربية",
  recognitionLocale: "ar-SA",
  direction: "rtl",
  script: "Arab",
  partnerName: "Layla",
  callAgentId: "agent_ar",
  micWords: {
    ready: "تحدث",
    listening: "أستمع",
    thinking: "لحظة",
    theySpeak: "استمع",
    right: "ممتاز",
    notYet: "حاول",
  },
  tabNames: {
    library: "المكتبة",
    words: "الكلمات",
    map: "الخريطة",
    speak: "تحدث",
    me: "أنا",
  },
});

describe("PlansScreen, LanguagesSheet, WelcomeGate & WelcomeSheet", () => {
  it("PlansScreen is pre-billing honest across free, course, and courseAndCalls with zero purchase CTAs", () => {
    const cases: readonly {
      readonly plan: "free" | "course" | "courseAndCalls";
      readonly has: Entitlements["has"];
      readonly expectedBody: string;
      readonly expectEverythingOpen: boolean;
    }[] = [
      {
        plan: "free",
        has: () => false,
        expectedBody: "Paid plans aren't open yet. No purchases are available while we build Coquí.",
        expectEverythingOpen: false,
      },
      {
        plan: "course",
        has: (feature) => feature !== "calls",
        expectedBody:
          "The course, Town, and library are open at no cost while we build Coquí. Live speaking calls aren't enabled in this build.",
        expectEverythingOpen: false,
      },
      {
        plan: "courseAndCalls",
        has: () => true,
        expectedBody: "Everything in Coquí is open at no cost while we build it.",
        expectEverythingOpen: true,
      },
    ];

    for (const testCase of cases) {
      const buy = vi.fn();
      const restore = vi.fn();
      const entitlements: Entitlements = {
        plan: testCase.plan,
        has: testCase.has,
        changes: new Emitter<void>(),
        priceOf: () => "$9.99",
        callMinutes: () => 30,
        buy,
        restore,
      };
      const { services, navigator } = createTestServices({ entitlements });
      const { unmount } = render(<PlansScreen services={services} />);

      const card = screen.getByTestId("plans-unavailable-card");
      expect(card).toBeInTheDocument();
      expect(screen.getByText("Plans aren't open yet")).toBeInTheDocument();
      expect(screen.getByText(testCase.expectedBody)).toBeInTheDocument();
      if (!testCase.expectEverythingOpen) {
        expect(screen.queryByText(/Everything in Coquí is open/i)).not.toBeInTheDocument();
      }
      expect(screen.queryByText(/What is open on this build/i)).not.toBeInTheDocument();
      expect(screen.queryByText(/Current access:/i)).not.toBeInTheDocument();
      expect(
        screen.queryByRole("button", { name: /buy|subscribe|upgrade|restore/i }),
      ).not.toBeInTheDocument();
      expect(screen.queryByText("$9.99")).not.toBeInTheDocument();

      fireEvent.click(screen.getByRole("button", { name: "Back" }));
      expect(navigator.backCount).toBe(1);
      expect(buy).not.toHaveBeenCalled();
      expect(restore).not.toHaveBeenCalled();
      unmount();
    }
  });

  it("LanguagesSheet partitions started vs addable languages, renders RTL Arabic with translate=no, and switches cleanly", () => {
    const stores = new FakeProgressStoreCollection("es");
    const esStore = new FakeProgressStore(SPANISH);
    esStore.setWord({
      w: "hola",
      primera: 1,
      oida: 1,
      ear: makeSkillRecord({ etapa: 2 }),
      mouth: makeSkillRecord(),
      read: null,
    });
    const frStore = new FakeProgressStore(FRENCH);
    frStore.setWord({
      w: "bonjour",
      primera: 1,
      oida: 1,
      ear: makeSkillRecord({ etapa: 1 }),
      mouth: makeSkillRecord(),
      read: null,
    });
    const arStore = new FakeProgressStore(ARABIC);
    stores.setStore("es", esStore);
    stores.setStore("fr", frStore);
    stores.setStore("ar", arStore);

    const esCourse = new FakeCourseCatalog(SPANISH);
    const frCourse = new FakeCourseCatalog(FRENCH);
    const arCourse = new FakeCourseCatalog(ARABIC);

    const { services, navigator } = createTestServices({
      courseCatalog: esCourse,
      progressStore: esStore,
    });
    const onClose = vi.fn();

    render(
      <LanguagesSheet
        services={services}
        extras={{
          progressStores: stores,
          availableCourses: [esCourse, frCourse, arCourse],
        }}
        onClose={onClose}
      />,
    );

    // Started languages: es (selected) and fr (switch)
    const esCard = screen.getByTestId("language-card-es");
    expect(esCard).toHaveAttribute("aria-checked", "true");
    expect(screen.getByTestId("language-card-fr")).toHaveAttribute("aria-checked", "false");
    expect(screen.getByTestId("language-switch-fr")).toHaveTextContent("Switch");

    // Addable language: Arabic with RTL native name and translate="no"
    const addAr = screen.getByTestId("add-language-ar");
    const nativeAr = screen.getByText("العربية");
    expect(nativeAr).toHaveAttribute("dir", "rtl");
    expect(nativeAr).toHaveAttribute("translate", "no");
    expect(nativeAr).toHaveAttribute("lang", "ar");
    expect(addAr).toContainElement(nativeAr);

    // Clicking current language closes sheet without navigating
    fireEvent.click(esCard);
    expect(onClose).toHaveBeenCalledTimes(1);
    expect(navigator.history).toHaveLength(0);

    // Clicking French switches and navigates to map tab
    fireEvent.click(screen.getByTestId("language-card-fr"));
    expect(stores.currentLanguageCode).toBe("fr");
    expect(navigator.history).toContainEqual({ type: "tabRoute", tab: "map" });

    // Clicking Arabic adds and navigates to map tab
    fireEvent.click(addAr);
    expect(stores.currentLanguageCode).toBe("ar");
    expect(navigator.history).toContainEqual({ type: "tabRoute", tab: "map" });
  });

  it("WelcomeGate presents modal 3-step flow when unseen, resets on erase, and supports 2-step How Coquí works when seen", async () => {
    const { services, progressStore, navigator } = createTestServices({ levelCheckReady: true });

    render(
      <WelcomeGate services={services}>
        <div data-testid="app-shell">Shell</div>
      </WelcomeGate>,
    );

    // Step 0 visible and non-dismissible
    expect(screen.getByTestId("welcome-step-0")).toBeInTheDocument();
    const dialog = document.querySelector("dialog");
    expect(dialog).not.toBeNull();
    expect(dialog).toHaveAttribute("closedby", "none");
    expect(screen.queryByRole("button", { name: "Close" })).not.toBeInTheDocument();
    dialog?.dispatchEvent(new Event("cancel", { cancelable: true }));
    if (dialog) {
      fireEvent.pointerDown(dialog);
      fireEvent.click(dialog);
    }
    expect(screen.getByTestId("welcome-step-0")).toBeInTheDocument();

    // Advance to step 1 (daily goal)
    fireEvent.click(screen.getByRole("button", { name: "Next" }));
    expect(screen.getByTestId("welcome-step-1")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("radio", { name: "60 min" }));
    expect(progressStore.setting("min")).toBe(60);

    // Advance to step 2 (where do you start)
    fireEvent.click(screen.getByRole("button", { name: "Next" }));
    expect(screen.getByTestId("welcome-step-2")).toBeInTheDocument();

    // "I'm new to Spanish" sets bienvenida = 1 and closes gate
    fireEvent.click(screen.getByRole("button", { name: "I'm new to Spanish" }));
    expect(progressStore.setting("bienvenida")).toBe(1);
    expect(screen.queryByTestId("welcome-step-2")).not.toBeInTheDocument();

    // Resetting store reopens gate at step 0
    progressStore.reset();
    expect(await screen.findByTestId("welcome-step-0")).toBeInTheDocument();

    // Navigate to step 2 and pick "I understand some Spanish"
    fireEvent.click(screen.getByRole("button", { name: "Next" }));
    fireEvent.click(screen.getByRole("button", { name: "Next" }));
    fireEvent.click(screen.getByRole("button", { name: "I understand some Spanish" }));
    expect(progressStore.setting("bienvenida")).toBe(1);
    expect(navigator.history).toContainEqual({ type: "levelCheckRoute" });

    // When seen === true, WelcomeSheet has 2 steps and ends with "Done"
    const onClose = vi.fn();
    render(<WelcomeSheet open services={services} onClose={onClose} />);
    expect(screen.getByText("Level check")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Next" }));
    fireEvent.click(screen.getByRole("button", { name: "Done" }));
    expect(onClose).toHaveBeenCalledTimes(1);
  });

  it("WelcomeSheet passes dismissible to NocheSheet and defaults to dismissible", () => {
    const { services } = createTestServices();
    const onCloseBlocked = vi.fn();
    const { unmount } = render(
      <WelcomeSheet open services={services} dismissible={false} onClose={onCloseBlocked} />,
    );

    const fixedDialog = document.querySelector("dialog");
    expect(fixedDialog).not.toBeNull();
    expect(fixedDialog).toHaveAttribute("closedby", "none");
    expect(screen.queryByRole("button", { name: "Close" })).not.toBeInTheDocument();
    fixedDialog?.dispatchEvent(new Event("cancel", { cancelable: true }));
    if (fixedDialog) {
      fireEvent.pointerDown(fixedDialog);
      fireEvent.click(fixedDialog);
    }
    expect(onCloseBlocked).not.toHaveBeenCalled();
    unmount();

    const onCloseDefault = vi.fn();
    render(<WelcomeSheet open services={services} onClose={onCloseDefault} />);
    const dismissibleDialog = document.querySelector("dialog");
    expect(dismissibleDialog).not.toBeNull();
    expect(dismissibleDialog).not.toHaveAttribute("closedby");
    fireEvent.click(screen.getByRole("button", { name: "Close" }));
    expect(onCloseDefault).toHaveBeenCalledTimes(1);
  });

  it("WelcomeSheet parameterizes language buttons for French and Arabic when level check is ready", () => {
    for (const lang of [FRENCH, ARABIC] as const) {
      const { services } = createTestServices({
        language: lang,
        courseCatalog: makeReadyCheckCatalog(lang),
      });
      const { unmount } = render(
        <WelcomeSheet open services={services} step={2} onClose={() => undefined} />,
      );

      expect(
        screen.getByRole("button", { name: `I understand some ${lang.englishName}` }),
      ).toBeInTheDocument();
      expect(
        screen.getByRole("button", { name: `I'm new to ${lang.englishName}` }),
      ).toBeInTheDocument();
      expect(screen.queryByRole("button", { name: /Spanish/ })).not.toBeInTheDocument();
      unmount();
    }
  });

  it("WelcomeGate and WelcomeSheet skip step 3 and hide Level check when unready across non-CheckCatalog, CheckCatalog null, and explicit false", () => {
    const cases: readonly {
      readonly label: string;
      readonly language: Language;
      readonly catalog: FakeCourseCatalog;
      readonly levelCheckAvailable?: boolean;
    }[] = [
      {
        label: "empty levelItems (Arabic)",
        language: ARABIC,
        catalog: new FakeCourseCatalog(ARABIC),
      },
      {
        label: "empty levelItems (French)",
        language: FRENCH,
        catalog: new FakeCourseCatalog(FRENCH),
      },
      {
        label: "CheckCatalog levelCheck: null",
        language: SPANISH,
        catalog: makeUnreadyCheckCatalog(SPANISH),
      },
      {
        label: "explicit levelCheckAvailable: false",
        language: SPANISH,
        catalog: makeReadyCheckCatalog(SPANISH),
        levelCheckAvailable: false,
      },
    ];

    for (const testCase of cases) {
      const { services, progressStore, navigator } = createTestServices({
        language: testCase.language,
        courseCatalog: testCase.catalog,
      });
      const gate = render(
        <WelcomeGate
          services={services}
          {...(testCase.levelCheckAvailable !== undefined
            ? { levelCheckAvailable: testCase.levelCheckAvailable }
            : {})}
        >
          <div data-testid="app-shell">Shell</div>
        </WelcomeGate>,
      );

      expect(screen.getByTestId("welcome-step-0")).toBeInTheDocument();
      fireEvent.click(screen.getByRole("button", { name: "Next" }));
      expect(screen.getByTestId("welcome-step-1")).toBeInTheDocument();

      // Step 2 ends with "Done" instead of "Next" / choice buttons
      expect(screen.queryByRole("button", { name: "Next" })).not.toBeInTheDocument();
      fireEvent.click(screen.getByRole("button", { name: "Done" }));
      expect(progressStore.setting("bienvenida")).toBe(1);
      expect(navigator.history).not.toContainEqual({ type: "levelCheckRoute" });
      expect(screen.queryByTestId("welcome-step-1")).not.toBeInTheDocument();
      gate.unmount();

      // Reopening when seen hides Level check section in step 0
      const sheet = render(
        <WelcomeSheet
          open
          services={services}
          {...(testCase.levelCheckAvailable !== undefined
            ? { levelCheckAvailable: testCase.levelCheckAvailable }
            : {})}
          onClose={() => undefined}
        />,
      );
      expect(screen.queryByText("Level check")).not.toBeInTheDocument();
      sheet.unmount();
    }
  });

  it("LanguagesSheet renders Arabic place names in CourseText and supports roving tabIndex keyboard navigation without switching prematurely", () => {
    const stores = new FakeProgressStoreCollection("ar");
    const arStore = new FakeProgressStore(ARABIC);
    arStore.setWord({
      w: "مرحبا",
      primera: 1,
      oida: 1,
      ear: makeSkillRecord({ etapa: 2 }),
      mouth: makeSkillRecord(),
      read: null,
    });
    const esStore = new FakeProgressStore(SPANISH);
    esStore.setWord({
      w: "hola",
      primera: 1,
      oida: 1,
      ear: makeSkillRecord({ etapa: 2 }),
      mouth: makeSkillRecord(),
      read: null,
    });
    stores.setStore("ar", arStore);
    stores.setStore("es", esStore);

    const arCourse = new FakeCourseCatalog(ARABIC);
    const esCourse = new FakeCourseCatalog(SPANISH);
    const townPack = makeTestTownPack({
      language: ARABIC,
      signs: {
        sign_family_house: "بيت العائلة",
        sign_bakery: "المخبز",
        sign_home: "البيت",
      },
    });

    const { services, navigator } = createTestServices({
      language: ARABIC,
      courseCatalog: arCourse,
      progressStore: arStore,
    });

    render(
      <LanguagesSheet
        services={services}
        extras={{
          progressStores: stores,
          availableCourses: [arCourse, esCourse],
          townPack,
        }}
      />,
    );

    const arCard = screen.getByTestId("language-card-ar");
    const esCard = screen.getByTestId("language-card-es");

    // Place name is wrapped in CourseText with Arabic metadata
    const arabicPlace = within(arCard).getByText("بيت العائلة");
    expect(arabicPlace).toHaveAttribute("lang", "ar");
    expect(arabicPlace).toHaveAttribute("dir", "rtl");
    expect(arabicPlace).toHaveAttribute("translate", "no");
    expect(arabicPlace).toHaveAttribute("data-script", "Arab");

    // Roving tabIndex starts on current language (ar)
    expect(arCard).toHaveAttribute("tabindex", "0");
    expect(esCard).toHaveAttribute("tabindex", "-1");

    arCard.focus();
    fireEvent.keyDown(arCard, { key: "ArrowDown" });
    expect(document.activeElement).toBe(esCard);
    expect(esCard).toHaveAttribute("tabindex", "0");
    expect(arCard).toHaveAttribute("tabindex", "-1");
    // Does not switch language until activated
    expect(stores.currentLanguageCode).toBe("ar");
    expect(navigator.history).toHaveLength(0);

    fireEvent.keyDown(esCard, { key: "ArrowUp" });
    expect(document.activeElement).toBe(arCard);
    fireEvent.keyDown(arCard, { key: "End" });
    expect(document.activeElement).toBe(esCard);
    fireEvent.keyDown(esCard, { key: "Home" });
    expect(document.activeElement).toBe(arCard);

    // Explicit click on focused option switches
    fireEvent.click(esCard);
    expect(stores.currentLanguageCode).toBe("es");
    expect(navigator.history).toContainEqual({ type: "tabRoute", tab: "map" });
  });

  it("ProfileScreen mounts YoScreen underneath LanguagesSheet on languagesRoute", () => {
    const { services } = createTestServices();
    render(<ProfileScreen route={{ type: "languagesRoute" }} services={services} />);

    expect(screen.getByTestId("yo-screen")).toBeInTheDocument();
    expect(screen.getByTestId("languages-sheet")).toBeInTheDocument();
  });
});
