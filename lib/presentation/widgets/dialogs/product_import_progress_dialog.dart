import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/i18n/tr.dart';
import '../../../data/services/excel_service.dart';

final _activeImports = Expando<bool>('product imports');

/// Owns only its dialog route, so navigation during import cannot pop a screen.
Future<ImportResult?> showProductImportProgress(
  BuildContext context,
  // `excelServiceProvider` is a `Provider<dynamic>` in this repo, so callers
  // pass its value as-is; it is narrowed to [ExcelService] here.
  Object service,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  if (_activeImports[navigator] == true) return null;
  _activeImports[navigator] = true;
  final progress = ValueNotifier<ProductImportProgress?>(null);
  final route = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(tr('استيراد أصناف')),
        content: SizedBox(
          width: 360,
          child: ValueListenableBuilder<ProductImportProgress?>(
            valueListenable: progress,
            builder: (_, counts, child) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LinearProgressIndicator(
                  value: counts == null || counts.total == 0
                      ? null
                      : counts.processed / counts.total,
                ),
                const SizedBox(height: 16),
                if (counts != null)
                  Text(
                    tr('تمت معالجة {processed} من {total} — أخطاء: {errors}', {
                      'processed': '${counts.processed}',
                      'total': '${counts.total}',
                      'errors': '${counts.errors}',
                    }),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  unawaited(navigator.push(route));
  try {
    return await (service as ExcelService).importProducts(
      onProgress: (counts) {
        progress.value = counts;
      },
    );
  } finally {
    _activeImports[navigator] = false;
    if (route.isActive) navigator.removeRoute(route);
    progress.dispose();
  }
}
