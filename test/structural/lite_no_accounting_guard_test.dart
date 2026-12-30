// حارسُ «لا محاسبة في لايت» على مستوى المصدر.
//
// كلُّ نصٍّ في الواجهة يذكر مصطلحاً محاسبيّاً له واحدٌ من ثلاثة:
//   1. صياغةٌ للايت في `kLiteWording` (جملةٌ في شاشةٍ مشتركة).
//   2. ملفٌّ كاملٌ خارج لايت ([_fullOnly]).
//   3. عنصرٌ محجوبٌ بـ`editionAllows` في ملفٍّ مشترك ([_hiddenByPolicy]، بعدده).
// نصٌّ جديدٌ ليس منها يُسقط الاختبار. وما يصل الشاشةَ فعلاً يفحصه
// `test/widget/lite_no_accounting_screens_test.dart`.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/business_profile.dart';
import 'package:picpos_erp/core/config/feature_policy.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/edition/lite_wording.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/navigation/screen_registry.dart';
import 'package:picpos_erp/domain/reporting/catalog/lite_report_catalog.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';

import '../helpers/lite_accounting_terms.dart';

/// شاشاتٌ وحواراتٌ لا مدخلَ إليها في «لايت»، بسبب كلٍّ منها.
const _fullOnly = <String>[
  // شاشاتُ المحاسبة والأصول والموارد البشرية والمصروفات والأداء المالي.
  'lib/presentation/accounting_picpos/',
  'lib/presentation/analytics_picpos/',
  'lib/presentation/finance_performance_picpos/',
  'lib/presentation/fixed_assets_picpos/',
  'lib/presentation/hr_picpos/',
  'lib/presentation/opex_picpos/',
  'lib/presentation/import_purchases_picpos/',
  'lib/presentation/landed_cost_picpos/',
  'lib/presentation/screens/audit/',
  'lib/presentation/screens/coa/',
  'lib/presentation/screens/commercial_papers/',
  'lib/presentation/screens/budget_screen.dart',
  'lib/presentation/screens/create_budget_dialog.dart',
  'lib/presentation/screens/create_journal_template_dialog.dart',
  'lib/presentation/screens/fiscal_year_screen.dart',
  'lib/presentation/screens/fixed_assets_dialogs.dart',
  'lib/presentation/screens/fixed_assets_screen.dart',
  'lib/presentation/screens/journal_',
  'lib/presentation/screens/landed_cost_screen.dart',
  'lib/presentation/screens/loyalty_',
  'lib/presentation/screens/sales_orders_screen.dart',
  'lib/presentation/screens/help_center_screen.dart',
  'lib/presentation/screens/widgets/dialogs/',
  'lib/presentation/settings_picpos/screens/branches_picpos_screen.dart',
  'lib/presentation/treasury_picpos/screens/cheque_books_picpos_screen.dart',
  'lib/presentation/treasury_picpos/screens/voucher_',
  'lib/presentation/treasury_picpos/widgets/voucher_form_parts.dart',
  // بوابةُ السنة المالية لا تعمل في «لايت» (`EditionFeature.fiscalYears`).
  'lib/presentation/widgets/fiscal_year_',
  // حواراتُ المطابقة خلف مداخل تقارير مخفية (`kLiteHiddenReportEntryIds`).
  'lib/presentation/reports_picpos/screens/inventory_gl_movement_section.dart',
  'lib/presentation/reports_picpos/screens/reports_picpos_support.dart',
  'lib/presentation/screens/reports/vat_reconciliation_screen.dart',
  // حواراتٌ مدخلُها مربعٌ محجوب في الإعدادات والخزينة.
  'lib/presentation/widgets/settings/cheque_receipt_drift_admin_dialog.dart',
  'lib/presentation/widgets/settings/party_balance_repair_dialog.dart',
  'lib/presentation/treasury_picpos/widgets/cash_box_ledger_reconciliation_card.dart',
  // أدواتُ المورِّد: برنامجُ الصيانة المستقل، وأدواتُ المطوّر بكلمة مروره.
  'lib/presentation/maintenance/',
  'lib/presentation/screens/developer_tools_',
  // قديمةٌ بلا مستدعٍ.
  'lib/presentation/screens/enhanced_role_management_screen.dart',
  'lib/presentation/screens/parties/party_dialogs.dart',
  'lib/presentation/screens/purchase_invoices/',
  'lib/presentation/screens/reports/tax_report_screen.dart',
  'lib/presentation/screens/sales_invoices/',
  'lib/presentation/treasury/widgets/payment_voucher_dialog.dart',
  'lib/presentation/treasury/widgets/receipt_voucher_dialog.dart',
  'lib/presentation/widgets/branch_pl_filter.dart',
  'lib/presentation/widgets/help_panel_overlay.dart',
  'lib/presentation/widgets/settings/settings_permission_tiles.dart',
  'lib/presentation/widgets/settings/permissions_management_widget.dart',
  // أول تشغيل: نصوصُه مهمةٌ مستقلة (ع-7).
  'lib/presentation/screens/first_run/',
  'lib/presentation/screens/setup_wizard/',
];

