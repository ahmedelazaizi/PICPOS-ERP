// CON-Z (الدفعة 3): كتالوجُ التقارير في «لايت» خالٍ من الأستاذ والفوترة
// الإلكترونية والقوائم المالية وتسوية المخزون/الذمم؛ و«الكاملة» بلا أيّ حجب.
// الكتالوجُ هنا هو الحقيقيُّ (`buildPicposReportCatalog`) لا نسخةٌ مصغَّرة.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/app_config.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/reports_picpos_screen.dart';

const _hidden = <String>[
  'an_financial',
  'tx_vat_recon',
  'inv_gl_reconciliation',
  'cust_reconciliation',
  'tx_einvoice',
];

List<PicposReportCategory> _catalog() => buildPicposReportCatalog(
      actions: PicposReportActions.inert,
      eInvoicePlatform: 'eta', // بدونه لا يدخل `tx_einvoice` الكتالوجَ أصلاً
    );

List<String> _ids(List<PicposReportCategory> cats) => [
      for (final c in cats) for (final e in c.mainReports) e.id,
    ];

void main() {
  final original = AppConfig.features;

  tearDown(() {
    EffectiveEdition.debugOverride = null;
    AppConfig.updateFeatures(original);
  });

  group('لايت', () {
    setUp(() => EffectiveEdition.debugOverride = 'lite');

    test('لا مدخلَ للأستاذ ولا للفوترة الإلكترونية ولا للقوائم المالية', () {
      final cats = hideLiteReportEntries(_catalog());
      final ids = _ids(cats);
      for (final id in _hidden) {
        expect(ids, isNot(contains(id)), reason: id);
      }
      for (final c in cats) {
        for (final e in c.mainReports) {
          for (final word in ['الأستاذ', 'الفوترة الإلكترونية', 'القوائم المالية']) {
            expect('${e.title} ${e.subtitle}', isNot(contains(word)),
                reason: '${e.id} يذكر «$word»');
          }
        }
      }
      // وما لا علاقة له بالمحاسبة يبقى.
      expect(ids, containsAll(['sales_main', 'tx_main', 'br_transfers']));
    });

    test('أداء الفروع يتبع ميزة الفروع', () {
      AppConfig.updateFeatures(original.copyWith(branchesEnabled: false));
      expect(_ids(hideLiteReportEntries(_catalog())),
          isNot(contains('br_performance')));
      AppConfig.updateFeatures(original.copyWith(branchesEnabled: true));
      expect(_ids(hideLiteReportEntries(_catalog())),
          contains('br_performance'));
    });
  });

  group('الكاملة', () {
    setUp(() => EffectiveEdition.debugOverride = 'full');

    test('كلُّ المداخل باقية والقائمةُ نفسُها بلا تغيير', () {
      final cats = _catalog();
      expect(identical(hideLiteReportEntries(cats), cats), isTrue);
      final ids = _ids(cats);
      for (final id in _hidden) {
        expect(ids, contains(id), reason: id);
      }
    });

    test('وأداء الفروع باقٍ ولو كانت الفروعُ مطفأة', () {
      AppConfig.updateFeatures(original.copyWith(branchesEnabled: false));
      expect(_ids(hideLiteReportEntries(_catalog())), contains('br_performance'));
    });
  });
}
