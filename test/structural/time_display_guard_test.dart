// FROZ-1: وقتُ اليوم المعروضُ يمرّ من `formatClock`/`formatDateClock` كي يتبع
// نظامَ ويندوز 12/24. كلُّ صيغةِ ساعةٍ يدويّةٍ أو `DateFormat` بساعةٍ في `lib/`
// ممنوعةٌ إلا المذكورةَ أدناه بعددها وسببها.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _patterns = <RegExp>[
  // `DateFormat('… HH:mm')` · `DateFormat('hh:mm a')` · `DateFormat.jm()`
  RegExp(r'''DateFormat\(\s*(['"])(?:(?!\1)[^\n])*?[HhkKj](?:(?!\1)[^\n])*\1'''),
  RegExp(r'DateFormat\.(?:j|H)\w*\('),
  RegExp(r'\.add_[jH]\w*\('),
  // `${dt.hour.toString().padLeft(2, '0')}` · `'${dt.hour}:…'`
  RegExp(r'\.hour(?:\.toString\(\)|\}(?=[^\n]{0,30}\.padLeft|:))'),
  RegExp(r"\$\{'\$\{[\w.]+\.hour\}'\.padLeft"),
  // `invoiceDate.toString().substring(0, 16)`
  RegExp(r'(?:At|Date|date|time)\)?\s*\.toString\(\)\s*\.substring\(0,\s*1[3-9]\)'),
];

/// ملفٌّ ← (عددُ المواضع، لماذا ليست عرضاً يتبع ويندوز).
const _allowed = <String, (int, String)>{
  'lib/core/utils/date_utils.dart': (2, 'أداةٌ بلا مستدعٍ للعرض'),
  'lib/core/logging/app_logger.dart': (1, 'سجلٌّ تقنيّ'),
  'lib/core/services/backup_service.dart': (1, 'اسمُ ملف'),
  'lib/data/database/daos/hr_attendance_dao.dart': (1, 'نصُّ تدقيقٍ مخزَّن'),
  'lib/data/database/daos/offers_dao.dart': (2, 'مقارنةٌ بقيمةٍ مخزَّنة'),
  'lib/domain/models/offer_rules.dart': (2, 'مقارنةٌ بقيمةٍ مخزَّنة'),
  'lib/domain/usecases/sales/hold_order_usecase.dart': (1, 'رقمُ مستند'),
  'lib/presentation/hr_picpos/hr_attendance_labels.dart': (1, 'حقلُ إدخال'),
  'lib/presentation/pos/providers/cart_controller.dart': (1, 'رقمُ مستند'),
  'lib/presentation/pos/providers/pos_closing_controller.dart': (1, 'رقمٌ/اسمُ ملف'),
  'lib/presentation/pos/screens/table_pos_kitchen_send.dart': (1, 'رقمُ مستند'),
  'lib/presentation/screens/stock_movements_screen.dart': (1, 'اسمُ ملف التصدير'),
  'lib/presentation/screens/tables/table_order_dialogs.dart': (1, 'رقمُ مستند'),
  'lib/presentation/screens/widgets/manufacturing/production_dialog_analytics.dart':
      (1, 'رقمُ مستند'),
  'lib/services/aclas_sdk_ffi.dart': (1, 'بروتوكولُ الجهاز'),
  'lib/services/audit_report_generator.dart': (1, 'بلا مستدعٍ'),
  'lib/services/error_handler.dart': (1, 'سجلٌّ تقنيّ'),
  'lib/services/excel_export_helper.dart': (1, 'اسمُ ملف'),
};

int _hits(String source) {
  // التعليقاتُ ليست كوداً يعرض.
  final code = source.replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');
  return _patterns.fold(0, (n, p) => n + p.allMatches(code).length);
}

void main() {
  test('الحارسُ يلتقط أشكالَ الساعة اليدويّة', () {
    for (final sample in [
      "DateFormat('yyyy-MM-dd HH:mm')",
      "intl.DateFormat('hh:mm a', 'ar')",
      "DateFormat(\n 'MM/dd HH:mm',\n )",
      'DateFormat.jm()',
      r"'${dt.hour.toString().padLeft(2, '0')}:x'",
      r"'${dt.hour}:${dt.minute}'",
      'invoice.invoiceDate.toString().substring(0, 16)',
      'c.detectedAt.toString().substring(0, 16)',
    ]) {
      expect(_hits(sample), greaterThan(0), reason: sample);
    }
    expect(_hits("DateFormat('yyyy-MM-dd'); DateFormat('d/M');"), 0);
  });

  test('لا وقتَ معروضاً خارج formatClock', () {
    final found = <String, int>{};
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      if (path.endsWith('.g.dart') ||
          path == 'lib/core/utils/time_display.dart') {
        continue;
      }
      final hits = _hits(entity.readAsStringSync());
      if (hits > 0) found[path] = hits;
    }
    final offenders = [
      for (final e in found.entries)
        if (e.value > (_allowed[e.key]?.$1 ?? 0)) '${e.key}: ${e.value}',
    ];
    expect(offenders, isEmpty,
        reason: 'استعمل formatClock/formatDateClock:\n${offenders.join('\n')}');
  });
}
