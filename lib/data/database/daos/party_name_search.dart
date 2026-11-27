import 'package:drift/drift.dart';

import '../../../domain/models/party_name_match.dart';
import '../../../domain/models/party_name_normalizer.dart';
import '../database.dart';

class PartyNameSearch {
  PartyNameSearch(this._db);

  final AppDatabase _db;

  Future<List<PartyNameMatch>> find(String name) async {
    final wanted = normalizePartyName(name);
    if (wanted.isEmpty) return [];
    final names = await _db.customSelect(
      'SELECT id, name FROM parties WHERE is_active = ? AND deleted_at IS NULL',
      variables: [const Variable<bool>(true)],
      readsFrom: {_db.parties},
    ).get();
    final ids = names
        .where((row) => normalizePartyName(row.read<String>('name')) == wanted)
        .map((row) => row.read<int>('id'))
        .toList();
    if (ids.isEmpty) return [];
    final query = _db.select(_db.parties).join([
      leftOuterJoin(_db.accounts, _db.accounts.id.equalsExp(_db.parties.accountId)),
    ])..where(_db.parties.id.isIn(ids));
    final rows = await query.get();
    return rows.map(_toMatch).toList();
  }

  /// Every active, non-deleted party (read-only; feeds the duplicates report).
  Future<List<PartyNameMatch>> all() async {
    final query = _db.select(_db.parties).join([
      leftOuterJoin(_db.accounts, _db.accounts.id.equalsExp(_db.parties.accountId)),
    ])
      ..where(_db.parties.isActive.equals(true) & _db.parties.deletedAt.isNull());
    return (await query.get()).map(_toMatch).toList();
  }

  PartyNameMatch _toMatch(TypedResult row) {
    final party = row.readTable(_db.parties);
    return PartyNameMatch(
      id: party.id,
      name: party.name,
      isCustomer: party.isCustomer,
      isSupplier: party.isSupplier,
      accountCode: row.readTableOrNull(_db.accounts)?.code,
      balance: party.balance,
      phone: party.phone,
    );
  }
}
