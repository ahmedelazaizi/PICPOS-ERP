// TABS-2 (٢ و٣) — فشلُ PostgreSQL يُعرَض بجملةٍ مفهومة لا بنصِّ الاستثناء، و
// «إعادة التشغيل الآن» تعيد التشغيل فعلاً: إغلاقٌ نظيفٌ ثمّ نسخةٌ جديدةٌ ثمّ إنهاء.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_controller.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_providers.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_restart.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_setup_screen.dart';
import 'package:picpos_erp/presentation/screens/first_run/widgets/first_run_pg_error.dart';

import 'first_run_server_kit.dart';
import 'first_run_test_kit.dart';

const _rawPort = 'Invalid argument(s): Invalid port 543255432';
const _portMessage =
    'رقم المنفذ غير صالح. المنفذ رقم بين 1 و65535 (المعتاد 5432).';

/// الشاشةُ بلا `onRestart` محقون: الزرُّ يمرّ بالمسار الإنتاجيّ.
class _RestartHarness extends FirstRunHarness {
  int restarts = 0;
  int exits = 0;
  int quits = 0;
  Object? restartError;

  @override
  List<Override> get overrides => [
        ...super.overrides,
        firstRunRestartProvider.overrideWithValue(() async {
          restarts++;
          if (restartError != null) throw restartError!;
        }),
        firstRunExitProvider.overrideWithValue(() async {
          exits++;
        }),
        firstRunQuitProvider.overrideWithValue(() async {
          quits++;
        }),
      ];

  @override
  Future<void> pump(
    WidgetTester tester, {
    bool dark = false,
    Size size = const Size(1366, 768),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const FirstRunSetupScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    container = ProviderScope.containerOf(
      tester.element(find.byType(FirstRunSetupScreen)),
    );
  }
}

Future<void> _finishBranch(WidgetTester tester, _RestartHarness h) async {
  h.persistence.branches = [testBranch(7, 'فرع عمّان', 'AMM')];
  await h.pump(tester);
  await fillBranchUntilReview(tester);
  await tapKey(tester, 'first_run_finish');
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  setUpAll(loadEnglishCatalog);
  setUp(() => useLocale(english: false));
  tearDown(() => useLocale(english: false));

  test('أخطاءُ المكتبة تصير جملاً مفهومة، والعربيُّ الجاهزُ يبقى', () {
    expect(firstRunPgErrorText(_rawPort), _portMessage);
    expect(firstRunPgErrorText('Exception: فشل الاتصال: $_rawPort'),
        _portMessage);
    expect(
      firstRunPgErrorText(
          'Severity.fatal 28P01: password authentication failed for user "a"'),
      'اسم المستخدم أو كلمة المرور غير صحيحة.',
    );
    expect(
      firstRunPgErrorText('Severity.fatal 3D000: database "x" does not exist'),
      startsWith('قاعدة البيانات غير موجودة'),
    );
    expect(
      firstRunPgErrorText('SocketException: Connection refused (OS Error)'),
      startsWith('تعذّر الوصول إلى الخادم'),
    );
    expect(
      firstRunPgErrorText('Severity.error 42P01: relation "x" is missing'),
      startsWith('تعذّر الاتصال بقاعدة PostgreSQL'),
    );
    expect(firstRunPgErrorText('Bad state: بيانات ناقصة'), 'بيانات ناقصة');

    useLocale(english: true);
    expect(firstRunPgErrorText(_rawPort), startsWith('Invalid port number.'));
  });

  testWidgets('«اختبار الاتصال» والتهيئةُ لا يعرضان نصَّ الاستثناء الخام', (
    tester,
  ) async {
    final h = FirstRunHarness();
    await h.pump(tester);
    h.provisioning.testError = _rawPort;
    h.provisioning.provisionError = 'Exception: فشل الاتصال: $_rawPort';
    final controller = h.container.read(firstRunControllerProvider.notifier);
    controller.selectPathTo(FirstRunPath.hq);
    controller.update((d) => d.copyWith(step: 2, maxStep: 2));
    await tester.pumpAndSettle();

    await tapKey(tester, 'first_run_pg_test');
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('first_run_pg_message'))).data,
      '❌ فشل الاتصال: $_portMessage',
    );

    await tapKey(tester, 'first_run_pg_provision');
    await tester.pumpAndSettle();
    expect(find.textContaining(_portMessage), findsOneWidget);
    expect(find.textContaining('Invalid'), findsNothing);
    await h.teardown(tester);
  });

  testWidgets('زرُّ صفحة النجاح يستدعي إعادةَ التشغيل لا الإغلاقَ وحده', (
    tester,
  ) async {
    final h = _RestartHarness();
    await _finishBranch(tester, h);

    await tapKey(tester, 'first_run_restart');
    await tester.pump(const Duration(milliseconds: 50));

    expect(h.restarts, 1);
    expect(h.exits, 0);
    await h.teardown(tester);
  });

  testWidgets('تعذّرُ تشغيل النسخة الجديدة يُقال ويُتاح الإغلاق', (tester) async {
    final h = _RestartHarness()
      ..restartError = const FirstRunRelaunchFailed('no exe');
    await _finishBranch(tester, h);

    await tapKey(tester, 'first_run_restart');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('تعذّر تشغيل البرنامج من جديد'), findsOneWidget);

    await tester.tap(find.byKey(const Key('first_run_quit')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(h.quits, 1);
    await h.teardown(tester);
  });

  group('ترتيبُ إعادة التشغيل', () {
    test('إغلاقُ القاعدة ثمّ تحريرُ القفل ثمّ النسخةُ الجديدةُ ثمّ الإنهاء',
        () async {
      final order = <String>[];
      await relaunchAfterCleanClose(
        closeDatabase: () async {
          order.add('close');
          return true;
        },
        releaseInstanceLock: () async => order.add('release'),
        spawn: () async => order.add('spawn'),
        quit: () async => order.add('quit'),
      );
      expect(order, ['close', 'release', 'spawn', 'quit']);
    });

    test('إغلاقٌ غيرُ نظيف ⇒ القفلُ باقٍ ولا نسخةَ ثانيةً ولا إنهاء', () async {
      final order = <String>[];
      await expectLater(
        relaunchAfterCleanClose(
          closeDatabase: () async => false,
          releaseInstanceLock: () async => order.add('release'),
          spawn: () async => order.add('spawn'),
          quit: () async => order.add('quit'),
        ),
        throwsStateError,
      );
      expect(order, isEmpty);
    });

    test('فشلُ التشغيل ⇒ خطأٌ مميَّزٌ ولا إنهاء', () async {
      var quit = false;
      await expectLater(
        relaunchAfterCleanClose(
          closeDatabase: () async => true,
          releaseInstanceLock: () async {},
          spawn: () async => throw StateError('no exe'),
          quit: () async => quit = true,
        ),
        throwsA(isA<FirstRunRelaunchFailed>()),
      );
      expect(quit, isFalse);
    });
  });
}
