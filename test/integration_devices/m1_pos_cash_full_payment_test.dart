// CASH-1 عبر كاشير الهاتف (`POST /api/m1/pos/sales`): بيعٌ بلا عميل أو على «عميل
// نقدي» أو باسمٍ حر لا يُحفظ إلا مسدَّداً كاملاً، إلى آخر فلس.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/lan_host_harness.dart';

void main() {
  late LanHost host;
  late LanDevice phone;
  late int productId;
  late int safeId;
  late int cashId;
  late String originalCurrency;

  setUp(() async {
    originalCurrency = AppConstants.currencyCode;
    host = await LanHost.start();
    final fixture = await HostFixture.seed(host.db);
    await (host.db.update(host.db.branches)
          ..where((b) => b.id.equals(fixture.branch1)))
        .write(const BranchesCompanion(code: Value('B1')));
    await host.db.setSetting('system_currency', 'JOD');
    AppConstants.setCurrency('JOD');
    await host.db.ensureSystemCashParties();
    cashId = (await host.db.systemPartyId(kSystemRoleCashCustomer))!;
    final warehouse = (await host.db.select(host.db.warehouses).get())
        .firstWhere((w) => w.branchId == fixture.branch1);
    safeId = (await host.db.select(host.db.safes).get())
        .firstWhere((s) => s.safeType == 'cash' && s.isActive)
        .id;
    await (host.db.update(host.db.safes)..where((s) => s.id.equals(safeId)))
        .write(SafesCompanion(branchId: Value(fixture.branch1)));
    productId = await host.db.insertProduct(ProductsCompanion.insert(
      code: 'M1-CASH1',
      name: 'Cash one',
      salePrice: const Value(12.343),
      costPrice: const Value(5),
      warehouseId: Value(warehouse.id),
      trackInventory: const Value(false),
    ));
    phone = LanDevice(host.overHttp(await host.serve()), 'cash1-pos',
        rolesFrom: host.db);
    final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect(
        (await phone.pair(offer.code, kind: 'pos', branchId: fixture.branch1))
            .status,
        200);
    expect((await phone.login('admin', kHostAdminPw)).status, 200);
  });
  tearDown(() async {
    await phone.dispose();
    await host.close();
    AppConstants.setCurrency(originalCurrency);
  });

  Map<String, dynamic> sale(String gid, double paid,
          [Map<String, dynamic> extra = const {}]) =>
      {
        'globalId': gid,
        'subtotal': 12.343,
        'discount': 0.0,
        'tax': 0.0,
        'total': 12.343,
        'paid': paid,
        'cashAmount': paid,
        'paymentMethod': 'cash',
        'cashSafeId': safeId,
        'items': [
          {
            'productId': productId,
            'quantity': 1.0,
            'unitPrice': 12.343,
            'discount': 0.0,
            'taxRate': 0.0,
            'quantityInBase': 1.0,
          }
        ],
        ...extra,
      };

  test('نقصٌ بفلسٍ فأكثر ⇒ 422 برسالة واضحة ولا فاتورة؛ والكامل يُحفظ', () async {
    var n = 0;
    for (final paid in [12.34, 12.342, 0.0]) {
      for (final extra in <Map<String, dynamic>>[
        {},
        {'customerId': cashId},
        {'adhocCustomerName': 'زبون عابر'},
      ]) {
        final r = await phone.post(
            '/api/m1/pos/sales', sale('cash1-${n++}', paid, extra));
        expect(r.status, 422, reason: '$r');
        expect(r.json['code'], 'customer_required_for_credit');
        expect(r.json['message'],
            'البيع النقدي يتطلب دفع كامل المبلغ؛ اختر عميلاً للبيع الآجل');
      }
    }
    expect(await host.db.select(host.db.salesInvoices).get(), isEmpty);

    final ok = await phone.post('/api/m1/pos/sales', sale('cash1-ok', 12.343));
    expect(ok.status, 200, reason: '$ok');
    expect(await host.db.getCashCustomerShortfalls(), isEmpty);
    expect((await host.db.getPartyById(cashId))!.balance, 0);
  });
}
