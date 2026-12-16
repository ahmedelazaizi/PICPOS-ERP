import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/app.dart';
import 'package:picpos_admin/l10n/strings.dart';
import 'package:picpos_admin/operations/command_log_watch.dart';
import 'package:picpos_admin/operations/operations_format.dart';
import 'package:picpos_admin/operations/operations_page.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'operations_fixture.dart';
import 'support.dart';

const _opsTab = 3;

Future<void> _open(
  WidgetTester tester,
  AdminSession session, {
  String locale = 'ar',
  double scale = 1.0,
  Size size = kTablet,
}) async {
  setSurface(tester, size);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    PicPosAdminApp(
      settings: PicPosAppSettings(locale: Locale(locale)),
      session: session,
      startInShell: true,
      initialDestination: _opsTab,
    ),
  );
  await tester.pumpAndSettle();
}

FakeHandler _log(List<Map<String, Object?>> rows, {bool hasMore = false}) =>
    (r) => r.path == '/manage/commands' ? commandsReply(rows, hasMore: hasMore) : const ApiResponse(404, '{}');

void main() {
  setUpAll(loadTestFonts);
  final now = DateTime.now();

  testWidgets('the log is grouped by day with Arabic status badges', (tester) async {
    final p = commandsPhone(_log([
      cmdRow('q1', status: 'queued', at: now),
      cmdRow('d1', status: 'done', at: now.subtract(const Duration(hours: 1))),
      cmdRow('r1', status: 'rejected', reason: 'maker_checker', at: now.subtract(const Duration(hours: 2))),
      cmdRow('x1', status: 'expired', reason: 'cancelled', type: 'leave.approve', at: now.subtract(const Duration(days: 3))),
    ]));
    await _open(tester, p.session);
    expect(find.byType(OperationsPage), findsOneWidget);
    expect(find.text('اليوم'), findsOneWidget);
    final old = now.subtract(const Duration(days: 3));
    expect(find.text('${old.day} ${S.table.lookup('opM${old.month}', ar: true)} ${old.year}'), findsOneWidget);
    for (final id in ['q1', 'd1', 'r1', 'x1']) {
      expect(find.byKey(Key('operation.$id')), findsOneWidget, reason: id);
    }
    String badge(String id) => tester.widget<StatusPill>(find.byKey(Key('operation.status.$id'))).label;
    expect(badge('q1'), 'بانتظار المكتب');
    expect(badge('d1'), 'نُفِّذ');
    expect(badge('r1'), 'رُفض');
    expect(badge('x1'), 'أُلغي', reason: 'a cancel is stored as expired + cancelled');
    expect(find.text('اعتماد مرتجع مبيعات'), findsNWidgets(3));
    expect(find.text('اعتماد طلب إجازة'), findsOneWidget);
    expect(find.textContaining('آخر تحديث'), findsWidgets);
  });

  testWidgets('English badges', (tester) async {
    final p = commandsPhone(_log([cmdRow('d1', status: 'done'), cmdRow('q1', status: 'queued')]));
    await _open(tester, p.session, locale: 'en');
    expect(tester.widget<StatusPill>(find.byKey(const Key('operation.status.d1'))).label, 'Done');
    expect(tester.widget<StatusPill>(find.byKey(const Key('operation.status.q1'))).label, 'Waiting for the office');
    expect(find.text('Approve sales return'), findsNWidgets(2));
    expect(find.text('Today'), findsOneWidget);
  });

  testWidgets('filter by status', (tester) async {
    final p = commandsPhone(_log([cmdRow('q1', status: 'queued'), cmdRow('d1', status: 'done'), cmdRow('d2', status: 'done')]));
    await _open(tester, p.session);
    await tester.tap(find.byKey(const Key('operations.filter.done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('operation.d1')), findsOneWidget);
    expect(find.byKey(const Key('operation.d2')), findsOneWidget);
    expect(find.byKey(const Key('operation.q1')), findsNothing);
    await tester.tap(find.byKey(const Key('operations.filter.all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('operation.q1')), findsOneWidget);
  });

  testWidgets('tapping a row shows type, reference, branch, times and reason', (tester) async {
    final at = DateTime(2026, 5, 4, 9, 30);
    final p = commandsPhone(_log([
      cmdRow('r1', status: 'rejected', reason: 'maker_checker', at: at, deliveredAt: at.add(const Duration(minutes: 2))),
    ]));
    await _open(tester, p.session);
    await tester.tap(find.byKey(const Key('operation.r1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('operation.details')), findsOneWidget);
    Finder inDialog(String s) => find.descendant(of: find.byKey(const Key('operation.details')), matching: find.text(s));
    expect(inDialog('النوع: اعتماد مرتجع مبيعات'), findsOneWidget);
    expect(inDialog('المرجع: 12'), findsOneWidget);
    expect(inDialog('الفرع: فرع 2'), findsOneWidget);
    expect(inDialog('وقت الإرسال: 2026-05-04 09:30'), findsOneWidget);
    expect(inDialog('وقت التسليم: 2026-05-04 09:32'), findsOneWidget);
    expect(inDialog('السبب: لا يجوز اعتماد قيد أنشأتَه بنفسك'), findsOneWidget);
    expect(find.byKey(const Key('operation.details.cancel')), findsNothing, reason: 'rejected: no cancel');
  });

  testWidgets('cancel exists for a queued command only, and posts the cancel', (tester) async {
    final posted = <String>[];
    final p = commandsPhone((r) {
      if (r.method == 'POST') {
        posted.add(r.path);
        return ApiResponse(200, jsonEncode({'status': 'expired', 'reason': 'cancelled'}));
      }
      return commandsReply([
        for (final s in ['queued', 'delivered', 'executing', 'done', 'rejected', 'expired']) cmdRow('c-$s', status: s),
      ]);
    });
    await _open(tester, p.session);
    for (final s in ['delivered', 'executing', 'done', 'rejected', 'expired']) {
      expect(find.byKey(Key('operation.cancel.c-$s')), findsNothing, reason: s);
    }
    expect(find.byKey(const Key('operation.cancel.c-queued')), findsOneWidget);
    await tester.tap(find.byKey(const Key('operation.cancel.c-queued')));
    await tester.pumpAndSettle();
    expect(posted, ['/manage/commands/c-queued/cancel']);
    expect(find.text('أُلغي الأمر'), findsOneWidget);
  });

  testWidgets('a cancel the office refused says so', (tester) async {
    final p = commandsPhone((r) => r.method == 'POST'
        ? const ApiResponse(409, '{"error":"command_not_cancellable"}')
        : commandsReply([cmdRow('q1', status: 'queued')]));
    await _open(tester, p.session);
    await tester.tap(find.byKey(const Key('operation.cancel.q1')));
    await tester.pumpAndSettle();
    expect(find.text('تعذّر الإلغاء؛ استلم جهاز المكتب الأمر'), findsOneWidget);
  });

  testWidgets('the next page loads on scroll with before = the last created_at', (tester) async {
    final base = now.subtract(const Duration(days: 1));
    final first = [for (var i = 0; i < 12; i++) cmdRow('p1-$i', status: 'done', at: base.subtract(Duration(minutes: i)))];
    final second = [for (var i = 0; i < 3; i++) cmdRow('p2-$i', status: 'done', at: base.subtract(Duration(hours: 5 + i)))];
    final p = commandsPhone((r) {
      final before = r.query['before'];
      return before == null ? commandsReply(first, hasMore: true) : commandsReply(second);
    });
    await _open(tester, p.session, size: const Size(411, 500));
    expect(find.byKey(const Key('operation.p2-0')), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const Key('operation.p2-2')),
      300,
      scrollable: find.descendant(of: find.byKey(const Key('operations.list')), matching: find.byType(Scrollable)),
    );
    final calls = p.transport.requests.where((r) => r.path == '/manage/commands').toList();
    expect(calls, hasLength(2));
    expect(calls.last.query['before'], '${first.last['created_at']}');
    expect(find.byKey(const Key('operations.loadMore')), findsNothing, reason: 'no more pages');
    // Scrolling again asks for nothing more.
    await tester.drag(find.byKey(const Key('operations.list')), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(p.transport.requests.where((r) => r.path == '/manage/commands'), hasLength(2));
  });

  testWidgets('an old cloud (404) shows the local pending commands with the message', (tester) async {
    final p = commandsPhone((_) => const ApiResponse(404, '{}'));
    await p.session.savePendingCommand('k1', localCommand('local-1'));
    await _open(tester, p.session);
    expect(find.text('سجل العمليات غير متاح بعد من الخادم'), findsOneWidget);
    expect(find.byKey(const Key('operation.local.local-1')), findsOneWidget);
    expect(find.text('لم يُرسل بعد'), findsWidgets);
    expect(find.text('رفض مرتجع مشتريات'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('local pending commands sit on top and are not repeated once the log has them', (tester) async {
    final p = commandsPhone(_log([cmdRow('seen', status: 'queued')]));
    await p.session.savePendingCommand('k1', localCommand('local-1'));
    await p.session.savePendingCommand('k2', localCommand('seen'));
    await _open(tester, p.session);
    expect(find.byKey(const Key('operation.local.local-1')), findsOneWidget);
    expect(find.byKey(const Key('operation.local.seen')), findsNothing);
    expect(
      tester.getTopLeft(find.byKey(const Key('operation.local.local-1'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const Key('operation.seen'))).dy),
    );
  });

  testWidgets('an unknown status or type never crashes the list', (tester) async {
    final p = commandsPhone(_log([
      cmdRow('ok', status: 'done', type: 'future.thing'),
      cmdRow('odd', status: 'teleported'),
    ]));
    await _open(tester, p.session);
    expect(tester.takeException(), isNull);
    expect(find.text('future.thing'), findsOneWidget, reason: 'an unknown type is shown as it is');
    expect(find.byKey(const Key('operation.odd')), findsNothing);
    expect(find.text('1 عملية بحالة غير معروفة لم تُعرض'), findsOneWidget);
    final t = Tr(S.table, const Locale('ar'));
    expect(operationStatusText(t, 'teleported'), 'teleported');
    expect(operationTypeText(t, 'x.y'), 'x.y');
  });

  testWidgets('each re-read of the log raises «نُفِّذ أمرك» once; a 404 raises nothing and never throws', (tester) async {
    final p = commandsPhone(_log([cmdRow('d1', status: 'done'), cmdRow('r1', status: 'rejected', reason: 'period_closed')]));
    for (var i = 0; i < 3; i++) {
      await watchCommandLog(p.session);
    }
    expect(p.session.notifications.items, hasLength(2));
    final old = commandsPhone((_) => const ApiResponse(404, '{}'));
    await watchCommandLog(old.session);
    expect(old.session.notifications.items, isEmpty);
    // Opening the page reads the same log: still two.
    await _open(tester, p.session);
    expect(p.session.notifications.items, hasLength(2));
  });

  testWidgets('an empty log says so', (tester) async {
    final p = commandsPhone(_log(const []));
    await _open(tester, p.session);
    expect(find.text('لا توجد عمليات بعد'), findsOneWidget);
  });

  testWidgets('a phone gets «النشاط» with the two inner tabs; five tabs in the bar', (tester) async {
    final p = commandsPhone(_log([cmdRow('d1', status: 'done')]));
    await _open(tester, p.session, size: kPhone);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).destinations, hasLength(5));
    expect(find.byKey(const Key('activity.tabs')), findsOneWidget);
    expect(find.byKey(const Key('operation.d1')), findsOneWidget, reason: 'deep link 3 opens the operations tab');
    await tester.tap(find.byKey(const Key('activity.tab.notifications')));
    await tester.pumpAndSettle();
    expect(find.text('لا تصل الإشعارات والتطبيق مغلق'), findsOneWidget);
  });

  group('RTL / LTR and font scale', () {
    for (final locale in ['ar', 'en']) {
      for (final scale in [.85, 1.0, 1.3]) {
        for (final size in [const Size(360, 640), kPhone, kTablet]) {
          testWidgets('$locale ×$scale ${size.width.toInt()}', (tester) async {
            final p = commandsPhone(_log([
              cmdRow('q1', status: 'queued'),
              cmdRow('r1', status: 'rejected', reason: 'maker_checker', at: now.subtract(const Duration(days: 2))),
            ]));
            await p.session.savePendingCommand('k1', localCommand('local-1'));
            await _open(tester, p.session, locale: locale, scale: scale, size: size);
            expect(tester.takeException(), isNull);
            final ctx = tester.element(find.byKey(const Key('operations.list')));
            expect(Directionality.of(ctx), locale == 'ar' ? TextDirection.rtl : TextDirection.ltr);
            for (var i = 0; i < 4; i++) {
              await tester.drag(find.byKey(const Key('operations.list')), const Offset(0, -300));
              await tester.pump();
              expect(tester.takeException(), isNull, reason: 'scroll $i');
            }
            for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
              final px = rich.text.style?.fontSize;
              expect(px == null || px >= 12, isTrue, reason: '${rich.text.toPlainText()} is $px');
            }
          });
        }
      }
    }
  });
}
