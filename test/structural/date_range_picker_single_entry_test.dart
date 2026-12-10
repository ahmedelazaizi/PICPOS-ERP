// DEFECT-316: نافذة اختيار نطاق الفترة تُعرض من دالة مركزية واحدة
// (`showPicposDateRangePicker`)، لأن `showDateRangePicker` يرسم
// `DateRangePickerDialog` بحجم `MediaQuery.sizeOf` أي بملء الشاشة على
// سطح المكتب ولا يُصلحه `builder`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// الملفات الوحيدة المسموح لها بالاستدعاء المباشر، وهي تحت `screens/**`
/// المجمَّدة بقرار المالك (تبقى على سلوكها القائم). لا تُوسَّع.
const _frozenExceptions = <String>{
  'lib/presentation/screens/coa/coa_dialogs.dart',
  'lib/presentation/screens/branch_performance_screen.dart',
  'lib/presentation/screens/distribution/distribution_collections_tab.dart',
  'lib/presentation/screens/party_statement/party_statement_table.dart',
  'lib/presentation/screens/opex_expenses_tab.dart',
  'lib/presentation/screens/quotations/quotations_tab.dart',
  'lib/presentation/screens/reports/expenses_report_screen.dart',
  'lib/presentation/screens/reports/category_profit_report_screen.dart',
  'lib/presentation/screens/reports/purchase_returns_report_screen.dart',
  'lib/presentation/screens/reports/sales_by_classification_report_async.dart',
  'lib/presentation/screens/reports/sales_returns_report_screen.dart',
  'lib/presentation/screens/reports/top_products_report_screen.dart',
};

const _central = 'lib/presentation/widgets/picpos_date_range_dialog.dart';

String _stripComments(String s) => s
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .split('\n')
    .map((l) => l.replaceFirst(RegExp(r'//.*$'), ''))
    .join('\n');

void main() {
  test('لا استدعاء مباشر لـ showDateRangePicker في presentation خارج المركزية',
      () {
    final offenders = <String>[];
    for (final e in Directory('lib/presentation').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      final rel = e.path.replaceAll('\\', '/');
      if (_frozenExceptions.contains(rel)) continue;
      if (_stripComments(e.readAsStringSync()).contains('showDateRangePicker(')) {
        offenders.add(rel);
      }
    }
    expect(offenders, isEmpty,
        reason: 'استعمل showPicposDateRangePicker بدل الاستدعاء المباشر');
  });

  test('الدالة المركزية تعرض DateRangePickerDialog لا showDateRangePicker', () {
    final code = _stripComments(File(_central).readAsStringSync());
    expect(code.contains('showDateRangePicker('), isFalse);
    expect(code.contains('DateRangePickerDialog('), isTrue);
  });

  test('قائمة الاستثناءات المجمَّدة موجودة فعلاً وما زالت تستدعي مباشرة', () {
    for (final f in _frozenExceptions) {
      final file = File(f);
      expect(file.existsSync(), isTrue, reason: f);
      expect(_stripComments(file.readAsStringSync()),
          contains('showDateRangePicker('),
          reason: '$f لم يعد يحتاج استثناءً: احذفه من القائمة');
    }
  });
}
