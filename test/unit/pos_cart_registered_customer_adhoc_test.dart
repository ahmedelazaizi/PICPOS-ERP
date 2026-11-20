// S4.4 (م‑5) — البيع السريع: الاسمُ/الهاتفُ الحرّان للعميل النقديّ لا يلحقان
// بفاتورة عميلٍ مسجَّل ولا بتذكرة المطبخ.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/settings_providers.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';

void main() {
  late ProviderContainer container;
  late CartController cart;

  setUp(() {
    container = ProviderContainer(overrides: [
      posDefaultTaxRateProvider.overrideWith((ref) async => 0.0),
    ]);
    cart = container.read(cartControllerProvider.notifier);
    addTearDown(container.dispose);
  });

  CartState s() => container.read(cartControllerProvider);

  test('a stale free name is dropped when a registered customer is chosen', () {
    cart.setAdhocCustomer(name: 'سليمان', phone: '0791', note: 'بلا بصل');
    cart.setCustomer(5, 'شركة النيل');
    expect(s().selectedCustomerId, 5);
    expect(s().adhocCustomerName, isNull);
    expect(s().adhocCustomerPhone, isNull);
    expect(s().adhocCustomerNote, 'بلا بصل',
        reason: 'the order note is not a customer identity');
  });

  test('going back to the cash path (no customer) keeps the typed name', () {
    cart.setCustomer(5, 'شركة النيل');
    cart.setAdhocCustomer(name: 'سليمان', phone: null, note: null);
    // لا يمكن أن يبقى اسمٌ حرٌّ مع مسجَّل عبر الواجهة، فنُسقطه ثم نعود للنقدي.
    cart.setCustomer(null, null);
    expect(s().selectedCustomerId, isNull);
    expect(s().adhocCustomerName, 'سليمان');
  });

  test('re-picking the same customer does not touch the free name', () {
    cart.setCustomer(1, 'عميل نقدي');
    cart.setAdhocCustomer(name: 'سليمان', phone: null, note: null);
    cart.setCustomer(1, 'عميل نقدي');
    expect(s().adhocCustomerName, 'سليمان');
  });

  test('the kitchen ticket takes the registered name, never a stale free one',
      () {
    cart.setAdhocCustomer(name: 'سليمان', phone: null, note: null);
    cart.setCustomer(5, 'شركة النيل');
    // نفسُ التعبير المستعمَل في تذكرة المطبخ (cart_controller: customerName).
    expect(s().adhocCustomerName ?? s().selectedCustomerName, 'شركة النيل');
  });
}
