/// The English words of the home chips (`home_chips.dart`). Course-language words are data (`shell_names.dart`).
library;

/// The streak pill: "1 day", "6 days".
String streakLabel(int days) => '$days ${days == 1 ? 'day' : 'days'}';

/// What a screen reader says of the language pill.
String languagePillLabel(String englishName, String level) =>
    '$englishName, level $level. Change language.';

/// What a screen reader says of the streak pill.
String streakPillLabel(int days) => 'Streak: ${streakLabel(days)}';
