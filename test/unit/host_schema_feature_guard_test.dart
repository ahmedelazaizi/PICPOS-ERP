// مخطط 201 §10 «مضيف 200 ← عميل 201»: حارس ميزات العميل.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/host_schema_feature_guard.dart';

void main() {
  final guard = HostSchemaFeatureGuard.instance;

  setUp(guard.resetForTest);

  test('الرسالة الموحَّدة وحدّ المخطط', () {
    expect(HostSchemaFeatureGuard.upgradeMessage, 'تتطلب ترقية الخادم إلى 201');
    expect(HostSchemaFeatureGuard.requiredHostSchema, 201);
  });

  test('عميل ومضيف 200: كل ميزات 201 معطَّلة بالرسالة', () {
    guard.observeHostJson({'schemaVersion': 200});
    for (final f in HostSchemaFeature.values) {
      expect(
          guard.isEnabled(f, isClientMode: true, localSchema: 201), isFalse,
          reason: '$f');
      expect(
          guard.disabledReason(f, isClientMode: true, localSchema: 201),
          'تتطلب ترقية الخادم إلى 201',
          reason: '$f');
    }
  });

  test('عميل ومضيف 201 (أو أحدث): الميزات متاحة بلا رسالة', () {
    for (final host in [201, 202]) {
      guard.observeHostJson({'schemaVersion': host});
      for (final f in HostSchemaFeature.values) {
        expect(guard.isEnabled(f, isClientMode: true, localSchema: 201),
            isTrue);
        expect(guard.disabledReason(f, isClientMode: true, localSchema: 201),
            isNull);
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
