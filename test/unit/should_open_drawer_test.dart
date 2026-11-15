import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/should_open_drawer.dart';

void main() {
  group('shouldOpenDrawer decision matrix', () {
    test('sale payment method × setting', () {
      for (final enabled in [false, true]) {
        for (final method in ['cash', 'card', 'credit', 'transfer', 'mixed']) {
          for (final cash in [0.0, 10.0]) {
            final expected =
                enabled &&
                (method == 'cash' || (method == 'mixed' && cash > 0));
            expect(
              shouldOpenDrawer(
                trigger: DrawerTrigger.sale,
                enabled: enabled,
                paymentMethod: method,
                cashAmount: cash,
              ),
              expected,
              reason: 'enabled=$enabled method=$method cash=$cash',
            );
          }
        }
      }
    });

    test(
      'automatic trigger groups respect setting and manual requires permission',
      () {
        for (final trigger in [
          DrawerTrigger.cashFlow,
          DrawerTrigger.voucher,
          DrawerTrigger.refund,
          DrawerTrigger.shiftClose,
        ]) {
          expect(shouldOpenDrawer(trigger: trigger, enabled: true), isTrue);
          expect(shouldOpenDrawer(trigger: trigger, enabled: false), isFalse);
        }
        expect(
          shouldOpenDrawer(trigger: DrawerTrigger.manual, enabled: false),
          isTrue,
        );
        expect(
          shouldOpenDrawer(
            trigger: DrawerTrigger.manual,
            enabled: true,
            permissionGranted: false,
          ),
          isFalse,
        );
        expect(
          shouldOpenDrawer(trigger: DrawerTrigger.shiftOpen, enabled: true),
          isFalse,
        );
        expect(
          shouldOpenDrawer(
            trigger: DrawerTrigger.shiftOpen,
            enabled: true,
            shiftOpenEnabled: true,
          ),
          isTrue,
        );
      },
    );
  });
}