/// ملفٌّ مشترك ← عددُ نصوصه المحجوبة بـ`editionAllows`. زيادةُ العدد تعني نصّاً
/// جديداً: احجبه ثم حدّث العدد، أو أضف له صياغةً.
const _hiddenByPolicy = <String, int>{
  'lib/presentation/invoice_form_picpos/picpos_invoice_header.dart':
      6,
  'lib/presentation/parties_picpos/dialogs/party_dialog_fields_picpos.dart':
      1,
  'lib/presentation/purchases_picpos/screens/purchase_invoice_panel.dart':
      1,
  'lib/presentation/purchases_picpos/screens/purchases_filter_bar.dart':
      1,
  'lib/presentation/purchases_picpos/screens/purchases_invoices_table.dart':
      7,
  'lib/presentation/purchases_picpos/screens/purchases_picpos_details.dart':
      1,
  'lib/presentation/reports_center/dashboard/report_dashboard_cards.dart':
      1,
  'lib/presentation/reports_center/dashboard/report_dashboard_panels.dart':
      1,
  'lib/presentation/reports_center/drill/report_document_dialog.dart':
      2,
  'lib/presentation/reports_picpos/screens/reports_picpos_catalog_sales_inventory.dart':
      5,
  'lib/presentation/sales_invoices_picpos/screens/sales_filter_bar.dart':
      1,
  'lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart':
      2,
  'lib/presentation/sales_invoices_picpos/screens/sales_invoice_panel.dart':
      1,
  'lib/presentation/sales_invoices_picpos/screens/sales_invoice_save_edit.dart':
      2,
  'lib/presentation/screens/exchange_rate_screen.dart':
      5,
  'lib/presentation/screens/purchase_orders_form.dart':
      1,
  'lib/presentation/screens/report_builder_screen.dart':
      2,
  'lib/presentation/screens/reports/category_profit_report_screen.dart':
      1,
  'lib/presentation/screens/reports/purchases_report_screen.dart':
      1,
  'lib/presentation/screens/reports/sales_report_screen.dart':
      1,
  'lib/presentation/screens/reports/treasury_report_screen.dart':
      1,
  'lib/presentation/screens/widgets/sales_invoices/sales_invoice_form.dart':
      1,
  'lib/presentation/settings_picpos/screens/settings_picpos_sections_security.dart':
      4,
  'lib/presentation/settings_picpos/screens/settings_picpos_tiles.dart':
      1,
  'lib/presentation/shared_widgets/sales_return_details_dialog.dart':
      3,
  'lib/presentation/treasury/widgets/safe_management_dialog.dart':
      6,
  'lib/presentation/treasury_picpos/screens/treasury_picpos_screen.dart':
      1,
  'lib/presentation/treasury_picpos/widgets/payment_voucher_dialog_picpos.dart':
      2,
  'lib/presentation/treasury_picpos/widgets/receipt_voucher_dialog_picpos.dart':
      3,
  'lib/presentation/treasury_picpos/widgets/treasury_actions_grid_picpos.dart':
      1,
  'lib/presentation/widgets/settings/branch_scope_admin_dialog.dart':
      10,
};

