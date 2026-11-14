// WP8 / DEFECT-020 — journal-entry ids derived from (documentType,
// documentGlobalId, role) with a STABLE hash (SHA-256), not String.hashCode.
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/journal_entry_gid.dart';

String _key(String t, String g, String r) => JournalEntryGid.stableKey(
    documentType: t, documentGlobalId: g, role: r);

String _isolateKey(List<String> a) =>
    JournalEntryGid.stableKey(documentType: a[0], documentGlobalId: a[1], role: a[2]);

void main() {
  test('pinned vector — the id is a specified function, identical on every device', () {
    // sha256("12:sales_return|5:gid-1|6:SRET-1") first 16 hex chars. If this
    // changes, ids already written by other devices stop deduplicating.
    expect(_key('sales_return', 'gid-1', 'SRET-1'), '7751348abe4cd072');
  });

  test('deterministic: same input ⇒ same key, 16 lowercase hex chars', () {
    final a = _key('sales_return', 'abc', 'SRET-9');
    expect(_key('sales_return', 'abc', 'SRET-9'), a);
    expect(a, matches(RegExp(r'^[0-9a-f]{16}$')));
  });

  test('deterministic across isolates (a separate heap/hash seed)', () async {
    final inputs = [
      for (var i = 0; i < 50; i++) ['sales_return', 'gid-$i', 'SRET-$i'],
    ];
    final local = inputs.map(_isolateKey).toList();
    for (final a in inputs) {
      expect(await Isolate.run(() => _isolateKey(a)), local[inputs.indexOf(a)]);
    }
  });

  test('every component matters, and fields cannot alias through the separator', () {
    final base = _key('sales_return', 'g', 'r');
    expect(_key('purchase_return', 'g', 'r'), isNot(base));
    expect(_key('sales_return', 'g2', 'r'), isNot(base));
    expect(_key('sales_return', 'g', 'r2'), isNot(base));
    expect(_key('a|b', 'c', 'r'), isNot(_key('a', 'b|c', 'r')));
    expect(_key('a', 'bc', 'r'), isNot(_key('ab', 'c', 'r')));
  });

  test('collision resistance on 10,000 realistic samples', () {
    final seen = <String>{};
    var n = 0;
    for (var inv = 0; inv < 2500; inv++) {
      for (final role in ['SRET-$inv', 'SRET-${inv + 1}', '${inv * 7 % 1000}.00', 'e$inv']) {
        seen.add(_key('sales_return', '0190a7c2-0000-7000-8000-${inv.toString().padLeft(12, '0')}', role));
        n++;
      }
    }
    expect(n, 10000);
    expect(seen.length, 10000, reason: 'no two distinct (type,gid,role) share a key');
  });
}
