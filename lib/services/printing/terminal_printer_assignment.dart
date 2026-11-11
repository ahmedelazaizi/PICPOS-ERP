/// Which receipt printer belongs to which POS terminal, and which terminal a
/// paired phone is bound to.
///
/// The `printers` table has no terminal column (and a schema change would
/// need a drift migration), so the assignment is a setting
/// `terminal_receipt_printer.<terminalId>` = printer id. Pure data access: no
/// UI, no printing.
library;

import 'package:drift/drift.dart' show Variable;

import '../../data/database/database.dart';

const String kTerminalPrinterKeyPrefix = 'terminal_receipt_printer.';

extension TerminalPrinterAssignment on AppDatabase {
  /// The printer id assigned to [terminalId] (null = none).
  Future<int?> terminalReceiptPrinterId(int terminalId) async {
    final raw = await getSettingValue('$kTerminalPrinterKeyPrefix$terminalId');
    return int.tryParse((raw ?? '').trim());
  }

  /// Assigns [printerId] as the receipt printer of [terminalId]
  /// (null clears the assignment).
  Future<void> setTerminalReceiptPrinter(int terminalId, int? printerId) =>
      setSetting('$kTerminalPrinterKeyPrefix$terminalId', printerId?.toString() ?? '');

  /// The active terminal a paired device is bound to (null = none / gone).
  Future<({int id, String name, int branchId})?> lanDeviceTerminal(String deviceId) async {
    final rows = await customSelect(
      'SELECT t.id AS id, t.name AS name, t.branch_id AS branch_id '
      'FROM lan_paired_devices d JOIN pos_terminals t ON t.id = d.terminal_id '
      'WHERE d.device_id = ? AND t.is_active = ${sqlBool(true)} LIMIT 1',
      variables: [Variable<String>(deviceId)],
    ).get();
    if (rows.isEmpty) return null;
    final d = rows.single.data;
    return (
      id: (d['id'] as num).toInt(),
      name: '${d['name']}',
      branchId: (d['branch_id'] as num).toInt(),
    );
  }

  /// Active terminals of [branchId], by id.
  Future<List<({int id, String name})>> activeTerminalsOfBranch(int branchId) async {
    final rows = await customSelect(
      'SELECT id, name FROM pos_terminals WHERE branch_id = ? '
      'AND is_active = ${sqlBool(true)} ORDER BY id',
      variables: [Variable<int>(branchId)],
    ).get();
    return [
      for (final r in rows) (id: (r.data['id'] as num).toInt(), name: '${r.data['name']}'),
    ];
  }
}
