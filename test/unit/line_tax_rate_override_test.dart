// كشفُ مخالفات نسبة السطر والتحقّق منها وتدقيقُها (بلا قاعدةٍ ولا واجهة).
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/tax/line_tax_rate_override.dart';
import 'package:picpos_erp/core/tax/tax_rate_policy.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/domain/repositories/activity_log_repository.dart';
import 'package:picpos_erp/services/line_tax_rate_audit.dart';

class _FakeLog implements IActivityLogRepository {
  final rows = <Map<String, Object?>>[];
  bool failNext = false;

  @override
  Future<int> logActivity({
    required int? userId,
    required String userName,
    required String action,
    required String entityType,
    int? entityId,
    required String description,
    String? oldValue,
    String? newValue,
    double? amount,
    String? ipAddress,
    String? deviceInfo,
    int? branchId,
  }) async {
    if (failNext) throw StateError('log down');
    rows.add({
      'userId': userId,
      'userName': userName,
      'action': action,
      'entityType': entityType,
      'entityId': entityId,
      'description': description,
      'oldValue': oldValue,
      'newValue': newValue,
    });
    return rows.length;
  }

  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('${i.memberName}');
}

Map<String, dynamic> _item(int id, double rate,
        {bool enabled = true, double? product}) =>
    {
      'productId': id,
      'productName': 'P$id',
      'taxRate': rate,
      'taxEnabled': enabled,
      kProductTaxRateKey: ?product,
    };

void main() {
  tearDown(TaxRatePolicy.resetForTests);

  group('detectLineTaxRateOverrides', () {
    test('بلا مفتاح نسبةِ الصنف ⇒ لا مخالفة (افتراضيّ/صنفٌ جديد/سطرٌ مخزَّن)', () {
      expect(detectLineTaxRateOverrides([_item(1, 16), _item(2, 4)]), isEmpty);
    });

    test('نسبةٌ مختلفةٌ ⇒ مخالفةٌ برقم السطر والقديم والجديد', () {
      final o = detectLineTaxRateOverrides([
        _item(1, 16, product: 16),
        _item(2, 4, product: 16),
      ]);
      expect(o, hasLength(1));
      expect(o.single.lineNo, 2);
      expect(o.single.productId, 2);
      expect(o.single.oldRate, 16);
      expect(o.single.newRate, 4);
    });

    test('حبّةٌ مُطفأةٌ = نسبةٌ مطبَّقةٌ صفر', () {
      final o = detectLineTaxRateOverrides(
          [_item(1, 16, enabled: false, product: 16)]);
      expect(o.single.newRate, 0);
    });
  });

  group('assertLineTaxRatesAllowed', () {
    test('نسبةٌ من السلّم تمرّ', () {
      assertLineTaxRatesAllowed([_item(1, 4, product: 16)]);
    });
    test('نسبةٌ حرّةٌ تُرفَض', () {
      expect(() => assertLineTaxRatesAllowed([_item(1, 7, product: 16)]),
          throwsArgumentError);
    });
    test('السلّمُ المضبوطُ هو المرجع', () {
      TaxRatePolicy.configureFromSetting('0,5');
      expect(() => assertLineTaxRatesAllowed([_item(1, 4, product: 5)]),
          throwsArgumentError);
      assertLineTaxRatesAllowed([_item(1, 0, product: 5)]);
    });
    test('نسبةُ الصنف الافتراضيّةُ غيرُ المسموحة لا تُفحَص (لم يخترها أحد)', () {
      assertLineTaxRatesAllowed([_item(1, 7)]);
    });
  });

  group('logLineTaxRateOverrides', () {
    test('سطرٌ في السجلّ لكلّ مخالفةٍ بالمستخدم والفاتورة والسطر والصنف والنسبتين',
        () async {
      final log = _FakeLog();
      final n = await logLineTaxRateOverrides(
        repo: log,
        userId: 3,
        userName: 'سامي',
        entityType: 'purchase_invoice',
        entityId: 12,
        invoiceRef: 'PINV-12',
        items: [_item(1, 16, product: 16), _item(2, 4, product: 16)],
      );
      expect(n, 1);
      final r = log.rows.single;
      expect(r['userId'], 3);
      expect(r['userName'], 'سامي');
      expect(r['action'], kLineTaxRateOverrideAction);
      expect(r['entityType'], 'purchase_invoice');
      expect(r['entityId'], 12);
      expect(r['oldValue'], '16');
      expect(r['newValue'], '4');
      expect(r['description'], allOf(contains('PINV-12'), contains('السطر 2'),
          contains('P2'), contains('16%'), contains('4%')));
    });

    test('فشلُ السجلّ لا يُسقط الحفظَ', () async {
      final log = _FakeLog()..failNext = true;
      final n = await logLineTaxRateOverrides(
        repo: log,
        userId: 1,
        userName: 'u',
        entityType: 'sales_invoice',
        entityId: 1,
        invoiceRef: 'X',
        items: [_item(2, 4, product: 16)],
      );
      expect(n, 0);
    });
  });

  group('PicPosInvoiceLine', () {
    const base = PicPosInvoiceLine(
        productId: 1,
        productName: 'a',
        quantity: 2,
        unitPrice: 50,
        taxRate: 16,
        taxEnabled: true);

    test('copyWith(taxRate) يغيّر النسبةَ وضريبةَ السطر فقط', () {
      final c = base.copyWith(taxRate: 4);
      expect(c.taxRate, 4);
      expect(c.taxAmount, 4.0);
      expect(c.quantity, 2);
      expect(base.copyWith().taxRate, 16, reason: 'بلا وسيطٍ ⇒ لا تغيير');
    });

    test('نسبةُ صفرٍ مع حبّةٍ مشعلةٍ تُحفَظ معفاةً في المبيعات والمشتريات', () {
      final z = base.copyWith(taxRate: 0, taxEnabled: true);
      expect(z.toSaveMap(PicPosInvoiceKind.sales)['taxEnabled'], isFalse);
      expect(z.toSaveMap(PicPosInvoiceKind.purchase)['taxEnabled'], isFalse);
      expect(base.toSaveMap(PicPosInvoiceKind.sales)['taxEnabled'], isTrue);
    });
  });
}
