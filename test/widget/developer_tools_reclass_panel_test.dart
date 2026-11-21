// DEFECT-096 — لوحة «نقل أرصدة المخزون بين الحسابات» في أدوات المطوّر.
//
// الخدمة والمساران مختبَران في `test/integration/inventory_reclassification_test`؛
// هنا الواجهة: معاينة بثلاث خانات، تأكيد بكلمة وسبب، رسائل الرفض، الصلاحية،
// منع الضغط المزدوج، RTL/LTR، en.json، وبوابة كلمة مرور المطوّر.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/business_profile_provider.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/presentation/screens/developer_tools_reclass_panel.dart';
import 'package:picpos_erp/presentation/screens/developer_tools_screen.dart';
import 'package:picpos_erp/services/admin/inventory_reclass_gateway.dart';
import 'package:picpos_erp/services/developer_auth_service.dart';

class _FakeDevAuth implements DeveloperAuthService {
  @override
  bool get isConfigured => true;
  @override
  Future<bool> verify(String plaintext) async => plaintext == 'dev';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AuthNotifier extends AuthNotifier {
  @override
  AuthState build() {
    final role = Role(
      id: 5,
      name: 'مدير مالي',
      isSystemRole: true,
      createdAt: DateTime(2026),
      rowVersion: 0,
    );
    final user = User(
      id: 7,
      username: 'fin',
      passwordHash: '',
      passwordSalt: '',
      displayName: 'مالي',
      roleId: role.id,
      defaultScreen: '0',
      isLocked: false,
      isActive: true,
      discountLimitIsPercent: true,
      forcePasswordChange: false,
      createdAt: DateTime(2026),
      rowVersion: 0,
    );
    return AuthState(
      userWithRole: UserWithRole(user: user, role: role),
      isAuthenticated: true,
      loginTime: DateTime(2026),
      lastActivity: DateTime(2026),
    );
  }
}

ReclassPreviewView _preview({
  bool hasWork = true,
  bool closed = false,
  double drift = 0,
}) =>
    ReclassPreviewView(
      date: DateTime(2026, 11, 10),
      token: 'tok-1',
      hasWork: hasWork,
      periodClosed: closed,
      residualDrift: drift,
      rows: const [
        ReclassRowView(
            code: '1131',
            name: 'مخزون خام',
            glBalance: 32.5,
            expectedValue: 19.5,
            movement: -13),
        ReclassRowView(
            code: '1134',
            name: 'مخزون تام',
            glBalance: 51.25,
            expectedValue: 30.75,
            movement: -20.5),
        ReclassRowView(
            code: '1136',
            name: 'مخزون عام',
            glBalance: -24.5,
            expectedValue: 9,
            movement: 33.5,
            isGeneral: true),
      ],
    );

class _FakeGateway implements InventoryReclassGateway {
  ReclassPreviewView? previewResult;
  ReclassGatewayException? previewError;
  ReclassGatewayException? confirmError;
  Completer<int?>? confirmGate;
  int previewCalls = 0;
  int confirmCalls = 0;
  String? lastReason;
  String? lastToken;
  int entriesCreated = 0;

  _FakeGateway({this.previewResult});

  @override
  Future<ReclassPreviewView> preview({required int userId}) async {
    previewCalls++;
    if (previewError != null) throw previewError!;
    return previewResult!;
  }

  @override
  Future<int?> confirm({
    required int userId,
    required String userName,
    required String previewToken,
    required String reason,
  }) async {
    confirmCalls++;
    lastReason = reason;
    lastToken = previewToken;
    if (confirmGate != null) await confirmGate!.future;
    if (confirmError != null) throw confirmError!;
    entriesCreated++;
    return 4242;
  }
}

late ProviderContainer _container;

/// يُلغي مؤقّت جلسة المطوّر قبل فحص الثوابت في نهاية الاختبار.
void _lock() => _container.read(developerSessionProvider.notifier).clear();

Future<void> _mount(
  WidgetTester t,
  _FakeGateway gw, {
  bool allowed = true,
  bool unlocked = true,
  bool gated = false,
  TextDirection dir = TextDirection.rtl,
  Widget? child,
}) async {
  t.view.physicalSize = const Size(1400, 1600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  final container = ProviderContainer(overrides: [
    authProvider.overrideWith(_AuthNotifier.new),
    hasPermissionProvider.overrideWith((ref, code) async => allowed),
    inventoryReclassGatewayProvider.overrideWithValue(gw),
    developerAuthServiceProvider.overrideWithValue(_FakeDevAuth()),
  ]);
  addTearDown(container.dispose);
  container.read(authProvider);
  _container = container;
  // الجلسة تُفتح فقط حين تُركَّب البوابة (مؤقّتُها 10 دقائق يمنع إنهاء الاختبار).
  if (gated && unlocked) {
    container.read(developerSessionProvider.notifier).unlock();
  }
  Widget body = child ?? const InventoryReclassDevPanel();
  if (gated) body = DeveloperPasswordGate(child: body);
  await t.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      home: Directionality(
        textDirection: dir,
        child: Scaffold(body: SingleChildScrollView(child: body)),
      ),
    ),
  ));
  await t.pump();
  await t.pump();
}

