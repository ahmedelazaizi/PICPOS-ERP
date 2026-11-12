import 'package:flutter/material.dart';

import '../printing/desktop_label_destination.dart';

import '../l10n/strings.dart';

class DesktopPrinterChooser extends StatefulWidget {
  const DesktopPrinterChooser({super.key, required this.destination});
  final DesktopLabelDestination destination;
  @override
  State<DesktopPrinterChooser> createState() => _ChooserState();
}

class _ChooserState extends State<DesktopPrinterChooser> {
  bool _saving = false;
  bool _saveFailed = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(widget.destination.refresh);
  }

  Future<void> _choose(bool desktop, {int? id, String? name}) async {
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await widget.destination.choose(desktop: desktop, id: id, name: name);
    } on Object {
      if (mounted) setState(() => _saveFailed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return ListenableBuilder(
      listenable: widget.destination,
      builder: (context, _) {
        final d = widget.destination;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RadioGroup<bool>(
              groupValue: d.selected,
              onChanged: (desktop) {
                if (!_saving && desktop != null) _choose(desktop);
              },
              child: Column(
                children: [
                  RadioListTile<bool>(
                    key: const Key('printer.desktop'),
                    value: true,
                    title: Text(t('printDesktop')),
                  ),
                  RadioListTile<bool>(
                    key: const Key('printer.bluetooth'),
                    value: false,
                    title: Text(t('printBluetooth')),
                  ),
                ],
              ),
            ),
            if (_saveFailed) Text(t('printSaveFailed')),
            if (d.selected) ...[
              if (d.loading) const LinearProgressIndicator(),
              if (d.error != null)
                Text(t('printDesktopFailed'), key: const Key('printer.desktop.error')),
              if (d.printers case final result?)
                RadioGroup<int?>(
                  groupValue: d.printerId,
                  onChanged: (id) {
                    if (!_saving) {
                      _choose(
                        true,
                        id: id,
                        name: result.printers
                            .where((p) => p.id == id)
                            .firstOrNull
                            ?.name,
                      );
                    }
                  },
                  child: Column(
                    children: [
                      RadioListTile<int?>(
                        value: null,
                        key: const Key('printer.default'),
                        title: Text(t('printBranchDefault')),
                        subtitle: Text(
                          result.defaultPrinter?.name ?? t('printNoPrinters'),
                        ),
                      ),
                      for (final p in result.printers)
                        RadioListTile<int?>(
                          value: p.id,
                          key: Key('printer.desktop.${p.id}'),
                          title: Text(p.name),
                        ),
                    ],
                  ),
                ),
              TextButton.icon(
                onPressed: d.loading ? null : d.refresh,
                icon: const Icon(Icons.refresh),
                label: Text(t('printRefresh')),
              ),
            ],
          ],
        );
      },
    );
  }
}
