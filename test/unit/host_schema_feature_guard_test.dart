// مخطط 201 §10 «مضيف 200 ← عميل 201»، ومخطط 203 §2-هـ «عميل 203 ← رئيسي 202»:
// حارس ميزات العميل، لكل ميزة حدّها.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/host_schema_feature_guard.dart';

void main() {
  final guard = HostSchemaFeatureGuard.instance;

  setUp(guard.resetForTest);

  const features201 = {
    HostSchemaFeature.deliveryNotes,
    HostSchemaFeature.individualBranchGrants,
    HostSchemaFeature.salesOrderFields,
    HostSchemaFeature.quotationFields,
  };

  test('مضيف أقدم من حدّ الميزة: معطَّلة برسالة حدّها؛ وعند الحدّ متاحة', () {
    for (final (host, open) in [
      (200, const <HostSchemaFeature>{}),
      (201, features201),
      (202, features201),
      (203, HostSchemaFeature.values.toSet()),
    ]) {
      guard.observeHostJson({'schemaVersion': host});
      for (final f in HostSchemaFeature.values) {
        final needed = features201.contains(f) ? 201 : 203;
        expect(guard.isEnabled(f, isClientMode: true, localSchema: 203),
            open.contains(f),
            reason: '$f على مضيف $host');
        expect(
            guard.disabledReason(f, isClientMode: true, localSchema: 203),
            open.contains(f) ? isNull : 'تتطلب ترقية الخادم إلى $needed',
            reason: '$f على مضيف $host');
      }
    }
  });

  test('عميل لم يرصد مضيفه بعد: معطَّلة (فشل مغلق)', () {
    expect(guard.observedHostSchema, isNull);
    expect(
        guard.isEnabled(HostSchemaFeature.deliveryNotes,
            isClientMode: true, localSchema: 201),
        isFalse);
  });

  test('جهاز المضيف/المستقل يقيس مخططه المحلي لا المرصود', () {
    guard.observeHostJson({'schemaVersion': 200}); // يُتجاهل على المضيف
    expect(
        guard.isEnabled(HostSchemaFeature.individualBranchGrants,
            isClientMode: false, localSchema: 201),
        isTrue);
    expect(
        guard.isEnabled(HostSchemaFeature.individualBranchGrants,
            isClientMode: false, localSchema: 200),
        isFalse);
  });

  test('جسم صحة غير صالح لا يمسح قيمة سليمة ولا يُسقط الحارس', () {
    guard.observeHostJson({'schemaVersion': 201});
    guard.observeHostJson({'schemaVersion': 'x'});
    guard.observeHostJson({});
    guard.observeHostJson({'schemaVersion': 0});
    expect(guard.observedHostSchema, 201);
    guard.observeHostJson({'schemaVersion': '200'}); // نص رقمي مقبول
    expect(guard.observedHostSchema, 200);
  });
}
