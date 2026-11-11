part of 'lan_pairing_service.dart';

// Point-of-sale (terminal) binding of a paired `pos` phone. Kept in its own
// part so the pairing service itself only gains one call
// (`_bindChosenTerminal` in `_persistAndBuildPosResult`).
//
// The operator picks one of the branch's `pos_terminals` while issuing the
// code; the choice is held in memory for THAT code only (like the pending
// offer) and written to `lan_paired_devices.terminal_id` when the phone claims
// it. No choice = today's behaviour: only the `T0x` slot code is allocated.

/// The code → terminal choice of the pending offer (at most one entry).
final _terminalChoices = Expando<Map<String, int>>('lanPairingTerminalChoice');

/// A terminal an operator can bind a phone to.
class PairingTerminalChoice {
  const PairingTerminalChoice({
    required this.id,
    required this.name,
    required this.branchId,
    this.printerId,
    this.printerName,
  });
  final int id;
  final String name;
  final int branchId;

  /// The receipt printer assigned to this terminal (null = branch default).
  final int? printerId;
  final String? printerName;
}

extension LanPairingTerminalBinding on LanPairingService {
  /// Active terminals of [branchId] with the printer assigned to each.
  Future<List<PairingTerminalChoice>> terminalChoices(int branchId) async {
    final db = _db;
    if (db == null) return const [];
    final printers = {for (final p in await db.getAllPrinters()) p.id: p};
    final out = <PairingTerminalChoice>[];
    for (final t in await db.activeTerminalsOfBranch(branchId)) {
      final printer = printers[await db.terminalReceiptPrinterId(t.id)];
      out.add(
        PairingTerminalChoice(
          id: t.id,
          name: t.name,
          branchId: branchId,
          printerId: printer?.id,
          printerName: printer?.name,
        ),
      );
    }
    return out;
  }

  /// Throws [ArgumentError] unless [terminalId] is an active terminal of
  /// [branchId] and the code is for a `pos` device.
  Future<void> validateTerminalChoice({
    required String? deviceKind,
    required int? branchId,
    required int terminalId,
  }) async {
    if (deviceKind != 'pos') {
      throw ArgumentError.value(deviceKind, 'deviceKind', 'terminal needs pos');
    }
    if (branchId == null) {
      throw ArgumentError.value(branchId, 'branchId', 'terminal needs a branch');
    }
    final known = await terminalChoices(branchId);
    if (!known.any((t) => t.id == terminalId)) {
      throw ArgumentError.value(terminalId, 'terminalId', 'not a terminal of the branch');
    }
  }

  /// Remembers the terminal for the code of [offer] (replaces any previous).
  void rememberTerminalChoice(PairingOffer offer, int? terminalId) {
    _terminalChoices[this] = {
      offer.code.trim().toUpperCase(): ?terminalId,
    };
  }

  /// Called when a `pos` phone claims [code]: binds (or clears) the terminal.
  Future<void> _bindChosenTerminal(String code, String deviceId) async {
    final db = _db;
    if (db == null) return;
    final chosen = _terminalChoices[this]?.remove(code.trim().toUpperCase());
    await db.customStatement(
      'UPDATE lan_paired_devices SET terminal_id = ? WHERE device_id = ?',
      [chosen, deviceId],
    );
  }

  /// The terminal a device is bound to (null = none, or the terminal is gone).
  Future<({int id, String name})?> terminalBindingOf(String deviceId) async {
    final t = await _db?.lanDeviceTerminal(deviceId);
    return t == null ? null : (id: t.id, name: t.name);
  }
}
