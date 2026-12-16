import type { TownPromptOption } from '@coqui/contracts';

interface ProofDay {
  readonly locale: string;
  readonly recognitionLocale: string;
  readonly direction: 'ltr' | 'rtl';
  readonly script: 'Latn' | 'Arab';
  readonly partner: string;
  readonly seed: number;
  readonly speaker: string;
  readonly homeTaps: readonly (readonly [string, string, string])[];
  readonly shopTaps: readonly (readonly [string, string, string])[];
  readonly greeting: readonly [string, string];
  readonly waterPrompts: readonly string[];
  readonly accepted: readonly {
    item: string;
    spoken: string;
    prompt?: string;
    response?: string;
  }[];
  readonly wrong: readonly [string, string, string, string, string];
  readonly unrecognized: readonly [string, string, number, string];
  readonly quiet: readonly TownPromptOption[];
  readonly normalization: readonly (readonly [string, string])[];
  readonly renders: readonly (readonly [string, string, string])[];
}

export const proofDays: Readonly<Record<'fr' | 'ar', ProofDay>> = {
  fr: {
    locale: 'fr-FR', recognitionLocale: 'fr-FR', direction: 'ltr', script: 'Latn', partner: 'Henri',
    seed: 542, speaker: 'epicier',
    homeTaps: [['ta_home_clock', 'item_clock', 'tap_clock'], ['ta_home_key', 'item_key', 'tap_key']],
    shopTaps: [['ta_shop_croissant', 'item_croissant', 'tap_croissant']],
    greeting: ['fr_g_morning', "Bonjour ! Qu'est-ce qu'il vous faut ce matin ?"],
    waterPrompts: ["Prenez l'eau, s'il vous plaît.", "Vous voulez de l'eau aujourd'hui ?"],
    accepted: [
      { item: 'item_jam', spoken: 'de la confiture', prompt: "Vous voulez de la confiture aujourd'hui ?", response: 'Parfait ! Voici la confiture.' },
      ...["l'œuf", 'un oeuf', '3 œufs', '3 oeufs'].map((spoken) => ({ item: 'item_egg', spoken })),
    ],
    wrong: ['item_apple', 'un croissant', 'item_croissant', 'Pardon, le croissant ? Vous vouliez autre chose ?', 'une pomme'],
    unrecognized: ['item_bread', 'du pain', 0.2, "Pardon ? Vous pouvez répéter, s'il vous plaît ?"],
    quiet: [
      { id: 'rule_quiet_shop_partitive', label: "Je voudrais du pain et de la confiture, s'il vous plaît.", clipId: 'fr_quiet_partitive', itemId: null },
      { id: 'rule_quiet_shop_elision', label: "Je prends de l'eau et une orange, s'il vous plaît.", clipId: 'fr_quiet_elision', itemId: null },
    ],
    normalization: [['3 œufs', 'trois oeufs'], ["l'ŒUF", 'l oeuf'], ['2 baguettes', 'deux baguettes'], ['1 croissant', 'un croissant'], ['5', 'cinq']],
    renders: [
      ['rule_prompt_partitive', 'item_bread', "Vous voulez du pain aujourd'hui ?"],
      ['rule_prompt_partitive', 'item_water', "Vous voulez de l'eau aujourd'hui ?"],
      ['rule_prompt_elided', 'item_orange', "Prenez l'orange, s'il vous plaît."],
      ['rule_prompt_countable', 'item_baguette', 'Voici une baguette. Vous en voulez ?'],
      ['rule_prompt_home', 'item_clock', "Regarde l'horloge chez toi."],
      ['rule_order_measure_1', 'item_water', "Je prends une bouteille d'eau, s'il vous plaît."],
      ['rule_order_measure_1', 'item_oil', "Je prends une bouteille d'huile, s'il vous plaît."],
      ['rule_speech_missed', 'item_milk', "D'accord, je vous mets le lait."],
    ],
  },
  ar: {
    locale: 'ar-XA', recognitionLocale: 'ar-SA', direction: 'rtl', script: 'Arab', partner: 'أبو كريم',
    seed: 543, speaker: 'baqqal',
    homeTaps: [['ta_home_window', 'item_window', 'tap_window'], ['ta_home_key', 'item_key', 'tap_key']],
    shopTaps: [],
    greeting: ['ar_g_morning', 'صباح الخير! ماذا تحتاج هذا الصباح؟'],
    waterPrompts: ['هل تحتاج زجاجة ماء اليوم؟'],
    accepted: [
      { item: 'item_apple', spoken: 'تفاحتان', prompt: 'هل تريد التفاحة اليوم؟', response: 'ممتاز! تفضل التفاحة.' },
      { item: 'item_apple', spoken: '٣ تفاحات' },
      { item: 'item_bread', spoken: 'خُبْزٌ', response: 'ممتاز! تفضل الخبز.' },
    ],
    wrong: ['item_loaf', 'كوب', 'item_cup', 'عفواً، الكوب؟ هل تريد شيئاً آخر؟', 'رغيفان'],
    unrecognized: ['item_milk', 'عفواً؟', 0.9, 'عفواً؟ هل يمكنك الإعادة من فضلك؟'],
    quiet: [
      { id: 'rule_quiet_shop_staples', label: 'أريد خبزاً وحليباً من فضلك.', clipId: 'ar_quiet_staples', itemId: null },
      { id: 'rule_quiet_shop_fruit', label: 'أريد تفاحتين وكوب شاي من فضلك.', clipId: 'ar_quiet_fruit', itemId: null },
    ],
    normalization: [
      ['خُبْزٌ', 'خبز'], ['تُفَّاحَة', 'تفاحة'], ['شـــاي', 'شاي'], ['ارز', 'ارز'], ['أرز', 'ارز'],
      ['اكواب', 'اكواب'], ['أكواب', 'اكواب'], ['3 تفاحات', 'ثلاثة تفاحات'], ['٣ تفاحات', 'ثلاثة تفاحات'],
      ['5 أرغفة', 'خمسة ارغفة'], ['٥ أرغفة', 'خمسة ارغفة'],
    ],
    renders: [
      ['rule_tap_object', 'item_apple', 'التفاحة'],
      ['rule_prompt_shop_countable', 'item_apple', 'هل تريد التفاحة اليوم؟'],
      ['rule_prompt_shop_measurable', 'item_water', 'هل تحتاج زجاجة ماء اليوم؟'],
      ['rule_prompt_home', 'item_window', 'انظر إلى النافذة في البيت.'],
      ['rule_order_singular_1', 'item_loaf', 'أريد رغيف من فضلك.'],
      ['rule_order_dual_2', 'item_apple', 'أريد تفاحتين من فضلك.'],
      ['rule_order_dual_2', 'item_loaf', 'أريد رغيفين من فضلك.'],
      ['rule_order_measure_1', 'item_coffee', 'أريد فنجان قهوة من فضلك.'],
      ['rule_speech_missed', 'item_milk', 'حسناً، سأعطيك الحليب.'],
    ],
  },
};