/// ملفاتٌ قرارُها في ملفٍّ آخر: مرشّحُ الكتالوج، وزرُّ المراجعة، ومصدرُ اللوحة
/// (قائمةُ الدخل لا تُشغَّل في «لايت» فلا اتجاهَ «من الأستاذ»).
const _policyOf = <String, String>{
  'lib/presentation/reports_picpos/screens/reports_picpos_catalog_sales_inventory.dart':
      'lib/presentation/reports_picpos/screens/reports_picpos_edition_filter.dart',
  'lib/presentation/treasury_picpos/screens/treasury_picpos_screen.dart':
      'lib/presentation/treasury_picpos/widgets/treasury_actions_grid_picpos.dart',
  'lib/presentation/reports_center/dashboard/report_dashboard_panels.dart':
      'lib/services/reporting/report_center_service.dart',
};

/// ليست محاسبة: «بلا قيود» بمعنى بلا حدود، و«سلّة قيد التحضير» بالتشكيل.
const _notAccounting = <String>{
  'لديك صلاحية الوصول لكافة مميزات النظام بدون قيود.',
  'هذه النسخة محدودة بـ 50 صنف/عميل. قم بالتفعيل لإزالة القيود.',
  'سلّةُ بيعٍ قيدَ التحضير',
  // اسمُ دورٍ يُقارَن لاختيار أيقونته، لا نصٌّ يُعرض.
  'محاسب',
};

final _literals = RegExp(r"((?:'(?:[^'\\\n]|\\.)*'\s*)+)");
final _part = RegExp(r"'((?:[^'\\\n]|\\.)*)'");
final _comment = RegExp(r'^\s*//.*$', multiLine: true);
final _trailing = RegExp(r'\s//\s.*$', multiLine: true);

/// نصوصُ الملف المحاسبيّة بلا صياغةٍ للايت. المتجاورُ يُضمّ كما يضمّه Dart.
List<String> _leaks(String source) {
  final src = source
      .replaceAll('\r\n', '\n')
      .replaceAll(_comment, '')
      .replaceAll(_trailing, '');
  return [
    for (final m in _literals.allMatches(src))
      if (_part
              .allMatches(m[1]!)
              .map((p) => p[1]!)
              .join()
              .replaceAll(r'\n', '\n')
          case final s
          when accountingTerms.hasMatch(s) &&
              !kLiteWording.containsKey(s) &&
              !_notAccounting.contains(s))
        s,
  ];
}

Map<String, List<String>> _scan() {
  final out = <String, List<String>>{};
  for (final dir in const [
    'lib/presentation',
    'lib/web',
    'lib/data/reporting/datasets/parties',
  ]) {
    for (final f in Directory(dir).listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll('\\', '/');
      if (_fullOnly.any(path.startsWith)) continue;
      final found = _leaks(f.readAsStringSync());
      if (found.isNotEmpty) out[path] = found;
    }
  }
  return out;
}

