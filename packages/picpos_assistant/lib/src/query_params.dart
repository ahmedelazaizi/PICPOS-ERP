/// استخراج الفترة واسم الطرف والحساب والصنف من نص السؤال محلياً (دراسة
/// التوجيه §3.4). دالة نقية حتمية: نفس النص ونفس الساعة ⇒ نفس الناتج؛ لا بيانات
/// شركة ولا تخمين ولا تصحيح: النص المستخرج يُمرَّر كما كُتب والشاشة تبحث به.
///
/// تُستدعى قبل الترتيب: [ExtractedParams.residualQuestion] هو السؤال بعد حذف
/// مقاطع الفترة وأسماء الأطراف (فلا تُحسب «كلمات مجهولة» تُسقط الثقة)، وتبقى
/// كلمة المحفّز («العميل») فيه لأنها تدل على نوع السؤال.
///
/// قواعد ثابتة: اليوم أولاً في التاريخ الرقمي؛ تاريخ مستحيل ⇒ يُهمَل المعامل
/// لا السؤال؛ `from > to` ⇒ يُبادَلان؛ الأسبوع يبدأ السبت؛ الشهر والربع
/// والسنة النسبية («هذا/الحالي») حتى اليوم، والمسمّاة بلا تحديد كاملة.
library;

import 'arabic_text.dart';
import 'dialect_lexicon.dart' show kInterrogatives;
import 'engine_api.dart';
import 'query_params_tables.dart';

/// ناتج الاستخراج.
class ExtractedParams {
  const ExtractedParams({
    this.period,
    this.party,
    this.partyKind,
    this.account,
    this.product,
    required this.residualQuestion,
  });

  final AssistantPeriod? period;
  final AssistantTextParam? party;

  /// `customer` أو `supplier` من محفّز الطرف، وإلا null (تحدده البطاقة).
  final String? partyKind;
  final AssistantTextParam? account;
  final AssistantTextParam? product;

  /// السؤال بعد حذف المقاطع المستخرجة (للترتيب).
  final String residualQuestion;

  bool get isEmpty =>
      period == null && party == null && account == null && product == null;
}

/// أقصى طول للمدخل المفحوص (السؤال أصلاً يُقصّ عند 500 حرف في المحرك).
const int _kMaxInput = 1000;
const int _kMaxSegmentWords = 4;
const int _kMaxNameLength = 40;

final Set<String> _interrogatives = normalizedSet(
    [for (final l in kInterrogatives.values) ...l]);

/// يستخرج المعاملات من [rawQuestion] بساعة [now].
ExtractedParams extract(String rawQuestion, DateTime now) {
  final text = rawQuestion.length > _kMaxInput
      ? rawQuestion.substring(0, _kMaxInput)
      : rawQuestion;
  return _Extractor(text, now).run();
}

/// هل أول كلمة من [normalized] (نص الاسم المطبَّع) اسم حساب دليل شائع
/// («البنك الأهلي»، «الصندوق»)؟ قائمة مغلقة ([kAccountNameHints]).
bool looksLikeAccountName(String normalized) {
  final first = normalized.trim().split(' ').first;
  if (first.isEmpty) return false;
  final bare = first.length > 3 && first.startsWith('ال') ? first.substring(2) : first;
  return kAccountNameHints.contains(bare);
}

/// فترة نسبية ثابتة تُحسب من الساعة وحدها (للفترة الافتراضية في البطاقة).
/// null لما لا يُحسب بلا نص (شهر مسمّى، مدى…).
AssistantPeriod? simplePeriod(AssistantPeriodKind kind, DateTime now) {
  final t = DateTime(now.year, now.month, now.day);
  AssistantPeriod mk(DateTime from, DateTime to, String label) =>
      _period(kind, from, to, label, null);
  switch (kind) {
    case AssistantPeriodKind.today:
      return mk(t, t, 'اليوم');
    case AssistantPeriodKind.yesterday:
      final y = DateTime(t.year, t.month, t.day - 1);
      return mk(y, y, 'أمس');
    case AssistantPeriodKind.thisWeek:
      return mk(_weekStart(t), t, 'هذا الأسبوع');
    case AssistantPeriodKind.lastWeek:
      final s = _weekStart(t);
      return mk(DateTime(s.year, s.month, s.day - 7),
          DateTime(s.year, s.month, s.day - 1), 'الأسبوع الماضي');
    case AssistantPeriodKind.thisMonth:
      return mk(DateTime(t.year, t.month, 1), t, 'هذا الشهر');
    case AssistantPeriodKind.monthToDate:
      return mk(DateTime(t.year, t.month, 1), t, 'من أول الشهر');
    case AssistantPeriodKind.lastMonth:
      return mk(DateTime(t.year, t.month - 1, 1), DateTime(t.year, t.month, 0),
          'الشهر الماضي');
    case AssistantPeriodKind.thisYear:
      return mk(DateTime(t.year, 1, 1), t, 'هذه السنة');
    case AssistantPeriodKind.lastYear:
      return mk(DateTime(t.year - 1, 1, 1), DateTime(t.year - 1, 12, 31),
          'السنة الماضية');
    default:
      return null;
  }
}

