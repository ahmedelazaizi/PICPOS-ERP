// A5 and 58 mm sales designs with the largest amounts the screen allows
// (999,999.999), a 90-character Arabic name and a long customer name: every
// amount must print whole (never wrapped across lines) inside the paper.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../../tool/ready_templates/generate.dart';
import '../helpers/long_invoice_harness.dart';
import '../helpers/pdf_probe.dart';

const _bigPrice = 999999.999;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  final paths = [
    for (final path in generatedTemplates().keys)
      if (path.contains('/a5/') || path.contains('/58mm/')) path,
  ];
  test('the A5 and 58 mm sets are all covered', () {
    expect(paths, hasLength(10));
  });

  for (final path in paths) {
    final id = path.split('/').last.replaceFirst('.json', '');
    test('$id: 999,999.999 amounts print whole inside the paper', () async {
      final items = [
        {
          'name': '${rowMarker(0)} $kArabic90 ${rowEndMarker(0)}',
          'code': 'C0',
          'quantity': 1.0,
          'price': _bigPrice,
          'discount': 0.0,
          'tax': 0.0,
          'total': _bigPrice,
        },
      ];
      final bytes = await renderSeedInvoice(
        db,
        path.substring('$kSeedDir/'.length),
        items,
        discount: 0.001,
        deliveryFee: 0,
        customer: '$kLongCustomer CUSTEND',
      );
      final probe = probePdf(bytes);
      final runs = probe.allTexts;
      if (Platform.environment['INVOICE_READY_PREVIEWS'] == '1') {
        final directory = Directory(r'D:\qa\template-previews\extreme')
          ..createSync(recursive: true);
        await File('${directory.path}/$id.pdf').writeAsBytes(bytes);
      }

      // Row price/total, subtotal, total (…998), paid/cash/remaining (…999).
      for (final amount in ['999999.999', '999999.998', '499999.999']) {
        expect(
          runs.where((run) => run.text.contains(amount)),
          isNotEmpty,
          reason: '$amount wrapped or missing',
        );
      }
      expect(
        runs.where((run) => run.text.trim() == '999999.998'),
        isNotEmpty,
        reason: 'the grand total must be a run of its own',
      );
      expect(markerCounts(probe), {rowMarker(0): 1, rowEndMarker(0): 1});

      // The long customer name ends above the phone line, never over it.
      final lastNameLine = runs.singleWhere(
        (run) => run.text.contains('CUSTEND'),
      );
      final phone = runs.singleWhere((run) => run.text.contains('6543'));
      expect(
        lastNameLine.y - phone.y,
        greaterThanOrEqualTo(8),
        reason: 'customer name overlaps the phone line',
      );

      final page = probe.pages.first;
      final marginPts = id.contains('_58mm_') ? 2 * 72 / 25.4 : 7 * 72 / 25.4;
      for (final run in runs) {
        expect(
          run.x,
          greaterThanOrEqualTo(marginPts - 1),
          reason: 'clipped at the paper edge: ${run.text}',
        );
        expect(run.x, lessThanOrEqualTo(page.widthPts), reason: run.text);
      }
      if (id.contains('_58mm_')) {
        final body = runs.where((run) => run.size < 8);
        expect(body, isEmpty, reason: '58 mm text must be at least 8 pt');
      }
    });
  }
}
