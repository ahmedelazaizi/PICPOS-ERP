import 'package:intl/intl.dart';

import '../../core/i18n/tr.dart';
import '../../core/utils/time_display.dart';
import 'report_contract.dart';
import 'report_math.dart';

/// يحوّل قيم `ReportResult` إلى نص معروض. لا يحسب ولا يقرّب مبلغاً.
class ReportValueFormat {
  const ReportValueFormat({required this.decimalPlaces});

  /// من النتيجة نفسها لا من إعداد الجهاز: المبلغ وحدات صغرى بهذه المنازل.
  final int decimalPlaces;

  static final NumberFormat _grouped = NumberFormat('#,##0', 'en');
  static final NumberFormat _quantity = NumberFormat('#,##0.###', 'en');
  static final NumberFormat _plain = NumberFormat('0.######', 'en');
  static final NumberFormat _times = NumberFormat('#,##0.00', 'en');

  /// علامة الخلية التي لا قيمة لها.
  static const String empty = '—';

  String measure(ReportMeasure measure, num? value) =>
      value == null ? empty : amount(measure.type, value);

  String amount(ReportValueType type, num value) => switch (type) {
        ReportValueType.money => money(value.toInt()),
        ReportValueType.quantity => _quantity.format(value),
        ReportValueType.percent => formatBasisPoints(value.toInt()),
        ReportValueType.minutes => _duration(value.toInt()),
        ReportValueType.count ||
        ReportValueType.days =>
          _grouped.format(value),
        ReportValueType.times => _times.format(value),
      };

  /// قسمة صحيحة على نص، فلا يمر المبلغ بكسر ثنائي.
  String money(int minor) {
    final digits = minor.abs().toString().padLeft(decimalPlaces + 1, '0');
    final split = digits.length - decimalPlaces;
    final whole = _grouped.format(int.parse(digits.substring(0, split)));
    final sign = minor < 0 ? '-' : '';
    return decimalPlaces == 0
        ? '$sign$whole'
        : '$sign$whole.${digits.substring(split)}';
  }

  String _duration(int minutes) {
    final sign = minutes < 0 ? '-' : '';
    final m = minutes.abs();
    return '$sign${m ~/ 60}:${_two(m % 60)}';
  }

  String field(ReportField field, Object? value) {
    if (value == null || value == '') return empty;
    if (value is DateTime) {
      return switch (field.type) {
        ReportFieldType.dateTime => ltrMoment(value),
        ReportFieldType.month => day(value).substring(0, 7),
        _ => day(value),
      };
    }
    return value is num ? _plain.format(value) : '$value';
  }

  /// بأرقام لاتينية في اللغتين، كبقية أرقام الجدول.
  static String day(DateTime value) =>
      '${value.year}-${_two(value.month)}-${_two(value.day)}';

  static String _two(int value) => value.toString().padLeft(2, '0');

  static String count(int value) => _grouped.format(value);

  static String quantity(num value) => _quantity.format(value);

  static String plain(num value) => _plain.format(value);
}

/// تاريخ ووقت داخل جملة عربية: بلا عزل ينقلب إلى «10:15 27-12-2026».
String ltrMoment(DateTime moment) => '\u2066${formatDateClock(moment)}\u2069';

/// نص المؤشر غير القابل للحساب (متوسط بلا فواتير).
String get reportNotCalculable => tr('غير قابلة للاحتساب');
