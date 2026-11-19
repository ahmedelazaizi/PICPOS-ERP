/// وسمُ «المستلَم/الباقي» للنقد داخل `sales_invoices.notes` (دون تغيير مخطط).
///
/// الصيغةُ هي نفسُها التي يكتبها مسارُ الهاتف (`api_routes_m1_pos.dart`)
/// وموثَّقةٌ في `.agents/qa/cash_tendered_change.md`:
/// `[[picpos_cash_tender:v1:<tendered>:<change>]]` بثلاث منازل.
///
/// ⚠️ المبلغُ المستحَقُّ (`paid`/`cashPaid`) هو وحدَه ما يدخل القيدَ والخزنةَ
/// والوردية؛ هذا الوسمُ **عرضٌ للإيصال فقط**.
///
/// 🔒 الوسمُ لا يُوثَق به إلا إن كتبه **الخادمُ/المتحكّمُ** وحدَه: كلُّ نصٍّ
/// قادمٍ من مستخدمٍ أو عميلٍ يمرّ بـ[scrub] قبل أن يدخل `notes`، و[parse]
/// لا تقبل إلا وسماً واحداً في آخر النصّ أو قبله مباشرةً لاحقةُ الإلغاء/
/// الاستبدال المعروفة.
class CashTenderTag {
  const CashTenderTag({required this.tendered, required this.change});

  final double tendered;
  final double change;

  static const String _token = 'picpos_cash_tender';

  static final RegExp _pattern = RegExp(
    r'\[\[picpos_cash_tender:v1:(\d{1,12}(?:\.\d{1,3})?):(\d{1,12}(?:\.\d{1,3})?)\]\](?:\s*\n\[ملغي\].*|\|exch:[^|]*\|ex(?:sale|ret):[^|]*)?\s*$',
  );

  /// أيُّ شيءٍ يشبه الوسمَ (مغلقاً أو لا، بأيّ حالة أحرف) — للتعقيم.
  static final RegExp _loose = RegExp(
    r'\[\[\s*picpos_cash_tender[^\]]*(\]\])?',
    caseSensitive: false,
  );
  static final RegExp _looseToken = RegExp(_token, caseSensitive: false);

  /// سقفُ المستلَم المعقول لمستحَقٍّ [due]: `10×due + 100` وبحدٍّ أعلى 1e9.
  static double maxTenderedFor(double due) {
    final cap = due * 10 + 100;
    return cap > 1e9 ? 1e9 : cap;
  }

  /// وسمٌ للمستلَم [tendered] مقابل المستحَقِّ نقداً [due]؛ `null` إن نقص المستلَم
  /// عن المستحَقّ أو تجاوز السقفَ أو لم يكن عدداً سليماً (فلا يُكتب وسمٌ كاذب).
  /// الحسابُ بالمليم الصحيح فلا يخرج باقٍ سالب (`-0.001`).
  static CashTenderTag? forDue({required double tendered, required double due}) {
    if (!tendered.isFinite || !due.isFinite || tendered < 0 || due < 0) {
      return null;
    }
    if (tendered > maxTenderedFor(due)) return null;
    final t = (tendered * 1000).round();
    final d = (due * 1000).round();
    if (t < d) return null;
    return CashTenderTag(tendered: t / 1000, change: (t - d) / 1000);
  }

  String encode() =>
      '[[picpos_cash_tender:v1:${tendered.toStringAsFixed(3)}:${change.toStringAsFixed(3)}]]';

  /// يضيف الوسمَ إلى ملاحظاتٍ قائمة بنفس فاصل مسار الهاتف ` | `.
  /// الملاحظاتُ تُعقَّم أولاً فلا يبقى وسمٌ سواه.
  static String appendTo(String? notes, CashTenderTag tag) {
    final old = (scrub(notes) ?? '').trim();
    return old.isEmpty ? tag.encode() : '$old | ${tag.encode()}';
  }

  /// ملاحظاتُ حوار تعديل فاتورة: النصُّ المحرَّر مُعقَّماً، والوسمُ الأصليُّ
  /// [original] (المخفيُّ عن الحقل) يُعاد إلحاقُه **فقط** إن لم يتغيّر
  /// الجانبُ المالي ([financialUnchanged])، وإلا سقط فلا يبقى باقٍ قديم.
  static String? keepAfterEdit(
    String? edited,
    CashTenderTag? original, {
    required bool financialUnchanged,
  }) {
    final clean = (scrub(edited) ?? '').trim();
    if (original == null || !financialUnchanged) {
      return clean.isEmpty ? null : clean;
    }
    return appendTo(clean, original);
  }

  /// يحذف من نصٍّ قادمٍ من العميل كلَّ ما يشبه الوسمَ — حتى المبتور أو
  /// المبنيَّ بتجميعِ ما يبقى بعد الحذف (يُكرَّر إلى الثبات).
  static String? scrub(String? text) {
    if (text == null) return null;
    var cur = text;
    while (true) {
      final next =
          cur.replaceAll(_loose, '').replaceAll(_looseToken, '');
      if (next == cur) return cur;
      cur = next;
    }
  }

  /// الوسمُ الوحيدُ الواقعُ في **آخر** [notes] أو قبله مباشرةً لاحقةُ إلغاءٍ/
  /// استبدالٍ معروفة، وإلا `null` (تعدّدُ الوسم أو وجودُه في الوسط عبثٌ).
  static CashTenderTag? parse(String? notes) {
    if (notes == null) return null;
    if (_looseToken.allMatches(notes).length != 1) return null;
    final m = _pattern.firstMatch(notes);
    if (m == null) return null;
    return CashTenderTag(
      tendered: double.parse(m.group(1)!),
      change: double.parse(m.group(2)!),
    );
  }

  /// الملاحظاتُ بلا أيّ وسمٍ (وبلا فاصلٍ يتيم)؛ `null` إن لم يبقَ شيء.
  static String? strip(String? notes) {
    if (notes == null) return null;
    final parts = scrub(notes)!
        .split(' | ')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    return parts.isEmpty ? null : parts.join(' | ');
  }

  /// ملاحظاتُ الإيصال المعروضة: الأصليةُ بلا الوسم، يتبعها سطرُ
  /// «المستلَم · الباقي» مقروءاً — وتبقى [notes] كما هي حين لا أثرَ لوسم.
  /// وسمٌ غيرُ صالحٍ (مزوَّر/مكرَّر) يُحذف ولا يُعرض.
  static String? forReceipt(String? notes, {String locale = 'ar'}) {
    if (notes == null || !_looseToken.hasMatch(notes)) return notes;
    final tag = parse(notes);
    final rest = strip(notes);
    if (tag == null) return rest;
    final line = locale == 'en'
        ? 'Received: ${tag.tendered.toStringAsFixed(3)} | '
            'Change: ${tag.change.toStringAsFixed(3)}'
        : 'المستلَم: ${tag.tendered.toStringAsFixed(3)} | '
            'الباقي: ${tag.change.toStringAsFixed(3)}';
    return rest == null ? line : '$rest | $line';
  }
}
