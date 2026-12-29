import '../../core/i18n/tr.dart';

// حساب النسب على وحدات صغرى صحيحة (1,444.500 د = 1444500)، فلا يدخل كسر
// ثنائي بين الجدول والمؤشر والملف المصدَّر. التقريب إلى الأبعد عن الصفر.

/// [amount] ÷ [count] مقرّباً، أو `null` حين المقام صفر.
int? divideMinor(int amount, int count) {
  if (count == 0) return null;
  final negative = amount.isNegative != count.isNegative;
  final n = amount.abs(), d = count.abs();
  final rounded = (2 * n + d) ~/ (2 * d);
  return negative ? -rounded : rounded;
}

/// [part] من [whole] بأجزاء من عشرة آلاف: 4000 = 40.00%. `null` حين المقام صفر.
int? shareBasisPoints(int part, int whole) => divideMinor(part * 10000, whole);

String formatBasisPoints(int basisPoints) {
  final a = basisPoints.abs();
  final sign = basisPoints < 0 ? '-' : '';
  return '$sign${a ~/ 100}.${(a % 100).toString().padLeft(2, '0')}%';
}

/// تغيّر قيمة عن فترتها المرجعية: (الحالي − المرجعي) ÷ |المرجعي|.
///
/// المقام بقيمته المطلقة كي تتبع إشارة النسبة اتجاه التغير: خسارة 100 صارت 50
/// تحسّن (+50%) لا تراجع.
///
/// الدالة الوحيدة لمعدل التغير في المركز. المرجعي صفر ← «غير قابلة للاحتساب»،
/// لا صفر ولا 100%.
class ReportChange {
  const ReportChange({required this.reference, required this.current});

  final int reference;
  final int current;

  int get difference => current - reference;

  int? get basisPoints => shareBasisPoints(difference, reference.abs());

  String get text {
    final value = basisPoints;
    return value == null
        ? tr('غير قابلة للاحتساب')
        : formatBasisPoints(value);
  }
}
