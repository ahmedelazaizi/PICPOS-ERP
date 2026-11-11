import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/services/excel_service.dart';
import 'package:picpos_erp/presentation/widgets/dialogs/product_import_progress_dialog.dart';

class _ImportService extends Fake implements ExcelService {
  final completion = Completer<ImportResult>();
  ProductImportProgressCallback? progress;
  @override
  Future<ImportResult> importProducts({
    ProductImportProgressCallback? onProgress,
  }) {
    progress = onProgress;
    return completion.future;
  }
}

void main() {
  testWidgets(
    'counts update, dismissal and duplicate start are blocked, then only the dialog closes',
    (tester) async {
      late BuildContext screen;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              screen = context;
              return const Scaffold(body: Text('Products screen'));
            },
          ),
        ),
      );
      final service = _ImportService();
      final importing = showProductImportProgress(screen, service);
      await tester.pump();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        isNull,
      );
      service.progress!(const ProductImportProgress(100, 7000, 2));
      await tester.pump();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        100 / 7000,
      );
      expect(find.textContaining('7000'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(await showProductImportProgress(screen, service), isNull);
      final summary = ImportResult(
        success: true,
        message: 'done',
        imported: 6998,
        errors: 2,
      );
      service.completion.complete(summary);
      expect(await importing, same(summary));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Products screen'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a thrown import closes the progress route without hiding the error',
    (tester) async {
      late BuildContext screen;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              screen = context;
              return const Scaffold(body: Text('Products screen'));
            },
          ),
        ),
      );
      final service = _ImportService();
      final importing = showProductImportProgress(screen, service);
      await tester.pump();
      final assertion = expectLater(importing, throwsStateError);
      service.completion.completeError(StateError('unavailable'));
      await assertion;
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Products screen'), findsOneWidget);
    },
  );
}
