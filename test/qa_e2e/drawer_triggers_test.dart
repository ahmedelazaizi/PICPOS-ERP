import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/cash_drawer_service.dart';
import 'package:picpos_erp/services/cash_drawer_service_io.dart';
import 'package:picpos_erp/services/should_open_drawer.dart';

void main() {
  group('drawer trigger scenarios', () {
    late List<List<int>> pulses;
    late List<String?> printers;

    setUp(() {
      pulses = [];
      printers = [];
      CashDrawerService.debugFactory = () => CashDrawerServiceIO();
      CashDrawerServiceIO.rawSink = (printer, bytes) async {
        printers.add(printer);
        pulses.add(List<int>.from(bytes));
        return true;
      };
    });

    tearDown(() {
      CashDrawerService.debugFactory = null;
      CashDrawerServiceIO.rawSink = null;
    });

    test(
      'DRW-001: committed cash drawer service emits one ESC/POS pulse batch',
      () async {
        final result = await CashDrawerService().openDrawer();
        expect(result, isTrue);
        expect(pulses, hasLength(1));
        expect(printers, [null], reason: 'null selects the OS default printer');
        expect(pulses.single, [
          0x1B,
          0x70,
          0x00,
          0x19,
          0xFA,
          0x1B,
          0x70,
          0x01,
          0x19,
          0xFA,
        ]);
      },
    );

    test('DRW-002: non-cash sale policy emits no service pulse', () async {
      final shouldPulse = shouldOpenDrawer(
        trigger: DrawerTrigger.sale,
        enabled: true,
        paymentMethod: 'card',
      );
      if (shouldPulse) await CashDrawerService().openDrawer();
      expect(shouldPulse, isFalse);
      expect(pulses, isEmpty);
    });

    test('DRW-004: refund action emits exactly one pulse', () async {
      final shouldPulse = shouldOpenDrawer(
        trigger: DrawerTrigger.refund,
        enabled: true,
      );
      if (shouldPulse) await CashDrawerService().openDrawer();
      expect(shouldPulse, isTrue);
      expect(pulses, hasLength(1));
    });

    test('DRW-005: disabled automatic actions emit no pulses', () async {
      for (final trigger in [
        DrawerTrigger.cashFlow,
        DrawerTrigger.voucher,
        DrawerTrigger.refund,
        DrawerTrigger.shiftClose,
        DrawerTrigger.shiftOpen,
      ]) {
        final shouldPulse = shouldOpenDrawer(
          trigger: trigger,
          enabled: false,
          shiftOpenEnabled: true,
        );
        if (shouldPulse) await CashDrawerService().openDrawer();
      }
      expect(pulses, isEmpty);
    });

    test('DRW-006: manual action obeys the permission decision', () async {
      final allowed = shouldOpenDrawer(
        trigger: DrawerTrigger.manual,
        enabled: false,
        permissionGranted: true,
      );
      final denied = shouldOpenDrawer(
        trigger: DrawerTrigger.manual,
        enabled: false,
        permissionGranted: false,
      );
      if (allowed) await CashDrawerService().openDrawer();
      if (denied) await CashDrawerService().openDrawer();
      expect(allowed, isTrue);
      expect(denied, isFalse);
      expect(pulses, hasLength(1));
    });

    test(
      'DRW-007: sink exception is contained as a non-blocking failure',
      () async {
        CashDrawerServiceIO.rawSink = (printer, bytes) async =>
            throw StateError('drawer unavailable');
        expect(await CashDrawerService().openDrawer(), isFalse);
        expect(pulses, isEmpty);
      },
    );

    test('DRW-003: printer rejection returns a failed pulse result', () async {
      CashDrawerServiceIO.rawSink = (printer, bytes) async => false;
      expect(await CashDrawerService().openDrawer(), isFalse);
      expect(pulses, isEmpty);
    });
  });
}
