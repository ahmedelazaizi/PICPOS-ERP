// Real PDFs of the A4/A5 payment card (unpaid, cash only, full) and of the four
// statements (empty vs full extras, empty party fields): the card closes up on
// the rows it prints and the statement blocks that have no data are not on the
// paper. `INVOICE_READY_PREVIEWS=1` (tool/ready_templates/preview.dart) also
// writes the PDFs to D:\qa\template-previews\collapse2\ for rasterising.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/printing/party_statement_snapshot.dart';

import '../helpers/arabic_pdf_text.dart';
import '../helpers/pdf_probe.dart';
import '../helpers/ready_document_harness.dart';
import '../helpers/ready_invoice_sample.dart';

const _invoices = [
  'a4/ready_a4_sales_modern',
  'a4/ready_a4_sales_classic',
  'a4/ready_a4_sales_tax',
  'a5/ready_a5_sales_tax',
  'a5/ready_a5_sales_classic',
];

const _statements = [
  'a4/ready_a4_statement_customer_classic',
  'a4/ready_a4_statement_customer_modern',
  'a4/ready_a4_statement_supplier_classic',
  'a4/ready_a4_statement_supplier_modern',
];

String _text(PdfProbe probe) =>
    probe.allTexts.map((t) => deshapeArabic(t.text)).join(' ');

bool _has(String text, String phrase) =>
    deshapeArabic(phrase).split(' ').every(text.contains);

Future<void> _save(String name, Uint8List bytes) async {
  if (Platform.environment['INVOICE_READY_PREVIEWS'] != '1') return;
  final out = Directory(r'D:\qa\template-previews\collapse2')
    ..createSync(recursive: true);
  await File('${out.path}/$name.pdf').writeAsBytes(bytes);
}

PartyStatementSnapshot _statement({
  required bool supplier,
  bool extras = false,
  bool emptyParty = false,
}) {
  final base = sampleStatement(supplier: supplier);
  return PartyStatementSnapshot(
    partyName: emptyParty ? '' : base.partyName,
    partyCode: emptyParty ? '' : base.partyCode,
    partyTaxNumber: emptyParty ? null : '310123456',
    isSupplier: supplier,
    periodFrom: base.periodFrom,
    periodTo: base.periodTo,
    openingBalance: base.openingBalance,
    closingBalance: base.closingBalance,
    totalDebit: base.totalDebit,
    totalCredit: base.totalCredit,
    creditLimit: extras ? 5000 : 0,
    overdueAmount: extras ? 120 : 0,
    outstandingPapers: extras ? 300 : 0,
    ageingBuckets: extras ? const {'0-30': 100, '31-60': 20} : const {},
    lines: base.lines,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  for (final design in _invoices) {
    final id = design.split('/').last;
    final path = 'assets/invoice_templates/ready/$design.json';

    test('$id: the payment card closes up on its rows', () async {
      final unpaid = await renderReadySample(db, path, unpaid: true);
      final cash = await renderReadySample(db, path, cashOnly: true);
      final full = await renderReadySample(db, path);
      await _save('${id}__unpaid', unpaid);
      await _save('${id}__cashonly', cash);
      await _save('${id}__full', full);

      final texts = [
        for (final b in [unpaid, cash, full]) _text(probePdf(b)),
      ];
      for (final t in texts) {
        expect(_has(t, 'تفاصيل الدفع'), isTrue, reason: 'the card title');
        expect(t, contains('110.20'), reason: 'the grand total stays');
      }
      // unpaid: only the remaining row; cash only: no bank row; full: both.
      expect(_has(texts[0], 'نقداً'), isFalse);
      expect(_has(texts[0], 'المتبقي'), isTrue);
      expect(_has(texts[1], 'نقداً'), isTrue);
      expect(_has(texts[1], 'بنك'), isFalse);
      expect(_has(texts[2], 'بنك'), isTrue);
      for (final b in [unpaid, cash, full]) {
        expect(probePdf(b).pageCount, 1);
      }
    });
  }

  for (final design in _statements) {
    final id = design.split('/').last;
    final supplier = id.contains('supplier');
    final path = 'assets/invoice_templates/ready/$design.json';
    final extraWords = supplier ? 'شيكات صادرة' : 'مدة السماح';

    test('$id: empty extras and empty party fields leave no frame', () async {
      final empty = await renderDocument(db, path);
      final extras = await renderDocument(
        db,
        path,
        statementOverride: _statement(supplier: supplier, extras: true),
      );
      final bare = await renderDocument(
        db,
        path,
        statementOverride: _statement(supplier: supplier, emptyParty: true),
      );
      await _save('${id}__empty', empty);
      await _save('${id}__extras', extras);
      await _save('${id}__partyempty', bare);

      expect(_has(_text(probePdf(empty)), extraWords), isFalse);
      expect(_has(_text(probePdf(extras)), extraWords), isTrue);
      final bareText = _text(probePdf(bare));
      expect(bareText, isNot(contains('C-0042')));
      expect(bareText, isNot(contains('S-0007')));
      expect(bareText, contains('DOC-1000'), reason: 'the ledger stays');
      expect(_has(bareText, 'الطرف بالرصيد'), isTrue);
      for (final b in [empty, extras, bare]) {
        expect(probePdf(b).pageCount, 1);
      }
    });
  }
}
