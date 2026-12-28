// ت1: كلُّ معرّفٍ في الكتالوج القائم له تعريفٌ في المسجّل أو بديلٌ مكتوب.
// الكتالوجُ هنا هو الحقيقي (`buildPicposReportCatalog`) لا قائمةٌ منسوخة، فمدخلٌ
// جديدٌ فيه بلا تعريفٍ ولا بديلٍ يُسقط الاختبار.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/app_config.dart';
import 'package:picpos_erp/core/config/feature_key.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/reports_picpos_screen.dart';

List<PicposReportCategory> _catalog() => buildPicposReportCatalog(
      actions: PicposReportActions.inert,
      eInvoicePlatform: 'jofotara',
    );

List<PicposReportEntry> _entries(List<PicposReportCategory> cats) =>
    [for (final c in cats) ...c.mainReports];

void main() {
  final registry = ReportRegistry.standard;
  final originalFeatures = AppConfig.features;

  tearDown(() {
    EffectiveEdition.debugOverride = null;
    AppConfig.updateFeatures(originalFeatures);
  });

  test('51 معرّفاً قديماً، لكل منها تعريفٌ أو بديلٌ مكتوب، لا الاثنان', () {
    final ids = [for (final e in _entries(_catalog())) e.id];
    expect(ids, hasLength(51));
    expect(ids.toSet(), hasLength(51));

    final replaced = {for (final r in kReplacedReports) r.legacyId: r};
    expect(replaced, hasLength(kReplacedReports.length),
        reason: 'بديلان لمعرّفٍ واحد');

    for (final id in ids) {
      final hasDefinition = registry.report(id) != null;
      expect(hasDefinition != replaced.containsKey(id), isTrue,
          reason: '$id: تعريف=$hasDefinition بديل=${replaced.containsKey(id)}');
    }
    expect(replaced.keys.toSet().difference(ids.toSet()), isEmpty,
        reason: 'بديلٌ لمعرّفٍ لا وجود له في الكتالوج');
  });

  test('كلُّ بديلٍ يشير إلى تعريفٍ قائم أو شاشةٍ مسمّاة، وله سبب', () {
    for (final r in kReplacedReports) {
      expect(r.reason.trim(), isNotEmpty, reason: r.legacyId);
      expect(r.reportIds.isNotEmpty != (r.screen != null), isTrue,
          reason: '${r.legacyId}: إمّا تقاريرُ وإمّا شاشة');
      for (final id in r.reportIds) {
        expect(registry.report(id), isNotNull, reason: '${r.legacyId} -> $id');
      }
    }
  });

  test('المعرّفُ القديم يُحلّ إلى تقريره، والمجهولُ لا يُحلّ', () {
    expect(registry.resolveLegacy('sales_main').map((d) => d.id), ['sales_main']);
    expect(registry.resolveLegacy('top_profitable').map((d) => d.id),
        ['profit_by_item']);
    expect(registry.resolveLegacy('an_financial').map((d) => d.id),
        containsAll(['trial_balance', 'income_statement', 'balance_sheet']));
    expect(registry.resolveLegacy('u_perms'), isEmpty);
    expect(registry.resolveLegacy('no_such_report'), isEmpty);
  });

  test('المتكرراتُ الثلاثة صارت تقاريرَ مختلفةَ المحتوى', () {
    // «ملخص المبيعات» كان يفتح التفصيليَّ نفسَه.
    final detail = registry.report('sales_main')!;
    final summary = registry.report('sales_summary')!;
    expect(detail.groupBy, isEmpty);
    expect(summary.groupBy, isNotEmpty);
    // «الأكثر ربحية» كانت تُفرز بالقيمة.
    final profitable = registry.resolveLegacy('top_profitable').single;
    final selling = registry.resolveLegacy('inv_top_selling').single;
    expect(profitable.id, isNot(selling.id));
    expect(profitable.sort.first.id, 'line_gross_profit');
    expect(profitable.sort.first.descending, isTrue);
    // «التحويلات» كانت تفتح كلَّ الحركات.
    expect(registry.report('br_transfers')!.locked['movement_type'],
        unorderedEquals(['transfer_in', 'transfer_out']));
    expect(registry.report('inv_movement')!.locked, isEmpty);
  });

  test('لا تعريفَ أضعفُ صلاحيةً من مدخله القديم', () {
    for (final e in _entries(_catalog())) {
      final permission = e.permission;
      if (permission == null) continue;
      for (final d in registry.resolveLegacy(e.id)) {
        expect(d.permissions, contains(permission),
            reason: '${e.id} -> ${d.id}');
      }
    }
  });

  test('«لايت» يخفي القائمةَ نفسَها التي يخفيها الكتالوجُ اليوم', () {
    for (final edition in ['lite', 'full']) {
      for (final branches in [true, false]) {
        EffectiveEdition.debugOverride = edition;
        AppConfig.updateFeatures(
            originalFeatures.copyWith(branchesEnabled: branches));
        final environment = ReportEnvironment(
          isLite: edition == 'lite',
          featureEnabled: (key) => key == FeatureKey.enterpriseBranches
              ? branches
              : AppConfig.features.flag(key),
          eInvoicePlatform: 'jofotara',
        );
        final visible = {
          for (final e in _entries(hideLiteReportEntries(_catalog()))) e.id,
        };
        for (final e in _entries(_catalog())) {
          final targets = registry.resolveLegacy(e.id);
          if (targets.isEmpty) continue; // شاشةٌ لا تقرير
          for (final d in targets) {
            expect(environment.allows(d), visible.contains(e.id),
                reason: '$edition فروع=$branches ${e.id} -> ${d.id}');
          }
        }
      }
    }
  });

  test('بلا منصة فوترة لا يظهر تقريرها', () {
    final environment = ReportEnvironment(
      isLite: false,
      featureEnabled: (_) => true,
      eInvoicePlatform: null,
    );
    expect(environment.allows(registry.report('tx_einvoice')!), isFalse);
    expect(environment.allows(registry.report('tx_main')!), isTrue);
  });
}
