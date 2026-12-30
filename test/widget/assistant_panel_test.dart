// لوحةُ المحادثة الجانبيّةُ للمساعد الذكي (د-4) فوق محرّكٍ وهميّ:
//   الجوابُ بالنصّ والخطوات المرقّمة وشارةِ «المصدر»، تنبيهُ المخاطرة العالية،
//   تنبيهُ الصلاحية الناقصة، حالةُ «لا أعرف»، حالةُ المعطَّل (لا محرّكَ)،
//   زرُّ «افتح الشاشة»، RTL، الأهدافُ ≥ 48، ونسبةُ الخطّ 1.3.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/config/assistant_gate.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/assistant_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_chat_panel.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_shell_host.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_state.dart';

class _Auth extends AuthNotifier {
  @override
  AuthState build() {
    final now = DateTime.now();
    final role = Role(
        id: 1,
        name: 'مدير النظام',
        isSystemRole: true,
        createdAt: now,
        rowVersion: 1);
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

/// محرّكٌ يؤجّل جوابَه حتى يُطلَق (لعرض «جارٍ البحث»).
class _Gated implements AssistantEngine {
  final gate = Completer<AssistantAnswer>();
  AssistantContext? seen;
  @override
  Future<AssistantAnswer> ask(String question, AssistantContext context) {
    seen = context;
    return gate.future;
  }
}

int _created = 0;

Widget _app({
  AssistantSettings settings = AssistantSettings.defaults,
  AssistantEngine? engine,
  void Function(String)? onOpen,
  double textScale = 1,
  Locale locale = const Locale('ar'),
  List<String> permissions = const ['system_admin'],
}) {
  return ProviderScope(
    overrides: [
      authProvider.overrideWith(_Auth.new),
      currentUserPermissionsProvider.overrideWith((ref) async => permissions),
      assistantSettingsProvider.overrideWith((ref) async => settings),
      assistantEngineProvider.overrideWith((ref) {
        _created++;
        return engine ?? FakeAssistantEngine();
      }),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      locale: locale,
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: SizedBox(
            width: kAssistantPanelWidth,
            child: AssistantChatPanel(onOpenScreen: onOpen),
          ),
        ),
      ),
    ),
  );
}

Future<void> _pump(WidgetTester tester, Widget w) async {
  tester.view.physicalSize = const Size(1000, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  _created = 0;
  await tester.pumpWidget(w);
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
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
  }, timeout: const Timeout(Duration(minutes: 2)));
}

