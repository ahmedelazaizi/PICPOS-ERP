import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/admin_snapshots/admin_snapshot_builder.dart';

/// CON-AA: the office signs `grossProfit` only inside `profit.*` (guarded by
/// `dashboard_profit`), never inside `kpi.*`; and the daily kinds carry the
/// office-local calendar `day` inside the signed payload (defect 374).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late PayloadSigner signer;

  setUp(() async {
    db = AppDatabase.forTesting();
    signer = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => i));
    await db.syncDefaultAccounts();
    final cash = (await db.getAccountByCode('1111'))!.id;
    final revenue = (await db.getAccountByCode('4121'))!.id;
    await db.createJournalEntry(
      description: 'sale',
      date: DateTime(2026, 12, 17, 10),
      lines: [
        JournalLine(accountId: cash, debit: 150),
        JournalLine(accountId: revenue, credit: 150),
      ],
    );
  });
  tearDown(() => db.close());

  // 01:22 local on 17 Dec: in Cairo (UTC+2) this instant is 23:22 UTC of the 16th.
  final at = DateTime(2026, 12, 17, 1, 22);

  Future<List<Map<String, Object?>>> build() =>
      AdminSnapshotBuilder(db, signer).buildKpis(at);

  Map payloadOf(Map<String, Object?> s) => s['payload'] as Map;

  test('kpi.* never carries grossProfit; profit.* carries it with netProfit', () async {
    final all = await build();
    expect(all, isNotEmpty);
    for (final s in all) {
      final kind = s['kind'] as String;
      final payload = payloadOf(s);
      if (kind.startsWith('kpi.')) {
        expect(payload.containsKey('grossProfit'), isFalse, reason: '$kind/${s['scope']}');
        expect(payload.keys, containsAll(['netSales', 'invoiceCount', 'returns']));
      } else {
        expect(kind, startsWith('profit.'));
        expect(payload.containsKey('grossProfit'), isTrue, reason: '$kind/${s['scope']}');
        expect(payload.containsKey('netProfit'), isTrue);
        expect(payload['grossProfit'], matches(RegExp(r'^-?\d+\.\d+$')));
      }
    }
  });

  test('daily kinds carry the office-local day inside the signed payload', () async {
    final all = await build();
    for (final s in all) {
      final kind = s['kind'] as String;
      final payload = payloadOf(s);
      if (kind == SnapshotKinds.kpiToday || kind == SnapshotKinds.profitToday) {
        expect(payload['day'], '2026-12-17', reason: '$kind/${s['scope']}');
      } else {
        expect(payload.containsKey('day'), isFalse, reason: kind);
      }
    }
  });

  test('the day and the profit are covered by the signature', () async {
    final verifier = PayloadVerifier.fromBase64(await signer.publicKeyBase64());
    for (final s in await build()) {
      expect(await verifySnapshot(SignedPayload.fromJson(s), verifier), isTrue);
    }
    final today = (await build()).firstWhere((s) => s['kind'] == SnapshotKinds.kpiToday);
    final forged = {
      ...today,
      'payload': {...payloadOf(today), 'day': '2026-12-16'},
    };
    expect(await verifySnapshot(SignedPayload.fromJson(forged), verifier), isFalse);
  });
}
