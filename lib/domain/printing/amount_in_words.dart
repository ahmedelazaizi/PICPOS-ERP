// التفقيط — مبلغٌ بالأرقام إلى عبارةٍ عربيّة («فقط … لا غير»).
//
// دالّةٌ خالصة: لا `package:flutter` ولا `package:pdf` ولا قراءةُ إعدادات.
// العملةُ تُمرَّر اسماً وفئةً فرعيّةً، فلا يعرف هذا الملفُّ أين خُزِّنت.
//
// ── قواعدُ التمييز (ما بعد العدد) ────────────────────────────────────────
//   ١        ⇒ «دينارٌ واحد»          (المفرد + «واحد»)
//   ٢        ⇒ «ديناران»              (المثنّى وحدَه)
//   ٣–١٠     ⇒ «دنانير»              (الجمع)
//   ١١–٩٩    ⇒ «ديناراً»             (المفرد المنصوب)
//   ١٠٠…     ⇒ يُحكم بآخر خانتين: ٠ ⇒ «دينار» (مئةُ دينار)، ١١–٩٩ ⇒ «ديناراً»،
//              ٣–١٠ ⇒ «دنانير»، ١–٢ ⇒ «ديناراً»
// ومثالُ المالك: ١٢٥٫٥٠٠ دينار ⇒ «فقط مئة وخمسة وعشرون ديناراً وخمسمئة
// فلس لا غير».
//
// ⚠️ عبارةٌ **عربيّةٌ دائماً**: لا نسخةَ إنجليزيّة لها بعد، فمستندٌ بـ`locale: en`
// يحمل العبارةَ العربيّةَ كما هي ولا يُسقطها.
library;

/// صيغُ اسمٍ معدودٍ — المفردُ والمثنّى والجمعُ والمفردُ المنصوب (التمييز).
class CountedNoun {
  const CountedNoun({
    required this.singular,
    required this.dual,
    required this.plural,
    required this.accusative,
    String? dualConstruct,
  }) : dualConstruct = dualConstruct ?? dual;

  /// اسمٌ بصيغةٍ واحدةٍ لكلّ الأعداد — لعملةٍ لا نعرف تصريفَها.
  const CountedNoun.invariant(String name)
    : singular = name,
      dual = name,
      plural = name,
      accusative = name,
      dualConstruct = name;

  final String singular;
  final String dual;
  final String plural;
  final String accusative;

  /// المثنّى حين يليه معدودٌ بالإضافة: «ألفا دينار» لا «ألفان دينار».
  final String dualConstruct;
}

/// عملةٌ بفئتها الرئيسة والفرعيّة.
class WordsCurrency {
  const WordsCurrency({
    required this.major,
    required this.minor,
    required this.subunitsPerUnit,
  });

  final CountedNoun major;

  /// `null` ⇒ لا اسمَ للفئة الفرعيّة؛ يُكتب الكسرُ رقماً «و٥٠٠/١٠٠٠».
  final CountedNoun? minor;
  final int subunitsPerUnit;

  static const jod = WordsCurrency(
    major: CountedNoun(
      singular: 'دينار',
      dual: 'ديناران',
      plural: 'دنانير',
      accusative: 'ديناراً',
    ),
    minor: CountedNoun(
      singular: 'فلس',
      dual: 'فلسان',
      plural: 'فلوس',
      accusative: 'فلساً',
    ),
    subunitsPerUnit: 1000,
  );

  static const egp = WordsCurrency(
    major: CountedNoun(
      singular: 'جنيه',
      dual: 'جنيهان',
      plural: 'جنيهات',
      accusative: 'جنيهاً',
    ),
    minor: CountedNoun(
      singular: 'قرش',
      dual: 'قرشان',
      plural: 'قروش',
      accusative: 'قرشاً',
    ),
    subunitsPerUnit: 100,
  );

  /// عملةٌ من رمزها. الرمزُ المعروفُ يأخذ تصريفَه الكامل؛ وغيرُه يأخذ
  /// [nameAr] (أو الرمزَ نفسَه إن غاب) بصيغةٍ واحدةٍ وكسرٍ رقميٍّ مئويّ —
  /// أصدقُ من تخمين فئةٍ فرعيّةٍ لا نعرفها.
  factory WordsCurrency.fromCode(String? code, {String? nameAr}) {
    switch ((code ?? '').trim().toUpperCase()) {
      case 'JOD':
        return jod;
      case 'EGP':
        return egp;
    }
    final name = (nameAr ?? '').trim();
    final fallback = name.isNotEmpty ? name : (code ?? '').trim();
    return WordsCurrency(
      major: CountedNoun.invariant(fallback.isEmpty ? 'وحدة' : fallback),
      minor: null,
      subunitsPerUnit: 100,
    );
  }
}

const _units = <String>[
  '',
  'واحد',
  'اثنان',
  'ثلاثة',
  'أربعة',
  'خمسة',
  'ستة',
  'سبعة',
  'ثمانية',
  'تسعة',
];

const _teens = <String>[
  'عشرة',
  'أحد عشر',
  'اثنا عشر',
  'ثلاثة عشر',
  'أربعة عشر',
  'خمسة عشر',
  'ستة عشر',
  'سبعة عشر',
  'ثمانية عشر',
  'تسعة عشر',
];

