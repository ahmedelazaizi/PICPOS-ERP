import 'package:flutter/material.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../services/api/lan_pairing_service.dart';
import '../../../services/network_service.dart';

Future<List<PairingTerminalChoice>> _serverTerminals(int branchId) async =>
    await NetworkService.instance.lanPairingService?.terminalChoices(branchId) ??
    const [];

/// The operator's choice of point of sale for a `pos` phone.
/// [terminalId] null = automatic (the phone only gets its `T0x` slot code).
class PairingTerminalPick {
  const PairingTerminalPick(this.terminalId);
  final int? terminalId;
}

/// Lists the branch's active POS terminals (name + the receipt printer
/// assigned to each) so the operator binds the phone to ONE of them; the
/// phone then prints through that terminal's printer. «تلقائي» keeps the
/// behaviour that existed before terminals could be chosen.
///
/// Embed it in a dialog and read [onChanged]; or use [show] for a ready step.
class PairingTerminalPicker extends StatefulWidget {
  const PairingTerminalPicker({
    super.key,
    required this.branchId,
    required this.onChanged,
    this.initialTerminalId,
    this.loader,
  });

  final int branchId;
  final int? initialTerminalId;

  /// Called with the chosen terminal id (null = automatic), also once on load.
  final ValueChanged<int?> onChanged;

  /// Test seam; defaults to the running server's terminals.
  final Future<List<PairingTerminalChoice>> Function(int branchId)? loader;

  /// A dialog step: resolves to the pick, or `null` when cancelled. A branch
  /// with no registered terminal resolves to automatic without any UI.
  static Future<PairingTerminalPick?> show(
    BuildContext context, {
    required int branchId,
    Future<List<PairingTerminalChoice>> Function(int branchId)? loader,
  }) async {
    final load = loader ?? _serverTerminals;
    if ((await load(branchId)).isEmpty) return const PairingTerminalPick(null);
    if (!context.mounted) return null;
    int? chosen;
    return showDialog<PairingTerminalPick>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('نقطة البيع')),
        content: SizedBox(
          width: 420,
          child: PairingTerminalPicker(
            branchId: branchId,
            loader: load,
            onChanged: (id) => chosen = id,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('إلغاء')),
          ),
          FilledButton(
            key: const Key('pairing_terminal_confirm'),
            onPressed: () => Navigator.pop(ctx, PairingTerminalPick(chosen)),
            child: Text(tr('متابعة')),
          ),
        ],
      ),
    );
  }

  @override
  State<PairingTerminalPicker> createState() => _PairingTerminalPickerState();
}

class _PairingTerminalPickerState extends State<PairingTerminalPicker> {
  late Future<List<PairingTerminalChoice>> _terminals;
  late int? _selected = widget.initialTerminalId;

  @override
  void initState() {
    super.initState();
    _terminals = (widget.loader ?? _serverTerminals)(
      widget.branchId,
    );
  }

  void _select(int? id) {
    setState(() => _selected = id);
    widget.onChanged(id);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<PairingTerminalChoice>>(
      future: _terminals,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final terminals = snapshot.data!;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('اختر نقطة البيع التي يتبع لها هذا الهاتف؛ يطبع على طابعتها.'),
            ),
            RadioGroup<int?>(
              groupValue: _selected,
              onChanged: _select,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RadioListTile<int?>(
                    key: const Key('pairing_terminal_auto'),
                    value: null,
                    title: Text(tr('تلقائي')),
                  ),
                  for (final t in terminals)
                    RadioListTile<int?>(
                      key: Key('pairing_terminal_${t.id}'),
                      value: t.id,
                      title: Text(t.name),
                      subtitle: Text(
                        t.printerName == null
                            ? tr('الطابعة الافتراضية للفرع')
                            : '${tr('الطابعة')}: ${t.printerName}',
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
