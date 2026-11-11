import 'package:flutter/material.dart';
import 'package:picpos_device/picpos_device.dart'
    show PaperWidth, PrinterDevice, PrinterException;
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/printing_strings.dart';
import '../printing/pos_printing.dart';
import '../printing/print_destination.dart';

/// Settings «الطباعة»: where this phone prints a receipt — a printer of the
/// desktop system (default = the printer of the point of sale this phone is
/// bound to), a Bluetooth printer paired with the phone, or the PDF sheet.
class PrintSettingsBlock extends StatefulWidget {
  const PrintSettingsBlock({super.key, required this.printing});
  final PosPrinting printing;

  @override
  State<PrintSettingsBlock> createState() => _PrintSettingsBlockState();
}

class _PrintSettingsBlockState extends State<PrintSettingsBlock> {
  List<PrinterDevice>? _paired;
  String? _bluetoothError;
  bool _searching = false;

  PosPrinting get _p => widget.printing;

  @override
  void initState() {
    super.initState();
    _p.addListener(_changed);
    // The terminal name and the printers come from the desktop; a phone
    // without a session (preview) has none.
    if (_p.canUseDesktop) _p.refreshDesktop();
  }

  @override
  void dispose() {
    _p.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _findBluetooth() async {
    setState(() {
      _searching = true;
      _bluetoothError = null;
    });
    try {
      final devices = await _p.pairedBluetooth();
      if (mounted) setState(() => _paired = devices);
    } on PrinterException catch (e) {
      if (mounted) setState(() => _bluetoothError = e.code);
    } on Object {
      if (mounted) setState(() => _bluetoothError = 'unknown');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _pick(PrintDestinationKind kind) {
    final current = _p.destination;
    switch (kind) {
      case PrintDestinationKind.pdf:
        _p.setDestination(const PrintDestination.pdf());
      case PrintDestinationKind.desktop:
        _p.setDestination(
          current.kind == PrintDestinationKind.desktop
              ? current
              : const PrintDestination.desktop(),
        );
        if (_p.desktop == null && _p.canUseDesktop) _p.refreshDesktop();
      case PrintDestinationKind.bluetooth:
        _p.setDestination(
          current.kind == PrintDestinationKind.bluetooth
              ? current
              : PrintDestination.bluetooth(paper: current.paper),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = PrintStrings.of(context);
    final dest = _p.destination;
    return PicPosBlock(
      title: t('printSection'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _terminalLine(context, t),
          const SizedBox(height: PicPosSpacing.sm),
          Text(t('printWhere'), style: Theme.of(context).textTheme.bodyMedium),
          RadioGroup<PrintDestinationKind>(
            groupValue: dest.kind,
            onChanged: (kind) {
              if (kind != null) _pick(kind);
            },
            child: Column(
              children: [
                if (_p.canUseDesktop)
                  RadioListTile<PrintDestinationKind>(
                    key: const Key('print.dest.desktop'),
                    value: PrintDestinationKind.desktop,
                    title: Text(t('printDestDesktop')),
                    subtitle: Text(t('printDestDesktopHelp')),
                  ),
                if (_p.bluetoothAvailable)
                  RadioListTile<PrintDestinationKind>(
                    key: const Key('print.dest.bluetooth'),
                    value: PrintDestinationKind.bluetooth,
                    title: Text(t('printDestBluetooth')),
                    subtitle: Text(t('printDestBluetoothHelp')),
                  ),
                RadioListTile<PrintDestinationKind>(
                  key: const Key('print.dest.pdf'),
                  value: PrintDestinationKind.pdf,
                  title: Text(t('printDestPdf')),
                  subtitle: Text(t('printDestPdfHelp')),
                ),
              ],
            ),
          ),
          if (dest.kind == PrintDestinationKind.desktop) _desktopPrinters(context, t),
          if (dest.kind == PrintDestinationKind.bluetooth) _bluetooth(context, t),
        ],
      ),
    );
  }

  Widget _terminalLine(BuildContext context, Tr t) {
    final name = _p.terminalName;
    if (!_p.canUseDesktop) return const SizedBox.shrink();
    if (_p.desktop == null) return const SizedBox.shrink();
    return Row(
      key: const Key('print.terminal'),
      children: [
        const Icon(Icons.point_of_sale_outlined, size: 18),
        const SizedBox(width: PicPosSpacing.sm),
        Expanded(
          child: Text(
            name == null ? t('printPosNone') : t('printPosName', {'name': name}),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
      ],
    );
  }

  Widget _desktopPrinters(BuildContext context, Tr t) {
    final result = _p.desktop;
    final dest = _p.destination;
    if (_p.loadingDesktop && result == null) {
      return Padding(
        padding: const EdgeInsets.all(PicPosSpacing.md),
        child: Text(t('printLoading'), key: const Key('print.loading')),
      );
    }
    if (result == null) {
      return _errorRow(
        context,
        PrintStrings.errorText(context, _p.desktopErrorCode ?? 'network'),
        onRetry: _p.refreshDesktop,
        t: t,
      );
    }
    final defaultPrinter = result.defaultPrinter;
    final defaultLabel = result.defaultSource == 'terminal'
        ? t('printDefaultOfPos')
        : t('printDefaultOfBranch');
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: PicPosSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_p.desktopErrorCode != null)
            _errorRow(
              context,
              PrintStrings.errorText(context, _p.desktopErrorCode!),
              onRetry: _p.refreshDesktop,
              t: t,
            ),
          RadioGroup<int?>(
            groupValue: dest.printerId,
            onChanged: (id) {
              final printer = result.printers.where((p) => p.id == id).firstOrNull;
              _p.setDestination(
                PrintDestination.desktop(
                  printerId: id,
                  printerName: printer?.name,
                ),
              );
            },
            child: Column(
              children: [
                RadioListTile<int?>(
                  key: const Key('print.printer.default'),
                  value: null,
                  title: Text(defaultLabel),
                  subtitle: Text(
                    defaultPrinter?.name ?? t('printNoDefault'),
                    key: const Key('print.printer.defaultName'),
                  ),
                ),
                for (final p in result.printers)
                  RadioListTile<int?>(
                    key: Key('print.printer.${p.id}'),
                    value: p.id,
                    title: Text(p.name),
                    subtitle: Text(
                      [
                        p.role,
                        p.connectionType,
                        if (p.paperWidthMm != null) '${p.paperWidthMm!.round()} mm',
                        if (p.terminalName != null) p.terminalName!,
                        if (p.isTerminalDefault) t('printDefaultBadge'),
                      ].join(' · '),
                    ),
                  ),
              ],
            ),
          ),
          if (result.printers.isEmpty) Text(t('printNoPrinters')),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('print.refresh'),
              onPressed: _p.loadingDesktop ? null : _p.refreshDesktop,
              icon: const Icon(Icons.refresh),
              label: Text(t('printRefresh')),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bluetooth(BuildContext context, Tr t) {
    final dest = _p.destination;
    final paired = _paired;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: PicPosSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (dest.hasBluetoothPrinter)
            Text(
              t('printBluetoothSelected', {'name': dest.deviceName ?? dest.address}),
              key: const Key('print.bt.selected'),
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              key: const Key('print.bt.find'),
              onPressed: _searching ? null : _findBluetooth,
              icon: const Icon(Icons.bluetooth_searching),
              label: Text(t('printFindBluetooth')),
            ),
          ),
          if (_bluetoothError != null)
            _errorRow(
              context,
              PrintStrings.errorText(context, _bluetoothError!),
              t: t,
            ),
          if (paired != null && paired.isEmpty) Text(t('printNoBluetooth')),
          if (paired != null && paired.isNotEmpty)
            RadioGroup<String>(
              groupValue: dest.address,
              onChanged: (address) {
                final device = paired.firstWhere((d) => d.address == address);
                _p.setDestination(
                  PrintDestination.bluetooth(
                    address: device.address,
                    deviceName: device.name,
                    paper: dest.paper,
                  ),
                );
              },
              child: Column(
                children: [
                  for (final d in paired)
                    RadioListTile<String>(
                      key: Key('print.bt.${d.address}'),
                      value: d.address,
                      title: Text(d.name),
                      subtitle: Text(d.address, textDirection: TextDirection.ltr),
                    ),
                ],
              ),
            ),
          const SizedBox(height: PicPosSpacing.sm),
          Text(t('printPaper'), style: Theme.of(context).textTheme.titleSmall),
          SegmentedButton<PaperWidth>(
            key: const Key('print.bt.paper'),
            segments: [
              ButtonSegment(value: PaperWidth.mm58, label: Text(t('printPaper58'))),
              ButtonSegment(value: PaperWidth.mm80, label: Text(t('printPaper80'))),
            ],
            selected: {dest.paper},
            onSelectionChanged: (s) => _p.setDestination(
              PrintDestination.bluetooth(
                address: dest.address,
                deviceName: dest.deviceName,
                paper: s.first,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorRow(
    BuildContext context,
    String message, {
    required Tr t,
    Future<Object?> Function()? onRetry,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: PicPosSpacing.sm),
      child: Row(
        key: const Key('print.error'),
        children: [
          Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error),
          const SizedBox(width: PicPosSpacing.sm),
          Expanded(child: Text(message)),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: Text(t('printRefresh'))),
        ],
      ),
    );
  }
}