Finder _k(String key) => find.byKey(ValueKey(key));

Future<void> _preview1(WidgetTester t) async {
  await t.tap(_k('reclass-preview-btn'));
  await t.pump();
  await t.pump();
}

Future<void> _openDialog(WidgetTester t) async {
  await t.tap(_k('reclass-confirm-btn'));
  await t.pumpAndSettle();
}

Future<void> _fillDialog(WidgetTester t,
    {String word = 'نقل', String reason = 'تصحيح توزيع الأرصدة'}) async {
  await t.enterText(_k('reclass-word-field'), word);
  await t.enterText(_k('reclass-reason-field'), reason);
  await t.pump();
}

bool _dialogConfirmEnabled(WidgetTester t) =>
    t.widget<FilledButton>(_k('reclass-dialog-confirm-btn')).onPressed != null;

void main() {
  tearDown(() {
    I18nCatalog.setLocale(const Locale('ar', 'EG'));
    I18nCatalog.setCatalog(const {});
  });

  group('المعاينة', () {
    testWidgets('جدول بثلاث خانات + المجموع + القيد المقترح بتاريخ اليوم',
        (t) async {
      final gw = _FakeGateway(previewResult: _preview());
      await _mount(t, gw);
      expect(find.text('نقل أرصدة المخزون بين الحسابات'), findsOneWidget);
      expect(_k('reclass-confirm-btn'), findsNothing,
          reason: 'لا تأكيد قبل معاينة ناجحة');
      await _preview1(t);

      expect(gw.previewCalls, 1);
      for (final n in [
        '32.500', '19.500', '51.250', '30.750', '-24.500', '9.000', //
        '-13.000', '-20.500', '33.500',
      ]) {
        expect(find.text(n), findsWidgets, reason: n);
      }
      expect(find.text('1131 — مخزون خام'), findsWidgets);
      expect(find.text('حساب المخزون'), findsOneWidget);
      expect(find.text('رصيده الفعلي'), findsOneWidget);
      expect(find.text('قيمة أصناف نوعه بالتكلفة المتوسطة'), findsOneWidget);
      expect(find.text('الفرق'), findsOneWidget);
      // المجموع: مدين = دائن = 33.500
      expect(find.text('33.500'), findsWidgets);
      expect(find.text('المجموع'), findsOneWidget);
      expect(find.text('القيد المقترح بتاريخ 2026-11-10'), findsOneWidget);
      expect(find.text('مدين'), findsWidgets);
      expect(find.text('دائن'), findsWidgets);
      expect(_k('reclass-confirm-btn'), findsOneWidget);
    });

    testWidgets('لا فروق: رسالة ولا زر تأكيد', (t) async {
      final gw = _FakeGateway(previewResult: _preview(hasWork: false));
      await _mount(t, gw);
      await _preview1(t);
      expect(_k('reclass-no-diff'), findsOneWidget);
      expect(_k('reclass-confirm-btn'), findsNothing);
    });

    testWidgets('فترة مقفلة عند المعاينة: رسالة عربية ولا زر تأكيد', (t) async {
      final gw = _FakeGateway(previewResult: _preview(closed: true));
      await _mount(t, gw);
      await _preview1(t);
      expect(_k('reclass-closed'), findsOneWidget);
      expect(find.textContaining('فترة محاسبية مقفلة'), findsOneWidget);
      expect(_k('reclass-confirm-btn'), findsNothing);
    });

    testWidgets('رفض المعاينة (جهاز عميل شبكة) يُعرض كرسالة', (t) async {
      final gw = _FakeGateway()
        ..previewError = const ReclassGatewayException(
            ReclassGatewayFailure.clientMode);
      await _mount(t, gw);
      await _preview1(t);
      expect(find.textContaining('جهاز عميل شبكة'), findsOneWidget);
      expect(_k('reclass-confirm-btn'), findsNothing);
    });
  });

  group('التأكيد', () {
    testWidgets('يتعطل بلا كلمة التأكيد أو بلا سبب ثم يعمل بالاثنين',
        (t) async {
      final gw = _FakeGateway(previewResult: _preview());
      await _mount(t, gw);
      await _preview1(t);
      await _openDialog(t);

      expect(_dialogConfirmEnabled(t), isFalse);
      await _fillDialog(t, word: '', reason: '');
      expect(_dialogConfirmEnabled(t), isFalse);
      await _fillDialog(t, word: 'نقل', reason: '');
      expect(_dialogConfirmEnabled(t), isFalse, reason: 'السبب إلزامي');
      await _fillDialog(t, word: 'خطأ', reason: 'سبب كافٍ');
      expect(_dialogConfirmEnabled(t), isFalse, reason: 'كلمة خاطئة');
      await _fillDialog(t, word: 'نقل', reason: '  ');
      expect(_dialogConfirmEnabled(t), isFalse, reason: 'مسافات فقط');
      await _fillDialog(t);
      expect(_dialogConfirmEnabled(t), isTrue);
      expect(gw.confirmCalls, 0, reason: 'لا استدعاء قبل الضغط');
    });

    testWidgets('النجاح: يُمرَّر الرمز والسبب ويُعرض رقم القيد', (t) async {
      final gw = _FakeGateway(previewResult: _preview());
      await _mount(t, gw);
      await _preview1(t);
      await _openDialog(t);
      await _fillDialog(t, reason: '  تصحيح توزيع الأرصدة ');
      await t.tap(_k('reclass-dialog-confirm-btn'));
      await t.pumpAndSettle();

      expect(gw.confirmCalls, 1);
      expect(gw.lastToken, 'tok-1');
      expect(gw.lastReason, 'تصحيح توزيع الأرصدة');
      expect(find.text('تم نقل الأرصدة. رقم القيد: 4242'), findsOneWidget);
      expect(_k('reclass-confirm-btn'), findsNothing,
          reason: 'لا تأكيد ثانٍ على المعاينة نفسها');
    });

    testWidgets('إلغاء الحوار لا يستدعي شيئاً', (t) async {
      final gw = _FakeGateway(previewResult: _preview());
      await _mount(t, gw);
      await _preview1(t);
      await _openDialog(t);
      await t.tap(_k('reclass-dialog-cancel-btn'));
      await t.pumpAndSettle();
      expect(gw.confirmCalls, 0);
      expect(_k('reclass-confirm-btn'), findsOneWidget);
    });

    testWidgets('رفض الفترة المقفلة عند التأكيد يُعرض كرسالة', (t) async {
      final gw = _FakeGateway(previewResult: _preview())
        ..confirmError =
            const ReclassGatewayException(ReclassGatewayFailure.periodClosed);
      await _mount(t, gw);
      await _preview1(t);
      await _openDialog(t);
      await _fillDialog(t);
      await t.tap(_k('reclass-dialog-confirm-btn'));
      await t.pumpAndSettle();

      expect(_k('reclass-error'), findsOneWidget);
      expect(find.textContaining('فترة محاسبية مقفلة'), findsOneWidget);
      expect(_k('reclass-success'), findsNothing);
      expect(gw.entriesCreated, 0);
    });

    testWidgets('معاينة قديمة: رسالة وتختفي المعاينة فيُعاد الطلب', (t) async {
      final gw = _FakeGateway(previewResult: _preview())
        ..confirmError =
            const ReclassGatewayException(ReclassGatewayFailure.stalePreview);
      await _mount(t, gw);
      await _preview1(t);
      await _openDialog(t);
      await _fillDialog(t);
      await t.tap(_k('reclass-dialog-confirm-btn'));
      await t.pumpAndSettle();

      expect(find.textContaining('تغيّرت الأرقام منذ المعاينة'), findsOneWidget);
      expect(_k('reclass-confirm-btn'), findsNothing);
      expect(_k('reclass-preview-btn'), findsOneWidget);
    });

    testWidgets('لا صلاحية عند التأكيد: رسالة عربية', (t) async {
      final gw = _FakeGateway(previewResult: _preview())
        ..confirmError = const ReclassGatewayException(
            ReclassGatewayFailure.permissionDenied);
      await _mount(t, gw);
      await _preview1(t);
      await _openDialog(t);
      await _fillDialog(t);
      await t.tap(_k('reclass-dialog-confirm-btn'));
      await t.pumpAndSettle();
      expect(find.textContaining('لا تملك صلاحية'), findsOneWidget);
    });

    testWidgets('ضغطتان متتاليتان على زر التأكيد الرئيسي: قيد واحد', (t) async {
      final gw = _FakeGateway(previewResult: _preview());
      await _mount(t, gw);
      await _preview1(t);
      final btn = _k('reclass-confirm-btn');
      // ضغطتان في الإطار نفسه قبل أي إعادة بناء.
      final c = t.getCenter(btn);
      final g1 = await t.startGesture(c);
      await g1.up();
      final g2 = await t.startGesture(c);
      await g2.up();
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget,
          reason: 'حوار واحد فقط');
      await _fillDialog(t);
      await t.tap(_k('reclass-dialog-confirm-btn'));
      await t.pumpAndSettle();
      expect(gw.entriesCreated, 1);
    });

    testWidgets('ضغطتان على زر تأكيد الحوار والطلب جارٍ: قيد واحد', (t) async {
      final gw = _FakeGateway(previewResult: _preview())
        ..confirmGate = Completer<int?>();
      await _mount(t, gw);
      await _preview1(t);
      await _openDialog(t);
      await _fillDialog(t);
      final c = t.getCenter(_k('reclass-dialog-confirm-btn'));
      final g1 = await t.startGesture(c);
      await g1.up();
      final g2 = await t.startGesture(c);
      await g2.up();
      await t.pump();
      // الطلب معلَّق: زر المعاينة والتأكيد خامدان.
      expect(
          t.widget<OutlinedButton>(_k('reclass-preview-btn')).onPressed, isNull);
      await t.tap(_k('reclass-preview-btn'), warnIfMissed: false);
      await t.pump();
      gw.confirmGate!.complete(null);
      await t.pumpAndSettle();
      expect(gw.confirmCalls, 1);
      expect(gw.previewCalls, 1, reason: 'المعاينة لم تُعَد أثناء التنفيذ');
    });
  });

  group('الصلاحية والبوابة', () {
    testWidgets('بلا inventory_reclassify: لا زر معاينة ولا شيء', (t) async {
      final gw = _FakeGateway(previewResult: _preview());
      await _mount(t, gw, allowed: false);
      expect(_k('reclass-preview-btn'), findsNothing);
      expect(find.text('نقل أرصدة المخزون بين الحسابات'), findsNothing);
      expect(gw.previewCalls, 0);
    });

    testWidgets('اللوحة لا تفتح بلا كلمة مرور المطوّر', (t) async {
      final gw = _FakeGateway(previewResult: _preview());
      await _mount(t, gw, unlocked: false, gated: true);
      expect(_k('reclass-preview-btn'), findsNothing);
      expect(find.byType(TextField), findsWidgets, reason: 'حقل كلمة المرور');

      // الإدخال الخاطئ لا يفتح
      await t.enterText(find.byType(TextField).first, 'wrong');
      await t.tap(find.byType(ElevatedButton).first);
      await t.pumpAndSettle();
      expect(_k('reclass-preview-btn'), findsNothing);

      // الصحيح يفتح
      await t.enterText(find.byType(TextField).first, 'dev');
      await t.tap(find.byType(ElevatedButton).first);
      await t.pumpAndSettle();
      expect(_k('reclass-preview-btn'), findsOneWidget);
      _lock();
    });

    test('DeveloperToolsPanels تُدرج اللوحة بشرط الصلاحية فقط (ربط ساكن)', () {
      // تركيب DeveloperToolsPanels كاملاً يحتاج قاعدة ومؤقّتات بقية الأقسام؛
      // فالربط يُثبَت من المصدر، وسلوك اللوحة نفسها مختبَر أعلاه.
      final src = File('lib/presentation/screens/developer_tools_screen.dart')
          .readAsStringSync();
      expect(
          src,
          contains(
              'hasPermissionProvider(PermissionCodes.inventoryReclassify)'));
      expect(
          RegExp(r'if \(canReclass\)\s*\(reclassPanelTitle\(\), const InventoryReclassDevPanel\(\)\)')
              .hasMatch(src),
          isTrue);
      // وقشرة PicPos تلفّ اللوحات ببوابة كلمة المرور نفسها.
      final shell = File(
              'lib/presentation/settings_picpos/screens/developer_tools_picpos_screen.dart')
          .readAsStringSync();
      expect(
          RegExp(r'DeveloperPasswordGate\s*\([\s\S]{0,200}?DeveloperToolsPanels')
              .hasMatch(shell),
          isTrue);
    });
  });
  group('الاتجاه واللغة', () {
    for (final dir in [TextDirection.rtl, TextDirection.ltr]) {
      testWidgets('يُرسم بلا استثناءات في $dir والأرقام سليمة', (t) async {
        final gw = _FakeGateway(previewResult: _preview(drift: 1.5));
        await _mount(t, gw, dir: dir);
        await _preview1(t);
        expect(t.takeException(), isNull);
        expect(find.text('-13.000'), findsWidgets);
        expect(find.textContaining('1.500'), findsOneWidget);
        // خلايا الأرقام دائماً LTR كي لا تنقلب علامة الناقص.
        final cell = t.element(find.text('-13.000').first);
        expect(Directionality.of(cell), TextDirection.ltr);
        await _openDialog(t);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('en.json: كل مفتاح tr في اللوحة مترجَم يدوياً بلا عربية',
        (t) async {
      final en = jsonDecode(File('assets/i18n/en.json').readAsStringSync())
          as Map<String, dynamic>;
      final arabic = RegExp(r'[\u0600-\u06FF]');
      final keys = <String>{};
      for (final f in [
        'lib/presentation/screens/developer_tools_reclass_panel.dart',
        'lib/services/admin/inventory_reclass_gateway.dart',
      ]) {
        final src = File(f).readAsStringSync();
        for (final m in RegExp(r"tr\(\s*'((?:[^'\\]|\\.)*)'").allMatches(src)) {
          keys.add(m.group(1)!);
        }
      }
      expect(keys, isNotEmpty);
      for (final k in keys) {
        final v = en[k];
        expect(v, isA<String>(), reason: 'ناقص في en.json: $k');
        expect(arabic.hasMatch(v as String), isFalse, reason: 'ترجمة عربية: $k');
        expect(v.trim(), isNotEmpty, reason: k);
        // العناصر النائبة تتطابق بين المفتاح والترجمة.
        final ph = RegExp(r'\{(\w+)\}');
        expect(ph.allMatches(v).map((e) => e.group(1)).toSet(),
            ph.allMatches(k).map((e) => e.group(1)).toSet(),
            reason: k);
      }
    });

    testWidgets('بالإنجليزية: اللوحة والحوار بلا نص عربي من الواجهة', (t) async {
      final en = jsonDecode(File('assets/i18n/en.json').readAsStringSync())
          as Map<String, dynamic>;
      I18nCatalog.setCatalog({
        for (final e in en.entries)
          if (e.value is String) e.key: e.value as String,
      });
      I18nCatalog.setLocale(const Locale('en'));
      final gw = _FakeGateway(previewResult: _preview());
      await _mount(t, gw, dir: TextDirection.ltr);
      expect(find.text('Transfer inventory balances between accounts'),
          findsOneWidget);
      await t.tap(_k('reclass-preview-btn'));
      await t.pump();
      await t.pump();
      expect(find.text('Inventory account'), findsOneWidget);
      expect(find.text('Confirm transfer'), findsOneWidget);
      await _openDialog(t);
      expect(find.text('Confirmation word'), findsOneWidget);
      // الكلمة المطلوبة بالإنجليزية في هذه اللغة.
      await _fillDialog(t, word: 'Transfer', reason: 'because');
      expect(_dialogConfirmEnabled(t), isTrue);
    });
  });
}