void main() {
  tearDown(() => EffectiveEdition.debugOverride = null);

  group('المصدر', () {
    test('لا نصَّ محاسبيّاً جديداً في ملفٍّ يصل «لايت»', () {
      final found = _scan();
      final problems = <String>[
        for (final MapEntry(key: path, value: texts) in found.entries)
          if (texts.length > (_hiddenByPolicy[path] ?? 0))
            '$path (${texts.length}، والمسموح ${_hiddenByPolicy[path] ?? 0}):\n'
                '    ${texts.join('\n    ')}',
      ];
      expect(problems, isEmpty,
          reason: 'احجب العنصرَ بـ editionAllows(EditionFeature…) أو أضف '
              'صياغةً للايت في lite_wording.dart:\n${problems.join('\n')}');
      // عددٌ أكبرُ من الواقع يترك فراغاً يدخل منه نصٌّ جديد بصمت.
      expect({
        for (final e in _hiddenByPolicy.entries)
          if ((found[e.key]?.length ?? 0) != e.value)
            e.key: found[e.key]?.length ?? 0,
      }, isEmpty, reason: 'حدّث العددَ في _hiddenByPolicy');
    });

    test('كلُّ ملفٍّ في القائمة يقرأ سياسةَ الإصدار فعلاً', () {
      for (final path in _hiddenByPolicy.keys) {
        final own = File(_policyOf[path] ?? path).readAsStringSync();
        expect(own, matches(RegExp(r'editionAllows\(|isLiteEdition\(')),
            reason: path);
      }
    });

    test('الحارسُ نفسُه يمسك ما وُضع له', () {
      expect(_leaks("Text(tr('مركز التكلفة'))"), hasLength(1));
      expect(_leaks("Text('رقم القيد')"), hasLength(1));
      expect(_leaks("tr('سيُعكس قيد '\n    'الفاتورة')"), hasLength(1));
      expect(_leaks("tr('قيد التنفيذ')"), isEmpty);
      expect(_leaks("tr('قيد الطريق')"), isEmpty);
      expect(_leaks("tr('تحذير محاسبي')"), isEmpty, reason: 'له صياغة');
      expect(_leaks("// tr('دليل الحسابات')"), isEmpty);
    });
  });

  group('صياغة لايت', () {
    final english =
        jsonDecode(File('assets/i18n/en.json').readAsStringSync()) as Map;

    test('القيمُ بلا مصطلح محاسبيّ، ومترجمة، ولا تُستبدل مرتين', () {
      for (final MapEntry(:key, :value) in kLiteWording.entries) {
        expect(accountingTerms.hasMatch(value), isFalse, reason: value);
        expect(english[value], isA<String>(), reason: 'en.json: $value');
        expect(kLiteWording.containsKey(value), isFalse, reason: value);
        final names = RegExp(r'\{\w+\}');
        expect(
          {for (final m in names.allMatches(key)) m[0]},
          containsAll({for (final m in names.allMatches(value)) m[0]}),
          reason: 'متغيرٌ في الصياغة لا يمرّره المستدعي: $value',
        );
      }
    });

    test('«الكاملة» تقرأ النصَّ الأصليّ حرفاً بحرف', () {
      EffectiveEdition.debugOverride = 'full';
      for (final key in kLiteWording.keys) {
        expect(tr(key), key);
      }
      EffectiveEdition.debugOverride = 'lite';
      for (final MapEntry(:key, :value) in kLiteWording.entries) {
        expect(tr(key), value);
      }
    });
  });

  group('الشاشات', () {
    const accounting = {
      ScreenId.chartOfAccounts, ScreenId.journalEntries, //
      ScreenId.journalVoucher, ScreenId.journalTemplates,
      ScreenId.generalLedger, ScreenId.trialBalance,
      ScreenId.financialStatements, ScreenId.financialIndicators,
      ScreenId.financePerformance, ScreenId.costCenters,
      ScreenId.accountMapping, ScreenId.fiscalYear,
      ScreenId.bankReconciliation, ScreenId.fixedAssets,
      ScreenId.fixedAssetsDepreciation, ScreenId.fixedAssetsDisposals,
      ScreenId.operationalExpenses,
    };

    test('لايت بلا شاشة محاسبة، تجزئةً ومطعماً؛ والكاملة فيها كلُّها', () {
      for (final tables in [false, true]) {
        final lite = ScreenRegistry.forProfile(
          BusinessProfile.lite,
          features: FeaturePolicy.litePicpos.copyWith(tablesEnabled: tables),
        ).toSet();
        expect(lite.intersection(accounting), isEmpty);
        // ولا حجبَ لعمل المتجر والمطعم.
        expect(lite, containsAll(const {
          ScreenId.pos, ScreenId.salesInvoices, ScreenId.salesReturns, //
          ScreenId.quotations, ScreenId.offers, ScreenId.purchases,
          ScreenId.purchaseReturns, ScreenId.purchaseOrders,
          ScreenId.products, ScreenId.inventory, ScreenId.stockTransfer,
          ScreenId.treasury, ScreenId.shiftClose, ScreenId.reports,
          ScreenId.manufacturing, ScreenId.customers, ScreenId.suppliers,
        }));
        if (tables) {
          expect(lite, containsAll(const {ScreenId.tables, ScreenId.kitchen}));
        }
      }
      final full = ScreenRegistry.forProfile(BusinessProfile.unified).toSet();
      expect(accounting.difference(full), isEmpty);
    });
  });

  group('التقارير', () {
    ReportRegistry registry(String edition) {
      EffectiveEdition.debugOverride = edition;
      return ReportRegistry.standard;
    }

    ReportEnvironment environment({required bool lite}) => ReportEnvironment(
        isLite: lite, featureEnabled: (_) => true, eInvoicePlatform: 'eta');
    final access = ReportAccess(can: (_) => true);

    test('ما يراه لايت بلا مصطلح: العنوان والوصف والأعمدة والفلاتر والمقاييس',
        () {
      final r = registry('lite');
      final shown = r.available(access, environment(lite: true));
      expect(shown, isNotEmpty);
      for (final d in shown) {
        final dataset = r.dataset(d.datasetId)!;
        final texts = [
          d.title(), d.subtitle(), d.section.label, //
          for (final id in {...d.columns, ...d.groupBy, ...dataset.fieldIds})
            r.field(id)!.label(),
          for (final id in {...d.filters, ...dataset.filterIds})
            r.filter(id)!.label(),
          for (final id in {...d.measures, ...d.kpis, ...dataset.measureIds})
            r.measure(id)!.label(),
        ];
        for (final t in texts) {
          expect(accountingTerms.hasMatch(t), isFalse, reason: '${d.id}: $t');
        }
        expect(d.columns, isNot(contains('account_code')), reason: d.id);
        expect(d.filters, isNot(contains('cost_center')), reason: d.id);
        expect(d.columns, isNotEmpty, reason: d.id);
      }
      for (final c in CustomReportChoices.of(r, access, environment(lite: true))) {
        expect({for (final f in c.fields) f.id}
            .intersection(kLiteHiddenReportFields), isEmpty, reason: c.base.id);
        expect(c.base.filters, isNot(contains('cost_center')));
      }
    });

    test('تقارير يبقيها قرارُ المالك في لايت', () {
      final ids = {
        for (final d
            in registry('lite').available(access, environment(lite: true)))
          d.id,
      };
      expect(ids, containsAll(const {
        'tx_main', 'liquidity_report', 'cb_treasury', 'cb_shifts', //
        'gross_profit_report', 'profit_by_item', 'category_profit',
        'cb_expenses', 'customer_balances', 'supplier_balances',
        'cust_statement', 'sup_statement', 'cust_aging', 'sup_aging',
        'sales_main', 'purch_main', 'stock_valuation',
      }));
    });

    test('الكاملة لم تنقص: كل تقرير وعمود وفلتر كما في الكتالوج', () {
      final full = registry('full');
      final source = reportDefinitions();
      expect({for (final d in full.definitions) d.id},
          {for (final d in source) d.id});
      for (final d in source) {
        final kept = full.report(d.id)!;
        expect(kept.columns, d.columns, reason: d.id);
        expect(kept.filters, d.filters, reason: d.id);
        expect(kept.measures, d.measures, reason: d.id);
      }
      expect(full.report('customer_balances')!.columns, contains('account_code'));
      expect(full.report('sales_main')!.filters, contains('cost_center'));
      expect(full.report('cb_treasury')!.filters, contains('cost_center'));
      expect(full.dataset('sales_documents')!.fieldIds, contains('cost_center'));
      expect(full.report('customer_balances')!.subtitle(), contains('الأستاذ'));
      expect({
        for (final d in full.available(access, environment(lite: false))) d.id,
      }, containsAll(const {
        'trial_balance', 'income_statement', 'balance_sheet', 'cash_flow', //
        'account_statement', 'cost_center_profit', 'posting_reconciliation',
      }));
    });

    test('فلترٌ محفوظٌ بمركز التكلفة يسقط في لايت ويبقى في الكاملة', () {
      const saved = {'cost_center': [3], 'branch': [1]};
      EffectiveEdition.debugOverride = 'lite';
      expect(editionReportFilters(saved), {'branch': [1]});
      EffectiveEdition.debugOverride = 'full';
      expect(editionReportFilters(saved), saved);
    });
  });
}