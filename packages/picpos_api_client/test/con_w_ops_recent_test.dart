// CON-W: the `ops.recent` kind constant and the tolerant payload parser.
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:test/test.dart';

Map<String, Object?> _row(String key, {String type = 'sale', Object? at = 1797423357000}) => {
  'key': key,
  'type': type,
  'at': at,
  'branchId': 1,
  'user': 'Ahmed',
  'ref': 'INV-1',
  'amount': '12.750',
  'status': 'completed',
  'note': null,
};

void main() {
  test('the kind is the contract string and is not an approvals/daily kind', () {
    expect(SnapshotKinds.opsRecent, 'ops.recent');
    expect(SnapshotKinds.approvals, isNot(contains(SnapshotKinds.opsRecent)));
  });

  test('a full contract payload parses field by field, order kept', () {
    final p = OpsRecentPayload.parse({
      'limit': 50,
      'rows': [
        _row('sale:2'),
        {..._row('shift_force_close:9', type: 'shift_force_close'), 'amount': null, 'ref': null, 'note': 'power cut'},
      ],
    });
    expect(p.skipped, 0);
    expect([for (final r in p.rows) r.key], ['sale:2', 'shift_force_close:9']);
    final r = p.rows.first;
    expect(r.type, OpsRecentTypes.sale);
    expect(r.isKnownType, isTrue);
    expect(r.at, DateTime.fromMillisecondsSinceEpoch(1797423357000, isUtc: true));
    expect((r.branchId, r.user, r.ref, r.amount, r.status, r.note), (1, 'Ahmed', 'INV-1', '12.750', 'completed', null));
    final f = p.rows.last;
    expect((f.amount, f.ref, f.note), (null, null, 'power cut'));
  });

  test('an incomplete row is skipped and counted; the others survive', () {
    final p = OpsRecentPayload.parse({
      'rows': [
        _row('sale:1'),
        {'type': 'sale', 'at': 1}, // no key
        {'key': 'sale:3', 'at': 1}, // no type
        {'key': 'sale:4', 'type': 'sale'}, // no at
        {'key': 'sale:5', 'type': 'sale', 'at': 'yesterday'}, // at not a number
        {'key': '', 'type': 'sale', 'at': 1}, // empty key
        'garbage',
        null,
        7,
        _row('sale:6'),
      ],
    });
    expect([for (final r in p.rows) r.key], ['sale:1', 'sale:6']);
    expect(p.skipped, 8);
  });

  test('an unknown type is kept as is and flagged, never a crash', () {
    final p = OpsRecentPayload.parse({
      'rows': [_row('gift_card:1', type: 'gift_card')],
    });
    expect(p.rows.single.type, 'gift_card');
    expect(p.rows.single.isKnownType, isFalse);
    expect(p.skipped, 0);
  });

  test('a row with only the required fields parses with null optionals; wrong-typed optionals become null', () {
    final p = OpsRecentPayload.parse({
      'rows': [
        {'key': 'expense:1', 'type': 'expense', 'at': 5},
        {'key': 'sale:2', 'type': 'sale', 'at': 6, 'branchId': 'x', 'user': {'a': 1}, 'amount': ['1']},
      ],
    });
    expect(p.skipped, 0);
    for (final r in p.rows) {
      expect((r.branchId, r.user, r.ref, r.amount, r.status, r.note), (null, null, null, null, null, null));
    }
  });

  test('a payload that is not a map or has no rows list is empty, never throws', () {
    for (final bad in <Object?>[null, 5, 'x', <Object?>[], {}, {'rows': 'no'}, {'rows': null}]) {
      final p = OpsRecentPayload.parse(bad);
      expect(p.rows, isEmpty, reason: '$bad');
      expect(p.skipped, 0);
    }
  });

  test('an `at` outside the DateTime range is skipped, not thrown', () {
    final p = OpsRecentPayload.parse({
      'rows': [_row('sale:1', at: 1e300), _row('sale:2', at: double.nan), _row('sale:3')],
    });
    expect([for (final r in p.rows) r.key], ['sale:3']);
    expect(p.skipped, 2);
  });

  test('the parsed rows list cannot be mutated', () {
    final p = OpsRecentPayload.parse({
      'rows': [_row('sale:1')],
    });
    expect(() => p.rows.add(p.rows.first), throwsUnsupportedError);
  });
}