/// بداية الأسبوع (السبت) الذي يقع فيه [d].
DateTime _weekStart(DateTime d) =>
    DateTime(d.year, d.month, d.day - (d.weekday - DateTime.saturday) % 7);

AssistantPeriod _period(AssistantPeriodKind kind, DateTime from, DateTime to,
        String label, String? source) =>
    AssistantPeriod(
      kind: kind,
      from: DateTime(from.year, from.month, from.day),
      to: DateTime(to.year, to.month, to.day, 23, 59, 59),
      label: label,
      sourceText: source,
    );

String _fmt(DateTime d) => '${d.day}/${d.month}/${d.year}';

/// يوم صالح فعلاً في التقويم الميلادي؟
DateTime? _validDay(int y, int m, int d) {
  if (y < 2000 || y > 2100 || m < 1 || m > 12 || d < 1 || d > 31) return null;
  final dt = DateTime(y, m, d);
  return dt.year == y && dt.month == m && dt.day == d ? dt : null;
}

// ===========================================================================
// التجزئة
// ===========================================================================

final RegExp _edgePunct =
    RegExp(r'^[^\p{L}\p{N}\p{M}]+|[^\p{L}\p{N}\p{M}]+$', unicode: true);
final RegExp _trailPunct = RegExp(r'[^\p{L}\p{N}\p{M}]$', unicode: true);
final RegExp _lamDigit =
    RegExp('^\u0644\u0640?(?=[0-9\u0660-\u0669\u06F0-\u06F9])');
final RegExp _dateLike = RegExp(r'^[0-9][0-9/\-]*$');
final RegExp _hasDigit = RegExp(r'\d');
final RegExp _smallInt = RegExp(r'^\d{1,2}$');
final RegExp _ymd = RegExp(r'^(\d{4})[/-](\d{1,2})[/-](\d{1,2})$');
final RegExp _dmy = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$');
final RegExp _dm = RegExp(r'^(\d{1,2})/(\d{1,2})$');
final RegExp _yearTok = RegExp(r'^(20\d\d|2100)$');