const _tens = <String>[
  '',
  '',
  'عشرون',
  'ثلاثون',
  'أربعون',
  'خمسون',
  'ستون',
  'سبعون',
  'ثمانون',
  'تسعون',
];

const _hundreds = <String>[
  '',
  'مئة',
  'مئتان',
  'ثلاثمئة',
  'أربعمئة',
  'خمسمئة',
  'ستمئة',
  'سبعمئة',
  'ثمانمئة',
  'تسعمئة',
];

const _thousand = CountedNoun(
  singular: 'ألف',
  dual: 'ألفان',
  plural: 'آلاف',
  accusative: 'ألفاً',
  dualConstruct: 'ألفا',
);

const _million = CountedNoun(
  singular: 'مليون',
  dual: 'مليونان',
  plural: 'ملايين',
  accusative: 'مليوناً',
  dualConstruct: 'مليونا',
);

const _billion = CountedNoun(
  singular: 'مليار',
  dual: 'ملياران',
  plural: 'مليارات',
  accusative: 'ملياراً',
  dualConstruct: 'ملياري',
);

/// أكبرُ مبلغٍ يُفقَّط — ما فوقه يُترك فارغاً لا يُخطَأ فيه.
const int _maxMajor = 999999999999;

/// عددٌ صحيحٌ بين ١ و٩٩٩ بالكلمات. «مئتا» حين لا شيءَ بعد المئتين: المعدودُ
/// بعدها بالإضافة («مئتا ألف»، «مئتا دينار»).
String _group(int g) {
  final h = g ~/ 100;
  final rest = g % 100;
  if (h == 2 && rest == 0) return 'مئتا';

  final parts = <String>[];
  if (h > 0) parts.add(_hundreds[h]);
  if (rest > 0) {
    if (rest < 10) {
      parts.add(_units[rest]);
    } else if (rest < 20) {
      parts.add(_teens[rest - 10]);
    } else {
      final u = rest % 10;
      final t = _tens[rest ~/ 10];
      parts.add(u == 0 ? t : '${_units[u]} و$t');
    }
  }
  return parts.join(' و');
}

/// صيغةُ التمييز لعددٍ [n] (> ٠) — انظر رأسَ الملف.
String _formFor(int n, CountedNoun noun) {
  if (n == 1) return noun.singular;
  if (n == 2) return noun.dual;
  final r = n % 100;
  if (r >= 3 && r <= 10) return noun.plural;
  if (r >= 11) return noun.accusative;
  return r == 0 ? noun.singular : noun.accusative;
}

/// عددٌ صحيحٌ موجبٌ ومعدودُه: «ثلاثة دنانير» · «ديناران» · «دينار واحد».
String _counted(int n, CountedNoun noun) {
  if (n == 1) return '${noun.singular} واحد';
  if (n == 2) return noun.dual;
  return '${_integerWords(n)} ${_formFor(n, noun)}';
}

/// العددُ كلماتٍ بلا معدود — حتى [_maxMajor].
String _integerWords(int n) {
  if (n == 0) return 'صفر';
  final scales = <(int, CountedNoun)>[
    (1000000000, _billion),
    (1000000, _million),
    (1000, _thousand),
  ];
  final parts = <String>[];
  var rest = n;
  for (final (size, noun) in scales) {
    final g = rest ~/ size;
    rest %= size;
    if (g == 0) continue;
    if (g == 1) {
      parts.add(noun.singular);
    } else if (g == 2) {
      // «ألفا» وحدَها حين لا شيءَ بعدها فيليها المعدودُ مباشرةً.
      parts.add(rest == 0 ? noun.dualConstruct : noun.dual);
    } else {
      parts.add('${_group(g)} ${_formFor(g, noun)}');
    }
  }
  if (rest > 0) parts.add(_group(rest));
  return parts.join(' و');
}

/// مبلغٌ بالكلمات بلا إطار «فقط/لا غير»؛ `''` للمبلغ السالب أو غير المحدود
/// أو الأكبر من ألف مليار.
///
/// السالبُ يُترك فارغاً عمداً: «سالب مئة دينار» على سندٍ ضريبيٍّ أسوأُ من
/// لا شيء، والمرتجعُ يحمل مبلغه موجباً أصلاً.
String amountToArabicWords(double amount, WordsCurrency currency) {
  if (amount.isNaN || amount.isInfinite || amount < 0) return '';

  final perUnit = currency.subunitsPerUnit;
  final totalMinor = (amount * perUnit).round();
  final major = totalMinor ~/ perUnit;
  final minor = totalMinor % perUnit;
  if (major > _maxMajor) return '';

  final parts = <String>[];
  if (major > 0 || minor == 0) {
    parts.add(
      major == 0
          ? 'صفر ${currency.major.singular}'
          : _counted(major, currency.major),
    );
  }
  if (minor > 0) {
    final minorNoun = currency.minor;
    parts.add(
      minorNoun == null
          ? '$minor/$perUnit'
          : _counted(minor, minorNoun),
    );
  }
  return parts.join(' و');
}

/// العبارةُ كاملةً بإطارها: «فقط … لا غير». `''` حين يتعذّر التفقيط.
String amountInWords(double amount, WordsCurrency currency) {
  final words = amountToArabicWords(amount, currency);
  return words.isEmpty ? '' : 'فقط $words لا غير';
}
