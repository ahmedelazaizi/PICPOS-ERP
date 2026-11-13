// بيانُ أثر كلّ حالةٍ من حالات سند التحويل على المخزون (بلاغ المختبِر).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/stock_transfer_picpos/transfer_actions.dart';
import 'package:picpos_erp/presentation/stock_transfer_picpos/transfer_state_banner.dart';

void main() {
  test('stock effect per state matches the owner rule', () {
    for (final s in ['requested', 'approved']) {
      expect(transferStateInfo(s).stockEffect, contains('لا أثر'), reason: s);
    }
    expect(transferStateInfo('in_transit').stockEffect, contains('قيد الطريق'));
    expect(transferStateInfo('received').stockEffect, contains('الوجهة'));
    expect(transferStateInfo('cancelled').stockEffect, contains('لم يتحرّك'));
  });

  test('legacy documents are read-only', () {
    final doc = <String, Object?>{'state': 'legacy_done', 'legacy': true, 'createdBy': 1};
    expect(
      transferActionsFor(doc, canTransfer: true, canApprove: true, isAdmin: true, userId: 2),
      isEmpty,
    );
  });

  testWidgets('banner renders for each state without overflow', (tester) async {
    for (final s in ['requested', 'approved', 'in_transit', 'received', 'received_short', 'legacy_done']) {
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.rtl,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(1024, 768)),
          child: Material(child: SizedBox(width: 400, child: TransferStateBanner(state: s))),
        ),
      ));
      expect(find.byKey(const ValueKey('transfer-state-banner')), findsOneWidget, reason: s);
      expect(tester.takeException(), isNull, reason: s);
    }
  });
}
