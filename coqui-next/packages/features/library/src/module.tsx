import { type ReactElement, useEffect, useMemo, useState } from "react";
import type { AppRoute } from "@coqui/contracts";
import { NocheOutlineButton, NocheScreen, typeClass } from "@coqui/ui";
import type { LibraryExtraServices } from "./contracts.ts";
import { ReaderDocument } from "./reader-model.ts";
import { PERSONAL_BOOK_PREFIX, ReadingStore } from "./reading.ts";
import { LibraryServicesProvider, useLibraryServices } from "./services.ts";
import { ImportScreen } from "./ui/ImportScreen.tsx";
import { ReadingHome } from "./ui/ReadingHome.tsx";
import { TextReader } from "./ui/TextReader.tsx";
import { ReaderTexts } from "./wording.ts";

export const LIBRARY_MODULE_ID = "library";

export function ownsLibraryRoute(route: AppRoute): boolean {
  return (
    (route.type === "tabRoute" && route.tab === "library") ||
    route.type === "importRoute" ||
    route.type === "bookRoute"
  );
}

export interface LibraryScreenProps {
  readonly route: AppRoute;
  readonly extras?: LibraryExtraServices | undefined;
}

interface LoadedReaderState {
  readonly bookId: string;
  readonly doc: ReaderDocument | null;
  readonly isCourseBook: boolean;
}

function LibraryRouteSwitch({ route }: { readonly route: AppRoute }): ReactElement {
  const {
    courseCatalog,
    appNavigator,
    appInfo,
    bibliotecaStorage,
    bookFileStore,
  } = useLibraryServices();

  const store = useMemo(
    () => new ReadingStore(bibliotecaStorage, bookFileStore),
    [bibliotecaStorage, bookFileStore],
  );

  const bookRouteId = route.type === "bookRoute" ? route.id : null;
  const [loaded, setLoaded] = useState<LoadedReaderState | null>(null);

  useEffect(() => {
    const controller = new AbortController();
    const { signal } = controller;
    const isAborted = (): boolean => signal.aborted;
    if (bookRouteId === null) {
      setLoaded(null);
      return;
    }

    const syncPersonal = store.text(bookRouteId);
    if (syncPersonal) {
      setLoaded({
        bookId: bookRouteId,
        doc: ReaderDocument.fromPersonal(syncPersonal),
        isCourseBook: false,
      });
      return;
    }

    void (async () => {
      if (bookRouteId.startsWith(PERSONAL_BOOK_PREFIX)) {
        const loadedText = await store.loadText(bookRouteId);
        if (isAborted()) return;
        setLoaded({
          bookId: bookRouteId,
          doc: loadedText ? ReaderDocument.fromPersonal(loadedText) : null,
          isCourseBook: false,
        });
        return;
      }

      const courseBook = await courseCatalog.book(bookRouteId);
      if (isAborted()) return;
      if (courseBook) {
        const story = await courseCatalog.story(bookRouteId);
        if (isAborted()) return;
        const doc = ReaderDocument.fromCourseBook(courseBook, story, courseCatalog);
        setLoaded({ bookId: bookRouteId, doc, isCourseBook: true });
        return;
      }

      const loadedText = await store.loadText(bookRouteId);
      if (isAborted()) return;
      setLoaded({
        bookId: bookRouteId,
        doc: loadedText ? ReaderDocument.fromPersonal(loadedText) : null,
        isCourseBook: false,
      });
    })();

    return () => {
      controller.abort();
    };
  }, [bookRouteId, courseCatalog, store]);

  if (route.type === "importRoute") {
    return (
      <ImportScreen
        store={store}
        isWeb={appInfo.isWeb}
        onOpenBook={(bookId) => {
          appNavigator.go({ type: "bookRoute", id: bookId });
        }}
        onClose={() => {
          appNavigator.go({ type: "tabRoute", tab: "library" });
        }}
      />
    );
  }

  if (route.type === "bookRoute") {
    if (!loaded || loaded.bookId !== route.id) {
      return (
        <NocheScreen>
          <div className="library-state library-root">
            <div className="library-empty-card" data-testid={`book-loading:${route.id}`}>
              <span className={typeClass("body")}>{ReaderTexts.textUnavailable}</span>
            </div>
          </div>
        </NocheScreen>
      );
    }
    if (loaded.doc === null) {
      return (
        <NocheScreen>
          <div className="library-state library-root">
            <div className="library-empty-card">
              <p className={typeClass("body")}>{ReaderTexts.textUnavailable}</p>
              <div>
                <NocheOutlineButton
                  label={ReaderTexts.close}
                  onPress={() => {
                    appNavigator.go({ type: "tabRoute", tab: "library" });
                  }}
                />
              </div>
            </div>
          </div>
        </NocheScreen>
      );
    }
    return (
      <TextReader
        key={loaded.doc.id}
        document={loaded.doc}
        store={store}
        isCourseBook={loaded.isCourseBook}
        onClose={() => {
          appNavigator.go({ type: "tabRoute", tab: "library" });
        }}
      />
    );
  }

  return (
    <ReadingHome
      store={store}
      onOpenBook={(bookId) => {
        appNavigator.go({ type: "bookRoute", id: bookId });
      }}
      onOpenImport={() => {
        appNavigator.go({ type: "importRoute" });
      }}
    />
  );
}

export function LibraryScreen({ route, extras }: LibraryScreenProps): ReactElement {
  if (extras) {
    return (
      <LibraryServicesProvider extras={extras}>
        <LibraryRouteSwitch route={route} />
      </LibraryServicesProvider>
    );
  }
  return <LibraryRouteSwitch route={route} />;
}

export const Screen = LibraryScreen;
