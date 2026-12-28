// «Zero data»: movements, documents and parties go, with every balance they
// made; items, prices, settings, users, permissions, branches, warehouses,
// safes and the chart of accounts stay (`maintenance_tables.dart`). Document
// numbering is not reset.
import '../../data/database/database.dart';
import 'maintenance_tables.dart';
import 'maintenance_tx.dart';

/// The system cash parties and the delivery companies are part of the set-up.
const String _keptParties = 'system_role IS NOT NULL OR is_delivery_company';

/// Attachments of what stays; the rest belonged to a deleted document.
const String _keptAttachments = "entity_type IN ('product', 'employee')";

Future<void> zeroTransactionalData(MaintenanceTx tx) async {
  final wiped = kZeroDataWipedTables.where(tx.has).toSet();
  // An upgraded database may still hold tables PicPos no longer uses. One whose
  // rows cannot exist without an emptied table is emptied with it.
  for (var grew = true; grew;) {
    grew = false;
    for (final k in tx.links) {
      if (k.nullable || !wiped.contains(k.parent)) continue;
      if (kZeroDataKeptTables.contains(k.child)) continue;
      grew = wiped.add(k.child) || grew;
    }
  }

  final parties =
      await tx.ids('parties', 'NOT ($_keptParties)');
  final partyAccounts = await tx.ids('parties', 'NOT ($_keptParties)',
      column: 'account_id');

  // An optional link from what stays to what goes is cleared first.
  for (final k in tx.links) {
    if (wiped.contains(k.parent) && !wiped.contains(k.child) && k.nullable) {
      await tx.update(k.child, '${k.column} = NULL', '${k.column} IS NOT NULL');
    }
  }
  for (final table in _childrenFirst(wiped, tx.links)) {
    await tx.deleteWhere(table, '1 = 1');
  }

  await tx.deleteByIds('parties', parties);
  await _deletePartyAccounts(tx, partyAccounts);
  await tx.update('parties', 'balance = 0', 'balance <> 0');
  await tx.update('safes', 'balance = 0', 'balance <> 0');
  await tx.update('products', 'current_stock = 0', 'current_stock <> 0');
  await tx.update('products', 'supplier_id = NULL',
      'supplier_id IS NOT NULL AND supplier_id NOT IN (SELECT id FROM parties)');
  await tx.deleteWhere('attachments', 'NOT ($_keptAttachments)');
  await tx.deleteWhere(
      'attachment_blobs',
      'attachment_global_id NOT IN (SELECT global_id FROM attachments '
          'WHERE global_id IS NOT NULL)');
  await _forgetDeletedDefaultCustomer(tx.db);
}

/// A party's own sub-account goes with the party. It stays when anything else
/// still uses it, when it has children, or when it is a system account.
Future<void> _deletePartyAccounts(MaintenanceTx tx, Set<int> accounts) async {
  final unused = [
    for (final k in tx.links)
      if (k.parent == 'accounts')
        'NOT EXISTS (SELECT 1 FROM ${k.child} x '
            'WHERE x.${k.column} = accounts.id)',
  ].join(' AND ');
  for (final list in MaintenanceTx.lists(accounts)) {
    await tx.deleteByIds(
        'accounts',
        await tx.ids('accounts',
            'id IN ($list) AND NOT is_system${unused.isEmpty ? '' : ' AND $unused'}'));
  }
}

/// `pos_default_customer_id` may name a customer who no longer exists.
Future<void> _forgetDeletedDefaultCustomer(AppDatabase db) async {
  const key = 'pos_default_customer_id';
  final id = int.tryParse(await db.getSettingValue(key) ?? '');
  if (id == null || await db.getPartyById(id) != null) return;
  await db.setSetting(
      key, '${await db.systemPartyId(kSystemRoleCashCustomer) ?? ''}');
}

/// [tables] ordered so that a table comes before the tables it points at.
List<String> _childrenFirst(Set<String> tables, List<ForeignKey> links) {
  final waiting = {
    for (final t in tables)
      t: {
        for (final k in links)
          if (k.parent == t && k.child != t && tables.contains(k.child)) k.child,
      },
  };
  final ordered = <String>[];
  while (waiting.isNotEmpty) {
    final ready = [
      for (final e in waiting.entries)
        if (e.value.isEmpty) e.key,
    ];
    if (ready.isEmpty) {
      throw StateError('Foreign keys form a cycle: ${waiting.keys.join(', ')}');
    }
    for (final t in ready) {
      waiting.remove(t);
    }
    for (final children in waiting.values) {
      children.removeAll(ready);
    }
    ordered.addAll(ready);
  }
  return ordered;
}
