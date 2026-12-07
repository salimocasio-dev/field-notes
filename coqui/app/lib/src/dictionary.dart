/// The offline Spanish dictionary the app carries: one text file in the app's assets, read with the root bundle.
library;

import 'package:coqui_content/coqui_content.dart' show OfflineDictionary;
import 'package:flutter/services.dart' show AssetBundle;

/// The dictionary file in the app's assets (made by `coqui/tool/make_dictionary.py`).
const dictionaryAsset = 'assets/dictionary/es-en.tsv';

/// The dictionary read from [bundle]. The file is read once, on the first lookup or when the app warms it, with
/// `cache: false` so the bundle does not keep a second copy of the text. A missing or broken file gives no meanings,
/// never an error.
OfflineDictionary bundledDictionary(AssetBundle bundle) =>
    OfflineDictionary.load(
      () => bundle.loadString(dictionaryAsset, cache: false),
    );
