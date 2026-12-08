// زرُّ المساعد العائم القابل للسحب (إصلاح DEFECT-270):
//   (أ) يظهر افتراضياً في الموضع الافتراضيّ (نهاية/أسفل).
//   (ب) السحبُ يغيّر الموضعَ ويُحفظ في `shared_preferences` ويُستعاد بجلسةٍ جديدة.
//   (ج) يلتصق بأقرب حافةٍ أفقيّة ولا يخرج من الحدود (أبعادٌ وخطٌّ 1.3 وRTL/LTR).
//   (د) الضغطةُ القصيرة تفتح اللوحةَ والسحبُ لا يفتحها.
//   (و) هدفُ اللمس ≥ 48×48 حتى بعد السحب.
//   (هـ) قائمةُ الشاشات المخفيّة: نقطةُ البيع/البيع السريع ⇒ لا زرّ (ويُختبَر
//        الاختصارُ في `assistant_shell_test.dart`).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/assistant_gate.dart';
import 'package:picpos_erp/core/enums/app_screen.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/assistant_providers.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_fab.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_shell_host.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _btn = Key('assistant_entry_button');
const _panel = Key('assistant_panel');

Widget _host({
  required TextDirection dir,
  int index = 12,
  double textScale = 1,
}) {
  return ProviderScope(
    overrides: [
      assistantAvailableProvider.overrideWithValue(true),
      assistantSettingsProvider
          .overrideWith((ref) async => AssistantSettings.defaults),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      locale: dir == TextDirection.rtl ? const Locale('ar') : const Locale('en'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(textDirection: dir, child: child!),
      ),
      home: Scaffold(
        body: AssistantShellHost(
          currentIndex: index,
          onNavigate: (_) {},
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
}

Future<void> _pump(
  WidgetTester tester, {
  Size size = const Size(1000, 700),
  TextDirection dir = TextDirection.ltr,
  int index = 12,
  double textScale = 1,
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  SharedPreferences.resetStatic();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
      _host(dir: dir, index: index, textScale: textScale));
  for (var i = 0; i < 3; i++) {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }
}

Future<void> _dragBy(WidgetTester tester, Offset by) async {
  await tester.drag(find.byKey(_btn), by);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Rect _r(WidgetTester tester) => tester.getRect(find.byKey(_btn));

void _inBounds(Rect r, Size area) {
  expect(r.left, greaterThanOrEqualTo(0));
  expect(r.top, greaterThanOrEqualTo(0));
  expect(r.right, lessThanOrEqualTo(area.width));
  expect(r.bottom, lessThanOrEqualTo(area.height));
}

void _t(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  }, timeout: const Timeout(Duration(minutes: 2)));
}

void main() {
  group('(أ) الموضع الافتراضيّ', () {
    _t('🔴 LTR: أسفلَ اليمين بهامش 12', (tester) async {
      await _pump(tester);
      final r = _r(tester);
      expect(r.right, 1000 - kAssistantFabMargin);
      expect(r.bottom, 700 - kAssistantFabMargin);
    });

    _t('🔴 RTL: أسفلَ اليسار (النهاية) بهامش 12', (tester) async {
      await _pump(tester, dir: TextDirection.rtl);
      final r = _r(tester);
      expect(r.left, kAssistantFabMargin);
      expect(r.bottom, 700 - kAssistantFabMargin);
    });
  });

  group('(ب) السحبُ والحفظُ والاستعادة', () {
    _t('🔴 السحبُ يغيّر الموضعَ ويُحفظ ويُستعاد بجلسةٍ جديدة', (tester) async {
      await _pump(tester);
      final before = _r(tester);
      await _dragBy(tester, const Offset(-700, -300));
      final after = _r(tester);
      expect(after.left, kAssistantFabMargin, reason: 'التصق بحافة البداية');
      expect(after.top, lessThan(before.top - 250));
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(kAssistantFabPrefsKey);
      expect(saved, startsWith('start:'));
      // جلسةٌ جديدة بالقيمة المحفوظة.
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester, prefs: {kAssistantFabPrefsKey: saved!});
      final restored = _r(tester);
      expect(restored.left, after.left);
      expect(restored.top, closeTo(after.top, 1));
    });

    _t('قيمةٌ محفوظةٌ تالفةٌ ⇒ الموضعُ الافتراضيّ', (tester) async {
      await _pump(tester, prefs: {kAssistantFabPrefsKey: 'garbage:NaN'});
      expect(_r(tester).right, 1000 - kAssistantFabMargin);
      expect(_r(tester).bottom, 700 - kAssistantFabMargin);
    });

    _t('مفتاحُ الحفظ بادئتُه assistant_', (tester) async {
      expect(kAssistantFabPrefsKey, startsWith('assistant_'));
    });
  });

  group('(ج) الالتصاق والحدود', () {
    for (final dir in TextDirection.values) {
      for (final size in const [Size(360, 640), Size(800, 500), Size(1400, 900)]) {
        for (final scale in const [1.0, 1.3]) {
          _t('🔴 $dir $size ×$scale: خارجَ الحدود يُقصّ ويلتصق بحافة',
              (tester) async {
            await _pump(tester, size: size, dir: dir, textScale: scale);
            await _dragBy(tester, const Offset(-5000, -5000));
            var r = _r(tester);
            _inBounds(r, size);
            // سحبٌ نحو الأعلى والبداية الفيزيائيّة: اليسارُ في LTR واليمينُ في RTL
            // لا يتجاوز الحافة الفيزيائيّة.
            expect(r.top, kAssistantFabMargin);
            await _dragBy(tester, const Offset(5000, 5000));
            r = _r(tester);
            _inBounds(r, size);
            expect(r.bottom, size.height - kAssistantFabMargin);
            expect(
                r.left == kAssistantFabMargin ||
                    r.right == size.width - kAssistantFabMargin,
                isTrue,
                reason: 'ملتصقٌ بحافةٍ أفقيّة');
            expect(r.width, greaterThanOrEqualTo(48));
            expect(r.height, greaterThanOrEqualTo(48));
          });
        }
      }
    }

    _t('الإفلاتُ قربَ النصف الأيمن يلتصق بالنهاية والأيسر بالبداية',
        (tester) async {
      await _pump(tester);
      await _dragBy(tester, const Offset(-300, 0)); // المركزُ ≈ 664 > 500
      expect(_r(tester).right, 1000 - kAssistantFabMargin);
      await _dragBy(tester, const Offset(-600, 0)); // المركزُ ≈ 364 < 500
      expect(_r(tester).left, kAssistantFabMargin);
    });

    _t('🔴 RTL: الموضعُ المخزَّن نسبيٌّ للبداية لا لليسار', (tester) async {
      await _pump(tester, dir: TextDirection.rtl);
      // السحبُ نحو اليمين الفيزيائيّ = نحو البداية في RTL.
      await _dragBy(tester, const Offset(700, 0));
      expect(_r(tester).right, 1000 - kAssistantFabMargin);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(kAssistantFabPrefsKey), startsWith('start:'));
    });
  });

  group('(د) الضغطةُ مقابل السحب', () {
    _t('🔴 الضغطةُ القصيرة تفتح اللوحة', (tester) async {
      await _pump(tester);
      await tester.tap(find.byKey(_btn));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(_panel), findsOneWidget);
    });

    _t('🔴 السحبُ لا يفتح اللوحة', (tester) async {
      await _pump(tester);
      await _dragBy(tester, const Offset(-200, -150));
      expect(find.byKey(_panel), findsNothing);
      expect(find.byKey(_btn), findsOneWidget);
    });

    _t('الضغطةُ بعد السحب ما زالت تفتح اللوحة', (tester) async {
      await _pump(tester);
      await _dragBy(tester, const Offset(-200, -150));
      await tester.tap(find.byKey(_btn));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(_panel), findsOneWidget);
    });
  });

  group('(و) هدفُ اللمس', () {
    _t('🔴 ≥ 48×48 افتراضياً وبعد السحب وبخطٍّ 1.3', (tester) async {
      await _pump(tester, textScale: 1.3);
      expect(tester.getSize(find.byKey(_btn)).width, greaterThanOrEqualTo(48));
      await _dragBy(tester, const Offset(-300, -200));
      final s = tester.getSize(find.byKey(_btn));
      expect(s.width, greaterThanOrEqualTo(48));
      expect(s.height, greaterThanOrEqualTo(48));
    });
  });

  group('(هـ) الشاشاتُ المخفيّة', () {
    _t('🔴 نقطةُ البيع/البيع السريع (ScreenId.pos) ⇒ لا زرّ', (tester) async {
      await _pump(tester, index: AppScreen.pos.value);
      expect(find.byKey(_btn), findsNothing);
    });

    _t('🔴 شاشةٌ أخرى ⇒ الزرُّ ظاهر', (tester) async {
      for (final screen in [
        ScreenId.dashboard,
        ScreenId.tables,
        ScreenId.salesInvoices,
        ScreenId.settings,
      ]) {
        await _pump(tester, index: screen.navigationIndex);
        expect(find.byKey(_btn), findsOneWidget, reason: screen.name);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    test('القائمةُ المخفيّة هي pos وحدَها وتطابق فهرسَ شاشة البيع', () {
      expect(kAssistantFabHiddenScreens, {ScreenId.pos});
      expect(ScreenId.pos.navigationIndex, AppScreen.pos.value);
      for (final id in ScreenId.values) {
        expect(assistantFabHiddenFor(id.navigationIndex),
            id.navigationIndex == ScreenId.pos.navigationIndex,
            reason: id.name);
      }
    });
  });
}