void main() {
  // بطاقةُ إقفال الشهر وتنبيهُ المحاسب من «الكاملة»؛ والافتراضيُّ هنا «لايت».
  setUp(() => EffectiveEdition.debugOverride = 'full');
  tearDown(() => EffectiveEdition.debugOverride = null);
  group('عرضُ الجواب', () {
    _t('🔴 نصٌّ + خطواتٌ مرقّمة + شارةُ «المصدر» + تنبيهُ المخاطرة',
        (tester) async {
      await _pump(
          tester,
          _app(
              engine: FakeAssistantEngine(answers: {
            'إقفال': FakeAssistantEngine.sample(),
          })));
      await _ask(tester, 'كيف أعمل إقفال الشهر؟');
      expect(find.byKey(const Key('assistant_user_bubble')), findsOneWidget);
      expect(find.byKey(const Key('assistant_answer_bubble')), findsOneWidget);
      expect(find.textContaining('يُقفل الشهر من شاشة'), findsOneWidget);
      expect(find.byKey(const Key('assistant_step_1')), findsOneWidget);
      expect(find.byKey(const Key('assistant_step_2')), findsOneWidget);
      expect(find.text('افتح «السنوات المالية».'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key('assistant_citation_proc.close_month')),
              matching: find.text('المصدر: كيف أقفل الشهر المحاسبي؟')),
          findsOneWidget);
      expect(find.byKey(const Key('assistant_risk_warning')), findsOneWidget);
      expect(find.text('راجع المحاسب قبل الاعتماد'), findsOneWidget);
      expect(find.byKey(const Key('assistant_unknown')), findsNothing);
    });

    _t('خطرٌ منخفضٌ ⇒ لا تنبيه', (tester) async {
      await _pump(
          tester,
          _app(
              engine: FakeAssistantEngine(answers: {
            'إقفال': FakeAssistantEngine.sample(risk: KbRisk.low),
          })));
      await _ask(tester, 'إقفال');
      expect(find.byKey(const Key('assistant_risk_warning')), findsNothing);
    });

    _t('🔴 صلاحيةٌ ناقصةٌ ⇒ «تحتاج صلاحية …»', (tester) async {
      await _pump(
          tester,
          _app(
              engine: FakeAssistantEngine(answers: {
            'ربط': const AssistantAnswer(
              text: 'ربط الحسابات من إعدادات المالية.',
              missingPermission: PermissionCodes.accountingManage,
              confidence: 0.8,
            ),
          })));
      await _ask(tester, 'ربط الحسابات');
      expect(find.byKey(const Key('assistant_missing_permission')),
          findsOneWidget);
      expect(find.textContaining('تحتاج صلاحية ${PermissionCodes.accountingManage}'),
          findsOneWidget);
    });

    _t('🔴 «لا أعرف» بشكلٍ واضحٍ مع إحالة', (tester) async {
      await _pump(tester, _app());
      await _ask(tester, 'سؤال بلا جواب');
      expect(find.byKey(const Key('assistant_unknown')), findsOneWidget);
      expect(find.text('لا أعرف جواباً موثوقاً'), findsOneWidget);
      expect(find.byKey(const Key('assistant_unknown_referral')),
          findsOneWidget);
      expect(find.byKey(const Key('assistant_risk_warning')), findsNothing);
      expect(find.byKey(const Key('assistant_open_screen_btn')), findsNothing);
    });

    _t('🔴 زرُّ «افتح الشاشة» يمرّر screenRef إلى الدالّة المحقونة',
        (tester) async {
      String? opened;
      await _pump(
          tester,
          _app(
              onOpen: (r) => opened = r,
              engine: FakeAssistantEngine(answers: {
                'إقفال': FakeAssistantEngine.sample(),
              })));
      await _ask(tester, 'إقفال');
      final btn = find.byKey(const Key('assistant_open_screen_btn'));
      expect(btn, findsOneWidget);
      expect(tester.getSize(btn).height, greaterThanOrEqualTo(48));
      await tester.tap(btn);
      expect(opened, 'fiscalYear');
    });

    _t('بلا دالّة تنقّلٍ محقونةٍ ⇒ لا زرّ', (tester) async {
      await _pump(
          tester,
          _app(
              engine: FakeAssistantEngine(answers: {
            'إقفال': FakeAssistantEngine.sample(),
          })));
      await _ask(tester, 'إقفال');
      expect(find.byKey(const Key('assistant_open_screen_btn')), findsNothing);
    });

    _t('الجوابُ نصٌّ عاديّ: روابطُ وماركداون لا تُفسَّر (ق-11)',
        (tester) async {
      await _pump(
          tester,
          _app(
              engine: FakeAssistantEngine(answers: {
            'x': const AssistantAnswer(
                text: '**غامق** <b>وسم</b> https://example.test',
                confidence: 0.9),
          })));
      await _ask(tester, 'x');
      expect(find.text('**غامق** <b>وسم</b> https://example.test'),
          findsOneWidget);
    });
  });

  group('الحالات', () {
    _t('🔴 جارٍ البحث ثمّ الجواب، ويصل السياقُ إلى المحرّك', (tester) async {
      final eng = _Gated();
      await _pump(tester, _app(engine: eng));
      final c = ProviderScope.containerOf(
          tester.element(find.byKey(const Key('assistant_panel'))));
      c.read(activeScreenIdProvider.notifier).setFromIndex(32);
      await _ask(tester, 'سؤال');
      expect(find.byKey(const Key('assistant_busy')), findsOneWidget);
      expect(find.text('جارٍ البحث…'), findsOneWidget);
      expect(eng.seen?.currentScreenId, 'journalEntries');
      expect(eng.seen?.userPermissions, contains('system_admin'));
      expect(eng.seen?.mode, AssistantMode.localOnly);
      eng.gate.complete(const AssistantAnswer(text: 'تمّ', confidence: 1));
      await _settle(tester);
      expect(find.byKey(const Key('assistant_busy')), findsNothing);
      expect(find.text('تمّ'), findsOneWidget);
    });

    _t('🔴 المعطَّل: رسالةٌ صغيرةٌ ولا حقلَ ولا محرّك', (tester) async {
      await _pump(
          tester,
          _app(
              settings: AssistantSettings.defaults.copyWith(enabled: false)));
      expect(find.byKey(const Key('assistant_disabled_note')), findsOneWidget);
      expect(find.byKey(const Key('assistant_input')), findsNothing);
      expect(find.byKey(const Key('assistant_send_btn')), findsNothing);
      final c = ProviderScope.containerOf(
          tester.element(find.byKey(const Key('assistant_panel'))));
      await c.read(assistantChatProvider.notifier).send('سؤال');
      expect(c.read(assistantChatProvider).messages, isEmpty);
      expect(_created, 0, reason: 'المحرّكُ لا يُنشَأ والمساعدُ معطَّل');
    });

    _t('فشلُ المحرّك ⇒ «لا أعرف» لا انهيار', (tester) async {
      final eng = _Gated();
      await _pump(tester, _app(engine: eng));
      await _ask(tester, 'سؤال');
      eng.gate.completeError(StateError('boom'));
      await _settle(tester);
      expect(find.byKey(const Key('assistant_unknown')), findsOneWidget);
      expect(find.textContaining('تعذّر الحصول على جواب'), findsOneWidget);
    });

    _t('سؤالٌ فارغٌ لا يُرسَل', (tester) async {
      await _pump(tester, _app());
      await _ask(tester, '   ');
      expect(find.byKey(const Key('assistant_user_bubble')), findsNothing);
      expect(_created, 0);
    });

  });

  group('التنسيق', () {
    _t('🔴 RTL: اتجاهُ النصّ والفقاعات (المستخدمُ عند البداية=يمين)',
        (tester) async {
      await _pump(
          tester,
          _app(
              engine: FakeAssistantEngine(answers: {
            'إقفال': FakeAssistantEngine.sample(),
          })));
      await _ask(tester, 'إقفال');
      expect(
          Directionality.of(tester.element(find.byKey(const Key('assistant_panel')))),
          TextDirection.rtl);
      final user = tester.getTopRight(find.byKey(const Key('assistant_user_bubble')));
      final ans = tester.getTopLeft(find.byKey(const Key('assistant_answer_bubble')));
      final panel = tester.getRect(find.byKey(const Key('assistant_panel')));
      expect(user.dx, greaterThan(panel.center.dx),
          reason: 'فقاعةُ المستخدم تلتصق بيمين اللوحة في RTL');
      expect(ans.dx, lessThan(panel.center.dx),
          reason: 'فقاعةُ المساعد تلتصق بيسار اللوحة في RTL');
    });

    _t('🔴 الأهدافُ ≥ 48 (إرسال، إغلاق، مسح، الإدخال)', (tester) async {
      await _pump(tester, _app());
      for (final k in [
        'assistant_send_btn',
        'assistant_close_btn',
        'assistant_clear_btn',
      ]) {
        final s = tester.getSize(find.byKey(Key(k)));
        expect(s.width, greaterThanOrEqualTo(48), reason: k);
        expect(s.height, greaterThanOrEqualTo(48), reason: k);
      }
      expect(tester.getSize(find.byKey(const Key('assistant_input'))).height,
          greaterThanOrEqualTo(48));
    });

    _t('🔴 نسبةُ الخطّ 1.3 بلا فيضان', (tester) async {
      await _pump(
          tester,
          _app(
              textScale: 1.3,
              onOpen: (_) {},
              permissions: const ['system_admin'],
              engine: FakeAssistantEngine(answers: {
                'إقفال': FakeAssistantEngine.sample(),
              })));
      await _ask(tester, 'إقفال');
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('assistant_open_screen_btn')), findsOneWidget);
    });

    _t('الإنجليزيّة (LTR) بلا استثناء', (tester) async {
      await _pump(tester, _app(locale: const Locale('en')));
      expect(tester.takeException(), isNull);
    });
  });

  test('openAssistantScreenRef: معرّفٌ معروفٌ ينتقل، وغيرُ المعروف لا شيء', () {
    final nav = <int>[];
    expect(openAssistantScreenRef('fiscalYear', nav.add), isTrue);
    expect(nav, [28]);
    expect(openAssistantScreenRef('لا_شاشة', nav.add), isFalse);
    expect(nav, [28]);
  });
}
