/// The real platform: coqui_platform's audio, speech, call, storage, haptics, build facts, import picker, book file
/// store, web page fetcher, phone voice, offline dictionary (`dictionary.dart`) and external link opener, and the course read from the old site by address, with the preview content bundled in
/// the app (`previa.dart`).
library;

import 'package:app/src/content.dart';
import 'package:app/src/dictionary.dart';
import 'package:app/src/entitlements.dart';
import 'package:app/src/platform.dart';
import 'package:app/src/previa.dart';
import 'package:app/src/scripted_speech.dart';
import 'package:app/src/switches.dart';
import 'package:app/src/web/browser.dart';
import 'package:coqui_platform/coqui_platform.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;

/// The platform of the running app, for the address switches [sw].
AppPlatform realPlatform(AppSwitches sw) {
  final appBase = appBaseUri();
  final base = contentBaseOf(appBase);
  final townBase = townContentBaseOf(appBase);
  final info = createAppInfo();
  return AppPlatform(
    fetch: contentFetch(base, httpText),
    fetchSplit: splitContentFetch(splitContentBaseOf(appBase), httpText),
    contentBase: base,
    townFetch: townContentFetch(townBase, httpText),
    storage: () async {
      final s = await openStorage();
      return AppStorage(progress: s.progress, space: s.space);
    },
    clipPlayer: (lookup) => createClipPlayer(clipInfo: lookup, base: base),
    townClipPlayer: (packCode, lookup) => createClipPlayer(
      clipInfo: lookup,
      base: townClipBaseOf(townBase, packCode),
    ),
    speech: sw.micStub != null || sw.micOff
        ? ScriptedSpeechListener(sw.micStub ?? const [], off: sw.micOff)
        : createSpeechListener(),
    call: (info) async => createCallSession(
      appInfo: info,
      stub: sw.callStub
          ? CallStub(
              await CallStubScript.load(),
              options: sw.stubOptions,
              clock: sw.stubClock,
            )
          : null,
    ),
    haptics: createHaptics(),
    info: info,
    entitlements: ReleaseEntitlements.preBilling(
      callsAllowed: info.callsAllowed,
    ),
    clock: const SystemClock(),
    historyBack: kIsWeb ? historyBack : null,
    previa: bundledPrevia(rootBundle),
    filePicker: createImportFilePicker(),
    bookFiles: createBookFileStore(),
    webPages: createWebPageFetcher(),
    phoneVoice: createPhoneVoice(),
    dictionary: bundledDictionary(rootBundle),
    openExternalUrl: createExternalUrlOpener(),
  );
}