String _ascii(String s) {
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    if (r >= 0x0660 && r <= 0x0669) {
      b.writeCharCode(0x30 + r - 0x0660);
    } else if (r >= 0x06F0 && r <= 0x06F9) {
      b.writeCharCode(0x30 + r - 0x06F0);
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

class _Tok {
  _Tok(this.raw, this.norm, this.piece, {this.punctAfter = false});

  /// الكلمة كما كُتبت (بلا ترقيم الأطراف).
  final String raw;

  /// الصورة المطبَّعة (التاريخ الرقمي يبقى بفواصله لاتينياً).
  final String norm;

  /// رقم القطعة (المفصولة بفراغ) في السؤال الأصلي.
  final int piece;

  /// أتبع الكلمةَ علامةُ ترقيم (فاصلة، علامة استفهام…).
  bool punctAfter;
}

/// تاريخ أو مدى تاريخ مقروء: [from] و[to] اليوم نفسه للتاريخ اليومي.
class _D {
  _D(this.len, this.from, this.to, {this.valid = true, this.monthLevel = false});
  final int len;
  final DateTime from;
  final DateTime to;
  final bool valid;
  final bool monthLevel;
}

class _PHit {
  _PHit(this.len, this.period);
  final int len;

  /// null = مقطع فترة مفهوم الشكل لكن تاريخه مستحيل (يُحذف ولا يُعتمد).
  final AssistantPeriod? period;
}

class _Trig {
  _Trig(this.type, this.kind, this.start, {this.selfFirst = false});
  final String type; // party | account | product
  final String? kind;

  /// فهرس أول كلمة من المقطع.
  final int start;

  /// الكلمة المحفّزة نفسها هي أول كلمة من الاسم («لأحمد»).
  final bool selfFirst;
}

class _Extractor {
  _Extractor(String text, DateTime now)
      : today = DateTime(now.year, now.month, now.day),
        pieces = text.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList() {
    _tokenize();
  }

  final DateTime today;
  final List<String> pieces;
  final List<_Tok> toks = <_Tok>[];
  int get n => toks.length;

  void _tokenize() {
    for (var p = 0; p < pieces.length; p++) {
      final piece = pieces[p];
      var core = piece.replaceAll(_edgePunct, '');
      final trailing = _trailPunct.hasMatch(piece);
      if (core.isEmpty) {
        if (piece == '-' || piece == '–' || piece == '—') {
          toks.add(_Tok('-', '-', p));
        } else if (toks.isNotEmpty) {
          toks.last.punctAfter = true;
        }
        continue;
      }
      final lam = _lamDigit.firstMatch(core);
      if (lam != null) {
        toks.add(_Tok('ل', 'ل', p));
        core = core.substring(lam.end);
      }
      final a = _ascii(core);
      final norm = _dateLike.hasMatch(a)
          ? a
          : (normalizeArabic(core).isEmpty ? a : normalizeArabic(core));
      toks.add(_Tok(core, norm, p, punctAfter: trailing));
    }
  }

  // ------------------------------------------------------------------------
  // مطابقة العبارات
  // ------------------------------------------------------------------------

  /// «للشهر» ← «الشهر»، «لشهر» ← «شهر»، «لمارس» ← «مارس».
  List<String> _variants(String w) => <String>[
        w,
        if (w.length > 3 && w.startsWith('لل')) 'ال${w.substring(2)}',
        if (w.length > 2 && w.startsWith('ل')) w.substring(1),
      ];

  bool _tokIs(int i, String word, {bool lam = false}) {
    if (i >= n) return false;
    final w = toks[i].norm;
    return lam ? _variants(w).contains(word) : w == word;
  }

  /// طول أطول عبارة من [phrases] تبدأ عند [i] (0 = لا تطابق).
  int _phrase(List<List<String>> phrases, int i) {
    for (final p in phrases) {
      if (i + p.length > n) continue;
      var ok = true;
      for (var k = 0; k < p.length && ok; k++) {
        ok = _tokIs(i + k, p[k], lam: k == 0);
      }
      if (ok) return p.length;
    }
    return 0;
  }

  /// اسم شهر عند [j]: (الطول، الرقم) أو null.
  (int, int)? _monthAt(int j) {
    for (final e in kMonthNames) {
      if (j + e.key.length > n) continue;
      var ok = true;
      for (var k = 0; k < e.key.length && ok; k++) {
        ok = _tokIs(j + k, e.key[k], lam: k == 0);
      }
      if (ok) return (e.key.length, e.value);
    }
    return null;
  }

  int? _yearAt(int j) =>
      j < n && _yearTok.hasMatch(toks[j].norm) ? int.parse(toks[j].norm) : null;

  // ------------------------------------------------------------------------
  // التواريخ
  // ------------------------------------------------------------------------

  /// آخر يوم من الشهر.
  DateTime _monthEnd(int y, int m) => DateTime(y, m + 1, 0);

  /// الشهر المسمّى بلا سنة: أحدث وقوع غير مستقبلي.
  int _recentYear(int month) =>
      DateTime(today.year, month, 1).isAfter(today) ? today.year - 1 : today.year;

  _D? _numericDate(int i) {
    final w = toks[i].norm;
    Match? m;
    int y, mo, d;
    if ((m = _ymd.firstMatch(w)) != null) {
      y = int.parse(m!.group(1)!);
      mo = int.parse(m.group(2)!);
      d = int.parse(m.group(3)!);
    } else if ((m = _dmy.firstMatch(w)) != null) {
      d = int.parse(m!.group(1)!);
      mo = int.parse(m.group(2)!);
      y = int.parse(m.group(3)!);
    } else if ((m = _dm.firstMatch(w)) != null) {
      d = int.parse(m!.group(1)!);
      mo = int.parse(m.group(2)!);
      y = today.year;
    } else {
      return null;
    }
    final day = _validDay(y, mo, d);
    return day == null
        ? _D(1, today, today, valid: false)
        : _D(1, day, day);
  }

  /// تاريخ (أو شهر مسمّى/رقمي) يبدأ عند [i]، أو null.
  _D? _dateAt(int i) {
    if (i >= n) return null;
    final num = _numericDate(i);
    if (num != null) return num;
    final w = toks[i].norm;
    // «5 مارس [2026]».
    if (_smallInt.hasMatch(w)) {
      final day = int.parse(w);
      final mn = _monthAt(i + 1);
      if (day >= 1 && day <= 31 && mn != null) {
        final y = _yearAt(i + 1 + mn.$1);
        final len = 1 + mn.$1 + (y == null ? 0 : 1);
        final dt = _validDay(y ?? _recentYear(mn.$2), mn.$2, day);
        return dt == null
            ? _D(len, today, today, valid: false)
            : _D(len, dt, dt);
      }
    }
    // «[شهر] مارس [2026]» و«شهر 3 [2026]».
    final hasShahr = _tokIs(i, 'شهر', lam: true) || _tokIs(i, 'الشهر', lam: true);
    final j = hasShahr ? i + 1 : i;
    final mn = _monthAt(j);
    if (mn != null) {
      final y = _yearAt(j + mn.$1);
      final name = toks[j].norm;
      if (kAmbiguousMonthNames.contains(name) && !hasShahr && y == null) {
        return null;
      }
      final yy = y ?? _recentYear(mn.$2);
      return _D((j - i) + mn.$1 + (y == null ? 0 : 1), DateTime(yy, mn.$2, 1),
          _monthEnd(yy, mn.$2),
          monthLevel: true);
    }
    if (hasShahr && j < n && _smallInt.hasMatch(toks[j].norm)) {
      final mo = int.parse(toks[j].norm);
      if (mo >= 1 && mo <= 12) {
        final y = _yearAt(j + 1);
        final yy = y ?? _recentYear(mo);
        return _D((j - i) + 1 + (y == null ? 0 : 1), DateTime(yy, mo, 1),
            _monthEnd(yy, mo),
            monthLevel: true);
      }
    }
    return null;
  }

  String _source(int from, int len) =>
      toks.sublist(from, from + len).map((t) => t.raw).join(' ');

  _PHit? _periodAt(int i) {
    final w = toks[i].norm;
    final mtdPhrases = kPeriodPhrases[AssistantPeriodKind.monthToDate]!;

    // «من … [إلى …]» وما شابهها.
    if (w == 'من' || w == 'منذ') {
      final mtd = _phrase(mtdPhrases, i);
      if (mtd > 0) {
        return _PHit(
            mtd,
            simplePeriod(AssistantPeriodKind.monthToDate, today)!
                .copyWithSource(_source(i, mtd)));
      }
      var j = i + 1;
      var skipped = 0;
      while (j < n && skipped < 2 && kRangeStartFillers.contains(toks[j].norm)) {
        j++;
        skipped++;
      }
      final d1 = _dateAt(j);
      if (d1 == null) return null;
      var end = j + d1.len;
      _D? d2;
      var c = end;
      if (c < n && (kRangeConnectors.contains(toks[c].norm) || toks[c].norm == '-')) {
        c++;
        var s2 = 0;
        while (c < n && s2 < 2 && kRangeEndFillers.contains(toks[c].norm)) {
          c++;
          s2++;
        }
        d2 = _dateAt(c);
        if (d2 != null) end = c + d2.len;
      }
      final len = end - i;
      if (!d1.valid || (d2 != null && !d2.valid)) return _PHit(len, null);
      final DateTime from, to;
      if (d2 == null) {
        from = d1.from;
        to = today.isBefore(d1.from) ? d1.to : today;
      } else {
        from = d1.from.isBefore(d2.from) ? d1.from : d2.from;
        to = d1.to.isAfter(d2.to) ? d1.to : d2.to;
      }
      return _PHit(
          len,
          _period(AssistantPeriodKind.custom, from, to,
              '${_fmt(from)} — ${_fmt(to)}', _source(i, len)));
    }

    // «حتى/لغاية/لحد X»: حتى تاريخ.
    if (kAsOfConnectors.contains(w)) {
      var j = i + 1;
      var skipped = 0;
      while (j < n && skipped < 2 && kRangeEndFillers.contains(toks[j].norm)) {
        j++;
        skipped++;
      }
      final d = _dateAt(j);
      if (d != null) {
        final len = j + d.len - i;
        if (!d.valid) return _PHit(len, null);
        return _PHit(
            len,
            _period(
                AssistantPeriodKind.asOf,
                DateTime(d.to.year, d.to.month, 1),
                d.to,
                'حتى ${_fmt(d.to)}',
                _source(i, len)));
      }
    }

    // «آخر/نهاية الشهر [الماضي]»: حتى تاريخ آخر يوم (الأطول أولاً).
    final lastEnd = _phrase(kLastMonthEndPhrases, i);
    final curEnd = lastEnd > 0 ? 0 : _phrase(kMonthEndPhrases, i);
    if (lastEnd > 0 || curEnd > 0) {
      final last = lastEnd > 0;
      final end = _monthEnd(today.year, today.month - (last ? 1 : 0));
      return _PHit(
          last ? lastEnd : curEnd,
          _period(AssistantPeriodKind.asOf, DateTime(end.year, end.month, 1),
              end, 'حتى ${_fmt(end)}', _source(i, last ? lastEnd : curEnd)));
    }

    // فترات نسبية ثابتة (الأطول عبر كل الأنواع أولاً).
    var bestLen = 0;
    AssistantPeriodKind? bestKind;
    for (final e in kPeriodPhrases.entries) {
      final l = _phrase(e.value, i);
      if (l > bestLen) {
        bestLen = l;
        bestKind = e.key;
      }
    }
    if (bestKind != null) {
      return _PHit(bestLen,
          simplePeriod(bestKind, today)!.copyWithSource(_source(i, bestLen)));
    }

    // الربع.
    final q = _quarterAt(i);
    if (q != null) return q;

    // تاريخ أو شهر مسمّى.
    final d = _dateAt(i);
    if (d != null) {
      if (!d.valid) return _PHit(d.len, null);
      if (d.monthLevel) {
        return _PHit(
            d.len,
            _period(AssistantPeriodKind.month, d.from, d.to,
                '${kMonthLabels[d.from.month - 1]} ${d.from.year}',
                _source(i, d.len)));
      }
      return _PHit(
          d.len,
          _period(AssistantPeriodKind.custom, d.from, d.to, _fmt(d.from),
              _source(i, d.len)));
    }

    // سنة.
    final isYearWord = _tokIs(i, 'سنه', lam: true) ||
        _tokIs(i, 'عام', lam: true) ||
        _tokIs(i, 'السنه', lam: true) ||
        _tokIs(i, 'العام', lam: true);
    final y = _yearAt(isYearWord ? i + 1 : i);
    if (y != null) {
      final len = isYearWord ? 2 : 1;
      return _PHit(
          len,
          _period(AssistantPeriodKind.year, DateTime(y, 1, 1),
              DateTime(y, 12, 31), '$y', _source(i, len)));
    }
    return null;
  }

  static const List<String> _ordinalLabels = <String>[
    'الأول', 'الثاني', 'الثالث', 'الرابع',
  ];

  AssistantPeriod _quarter(int year, int q, {DateTime? clipTo, String? source}) {
    final from = DateTime(year, (q - 1) * 3 + 1, 1);
    return _period(AssistantPeriodKind.quarter, from,
        clipTo ?? DateTime(year, q * 3 + 1, 0),
        'الربع ${_ordinalLabels[q - 1]} $year', source);
  }

  _PHit? _quarterAt(int i) {
    final curQ = (today.month - 1) ~/ 3 + 1;
    final cur = _phrase(kThisQuarterPhrases, i);
    if (cur > 0) {
      return _PHit(cur, _quarter(today.year, curQ, clipTo: today, source: _source(i, cur)));
    }
    final last = _phrase(kLastQuarterPhrases, i);
    if (last > 0) {
      final y = curQ == 1 ? today.year - 1 : today.year;
      return _PHit(last, _quarter(y, curQ == 1 ? 4 : curQ - 1, source: _source(i, last)));
    }
    if (!(_tokIs(i, 'الربع', lam: true) || _tokIs(i, 'ربع'))) return null;
    final ord = i + 1 < n ? kQuarterOrdinals[toks[i + 1].norm] : null;
    if (ord != null) {
      final yr = _yearAt(i + 2);
      final len = 2 + (yr == null ? 0 : 1);
      var year = yr ?? today.year;
      if (yr == null && DateTime(year, (ord - 1) * 3 + 1, 1).isAfter(today)) {
        year--;
      }
      return _PHit(len, _quarter(year, ord, source: _source(i, len)));
    }
    // «للربع» بلا تحديد ⇒ الربع الحالي حتى اليوم.
    if (_tokIs(i, 'الربع', lam: true)) {
      return _PHit(1, _quarter(today.year, curQ, clipTo: today, source: _source(i, 1)));
    }
    return null;
  }

  // ------------------------------------------------------------------------
  // الطرف والحساب والصنف
  // ------------------------------------------------------------------------

  bool _isMainTrigger(String w) =>
      kCustomerTriggers.contains(w) ||
      kSupplierTriggers.contains(w) ||
      kProductTriggers.contains(w) ||
      kAccountTriggers.contains(w);

  static final Set<String> _lamStop = normalizedSet(const [
    'لازم', 'لكل', 'لكن', 'لما', 'لماذا', 'لانه', 'لاني', 'للي', 'لفتره', 'لهذا',
  ]);

  List<_PHit?> starts = const [];

  /// الكلمة تسبقها كلمة تسمح بمحفّز تابع: «كشف»، «حساب»، أو محفّز.
  bool _prevAllows(int i) {
    if (i == 0) return false;
    final p = toks[i - 1].norm;
    return kStatementWords.contains(p) ||
        kAccountTriggers.contains(p) ||
        _isMainTrigger(p);
  }

  bool _isLamDependent(int i) {
    final w = toks[i].norm;
    return w.length >= 4 &&
        w.startsWith('ل') &&
        !w.startsWith('لل') &&
        isArabicToken(w) &&
        !_isMainTrigger(w) &&
        !kSegmentSeparators.contains(w) &&
        !kRangeConnectors.contains(w) &&
        !_lamStop.contains(w) &&
        starts[i] == null &&
        _prevAllows(i);
  }

  bool _isWordDependent(int i) =>
      kDependentTriggers.contains(toks[i].norm) && _prevAllows(i);

  _Trig? _trigAt(int i) {
    final w = toks[i].norm;
    if (kCustomerTriggers.contains(w)) return _Trig('party', 'customer', i + 1);
    if (kSupplierTriggers.contains(w)) return _Trig('party', 'supplier', i + 1);
    if (kProductTriggers.contains(w)) return _Trig('product', null, i + 1);
    if (kAccountTriggers.contains(w)) {
      // «كشف حساب العميل X» و«كشف حساب لأحمد»: محفّز طرف لا حساب.
      if (i + 1 < n &&
          (kCustomerTriggers.contains(toks[i + 1].norm) ||
              kSupplierTriggers.contains(toks[i + 1].norm) ||
              _isWordDependent(i + 1) ||
              _isLamDependent(i + 1))) {
        return null;
      }
      return _Trig('account', null, i + 1);
    }
    if (_isWordDependent(i)) return _Trig('party', _kindBefore(i), i + 1);
    if (_isLamDependent(i)) {
      return _Trig('party', _kindBefore(i), i, selfFirst: true);
    }
    return null;
  }

  /// نوع الطرف من محفّز العميل/المورد الذي يسبق التابع مباشرة.
  String? _kindBefore(int i) {
    final p = toks[i - 1].norm;
    return kCustomerTriggers.contains(p)
        ? 'customer'
        : (kSupplierTriggers.contains(p) ? 'supplier' : null);
  }

  bool _isSeparator(int j) {
    final w = toks[j].norm;
    return starts[j] != null ||
        kSegmentSeparators.contains(w) ||
        _isMainTrigger(w) ||
        _hasDigit.hasMatch(w) ||
        kRangeConnectors.contains(w) ||
        kDependentTriggers.contains(w) ||
        _isLamDependent(j) ||
        w == '-';
  }

  /// «لأحمد» ← «أحمد» (يُسقط لام الجر الملتصقة، مع تطويلها إن وُجد).
  String _dropLam(String raw) {
    var r = raw.substring(1);
    if (r.startsWith('\u0640')) r = r.substring(1);
    return r;
  }

  ExtractedParams run() {
    starts = [for (var i = 0; i < n; i++) _periodAt(i)];
    final removed = <int>{}; // أرقام القطع المحذوفة من السؤال المتبقي
    final taken = <int>{}; // فهارس الكلمات المستهلكة

    AssistantPeriod? period;
    for (var i = 0; i < n; i++) {
      final h = starts[i];
      if (h == null) continue;
      period = h.period;
      for (var k = i; k < i + h.len && k < n; k++) {
        taken.add(k);
        removed.add(toks[k].piece);
      }
      // «خلال الشهر الماضي»: حرف الربط الملاصق للفترة يسقط معها.
      if (i > 0 && kPeriodLeadIns.contains(toks[i - 1].norm)) {
        taken.add(i - 1);
        removed.add(toks[i - 1].piece);
      }
      break;
    }

    AssistantTextParam? party, account, product;
    String? partyKind;
    for (var i = 0; i < n; i++) {
      if (taken.contains(i)) continue;
      final t = _trigAt(i);
      if (t == null) continue;
      final seg = <int>[];
      int? filler;
      var j = t.start;
      if (t.selfFirst) {
        seg.add(i);
        j = i + 1;
      } else if (j < n && kNameFillers.contains(toks[j].norm)) {
        filler = j;
        j++;
      }
      while (j < n && seg.length < _kMaxSegmentWords) {
        if (taken.contains(j) || _isSeparator(j)) break;
        seg.add(j);
        final stop = toks[j].punctAfter;
        j++;
        if (stop) break;
      }
      if (seg.isEmpty) continue;
      final words = [
        for (var k = 0; k < seg.length; k++)
          (t.selfFirst && k == 0) ? _dropLam(toks[seg[k]].raw) : toks[seg[k]].raw,
      ];
      final norms = [for (final w in words) normalizeArabic(w)];
      if (norms.any(_interrogatives.contains)) continue;
      var raw = words.join(' ');
      var normalized = norms.join(' ');
      if (norms.every(kGenericNameWords.contains)) {
        final cashName = t.type == 'party' &&
                norms.length == 1 &&
                kCashCustomerWords.contains(norms.first)
            ? (t.kind == 'customer'
                ? kCashCustomerName
                : t.kind == 'supplier'
                    ? kCashSupplierName
                    : null)
            : null;
        if (cashName == null) continue;
        raw = cashName;
        normalized = normalizeArabic(cashName);
      }
      if (raw.length > _kMaxNameLength || raw.isEmpty) continue;
      final p = AssistantTextParam(raw: raw, normalized: normalized);
      if (t.type == 'party') {
        if (party != null) continue;
        party = p;
        partyKind = t.kind;
      } else if (t.type == 'account') {
        if (account != null) continue;
        account = p;
      } else {
        if (product != null) continue;
        product = p;
      }
      // التابع الصريح («بتاع») لا معنى له بلا اسمه فيُحذف معه.
      final dep = !t.selfFirst && _isWordDependent(t.start - 1) ? t.start - 1 : null;
      for (final k in [...seg, ?filler, ?dep]) {
        taken.add(k);
        removed.add(toks[k].piece);
      }
      i = seg.last;
    }

    final residual = [
      for (var p = 0; p < pieces.length; p++)
        if (!removed.contains(p)) pieces[p],
    ].join(' ');
    return ExtractedParams(
      period: period,
      party: party,
      partyKind: partyKind,
      account: account,
      product: product,
      residualQuestion: residual,
    );
  }
}

extension on AssistantPeriod {
  AssistantPeriod copyWithSource(String source) => AssistantPeriod(
        kind: kind,
        from: from,
        to: to,
        label: label,
        sourceText: source,
      );
}
