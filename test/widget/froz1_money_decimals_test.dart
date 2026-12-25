// FROZ-1: مبالغُ شاشات الخزينة ولوحة الأعمار وأداء الفروع تتبع خاناتِ العملة
// (`AppConstants.decimalPlaces`) لا خانتين ثابتتين.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/treasury_metrics_panel_picpos.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/treasury_movements_list_picpos.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/treasury_safe_card_picpos.dart';
import 'package:picpos_erp/presentation/widgets/dashboard_kpi_widgets.dart';

void main() {
  Future<void> show(WidgetTester tester, Widget child) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: Center(child: SizedBox(width: 900, child: child)),
            ),
          ),
        ),
      );

  testWidgets('بثلاث خانات: البطاقةُ والحركةُ والإجماليُّ وأعمارُ الذمم',
      (tester) async {
    expect(AppConstants.decimalPlaces, 3);
    await show(
      tester,
      const TreasurySafeCardPicpos(
          name: 'ص', safeType: 'cash', balance: 1234.567, isDefault: false),
    );
    expect(find.textContaining('1,234.567'), findsOneWidget);

    await show(
      tester,
      const TreasuryMovementRowPicpos(
          isReceipt: true,
          voucherNumber: 'RV-1',
          time: 't',
          party: 'p',
          safeName: 's',
          amount: 0.125),
    );
    expect(find.textContaining('0.125'), findsOneWidget);

    await show(tester, const TreasuryHeroAmountPicpos(amount: 10.005));
    expect(find.textContaining('10.005'), findsOneWidget);

    await show(
      tester,
      const ARAgingWidget(buckets: [], totalOutstanding: 1234.567),
    );
    expect(find.textContaining('1,234.567'), findsOneWidget);
  });

  test('لا صيغةَ مبلغٍ بخانتين ثابتتين في هذه الملفّات', () {
    const files = [
      'lib/presentation/treasury_picpos/widgets/treasury_metrics_panel_picpos.dart',
      'lib/presentation/treasury_picpos/widgets/treasury_movements_list_picpos.dart',
      'lib/presentation/treasury_picpos/widgets/treasury_safe_card_picpos.dart',
      'lib/presentation/treasury/widgets/daily_closing_dialog.dart',
      'lib/presentation/treasury/widgets/treasury_closing_tab.dart',
      'lib/presentation/treasury/widgets/treasury_metrics_panel.dart',
      'lib/presentation/treasury/widgets/treasury_safe_card.dart',
      'lib/presentation/widgets/dashboard_kpi_widgets.dart',
      'lib/presentation/screens/branch_performance_screen.dart',
    ];
    final fixed = RegExp(r'''NumberFormat\(\s*'#,##0\.00'|'0\.00 \$\{''');
    final offenders = [
      for (final path in files)
        if (File(path)
            .readAsLinesSync()
            .where((l) => !l.trimLeft().startsWith('//'))
            .any(fixed.hasMatch))
          path,
    ];
    expect(offenders, isEmpty);
  });
}
