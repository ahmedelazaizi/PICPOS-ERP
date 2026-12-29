// خ-1: ما يراه المستخدم حين يستعيد الرئيسي نسخة: شريط لا يُخفى، وزرّا المراجعة
// لمن يملك النسخ الاحتياطي والاستعادة وحده.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/presentation/widgets/host_restored_notice.dart';
import 'package:picpos_erp/services/sync/host_epoch_follow.dart';

void main() {
  tearDown(() => HostEpochFollow.instance.pending.value = null);

  Future<void> pump(WidgetTester tester,
      {required bool manager,
      Future<HostRestoreReport> Function({bool resend})? recover}) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        hasPermissionProvider(PermissionCodes.settingsBackup)
            .overrideWith((_) async => manager),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Column(children: [
            const HostRestoredBanner(),
            HostRestoredPanel(recover: recover),
          ]),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('لا شيء يظهر والمزامنة تعمل', (tester) async {
    await pump(tester, manager: true);
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('الكاشير يرى أن البيع مستمر، ولا يملك زر المراجعة',
      (tester) async {
    HostEpochFollow.instance.pending.value = 'new';
    await pump(tester, manager: false);
    expect(find.textContaining('البيع هنا مستمر'), findsOneWidget);
    expect(find.textContaining('صلاحية النسخ الاحتياطي'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('الشاشة تذكر ما لا يُعاد وحده، والشريط أن الطاولات متوقفة',
      (tester) async {
    HostEpochFollow.instance.pending.value = 'new';
    await pump(tester, manager: true);
    for (final kind in ['فواتير الطاولات', 'موافقة مدير', 'إلغاء']) {
      expect(find.textContaining(kind), findsOneWidget, reason: kind);
    }
    expect(find.textContaining('الطاولات والبيع بنقاط الولاء متوقفة'), findsOneWidget);
  });

  testWidgets('المدير يراجع فتعود المزامنة ويُقال كم أُعيد', (tester) async {
    HostEpochFollow.instance.pending.value = 'new';
    final asked = <bool>[];
    await pump(tester, manager: true, recover: ({bool resend = true}) async {
      asked.add(resend);
      HostEpochFollow.instance.pending.value = null;
      return const HostRestoreReport(resent: 3, toReview: 1);
    });
    await tester.tap(find.text('مراجعة وإعادة إرسال الغائب'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(asked, [true]);
    expect(find.textContaining('يُعاد إرسال 3 حركة، و1'), findsOneWidget);
    expect(find.byType(HostRestoredBanner), findsOneWidget);
    expect(find.textContaining('البيع هنا مستمر'), findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('المتابعة دون إعادة إرسال تطلب تأكيداً', (tester) async {
    HostEpochFollow.instance.pending.value = 'new';
    final asked = <bool>[];
    await pump(tester, manager: true, recover: ({bool resend = true}) async {
      asked.add(resend);
      return const HostRestoreReport();
    });
    await tester.tap(find.text('المتابعة دون إعادة إرسال'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(asked, isEmpty);
    await tester.tap(find.text('المتابعة دون إعادة إرسال'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('متابعة'));
    await tester.pumpAndSettle(const Duration(seconds: 6));
    expect(asked, [false]);
  });
}
