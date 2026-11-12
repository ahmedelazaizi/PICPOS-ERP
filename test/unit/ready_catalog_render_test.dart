// Every catalog design goes through the real loader (install → database rows)
// and renders through the printing pipeline; the gallery's in-memory rows are
// the same rows the database would hold.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/ready_catalog.dart';
import 'package:picpos_erp/data/database/ready_catalog_deployment.dart';
import 'package:picpos_erp/data/database/ready_design_rows.dart';
import 'package:picpos_erp/data/database/ready_template_deployment.dart';
import 'package:picpos_erp/data/providers/template_library_providers.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

import '../../tool/ready_templates/catalog.dart' show readyCatalogRevision;
import '../helpers/ready_revisions.dart';
import '../helpers/arabic_pdf_text.dart';
import '../helpers/pdf_probe.dart';

Future<String> _disk(String f) =>
    File('assets/invoice_templates/$f').readAsString();

Future<List<ReadyCatalogEntry>> _catalog() async =>
    parseReadyCatalog(await _disk(kReadyCatalogFile));

/// The sales-invoice designs (revisions 1 and 2); the other document types are
/// covered by ready_documents_render_test and ready_catalog_revision3_test.
Future<List<ReadyCatalogEntry>> _salesCatalog() async => [
  for (final e in await _catalog())
    if (e.documentType == 'sales_invoice') e,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  test(
    'catalog has the twenty sales designs: five styles on four papers',
    () async {
      final entries = await _salesCatalog();

      expect(entries, hasLength(20));
      expect({for (final e in entries) e.paper}, {'A4', 'A5', '80mm', '58mm'});
      for (final paper in ['A4', 'A5', '80mm', '58mm']) {
        expect(
          entries.where((e) => e.paper == paper).map((e) => e.style).toSet(),
          {'classic', 'modern', 'minimal', 'tax', 'compact'},
          reason: paper,
        );
      }
      // One classic design per auto-installed paper; A5 and 58mm are gallery-only.
      final auto = entries.where((e) => e.autoInstall).toList();
      expect(auto.map((e) => e.style).toSet(), {'classic'});
      expect(auto.map((e) => e.paper), unorderedEquals(['A4', '80mm']));
    },
  );

  test('every changed design carries the new catalog revision', () async {
    final entries = await _catalog();

    for (final e in entries) {
      // Revision 5 re-issued every design (empty-block flags); revision 6
      // only the A4/A5 designs whose payment card / statement layout changed.
      expect(
        e.revision,
        expectedReadyRevision(e.id),
        reason: '${e.id}: a changed design gets the new revision',
      );
    }
    // Revision 7: the four tax designs (tax summary slot per rate).
    expect(entries.where((e) => e.revision == 7), hasLength(4));
    expect(entries.where((e) => e.revision == 6), hasLength(20));
    expect(entries.where((e) => e.revision == 5), hasLength(18));
    expect(
      entries.map((e) => e.revision).reduce(math.max),
      readyCatalogRevision,
    );
  });

  test(
    'every design installs, matches its in-memory rows, and renders',
    () async {
      for (final entry in await _catalog()) {
        final id = await db.installReadyDesign(entry, loadAsset: _disk);
        final stored = (await db.getTemplateWithData(id))!;
        expect(stored.template.name, entry.name, reason: entry.id);
        expect(stored.template.layoutVersion, 2, reason: entry.id);
        expect(stored.elements, isNotEmpty, reason: entry.id);

        // The gallery thumbnail rows are the stored rows.
        final rows = readyDesignRows(await _disk(entry.file));
        expect(
          readyTemplateSnapshotFingerprint(
            rows.template,
            rows.elements,
            rows.tableSettings,
          ),
          readyTemplateSnapshotFingerprint(
            stored.template,
            stored.elements,
            stored.tableSettings,
          ),
          reason: '${entry.id}: in-memory rows diverge from the importer',
        );
        expect(
          buildTemplateThumbnail(
            rows.template,
            rows.elements,
            rows.tableSettings,
          ).ops,
          isNotEmpty,
          reason: '${entry.id}: thumbnail is empty',
        );

        if (entry.documentType != 'sales_invoice') continue;
        await db.setDefaultTemplate(id);
        final printed = await TemplatedInvoiceService.printWithTemplate(
          db: db,
          debugBuildOnly: true,
          type: stored.template.type,
          category: stored.template.templateCategory,
          invoiceNumber: 'INV-2026-001',
          date: DateTime(2026, 11, 8, 14, 30),
          customerName: 'شركة النور للتجارة',
          customerPhone: '0791234567',
          customerAddress: 'عمّان',
          companyName: 'متجر الأمل للتجارة',
          companyAddress: 'عمّان',
          companyPhone: '065123456',
          companyTaxId: '987654321',
          items: [
            for (final n in ['قهوة عربية', 'تمر فاخر'])
              {
                'name': n,
                'code': 'P-1',
                'unit': 'علبة',
                'quantity': 2.0,
                'price': 10.0,
                'discount': 0.0,
                'tax': 3.2,
                'total': 23.2,
              },
          ],
          subtotal: 40,
          discount: 0,
          tax: 6.4,
          deliveryFee: 0,
          total: 46.4,
          paid: 46.4,
          cashierName: 'أحمد',
          salesType: 'default',
          paymentMethod: 'cash',
        );
        final probe = probePdf(printed.bytes);
        final text = probe.allTexts.map((t) => deshapeArabic(t.text)).join(' ');
        expect(probe.pageCount, 1, reason: entry.id);
        expect(text, contains('INV-2026-001'), reason: entry.id);
        expect(
          text,
          contains('46.40'),
          reason: '${entry.id}: total not printed',
        );
      }
    },
  );
}
