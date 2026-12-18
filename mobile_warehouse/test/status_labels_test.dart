// CON-AD guard: every status/state the screens print by name has a
// translation key (a missing key would show the English identifier raw).
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_device/picpos_device.dart' show OutboxStatus;
import 'package:picpos_warehouse/l10n/strings.dart';

/// Document states the transfer / voucher / receipt screens act on or show
/// (`state_<state>`); the office sends exactly these for the phone.
const _docStates = [
  'requested',
  'approved',
  'in_transit',
  'received',
  'received_short',
  'closed',
  'rejected',
  'pending',
  'posted',
];

void main() {
  final keys = <String>[
    for (final s in OutboxStatus.values) 'status_${s.name}',
    'status_locked',
    for (final s in _docStates) 'state_$s',
  ];

  for (final key in keys) {
    test('$key exists in ar and en', () {
      expect(S.table.entries.containsKey(key), isTrue, reason: 'add "$key" to the string table');
      for (final ar in [true, false]) {
        expect(S.table.lookup(key, ar: ar).trim(), isNotEmpty);
      }
    });
  }
}
