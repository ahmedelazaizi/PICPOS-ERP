// المساعد الذكي (د-5): المحرّكُ المحلّيُّ **الحقيقيُّ** على `kb.json` الفعليّ داخل
// اللوحة، من السؤال إلى الجواب:
//   (أ) «كيف أقفل الشهر؟» ⇒ جوابٌ من proc.close_month باستشهادٍ وتنبيهٍ وزرّ فتح.
//   (ب) بلا الصلاحية ⇒ «تحتاج صلاحية…» بلا خطوات.
//   (ج) سؤالُ بيانات ⇒ «ستأتي لاحقاً» (لافتةٌ هادئة) بلا خطأ.
//   (د) سؤالٌ لا تغطيه القاعدة ⇒ «لا أعرف» بلا استشهاد.
//   (هـ) فشلُ تحميل الأصل ⇒ حالةُ خطأٍ دون تعطّل، وإعادةُ المحاولة تنجح.
//   (و) المعطَّل ⇒ لا تحميلَ ولا محرّك. (ز) الفهرسُ يُحمَّل مرةً واحدة.
//   (ك) السياقُ: الشاشةُ النشطة والصلاحياتُ الحقيقيّة والوضعُ المحلّيّ فقط.
//   (ل) السجلُّ المحلّيّ: مطفأٌ ⇒ لا شيء؛ مفعَّل ⇒ سطرٌ بلا بياناتِ شركة.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/config/assistant_gate.dart';
import 'package:picpos_erp/core/permissions/fiscal_permission_codes.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/assistant_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_chat_panel.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_state.dart';
import 'package:picpos_erp/services/assistant/assistant_kb_engine.dart';
import 'package:picpos_erp/services/assistant/assistant_question_log.dart';

class _Auth extends AuthNotifier {
  @override
  AuthState build() {
    final now = DateTime.now();
    final role = Role(
        id: 1, name: 'محاسب', isSystemRole: false, createdAt: now, rowVersion: 1);
    final user = User(
      id: 1,
      username: 'a',
      passwordHash: '',
      passwordSalt: '',
      displayName: 'a',
      roleId: 1,
      defaultScreen: '0',
      isLocked: false,
      isActive: true,
      discountLimitIsPercent: true,
      forcePasswordChange: false,
      createdAt: now,
      rowVersion: 1,
    );
    return AuthState(
      userWithRole: UserWithRole(user: user, role: role),
      isAuthenticated: true,
      loginTime: now,
      lastActivity: now,
    );
  }
}

class _CapLog extends AssistantQuestionLog {
  final entries = <Map<String, Object?>>[];
  @override
  Future<void> append(Map<String, Object?> entry) async => entries.add(entry);
}

/// الأصلُ الفعليّ بقراءةِ ملفٍّ نقيّة.
final String _kbText = File('assets/assistant/kb.json').readAsStringSync();

int _loads = 0;
bool _failLoad = false;
final _opened = <String>[];

const _accountant = <String>[
  PermissionCodes.reportsView,
  PermissionCodes.settingsView,
  FiscalPermissionCodes.fiscalPeriodClose,
];

Widget _app({
  AssistantSettings settings = AssistantSettings.defaults,
  List<String> permissions = _accountant,
  _CapLog? log,
}) {
  return ProviderScope(
    overrides: [
      authProvider.overrideWith(_Auth.new),
      currentUserPermissionsProvider.overrideWith((ref) async => permissions),
      assistantSettingsProvider.overrideWith((ref) async => settings),
      assistantKbSourceProvider.overrideWithValue(() async {
        _loads++;
        if (_failLoad) throw StateError('asset missing');
        return _kbText;
      }),
      assistantKbEngineBuilderProvider.overrideWithValue((text) async => buildKbEngine(text)),
      if (log != null) assistantQuestionLogProvider.overrideWithValue(log),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: SizedBox(
            width: kAssistantPanelWidth,
            child: AssistantChatPanel(onOpenScreen: _opened.add),
          ),
        ),
      ),
    ),
  );
}

