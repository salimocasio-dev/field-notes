/// Reads the course, stories, review sets, books, clips and dictionary. Pure Dart.
///
/// [ContentCatalog] is the `CourseCatalog` of page 12, section 2, over a [FetchText] the shell gives it.
library;

export 'package:coqui_content/src/content_catalog.dart'
    show ContentCatalog, FetchText;
export 'package:coqui_content/src/level_check_loader.dart'
    show
        CheckAudioClip,
        LevelCheckLoader,
        LevelCheckValidationException,
        LevelCheckValidationIssue,
        LoadedLevelCheck,
        LoadedStageExam;
export 'package:coqui_content/src/offline_dictionary.dart'
    show OfflineDictionary;
export 'package:coqui_content/src/split_story.dart'
    show
        ParsedWordTable,
        joinSplitStory,
        mergeSplitLines,
        mergeWordTables,
        parseWordTable,
        parseWordTableFile,
        resolveTestedWord,
        splitGameFormat,
        splitLinesFormat,
        splitWordsFormat;
export 'package:coqui_content/src/town_pack_loader.dart'
    show
        LoadedTownPack,
        TownAudioEntry,
        TownCastSpeedPreset,
        TownCastVoice,
        TownCastVoices,
        TownPackLoader,
        TownPackValidationException,
        TownPackValidationIssue;
