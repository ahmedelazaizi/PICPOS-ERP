import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/widgets/settings/pairing_countdown.dart';

void main() {
  group('formatPairingCountdown', () {
    test('a fresh 10-minute code reads 10:00, not "9 minutes"', () {
      expect(formatPairingCountdown(const Duration(minutes: 10)), '10:00');
      expect(
        formatPairingCountdown(const Duration(minutes: 9, seconds: 59, milliseconds: 200)),
        '10:00',
        reason: 'rounded up, the old inMinutes floor showed 9',
      );
    });

    test('counts down in whole seconds, zero padded', () {
      expect(formatPairingCountdown(const Duration(minutes: 9, seconds: 59)), '09:59');
      expect(formatPairingCountdown(const Duration(minutes: 1, seconds: 5)), '01:05');
      expect(formatPairingCountdown(const Duration(seconds: 59, milliseconds: 1)), '01:00');
      expect(formatPairingCountdown(const Duration(milliseconds: 1)), '00:01');
    });

    test('never negative', () {
      expect(formatPairingCountdown(Duration.zero), '00:00');
      expect(formatPairingCountdown(const Duration(seconds: -30)), '00:00');
    });
  });

  testWidgets('PairingCountdown shows the label, ticks every second and then says '
      'the code expired (paired devices unaffected)', (tester) async {
    var now = DateTime(2026, 11, 8, 14);
    final expiresAt = now.add(const Duration(seconds: 3));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PairingCountdown(expiresAt: expiresAt, now: () => now)),
      ),
    );

    final countdown = find.byKey(const Key('pairing.countdown'));
    expect(find.textContaining('صالح لمدة ١٠ دقائق'), findsOneWidget);
    expect(find.textContaining('يبقى الهاتف مقترناً حتى لو انتهى هذا الرمز'), findsOneWidget);
    expect(tester.widget<Text>(countdown).data, contains('00:03'));

    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<Text>(countdown).data, contains('00:02'));

    now = now.add(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.widget<Text>(countdown).data, contains('انتهى الرمز'));
    expect(tester.widget<Text>(countdown).data, contains('الأجهزة المقترنة لا تتأثر'));
  });
}
