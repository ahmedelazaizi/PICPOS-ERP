import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import 'table_messages.dart';
import 'tables_controller.dart';

/// The warning of a kitchen ticket the main could not print, with the reprint.
/// Closes by itself once every ticket printed.
class TableTicketDialog extends StatefulWidget {
  const TableTicketDialog({
    super.key,
    required this.controller,
    required this.orderGid,
    required this.canReprint,
  });
  final TablesController controller;
  final String orderGid;
  final bool canReprint;

  /// True when every ticket ended up printed.
  static Future<bool> show(
    BuildContext context, {
    required TablesController controller,
    required String orderGid,
    required bool canReprint,
  }) async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => TableTicketDialog(
          controller: controller,
          orderGid: orderGid,
          canReprint: canReprint,
        ),
      ) ??
      false;

  @override
  State<TableTicketDialog> createState() => _TableTicketDialogState();
}

class _TableTicketDialogState extends State<TableTicketDialog> {
  bool _printing = false;
  String? _failure;

  Future<void> _reprint() async {
    setState(() {
      _printing = true;
      _failure = null;
    });
    String? failure;
    try {
      await widget.controller.reprint(widget.orderGid);
    } on Object catch (e) {
      if (mounted) failure = tableErrorText(context, e);
    }
    if (!mounted) return;
    final done = widget.controller.draft(widget.orderGid).unprinted.isEmpty;
    if (done || !widget.controller.session.loggedIn) {
      Navigator.of(context).pop(done);
      return;
    }
    setState(() {
      _printing = false;
      _failure = failure;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final tickets = widget.controller.draft(widget.orderGid).unprinted;
    return AlertDialog(
      icon: const Icon(Icons.print_disabled_outlined),
      title: Text(t('tablesNotPrintedTitle')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('tablesNotPrintedBody')),
            for (final ticket in tickets) ...[
              const SizedBox(height: PicPosSpacing.sm),
              Text('${ticket.orderNumber} · ${ticket.station}'),
              if (ticket.printError != null) Text(ticket.printError!),
            ],
            if (!widget.canReprint) ...[
              const SizedBox(height: PicPosSpacing.sm),
              Text(t('tablesReprintElsewhere')),
            ],
            if (_failure != null) ...[
              const SizedBox(height: PicPosSpacing.sm),
              Text(
                _failure!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (_printing) const LinearProgressIndicator(),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('tables.print.later'),
          onPressed: _printing ? null : () => Navigator.of(context).pop(false),
          child: Text(t('tablesLater')),
        ),
        if (widget.canReprint)
          FilledButton(
            key: const Key('tables.reprint'),
            onPressed: _printing ? null : _reprint,
            child: Text(t('tablesReprint')),
          ),
      ],
    );
  }
}
