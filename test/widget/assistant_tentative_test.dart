// «ربما تقصد» في لوحة المساعد (تصميم الثقة D9) فوق المحرك الحقيقي وقاعدة
// المعرفة المحزومة: فقاعة بزرّين بعنوانَي بطاقتين، والضغط يعيد السؤال الأصلي
// مع تثبيت البطاقة فيظهر جوابها الكامل؛ لا زرَّ لبطاقة لا يملك المستخدم
// صلاحيتها؛ أهداف اللمس ≥ 48؛ RTL ونسبة خط 1.3 بلا تعثّر.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:picpos_erp/core/config/assistant_gate.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/assistant_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_answer_view.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_chat_panel.dart';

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

/// يغلّف المحرك الحقيقي ويسجّل ما وصله.
class _Spy implements AssistantEngine {
  _Spy(this.inner);
  final LocalRetrievalEngine inner;
  final List<(String, AssistantContext)> calls = [];

  @override
  Future<AssistantAnswer> ask(String question, AssistantContext context) {
    calls.add((question, context));
    return inner.ask(question, context);
  }
}

// سؤال طبيعي طويل لا يحسمه المحرك: بطاقة إنشاء فاتورة بيع ثم تسجيل عميل ثم
// البيع الآجل (الأولى ثقتها دون عتبة الهامش).
const String _ambiguous =
    'عندي زبون جديد جاي النهاردة وعايز أسجل بياناته في النظام قبل ما أبيع له كيف أعمل';

late KbIndex _index;
late _Spy _spy;

Widget _app({
  Set<String>? without,
  double textScale = 1,
  Locale locale = const Locale('ar'),
}) {
  final perms = goldenPermissions('admin', _index).toList()
    ..removeWhere((p) => without?.contains(p) ?? false);
  _spy = _Spy(LocalRetrievalEngine(_index));
  return ProviderScope(
    overrides: [
      authProvider.overrideWith(_Auth.new),
      currentUserPermissionsProvider.overrideWith((ref) async => perms),
      assistantSettingsProvider
          .overrideWith((ref) async => AssistantSettings.defaults),
      assistantEngineProvider.overrideWith((ref) => _spy),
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
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const Scaffold(
        body: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: SizedBox(
            width: kAssistantPanelWidth,
            child: AssistantChatPanel(),
          ),
        ),
      ),
    ),
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _pump(WidgetTester tester, Widget w) async {
  tester.view.physicalSize = const Size(1000, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(w);
  await _settle(tester);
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

Finder _alt(String id) => find.byKey(Key('assistant_alt_$id'));

void main() {
  setUpAll(() {
    _index = KbIndex.parse(File('assets/assistant/kb.json').readAsStringSync());
  });

  group('ربما تقصد', () {
    _t('🔴 تظهر المقدّمة الثابتة وزرّان بعنوانَي البطاقتين بلا خطوات',
        (tester) async {
      await _pump(tester, _app());
      await _ask(tester, _ambiguous);

      expect(find.byKey(const Key('assistant_tentative')), findsOneWidget);
      expect(find.text(kTentativeText), findsOneWidget);
      final alts = _spy.inner
          .answer(_ambiguous,
              AssistantContext(userPermissions: goldenPermissions('admin', _index)))
          .alternatives;
      expect(alts.length, 2);
      for (final a in alts) {
        expect(_alt(a.cardId), findsOneWidget, reason: a.cardId);
        expect(find.text(a.title), findsOneWidget);
      }
      // لا خطوات ولا مصدر ولا «افتح الشاشة» ولا «لا أعرف» قبل الاختيار.
      expect(find.byKey(const Key('assistant_step_1')), findsNothing);
      expect(find.byKey(const Key('assistant_unknown')), findsNothing);
      expect(find.byKey(const Key('assistant_open_screen_btn')), findsNothing);
      expect(find.textContaining('المصدر'), findsNothing);
    });

    _t('🔴 هدفُ لمسِ كلّ زرٍّ ≥ 48×48 (ونسبة خط 1.3)', (tester) async {
      await _pump(tester, _app(textScale: 1.3));
      await _ask(tester, _ambiguous);
      final buttons = find.byWidgetPredicate((w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('assistant_alt_'));
      expect(buttons, findsNWidgets(2));
      for (final e in buttons.evaluate()) {
        final size = tester.getSize(find.byElementPredicate((x) => x == e));
        expect(size.width, greaterThanOrEqualTo(kAssistantMinTarget));
        expect(size.height, greaterThanOrEqualTo(kAssistantMinTarget));
      }
      expect(tester.takeException(), isNull);
    });

    _t('🔴 الضغط على زرٍّ يعيد السؤال الأصليّ مع تثبيت البطاقة ويعرض جوابها',
        (tester) async {
      await _pump(tester, _app());
      await _ask(tester, _ambiguous);
      const id = 'proc.add_party';
      expect(_alt(id), findsOneWidget);
      final title = _index.byId(id)!.title;

      await tester.ensureVisible(_alt(id));
      await tester.tap(_alt(id));
      await _settle(tester);

      expect(_spy.calls.length, 2);
      expect(_spy.calls.last.$1, _ambiguous);
      expect(_spy.calls.last.$2.pinnedCardId, id);
      expect(_spy.calls.first.$2.pinnedCardId, isNull);
      // عنوان البطاقة المختارة يظهر سؤالاً للمستخدم ثم جوابها الكامل بخطواته.
      expect(find.byKey(const Key('assistant_user_bubble')), findsNWidgets(2));
      expect(find.byKey(const Key('assistant_step_1')), findsOneWidget);
      expect(find.byKey(const Key('assistant_citation_$id')), findsOneWidget);
      expect(find.text(_index.byId(id)!.steps.first), findsOneWidget);
      expect(find.text(title), findsWidgets);
      // الجواب الجديد ليس «ربما تقصد»: المقدّمة الأولى فقط تبقى مع أزرارها.
      expect(find.text(kTentativeText), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    _t('🔴 لا يظهر زرٌّ لبطاقة لا يملك المستخدم صلاحيتها ولا اسمها', (tester) async {
      final blocked = _index.byId('proc.add_party')!;
      await _pump(tester, _app(without: {blocked.requiresPermission!}));
      await _ask(tester, _ambiguous);

      expect(find.byKey(const Key('assistant_tentative')), findsOneWidget);
      expect(_alt('proc.add_party'), findsNothing);
      expect(find.text(blocked.title), findsNothing);
      // البديل المسموح يبقى، والعدد لا يزيد عن اثنين.
      expect(_alt('proc.create_sales_invoice'), findsOneWidget);
      expect(_alt('proc.credit_sale'), findsOneWidget);
    });

    _t('🔴 أولى محجوبة ⇒ «لا أعرف» بلا زرٍّ ولا عنوان', (tester) async {
      final first = _index.byId('proc.create_sales_invoice')!;
      await _pump(tester, _app(without: {first.requiresPermission!}));
      await _ask(tester, _ambiguous);

      expect(find.byKey(const Key('assistant_tentative')), findsNothing);
      expect(find.byKey(const Key('assistant_unknown')), findsOneWidget);
      expect(find.text(first.title), findsNothing);
      expect(find.byKey(const Key('assistant_alt_proc.add_party')), findsNothing);
    });

    _t('🔴 LTR بالإنجليزية ونسبة خط 1.3: بلا تعثّر', (tester) async {
      await _pump(tester, _app(locale: const Locale('en'), textScale: 1.3));
      await _ask(tester, _ambiguous);
      expect(find.byKey(const Key('assistant_tentative')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