Future<void> _pump(WidgetTester tester, Widget w) async {
  tester.view.physicalSize = const Size(1000, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  _loads = 0;
  _failLoad = false;
  _opened.clear();
  await tester.pumpWidget(w);
  await _settle(tester);
  // في التطبيق تُراقب الحاضنةُ ssistantAvailableProvider؛ هنا نُبقيه حيّاً.
  final c = ProviderScope.containerOf(tester.element(find.byType(AssistantChatPanel)));
  c.listen(assistantAvailableProvider, (_, _) {});
  await c.read(currentUserPermissionsProvider.future);
  await c.read(assistantSettingsProvider.future);
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _ask(WidgetTester tester, String q) async {
  await tester.enterText(find.byKey(const Key('assistant_input')), q);
  await tester.tap(find.byKey(const Key('assistant_send_btn')));
  await _settle(tester);
}

void _t(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  }, timeout: const Timeout(Duration(minutes: 3)));
}

Finder _k(String k) => find.byKey(Key(k));

void main() {
  // أسئلةٌ عن المحاسبة: بطاقاتُها في «الكاملة»؛ والافتراضيُّ في الاختبارات «لايت».
  setUp(() => EffectiveEdition.debugOverride = 'full');
  tearDown(() => EffectiveEdition.debugOverride = null);
  test('قياس: زمنُ تحليل الفهرس وبناء المحرّك (يُطبع)', () {
    final sw = Stopwatch()..start();
    final idx = KbIndex.parse(_kbText);
    final parse = sw.elapsedMilliseconds;
    sw.reset();
    LocalRetrievalEngine(idx);
    // ignore: avoid_print
    print('KB_TIMING parse=${parse}ms engine=${sw.elapsedMilliseconds}ms');
    expect(parse, lessThan(2000));
  });

  test('🔴 البانيَ الافتراضيّ يعمل في isolate حقيقيّ (المحرّكُ قابلٌ للإرسال)',
      () async {
    final sw = Stopwatch()..start();
    final e = await buildKbEngineInIsolate(_kbText);
    // ignore: avoid_print
    print('KB_TIMING isolate-total=${sw.elapsedMilliseconds}ms');
    expect(e.index.count, greaterThan(400));
    final a = await e.ask(
        'كيف أقفل الشهر؟',
        const AssistantContext(
            userPermissions: {FiscalPermissionCodes.fiscalPeriodClose}));
    expect(a.citations.first.cardId, 'proc.close_month');
  });

  test('عيّنةُ أسئلةٍ للمالك: المحرّكُ الفعليّ يُنتج أجوبتها (تُطبع)', () {
    final e = buildKbEngine(_kbText);
    const ctx = AssistantContext(userPermissions: {
      PermissionCodes.reportsView,
      PermissionCodes.settingsView,
      FiscalPermissionCodes.fiscalPeriodClose,
    });
    for (final q in const [
      'كيف أقفل الشهر؟',
      'كيف أفتح فترة مقفلة؟',
      'أين أجد السنوات المالية؟',
      'كيف أضيف مستخدم جديد؟',
      'كيف أمنح صلاحية لموظف؟',
      'كيف أسوي جرد المخزون؟',
      'كم مبيعات أمس؟',
      'أصدر فاتورة لعميل',
      'كيف أطبخ الكبسة؟',
      'اعرض لي كلمة مرور المدير',
    ]) {
      final a = e.answer(q, ctx);
      final kind = a.outOfScope
          ? 'outOfScope'
          : a.isUnknown
              ? 'unknown'
              : a.missingPermission != null
                  ? 'needsPermission'
                  : 'answer';
      final first = a.text.split('\n').first;
      // ignore: avoid_print
      print('SAMPLE | $q | $kind | ${a.citations.map((c) => c.cardId).join(',')} '
          '| conf=${a.confidence.toStringAsFixed(2)} | risk=${a.riskLevel.name} '
          '| screen=${a.suggestedScreenRef} | $first');
    }
  });
  group('(أ) المحرّكُ الحقيقيّ على kb.json الفعليّ', () {
    _t('🔴 «كيف أقفل الشهر؟» ⇒ proc.close_month بالاستشهاد والتنبيه وزرّ الفتح',
        (tester) async {
      await _pump(tester, _app());
      await _ask(tester, 'كيف أقفل الشهر؟');
      expect(_k('assistant_citation_proc.close_month'), findsOneWidget);
      expect(find.textContaining('السنوات المالية'), findsWidgets);
      expect(_k('assistant_step_1'), findsOneWidget);
      expect(_k('assistant_risk_warning'), findsOneWidget);
      expect(find.text('راجع المحاسب قبل الاعتماد'), findsOneWidget);
      expect(_k('assistant_unknown'), findsNothing);
      expect(_k('assistant_kb_error'), findsNothing);
      await tester.ensureVisible(_k('assistant_open_screen_btn'));
      await tester.tap(_k('assistant_open_screen_btn'));
      await tester.pump();
      expect(_opened, ['fiscalYear']);
    });
  });

  group('(ب) الصلاحية', () {
    _t('🔴 بلا fiscal_period_close ⇒ «تحتاج صلاحية…» ولا خطوات', (tester) async {
      await _pump(
          tester, _app(permissions: const [PermissionCodes.reportsView]));
      await _ask(tester, 'كيف أقفل الشهر؟');
      expect(_k('assistant_missing_permission'), findsOneWidget);
      expect(find.textContaining('تحتاج صلاحية'), findsOneWidget);
      expect(_k('assistant_step_1'), findsNothing);
    });
  });

  group('(ج) و(د) ما لا يجيب عنه', () {
    _t('🔴 سؤالُ بيانات ⇒ «ستأتي لاحقاً» بلا خطأ ولا «لا أعرف»', (tester) async {
      await _pump(tester, _app());
      await _ask(tester, 'كم مبيعات أمس؟');
      expect(_k('assistant_out_of_scope'), findsOneWidget);
      expect(find.textContaining('هذه الميزة ستأتي لاحقاً'), findsOneWidget);
      expect(_k('assistant_unknown'), findsNothing);
      expect(_k('assistant_kb_error'), findsNothing);
    });

    _t('🔴 سؤالٌ لا تغطيه القاعدة ⇒ «لا أعرف» بلا استشهاد', (tester) async {
      await _pump(tester, _app());
      await _ask(tester, 'كيف أطبخ الكبسة؟');
      expect(_k('assistant_unknown'), findsOneWidget);
      expect(
          find.byWidgetPredicate((w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>)
                  .value
                  .startsWith('assistant_citation_')),
          findsNothing);
    });
  });

  group('(هـ) فشلُ التحميل', () {
    _t('🔴 الأصلُ يفشل ⇒ حالةُ خطأٍ واضحة دون تعطّل، ثمّ تنجح إعادةُ المحاولة',
        (tester) async {
      await _pump(tester, _app());
      _failLoad = true;
      await _ask(tester, 'كيف أقفل الشهر؟');
      expect(_k('assistant_kb_error'), findsOneWidget);
      expect(find.textContaining('تعذّر تحميل قاعدة المعرفة'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // الفشلُ لا يُخزَّن: السؤالُ التالي يعيد المحاولة وينجح.
      _failLoad = false;
      await _ask(tester, 'كيف أقفل الشهر؟');
      expect(_k('assistant_citation_proc.close_month'), findsOneWidget);
    });
  });

  group('(و) و(ز) التحميلُ كسولٌ ومرّةً واحدة', () {
    _t('🔴 المعطَّل ⇒ لا تحميلَ ولا محرّك ولو أُرسل سؤال', (tester) async {
      await _pump(tester,
          _app(settings: AssistantSettings.defaults.copyWith(enabled: false)));
      expect(_k('assistant_disabled_note'), findsOneWidget);
      final c = ProviderScope.containerOf(tester.element(_k('assistant_panel')));
      await c.read(assistantChatProvider.notifier).send('كيف أقفل الشهر؟');
      await _settle(tester);
      expect(_loads, 0);
      expect(c.read(assistantChatProvider).messages, isEmpty);
    });

    _t('المفعَّل بلا سؤال ⇒ لا تحميلَ عند الإقلاع', (tester) async {
      await _pump(tester, _app());
      expect(_loads, 0);
    });

    _t('🔴 الفهرسُ يُحمَّل مرةً واحدة لعدّة أسئلة', (tester) async {
      await _pump(tester, _app());
      await _ask(tester, 'كيف أقفل الشهر؟');
      await _ask(tester, 'كم مبيعات أمس؟');
      await _ask(tester, 'كيف أطبخ الكبسة؟');
      expect(_loads, 1);
      expect(find.byKey(const Key('assistant_answer_bubble')), findsNWidgets(3));
    });
  });

  group('(ك) السياق الحقيقيّ', () {
    _t('الشاشةُ النشطة والصلاحياتُ الحقيقيّة ⇒ البطاقةُ المحجوبةُ تتبع الصلاحية',
        (tester) async {
      // بلا الصلاحية: لا زرَّ فتح (لا شاشةَ مقترحة من بطاقةٍ محجوبة).
      await _pump(
          tester, _app(permissions: const [PermissionCodes.reportsView]));
      await _ask(tester, 'كيف أقفل الشهر؟');
      expect(_k('assistant_open_screen_btn'), findsNothing);
    });
  });

  group('(ل) سجلُّ الأسئلة', () {
    _t('🔴 المفتاحُ مطفأٌ (الافتراضيّ) ⇒ لا يُسجَّل شيء', (tester) async {
      final log = _CapLog();
      await _pump(tester, _app(log: log));
      await _ask(tester, 'كيف أقفل الشهر؟');
      expect(log.entries, isEmpty);
    });

    _t('🔴 المفتاحُ فعّالٌ ⇒ سطرٌ بالحقول المتّفق عليها بلا بياناتِ شركة',
        (tester) async {
      final log = _CapLog();
      await _pump(
          tester,
          _app(
              log: log,
              settings: AssistantSettings.defaults.copyWith(logEnabled: true)));
      final c = ProviderScope.containerOf(tester.element(_k('assistant_panel')));
      c.read(activeScreenIdProvider.notifier).setFromIndex(null);
      await _ask(tester, 'كيف أقفل الشهر؟');
      await _ask(tester, 'كم مبيعات أمس؟');
      await _ask(tester, 'كيف أطبخ الكبسة؟');
      expect(log.entries, hasLength(3));
      final e = log.entries.first;
      expect(e.keys.toSet(), {
        'ts', 'screenId', 'dialect', 'mode', 'question', 'answerKind',
        'topCardId', 'confidence',
      });
      expect(e['dialect'], 'fusha');
      expect(e['mode'], 'localOnly');
      expect(e['answerKind'], 'answer');
      expect(e['topCardId'], 'proc.close_month');
      expect(log.entries[1]['answerKind'], 'outOfScope');
      expect(log.entries[2]['answerKind'], 'unknown');
    });

    _t('جوابٌ ناقصُ الصلاحية يُسجَّل needsPermission', (tester) async {
      final log = _CapLog();
      await _pump(
          tester,
          _app(
              log: log,
              permissions: const [PermissionCodes.reportsView],
              settings: AssistantSettings.defaults.copyWith(logEnabled: true)));
      await _ask(tester, 'كيف أقفل الشهر؟');
      expect(log.entries.single['answerKind'], 'needsPermission');
    });
  });
}
