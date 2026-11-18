// «إغلاق البرنامج» (manual close button) must consult the dirty-screens
// registry before it offers to exit; a refusal keeps the app open.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/dirty_screens_registry.dart';
import 'package:picpos_erp/presentation/shell/app_shell_close_action.dart';

void main() {
  late List<String> log;
  late DirtyScreensRegistry registry;

  setUp(() {
    log = [];
    registry = DirtyScreensRegistry();
  });

  Future<void> pumpAndRun(
    WidgetTester tester, {
    int cart = 0,
  }) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (c) {
        ctx = c;
        return const Scaffold();
      }),
    ));
    // ignore: unawaited_futures
    runCloseAppAction(
      context: ctx,
      cartItemCount: cart,
      registry: registry,
      backup: () async => log.add('backup'),
      exitApp: () => log.add('exit'),
    );
    await tester.pumpAndSettle();
  }

  void registerDirty({required bool discard}) {
    registry.register(
      Object(),
      screenIndex: 3,
      isDirty: () => true,
      confirmDiscard: () async {
        log.add('confirmDiscard');
        return discard;
      },
    );
  }

  testWidgets('clean registry: goes straight to the exit dialog',
      (tester) async {
    await pumpAndRun(tester);
    expect(find.text('إغلاق البرنامج'), findsOneWidget);
    expect(log, isEmpty);
    await tester.tap(find.text('إغلاق وبالنسخ الاحتياطي'));
    await tester.pumpAndSettle();
    expect(log, ['backup', 'exit']);
  });

  Future<void> pumpAndRunWith(
    WidgetTester tester,
    Future<void> Function() backup,
  ) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (c) {
        ctx = c;
        return const Scaffold();
      }),
    ));
    // ignore: unawaited_futures
    runCloseAppAction(
      context: ctx,
      cartItemCount: 0,
      registry: registry,
      backup: backup,
      exitApp: () => log.add('exit'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('إغلاق وبالنسخ الاحتياطي'));
    await tester.pumpAndSettle();
  }

  testWidgets('M3: فشل النسخ الفعلي ⇒ لا خروج صامت؛ البقاء يلغي الإغلاق', (tester) async {
    await pumpAndRunWith(tester, () async => throw const CloseBackupFailed('integrity_check: bad'));
    expect(find.textContaining('integrity_check: bad'), findsOneWidget);
    expect(log, isEmpty);
    await tester.tap(find.text('البقاء'));
    await tester.pumpAndSettle();
    expect(log, isEmpty, reason: 'لا خروج بعد اختيار البقاء');
  });

  testWidgets('M3: فشل النسخ + «إغلاق بدون نسخة» ⇒ يخرج بقرار المستخدم', (tester) async {
    await pumpAndRunWith(tester, () async => throw const CloseBackupFailed('disk full'));
    await tester.tap(find.text('إغلاق بدون نسخة'));
    await tester.pumpAndSettle();
    expect(log, ['exit']);
  });

  testWidgets('M3: backupBeforeExit يستدعي النسخ الحقيقي مع مؤشر تقدّم ويفشل عند null/مهلة', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (c) {
        ctx = c;
        return const Scaffold();
      }),
    ));
    final gate = Completer<String?>();
    var done = false;
    // ignore: unawaited_futures
    backupBeforeExit(ctx, createBackup: () => gate.future).then((_) => done = true);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget, reason: 'مؤشر تقدّم أثناء النسخ');
    gate.complete('C:/x/backup.db');
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // null ⇒ CloseBackupFailed بسبب BackupDiagnostics.
    Object? err;
    final f1 = backupBeforeExit(ctx, createBackup: () async => null, failureReason: () => 'سبب ما')
        .catchError((Object e) => err = e);
    await tester.pumpAndSettle();
    await f1;
    expect(err, isA<CloseBackupFailed>());
    expect((err as CloseBackupFailed).reason, 'سبب ما');

    // مهلة.
    err = null;
    final f2 = backupBeforeExit(ctx,
            createBackup: () => Completer<String?>().future,
            timeout: const Duration(milliseconds: 100))
        .catchError((Object e) => err = e);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await f2;
    expect(err, isA<CloseBackupFailed>());
  });

  testWidgets('dirty screen: asks to discard BEFORE the exit dialog',
      (tester) async {
    registerDirty(discard: true);
    await pumpAndRun(tester);
    expect(log, ['confirmDiscard']);
    expect(find.text('إغلاق البرنامج'), findsOneWidget);
    expect(log, isNot(contains('exit')));
  });

  testWidgets('dirty screen refused: no dialog, no backup, no exit',
      (tester) async {
    registerDirty(discard: false);
    await pumpAndRun(tester);
    expect(log, ['confirmDiscard']);
    expect(find.text('إغلاق البرنامج'), findsNothing);
  });

  testWidgets('non-empty cart blocks before the registry is consulted',
      (tester) async {
    registerDirty(discard: true);
    await pumpAndRun(tester, cart: 2);
    expect(log, isEmpty);
    expect(find.text('لا يمكن إغلاق البرنامج'), findsOneWidget);
  });
}
