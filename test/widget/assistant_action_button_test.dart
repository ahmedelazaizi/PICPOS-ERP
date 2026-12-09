// عرضُ زرِّ الإجراء ورقائقِه في `AssistantAnswerView`: نصُّ الزرّ من `action.label`،
// الرقائقُ بالتواريخ والطرف، منعُ الإجراء بسببٍ ظاهر، وبلا `action` المظهرُ
// القديمُ بالضبط. RTL ونسبةُ الخطّ 1.3 والوضعُ الداكن.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_answer_view.dart';

const _btn = Key('assistant_open_screen_btn');

AssistantAction _action({List<String> ignored = const []}) => AssistantAction(
      screenRef: 'reports',
      label: 'افتح كشف حساب العميل: 1/10/2026 — 9/12/2026',
      reportCategoryId: 'customers',
      reportId: 'cust_statement',
      requiresPermission: 'customers_view',
      period: AssistantPeriod(
        kind: AssistantPeriodKind.custom,
        from: DateTime(2026, 10, 1),
        to: DateTime(2026, 12, 9, 23, 59, 59),
        label: '1/10/2026 — 9/12/2026',
      ),
      party: const AssistantTextParam(raw: 'عميل نقدي', normalized: 'عميل نقدي'),
      partyKind: 'customer',
      ignored: ignored,
    );

AssistantAnswer _answer({AssistantAction? action}) => AssistantAnswer(
      text: 'كشف حساب عميل',
      confidence: 0.9,
      suggestedScreenRef: 'reports',
      action: action,
    );

Future<void> _pump(
  WidgetTester tester,
  AssistantAnswer answer, {
  void Function(String)? onOpenScreen,
  void Function(AssistantAction)? onOpenAction,
  String? Function(AssistantAction)? block,
  bool Function(String)? canOpen,
  bool dark = false,
  double scale = 1,
  TextDirection dir = TextDirection.rtl,
}) async {
  tester.view.physicalSize = const Size(900, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: Directionality(textDirection: dir, child: child!),
    ),
    home: Scaffold(
      body: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: AssistantAnswerView(
              answer: answer,
              onOpenScreen: onOpenScreen ?? (_) {},
              onOpenAction: onOpenAction,
              actionBlockMessage: block,
              canOpenScreen: canOpen,
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  testWidgets('🔴 نصُّ الزرّ من action.label ورقائقُ الفترة والطرف', (tester) async {
    AssistantAction? opened;
    await _pump(tester, _answer(action: _action()),
        onOpenAction: (a) => opened = a);
    expect(find.descendant(of: find.byKey(_btn), matching: find.text('افتح الشاشة')),
        findsNothing);
    expect(
        find.descendant(
            of: find.byKey(_btn),
            matching: find.text('افتح كشف حساب العميل: 1/10/2026 — 9/12/2026')),
        findsOneWidget);
    expect(find.text('الفترة: 1/10/2026 — 9/12/2026'), findsOneWidget);
    expect(find.text('العميل: عميل نقدي'), findsOneWidget);
    await tester.tap(find.byKey(_btn));
    expect(opened?.reportId, 'cust_statement');
  });

  testWidgets('بلا onOpenAction: النقرُ يفتح screenRef الإجراء', (tester) async {
    String? ref;
    await _pump(tester, _answer(action: _action()), onOpenScreen: (r) => ref = r);
    await tester.tap(find.byKey(_btn));
    expect(ref, 'reports');
  });

  testWidgets('🔴 بلا action: المظهرُ القديمُ بالضبط (افتح الشاشة، بلا رقائق)',
      (tester) async {
    String? ref;
    await _pump(tester, _answer(), onOpenScreen: (r) => ref = r);
    expect(find.text('افتح الشاشة'), findsOneWidget);
    expect(find.byKey(const Key('assistant_action_chips')), findsNothing);
    expect(find.byKey(const Key('assistant_action_ignored')), findsNothing);
    await tester.tap(find.byKey(_btn));
    expect(ref, 'reports');
  });

  testWidgets('🔴 صلاحيةُ المدخل ناقصةٌ ⇒ لا زرَّ ولا رقائق ويظهر السببُ',
      (tester) async {
    await _pump(tester, _answer(action: _action()),
        onOpenAction: (_) {},
        block: (_) => 'تحتاج صلاحية «عرض العملاء» — يمنحها مدير النظام.');
    expect(find.byKey(_btn), findsNothing);
    expect(find.byKey(const Key('assistant_action_chips')), findsNothing);
    expect(find.text('تحتاج صلاحية «عرض العملاء» — يمنحها مدير النظام.'),
        findsOneWidget);
  });

  testWidgets('وجهةٌ خارجَ الباقة ⇒ لا زرَّ ولا رقائق (كالمسار القائم)',
      (tester) async {
    await _pump(tester, _answer(action: _action()),
        onOpenAction: (_) {}, canOpen: (_) => false);
    expect(find.byKey(_btn), findsNothing);
    expect(find.byKey(const Key('assistant_action_chips')), findsNothing);
  });

  testWidgets('ما فُهم ولا يدعمه الهدف يُذكر', (tester) async {
    await _pump(tester, _answer(action: _action(ignored: const ['product'])),
        onOpenAction: (_) {});
    expect(find.byKey(const Key('assistant_action_ignored')), findsOneWidget);
    expect(find.textContaining('الصنف'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    for (final dir in TextDirection.values) {
      testWidgets(
          'نسبةُ خطّ 1.3 — ${dark ? 'داكن' : 'فاتح'} · ${dir.name}: بلا فيضان',
          (tester) async {
        await _pump(tester, _answer(action: _action()),
            onOpenAction: (_) {}, scale: 1.3, dark: dark, dir: dir);
        expect(tester.takeException(), isNull);
        final chips = tester.getRect(find.byKey(const Key('assistant_action_chips')));
        final button = tester.getRect(find.byKey(_btn));
        expect(chips.right, lessThanOrEqualTo(900));
        expect(button.height, greaterThanOrEqualTo(48));
        expect(chips.bottom, lessThanOrEqualTo(button.top),
            reason: 'الرقائقُ فوق الزرّ لا تحته');
      });
    }
  }
}
