/// قواعدُ اسم الطاولة — لا طاولتَين بنفس الاسم.
///
/// النطاقُ: **كلُّ الطاولات الفعّالة في القاعدة**. لا عمودَ فرعٍ على
/// `RestaurantTables` ولا على `TableSections` (القاعدةُ فرعٌ واحدٌ لكلّ
/// تثبيت)، وأضيقُ من ذلك (القسمُ وحدَه) يسمح بـ«طاولة ١» في الصالة و«طاولة ١»
/// في التراس فيحار النادلُ والمطبخُ على التذكرة. فأشدُّ نطاقٍ له معنًى هو
/// القاعدة كلُّها.
///
/// المقارنةُ بعد التطبيع: الفراغاتُ تُطوى، والحروفُ اللاتينيّةُ صغيرة، وتُوحَّد
/// صورُ الألف (أإآٱ) والياء/الألف المقصورة والتاء المربوطة/الهاء، وتُحذف
/// التشكيلُ والتطويل، والأرقامُ الهنديّةُ تُكتب غربيّة — فـ«طاولة ١» و«طاولة 1»
/// و«طاولَة  ١» اسمٌ واحد.
String normalizeTableName(String name) {
  final buf = StringBuffer();
  for (final rune in name.runes) {
    // تشكيلٌ (064B–065F, 0670) وتطويل (0640).
    if ((rune >= 0x064B && rune <= 0x065F) ||
        rune == 0x0670 ||
        rune == 0x0640) {
      continue;
    }
    // أرقامٌ عربيّةٌ هنديّة ٠–٩ وفارسيّة ۰–۹ → 0–9.
    if (rune >= 0x0660 && rune <= 0x0669) {
      buf.writeCharCode(0x30 + rune - 0x0660);
      continue;
    }
    if (rune >= 0x06F0 && rune <= 0x06F9) {
      buf.writeCharCode(0x30 + rune - 0x06F0);
      continue;
    }
    switch (rune) {
      case 0x0623: // أ
      case 0x0625: // إ
      case 0x0622: // آ
      case 0x0671: // ٱ
        buf.write('\u0627');
      case 0x0649: // ى
      case 0x06CC: // ی
        buf.write('\u064A');
      case 0x0629: // ة
        buf.write('\u0647');
      default:
        buf.writeCharCode(rune);
    }
  }
  return buf
      .toString()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// اسمٌ مكرَّر — يُرمى من طبقة البيانات، وتعرضه الواجهةُ، ويُحوَّل في الخادم
/// إلى `422` برمز [code].
class TableNameDuplicateException implements Exception {
  const TableNameDuplicateException(this.name);

  static const String code = 'table_name_duplicate';

  final String name;

  String get message =>
      'يوجد طاولة بنفس الاسم «$name» — اختر اسماً مختلفاً';

  @override
  String toString() => message;
}
