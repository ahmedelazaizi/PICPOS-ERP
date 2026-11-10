// Purchase invoice / purchase return print paths honour an explicit binding of
// a thermal template (own type + category) instead of throwing
// «نوع القالب المحدد لا يطابق نوع الطباعة»; no binding → unchanged A4.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/invoice_generator.dart';
import 'package:picpos_erp/services/printing/pdf_compute_helper.dart';
import 'package:picpos_erp/services/printing/printing_models.dart' as pm;

import '../helpers/long_invoice_harness.dart' show kSeedDir;
import '../helpers/pdf_probe.dart';
import '../scenarios/scenario_world.dart';

const _rollSeed = 'ready/80mm/ready_80mm_sales_modern.json';
const _a4Seed = 'ready/a4/ready_a4_sales_classic.json';
const _mmToPt = 72 / 25.4;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ScenarioWorld w;
  late AppDatabase db;
  late int rollId;
  late int a4Id;
  final captured = <Uint8List>[];

  Future<int> import(String seed) async =>
      db.importTemplateFromJson(await File('$kSeedDir/$seed').readAsString());

  setUp(() async {
    captured.clear();
    PdfComputeHelper.nativeLayoutOverride = (bytes, _) async {
      captured.add(bytes);
      return true;
    };
    PdfComputeHelper.directPrintOverride = (_, bytes) async {
      captured.add(bytes);
      return true;
    };
    w = await ScenarioWorld.create();
    db = w.db;
    rollId = await import(_rollSeed);
    a4Id = await import(_a4Seed);
    await db.setDefaultTemplate(a4Id);
  });
  tearDown(() async {
    PdfComputeHelper.nativeLayoutOverride = null;
    PdfComputeHelper.directPrintOverride = null;
    await w.dispose();
  });

  Future<bool> printPurchase({required bool isReturn}) =>
      InvoiceGenerator.printPurchaseInvoice(
        invoiceNumber: 'PUR-1',
        date: DateTime(2026, 11, 8),
        supplierName: 'مورد',
        items: [pm.InvoiceItem(name: 'صنف', quantity: 2, price: 10, total: 20)],
        total: 20,
        paid: 20,
        companyName: 'شركة',
        db: db,
        isReturn: isReturn,
      );

  for (final isReturn in [false, true]) {
    final doc = isReturn ? 'purchase_return' : 'purchase_invoice';

    test('$doc with a thermal binding prints the bound 80mm design', () async {
      await db.activateBinding(
        documentType: doc,
        templateId: rollId,
        locale: 'ar',
      );
      expect(await printPurchase(isReturn: isReturn), isTrue);
      expect(
        probePdf(captured.single).pages.first.widthPts,
        lessThan(90 * _mmToPt),
      );
    });

    test('$doc without a binding keeps the A4 template path', () async {
      await db.seedDefaultTemplates();
      expect(await printPurchase(isReturn: isReturn), isTrue);
      expect(
        probePdf(captured.single).pages.first.widthPts,
        closeTo(210 * _mmToPt, 2),
      );
    });
  }
}
