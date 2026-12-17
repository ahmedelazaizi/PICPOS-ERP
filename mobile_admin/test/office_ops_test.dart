import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/app.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'office_ops_fixture.dart';
import 'support.dart';

const _activity = 3;

Future<void> _open(
  WidgetTester tester,
  AdminSession session, {
  String locale = 'ar',
  double scale = 1.0,
  Size size = const Size(411, 4000),
}) async {
  setSurface(tester, size);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(PicPosAdminApp(
    settings: PicPosAppSettings(locale: Locale(locale)),
    session: session,
    startInShell: true,
    initialDestination: _activity,
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('activity.tab.office')));
  await tester.pumpAndSettle();
}

Finder _row(String key) => find.byKey(Key('office.row.$key'));

void main() {
  setUpAll(loadTestFonts);
  final now = DateTime.now();
  final t0 = now.subtract(const Duration(minutes: 5));

  List<Map<String, Object?>> allTypes() => [
    opRow('sale:1', 'sale', t0, ref: 'INV-1', amount: '12.750'),
    opRow('sale_return:4', 'sale_return', t0.subtract(const Duration(minutes: 1)), ref: 'SRET-4', amount: '3.000'),
    opRow('shift_open:7', 'shift_open', t0.subtract(const Duration(minutes: 2)), status: 'open'),
    opRow('shift_close:7', 'shift_close', t0.subtract(const Duration(minutes: 3)), status: 'closed', amount: '500.000'),
    opRow('shift_force_close:8', 'shift_force_close', t0.subtract(const Duration(minutes: 4)),
        status: 'closed', note: 'الكاشير غادر'),
    opRow('invoice_void:2', 'invoice_void', t0.subtract(const Duration(minutes: 6)), status: 'cancelled', ref: 'INV-2', amount: '8.000'),
    opRow('expense:9', 'expense', t0.subtract(const Duration(minutes: 7)), status: 'posted', amount: '4.500'),
  ];

  testWidgets('every row type shows its Arabic title, amount and badge', (tester) async {
    final p = await tester.runAsync(OfficePhone.create) as OfficePhone;
    p.hold([await tester.runAsync(() => p.signed('all', allTypes())) as SignedPayload]);
    await _open(tester, p.session);
    for (final title in ['فاتورة بيع', 'مرتجع بيع', 'فتح وردية', 'إغلاق وردية', 'إغلاق قسري', 'إلغاء فاتورة', 'مصروف']) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    for (final a in ['12.750', '3.000', '500.000', '8.000', '4.500']) {
      expect(find.widgetWithText(AmountText, a), findsOneWidget, reason: a);
    }
    expect(find.text('بعد الضريبة'), findsOneWidget); // sales only
    expect(find.text('السبب: الكاشير غادر'), findsOneWidget);
    expect(find.text('المرجع: SRET-4'), findsOneWidget);
    expect(find.text('المستخدم: Ahmed'), findsWidgets);
    expect(find.text('مكتملة'), findsNWidgets(2));
    expect(find.text('ملغاة'), findsOneWidget);
    expect(find.textContaining('آخر تحديث'), findsWidgets);
  });

  testWidgets('grouped by local day, newest first, whatever order was signed', (tester) async {
    final p = await tester.runAsync(OfficePhone.create) as OfficePhone;
    final old = DateTime(now.year, now.month, now.day, 12).subtract(const Duration(days: 3));
    // Signed oldest first on purpose: the tab must still put the newest first.
    p.hold([
      await tester.runAsync(() => p.signed('all', [
        opRow('sale:old', 'sale', old, amount: '1.000'),
        opRow('sale:mid', 'sale', t0.subtract(const Duration(minutes: 30)), amount: '2.000'),
        opRow('sale:new', 'sale', t0, amount: '3.000'),
      ])) as SignedPayload,
    ]);
    await _open(tester, p.session);
    expect(find.text('اليوم'), findsOneWidget);
    final dy = [for (final k in ['new', 'mid', 'old']) tester.getTopLeft(_row('sale:$k')).dy];
    expect(dy[0] < dy[1] && dy[1] < dy[2], isTrue, reason: '$dy');
    final today = tester.getTopLeft(find.text('اليوم')).dy;
    expect(today < dy[0], isTrue);
  });

  testWidgets('filters: sales, returns, shifts, other', (tester) async {
    final p = await tester.runAsync(OfficePhone.create) as OfficePhone;
    p.hold([await tester.runAsync(() => p.signed('all', [
      ...allTypes(),
      opRow('mystery:1', 'refund_v2', t0.subtract(const Duration(minutes: 9))),
    ])) as SignedPayload]);
    await _open(tester, p.session);
    Future<void> pick(String f, List<String> shown) async {
      await tester.tap(find.byKey(Key('office.filter.$f')));
      await tester.pumpAndSettle();
      final all = [for (final r in allTypes()) r['key'] as String, 'mystery:1'];
      for (final k in all) {
        expect(_row(k), shown.contains(k) ? findsOneWidget : findsNothing, reason: '$f $k');
      }
    }
    await pick('sales', ['sale:1']);
    await pick('returns', ['sale_return:4']);
    await pick('shifts', ['shift_open:7', 'shift_close:7', 'shift_force_close:8']);
    await pick('other', ['invoice_void:2', 'expense:9', 'mystery:1']);
    await pick('all', [for (final r in allTypes()) r['key'] as String, 'mystery:1']);
  });

  testWidgets('a tampered snapshot is never drawn and the warning shows', (tester) async {
    final p = await tester.runAsync(OfficePhone.create) as OfficePhone;
    final good = await tester.runAsync(() => p.signed('all', allTypes())) as SignedPayload;
    p.hold([tampered(good)]);
    await _open(tester, p.session);
    expect(find.text('تعذّر التحقق من بيانات المكتب'), findsOneWidget);
    expect(_row('sale:1'), findsNothing);
    expect(find.text('999999.000'), findsNothing);
    expect(find.text('لم يرسل المكتب بعد آخر العمليات (يتطلب تحديث المكتب)'), findsOneWidget);
  });

  testWidgets('a snapshot signed under another scope is refused', (tester) async {
    final p = await tester.runAsync(OfficePhone.create) as OfficePhone;
    final other = await tester.runAsync(() => p.signed('branch:2', allTypes())) as SignedPayload;
    p.hold([SignedPayload(kind: other.kind, scope: 'all', asOf: other.asOf, payload: other.payload, signature: other.signature)]);
    await _open(tester, p.session);
    expect(_row('sale:1'), findsNothing);
    expect(find.byKey(const Key('office.unverified')), findsOneWidget);
  });

  testWidgets('no snapshot: «لم يرسل المكتب بعد» and no crash', (tester) async {
    final p = await tester.runAsync(OfficePhone.create) as OfficePhone;
    p.hold([]);
    await _open(tester, p.session);
    expect(find.text('لم يرسل المكتب بعد آخر العمليات (يتطلب تحديث المكتب)'), findsOneWidget);
    expect(find.byKey(const Key('office.unverified')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unknown type shows a generic title; incomplete rows are counted', (tester) async {
    final p = await tester.runAsync(OfficePhone.create) as OfficePhone;
    p.hold([await tester.runAsync(() => p.signed('all', [
      opRow('x:1', 'teleport', t0, amount: '1.000', status: 'weird'),
      {'type': 'sale', 'at': 1},
      'junk',
      {'key': 'bad', 'type': 'sale', 'at': 'soon'},
    ])) as SignedPayload]);
    await _open(tester, p.session);
    expect(_row('x:1'), findsOneWidget);
    expect(find.text('عملية'), findsOneWidget);
    expect(find.text('weird'), findsOneWidget);
    expect(find.text('3 صفوف لم تُعرض'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a branch-limited user never sees «كل الفروع»', (tester) async {
    final p = await tester.runAsync(OfficePhone.create) as OfficePhone;
    p.hold([await tester.runAsync(() => p.signed('branch:2', allTypes())) as SignedPayload]);
    await _open(tester, p.session);
    expect(find.text('كل الفروع'), findsNothing);
    expect(find.byKey(const Key('office.scope.branch:2')), findsOneWidget);
    expect(_row('sale:1'), findsOneWidget);
  });

  testWidgets('an all-branches user switches scope; old data shows «بيانات قديمة»', (tester) async {
    final p = await tester.runAsync(OfficePhone.create) as OfficePhone;
    final stale = now.toUtc().subtract(const Duration(minutes: 40));
    p.hold([
      await tester.runAsync(() => p.signed('all', [opRow('sale:a', 'sale', t0, amount: '1.000')], asOf: stale)) as SignedPayload,
      await tester.runAsync(() => p.signed('branch:2', [opRow('sale:b', 'sale', t0, amount: '2.000')])) as SignedPayload,
    ]);
    await _open(tester, p.session);
    expect(find.text('كل الفروع'), findsOneWidget);
    expect(_row('sale:a'), findsOneWidget);
    expect(find.text('بيانات قديمة'), findsOneWidget);
    await tester.tap(find.byKey(const Key('office.scope.branch:2')));
    await tester.pumpAndSettle();
    expect(_row('sale:b'), findsOneWidget);
    expect(_row('sale:a'), findsNothing);
    expect(find.text('بيانات قديمة'), findsNothing);
  });

  for (final locale in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      testWidgets('fits a small phone in $locale at $scale', (tester) async {
        final p = await tester.runAsync(OfficePhone.create) as OfficePhone;
        p.hold([await tester.runAsync(() => p.signed('all', allTypes())) as SignedPayload]);
        await _open(tester, p.session, locale: locale, scale: scale, size: const Size(360, 640));
        expect(Directionality.of(tester.element(find.byKey(const Key('office.list')))),
            locale == 'ar' ? TextDirection.rtl : TextDirection.ltr);
        await tester.scrollUntilVisible(_row('expense:9'), 200, scrollable: find.byType(Scrollable).last);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
