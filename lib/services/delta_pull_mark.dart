/// علامة سحب جدول، كما تُحفظ في `_watermark__<table>`.
///
/// `ثوانٍ` بعد سحب اكتمل، و`ثوانٍ:معرّف` بعد سحب أوقفه سقف الصفحات: كل صف حتى
/// هذا المؤشر طُبِّق. بالوقت وحده يعود السحب التالي إلى أول صف يحمل الختم نفسه،
/// فلا يصل ما فوق السقف حين تُختم صفوف كثيرة في ثانية واحدة (ر1). برنامج أقدم
/// لا يقرأ الشكل الثاني فيسحب الجدول كاملاً، ولا يفوته شيء.
class DeltaPullMark {
  const DeltaPullMark(this.seconds, [this.id]);

  final int seconds;
  final int? id;

  DateTime get since => DateTime.fromMillisecondsSinceEpoch(seconds * 1000);

  static DeltaPullMark? parse(String? raw) {
    final parts = (raw ?? '').split(':');
    final seconds = int.tryParse(parts.first);
    if (seconds == null) return null;
    return DeltaPullMark(
        seconds, parts.length > 1 ? int.tryParse(parts[1]) : null);
  }

  /// حيث يقف سحب بلغ السقف. المعرّف يُحفظ فقط إن سبق الختم [serverTime]: ثانية
  /// لم تنته بعد قد يُختم فيها صف أصغر معرّفاً.
  static DeltaPullMark atCap(int seconds, int? id, int? serverTime) =>
      DeltaPullMark(
          seconds, serverTime != null && seconds < serverTime ? id : null);

  @override
  String toString() => id == null ? '$seconds' : '$seconds:$id';
}
