// دفعة ١١ — لوحة التحكم: بانر تنبيه المخزون + حراسةُ الرئيسية العامّة (PicPos).
//
// W5: خرجت كروتُ الإيراد/الربح والرسومُ من رئيسية PicPos (صارت في «الأداء المالي»)،
// فحُذفت مجموعتا dashboard_sales_today وdashboard_chart من هنا — ما زالتا تحرسان
// لوحة UralCash (يغطّيهما permission_enforcement_coverage_test).
//
// ── ليه الحرّاس متبنيّة هنا بدل تركيب اللوحة ──────────────────────────────
// `DashboardScreen` و`DashboardPicposScreen` بيقرأوا `dashboardKpiProvider`
// و`dashboardCashBalanceProvider` و`lowStockProductsProvider` — كلهم بيوصلوا
// لقاعدة بيانات حقيقية. الحرّاس نفسها هي اللي تحت الاختبار: نفس الأكواد ونفس
// الشكل (بديل مموّه/إخفاء، وتجاوز مدير من عدمه) اللي مركّب في الشاشتين.
//
// الاختبار ده بيقفل على **الشكل** — إن كود العرض المالي بيموّه فعلاً وإن
// كود التنبيه بيخفي. التوصيلة نفسها (إن الشاشة بتنادي الحارس) مغطّاة
// بـ`permission_enforcement_coverage_test` اللي بيمسح `lib/` كله.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/widgets/permission_guard.dart';

/// نصُّ الملف بلا أسطر التعليقات (الرأسُ يذكر المحظورَ توثيقاً).
String _code(File f) => f
    .readAsLinesSync()
    .where((l) => !l.trimLeft().startsWith('//'))
    .join('\n');

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget guarded,
    List<String> perms,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserPermissionsProvider.overrideWith((ref) async => perms),
        ],
        child: MaterialApp(home: Scaffold(body: Center(child: guarded))),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  group('الرئيسية PicPos — لا فتحَ بكلمة مدير ولا قراءةَ مباشرةً للمؤشّرات', () {
    // ⚠️ كان هنا «الضغط على الرقم المموّه يطلب تصريح المسؤول» لكارت صافي
    // الإيراد. أُلغي بقرار المالك Q3: لا فتحَ لدقيقتين، والبطاقاتُ المالية
    // خرجت من الرئيسية إلى «الأداء المالي». السلوكُ الجديد مختبَرٌ على الشاشة
    // الحقيقيّة في picpos_home_sensitive_values_test (مقفلةٌ، لا ديالوج، لا نداءَ).
    // وهنا حارسٌ مصدريٌّ: لا عودةَ للتجاوز ولا للمزوِّدات غير المحروسة.
    final files = Directory('lib/presentation/dashboard_picpos')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();

    test('ملفاتُ الرئيسية موجودةٌ للمسح', () {
      expect(files.length, greaterThan(5));
    });

    for (final banned in [
      'allowManagerOverride',
      'dashboardKpiProvider',
      'dashboardCashBalanceProvider',
      'dashboardSalesToday',
      'dashboardProfit',
    ]) {
      test('لا «$banned» في lib/presentation/dashboard_picpos', () {
        final hits = [
          for (final f in files)
            if (_code(f).contains(RegExp('\\b$banned\\b'))) f.path,
        ];
        expect(hits, isEmpty);
      });
    }
  });
  group('dashboard_alerts — بانر تنبيه نقص المخزون', () {
    // إخفاء بلا تجاوز: ديالوج كلمة سر مدير عشان يظهر بانر تنبيه غلط
    // (نفس قرار `pos_low_stock_alert` في دفعة ٧ — حرفياً نفس التنبيه).
    Widget alertsGuard() => const PermissionGuard(
          permission: PermissionCodes.dashboardAlerts,
          fallback: SizedBox.shrink(),
          child: Text('تنبيه: 3 صنف وصل للحد الأدنى من المخزون'),
        );

    testWidgets('بالصلاحية: البانر ظاهر', (tester) async {
      await pump(tester, alertsGuard(), [PermissionCodes.dashboardAlerts]);
      expect(
        find.text('تنبيه: 3 صنف وصل للحد الأدنى من المخزون'),
        findsOneWidget,
      );
    });

    testWidgets('بدون الصلاحية: البانر مختفي ومفيش ديالوج مدير',
        (tester) async {
      await pump(tester, alertsGuard(), const []);

      expect(
        find.text('تنبيه: 3 صنف وصل للحد الأدنى من المخزون'),
        findsNothing,
      );
      expect(find.text('تصريح المسؤول مطلوب'), findsNothing);
    });
  });

  group('dashboard_sales_total — كود بلا سطح', () {
    test('متسجّل في nonToggleable بسبب صريح', () {
      expect(
        PermissionCodes.nonToggleable.containsKey('dashboard_sales_total'),
        isTrue,
        reason: 'مفيش كارت «إجمالي مبيعات» منفصل — نفس كارت '
            'dashboard_sales_today بفلتر فترة أوسع',
      );
      expect(
        PermissionCodes.nonToggleable['dashboard_sales_total'],
        isNotEmpty,
      );
    });
  });
}
