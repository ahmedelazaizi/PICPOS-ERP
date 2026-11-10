import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../data/providers/print_resolution_providers.dart';
import '../../../data/providers/print_route_test_providers.dart';

/// «اختبار الحسم»: يبيّن القالبَ الذي **سيُطبع** للمستند المحدَّد على الطابعة
/// المختارة وسببَه — بلا طباعة (انظر `print_route_explainer.dart`).
class RouteTestDialog extends ConsumerStatefulWidget {
  const RouteTestDialog({
    super.key,
    required this.documentType,
    required this.documentLabel,
  });

  final String documentType;
  final String documentLabel;

  @override
  ConsumerState<RouteTestDialog> createState() => _RouteTestDialogState();
}

class _RouteTestDialogState extends ConsumerState<RouteTestDialog> {
  late int? _printerId = ref.read(resolutionPrinterProvider);

  @override
  Widget build(BuildContext context) {
    final printers =
        ref.watch(resolutionPrinterOptionsProvider).value ?? const [];
    final result = ref.watch(
      printRouteExplanationProvider((
        documentType: widget.documentType,
        printerId: _printerId,
      )),
    );
    final selected = printers.any((p) => p.id == _printerId)
        ? _printerId
        : null;

    return AlertDialog(
      title: Text(
        tr('اختبار الحسم — {label}', {'label': tr(widget.documentLabel)}),
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButton<int?>(
              key: const ValueKey('route-test-printer'),
              isExpanded: true,
              value: selected,
              items: [
                DropdownMenuItem<int?>(
                  value: null,
                  child: Text(tr('بلا طابعة محدَّدة (نافذة الطباعة)')),
                ),
                for (final p in printers)
                  DropdownMenuItem<int?>(
                    value: p.id,
                    child: Text(
                      '${p.name} · ${p.paperWidthMm == null ? tr('عرض غير معروف') : '${p.paperWidthMm} مم'}',
                    ),
                  ),
              ],
              onChanged: (id) => setState(() => _printerId = id),
            ),
            const SizedBox(height: 12),
            result.when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => Text('$e'),
              data: (r) => Column(
                key: const ValueKey('route-test-result'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in r.lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(line),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('إغلاق')),
        ),
      ],
    );
  }
}