export const proofDigitWords = {
  fr: {
    "0": "zéro",
    "1": "un",
    "2": "deux",
    "3": "trois",
    "4": "quatre",
    "5": "cinq",
    "6": "six",
    "7": "sept",
    "8": "huit",
    "9": "neuf",
    "10": "dix",
    "11": "onze",
    "12": "douze",
    "13": "treize",
    "14": "quatorze",
    "15": "quinze",
    "16": "seize",
    "17": "dix-sept",
    "18": "dix-huit",
    "19": "dix-neuf",
    "20": "vingt",
    "30": "trente",
    "40": "quarante",
    "50": "cinquante",
    "60": "soixante",
    "70": "soixante-dix",
    "80": "quatre-vingts",
    "90": "quatre-vingt-dix",
    "100": "cent",
  },
  ar: {
    "0": "صفر",
    "1": "واحد",
    "2": "اثنان",
    "3": "ثلاثة",
    "4": "أربعة",
    "5": "خمسة",
    "6": "ستة",
    "7": "سبعة",
    "8": "ثمانية",
    "9": "تسعة",
    "10": "عشرة",
    "11": "أحد عشر",
    "12": "اثنا عشر",
    "13": "ثلاثة عشر",
    "14": "أربعة عشر",
    "15": "خمسة عشر",
    "16": "ستة عشر",
    "17": "سبعة عشر",
    "18": "ثمانية عشر",
    "19": "تسعة عشر",
    "20": "عشرون",
    "30": "ثلاثون",
    "40": "أربعون",
    "50": "خمسون",
    "60": "ستون",
    "70": "سبعون",
    "80": "ثمانون",
    "90": "تسعون",
    "100": "مائة",
    "٠": "صفر",
    "١": "واحد",
    "٢": "اثنان",
    "٣": "ثلاثة",
    "٤": "أربعة",
    "٥": "خمسة",
    "٦": "ستة",
    "٧": "سبعة",
    "٨": "ثمانية",
    "٩": "تسعة",
    "١٠": "عشرة",
    "١١": "أحد عشر",
    "١٢": "اثنا عشر",
    "١٣": "ثلاثة عشر",
    "١٤": "أربعة عشر",
    "١٥": "خمسة عشر",
    "١٦": "ستة عشر",
    "١٧": "سبعة عشر",
    "١٨": "ثمانية عشر",
    "١٩": "تسعة عشر",
    "٢٠": "عشرون",
    "٣٠": "ثلاثون",
    "٤٠": "أربعون",
    "٥٠": "خمسون",
    "٦٠": "ستون",
    "٧٠": "سبعون",
    "٨٠": "ثمانون",
    "٩٠": "تسعون",
    "١٠٠": "مائة",
  },
} as const;
