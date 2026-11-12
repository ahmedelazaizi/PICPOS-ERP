import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../data/providers/manufacturing_providers.dart'
    show branchListProvider;
import '../../../data/providers/providers.dart';
import '../../../services/printing/terminal_printer_assignment.dart';
import '../../picpos_shell/picpos_dialog.dart';

final terminalPrinterRowsProvider = FutureProvider.autoDispose
    .family<List<({int id, String name, int? printerId})>, int>((
      ref,
      branchId,
    ) async {
      final allowed = await ref.watch(
        hasPermissionProvider(PermissionCodes.settingsPrinter).future,
      );
      final scope = await ref.watch(branchScopeProvider.future);
      if (!allowed || !scope.isAllowed(branchId)) return const [];
      final db = ref.watch(databaseProvider);
      return [
        for (final t in await db.activeTerminalsOfBranch(branchId))
          (
            id: t.id,
            name: t.name,
            printerId: await db.terminalReceiptPrinterId(t.id),
          ),
      ];
    });

class TerminalPrinterAssignmentDialog extends ConsumerStatefulWidget {
  const TerminalPrinterAssignmentDialog({super.key});

  @override
  ConsumerState<TerminalPrinterAssignmentDialog> createState() =>
      _AssignmentState();
}

class _AssignmentState extends ConsumerState<TerminalPrinterAssignmentDialog> {
  int? _branchId;
  int? _saving;
  String? _error;

  Future<void> _assign(int branchId, int terminalId, int? printerId) async {
    setState(() {
      _saving = terminalId;
      _error = null;
    });
    try {
      final allowed = await ref.read(
        hasPermissionProvider(PermissionCodes.settingsPrinter).future,
      );
      final scope = await ref.read(branchScopeProvider.future);
      if (!allowed || !scope.isAllowed(branchId))
        throw StateError('permission_denied');
      final db = ref.read(databaseProvider);
      final terminals = await db.activeTerminalsOfBranch(branchId);
      if (!terminals.any((t) => t.id == terminalId))
        throw StateError('terminal_not_found');
      await db.setTerminalReceiptPrinter(terminalId, printerId);
      ref.invalidate(terminalPrinterRowsProvider(branchId));
    } on Object {
      if (mounted) setState(() => _error = tr('تعذّر حفظ التغييرات'));
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final allowed =
        ref
            .watch(hasPermissionProvider(PermissionCodes.settingsPrinter))
            .asData
            ?.value ==
        true;
    final scope = ref.watch(branchScopeProvider).asData?.value;
    final branches = ref
        .watch(branchListProvider)
        .asData
        ?.value
        .where((b) => b.isActive && scope?.isAllowed(b.id) == true)
        .toList();
    final branchId = _branchId ?? branches?.firstOrNull?.id;
    return PicPosDialog(
      icon: Icons.print_outlined,
      title: tr('نقطة البيع ← الطابعة'),
      width: 620,
      scrollable: false,
      body: [
        SizedBox(
          height: 360,
          child: !allowed
              ? Text(tr('غير متاح'))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (branches != null)
                      DropdownButtonFormField<int>(
                        key: ValueKey('assignment-branch-$branchId'),
                        initialValue: branchId,
                        decoration: InputDecoration(labelText: tr('الفرع')),
                        items: [
                          for (final b in branches)
                            DropdownMenuItem(value: b.id, child: Text(b.name)),
                        ],
                        onChanged: _saving != null
                            ? null
                            : (id) => setState(() => _branchId = id),
                      ),
                    if (_error != null)
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    const SizedBox(height: 12),
                    if (branchId == null)
                      Text(tr('لا بيانات'))
                    else
                      Expanded(child: _terminals(branchId)),
                  ],
                ),
        ),
      ],
      cancelLabel: tr('إغلاق'),
      onCancel: () {
        if (_saving == null) Navigator.pop(context);
      },
    );
  }
  Widget _terminals(int branchId) {
    final rows = ref.watch(terminalPrinterRowsProvider(branchId));
    return rows.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => Center(
        child: TextButton(
          onPressed: () =>
              ref.invalidate(terminalPrinterRowsProvider(branchId)),
          child: Text(tr('إعادة المحاولة')),
        ),
      ),
      data: (terminals) => FutureBuilder(
        future: ref.read(databaseProvider).getActivePrinters(),
        builder: (context, snap) {
          if (snap.hasError) return Text(tr('تعذّر تحميل البيانات'));
          final printers = snap.data;
          if (printers == null)
            return const Center(child: CircularProgressIndicator());
          if (terminals.isEmpty) return Text(tr('لا بيانات'));
          return ListView(
            children: [
              for (final t in terminals)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: DropdownButtonFormField<int>(
                    key: ValueKey('terminal-printer-${t.id}-${t.printerId}'),
                    initialValue: printers.any((p) => p.id == t.printerId)
                        ? t.printerId
                        : null,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: t.name),
                    items: [
                      DropdownMenuItem<int>(
                        value: null,
                        child: Text(tr('افتراضي الفرع')),
                      ),
                      for (final p in printers)
                        DropdownMenuItem(value: p.id, child: Text(p.name)),
                    ],
                    onChanged: _saving != null
                        ? null
                        : (id) => _assign(branchId, t.id, id),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
