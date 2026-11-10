// Catalog revision 3: the sales-return, purchase, purchase-return and
// statement designs. They bind to the (type, category) pair their real print
// path asks for, stay gallery-only, and leave every earlier design's catalog
// entry, install and printing untouched.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/ready_catalog.dart';
import 'package:picpos_erp/data/database/ready_catalog_deployment.dart';
import 'package:picpos_erp/services/printing/template_resolver.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

import '../../tool/ready_templates/catalog.dart' show readyCatalogRevision;
import '../helpers/ready_revisions.dart';

const _newTypes = {
  'sales_return': 8,
  'purchase_invoice': 8,
  'purchase_return': 2,
  'party_statement': 4,
};

Future<String> _disk(String f) =>
    File('assets/invoice_templates/$f').readAsString();

Future<List<ReadyCatalogEntry>> _catalog() async =>
    parseReadyCatalog(await _disk(kReadyCatalogFile));

Future<AppDatabase> _blankDb() async {
  final db = AppDatabase.forTesting();
  await db.customStatement('DELETE FROM template_bindings');
  for (final t in await db.getAllTemplates()) {
    await db.deleteTemplate(t.id);
  }
  await db.setSetting(kReadyTemplatesInstalledKey, '{}');
  await db.importTemplateFromJson(
    jsonEncode({
      'schemaVersion': 2,
      'name': 'مطبخ',
      'type': 'kitchen',
      'templateCategory': 'kitchen',
      'paperWidth': 80,
      'elements': <Object>[],
    }),
  );
  return db;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUp(() async => db = await _blankDb());
  tearDown(() => db.close());

  test('revision 3 adds 22 designs of the four document types', () async {
    final entries = await _catalog();
    expect(readyCatalogRevision, 6);
    final added = [
      for (final e in entries)
        if (e.documentType != 'sales_invoice') e,
    ];
    expect(added, hasLength(22));
    for (final type in _newTypes.entries) {
      expect(
        added.where((e) => e.documentType == type.key),
        hasLength(type.value),
        reason: type.key,
      );
    }
    expect(entries, hasLength(42));
    expect({for (final e in entries) e.id}, hasLength(42));
    // Revision 4 re-issued the modern designs (theme roles); revision 5
    // re-issued every design (empty blocks collapse).
    // re-issued the statements and A4/A5 documents with a payment card
    // (collapse rows, revision 6).
    for (final e in added) {
      expect(e.revision, expectedReadyRevision(e.id), reason: e.id);
    }
  });

  test('every new design binds to the pair its print path asks for', () async {
    for (final e in (await _catalog()).where(
      (e) => e.documentType != 'sales_invoice',
    )) {
      final context = TemplateResolver.documentContexts[e.documentType]!;
      expect(e.type, context.type, reason: '${e.id}: template type');
      expect(e.category, context.category, reason: '${e.id}: category');
      final json = jsonDecode(await _disk(e.file)) as Map<String, dynamic>;
      expect(json['type'], context.type, reason: e.id);
      expect(json['templateCategory'], context.category, reason: e.id);
      expect(
        TemplateResolver.wiredDocumentTypes,
        contains(e.documentType),
        reason: '${e.id}: a design for a document no caller prints',
      );
    }
  });

  test(
    'new designs are gallery-only and earlier entries keep revisions',
    () async {
      final entries = await _catalog();
      for (final e in entries.where((e) => e.documentType != 'sales_invoice')) {
        expect(e.autoInstall, isFalse, reason: e.id);
      }
      // Revision 5 re-issued every design, the A4 / 80 mm classics (revision
      // 1 until then) included: installed copies upgrade through the registry.
      for (final e in entries.where((e) => e.documentType == 'sales_invoice')) {
        expect(e.revision, expectedReadyRevision(e.id), reason: e.id);
      }
      expect(
        entries.where((e) => e.autoInstall).map((e) => e.id),
        unorderedEquals(['ready_a4_sales_classic', 'ready_80mm_sales_classic']),
      );
    },
  );

  test(
    'a boot after the update installs nothing new and changes no install',
    () async {
      final first = await db.deployReadyCatalog(loadAsset: _disk);
      expect(first.installed, hasLength(2));
      final registry = await db.readReadyInstallRegistry();
      final printedBefore = {
        for (final t in await db.getAllTemplates()) t.id: t.name,
      };

      final second = await db.deployReadyCatalog(loadAsset: _disk);

      expect(second.changed, isFalse, reason: second.toString());
      expect(second.failed, isEmpty);
      expect(
        (await db.readReadyInstallRegistry()).keys,
        registry.keys,
        reason: 'no revision-3 design is auto-installed',
      );
      expect({
        for (final t in await db.getAllTemplates()) t.id: t.name,
      }, printedBefore);
    },
  );

  for (final documentType in _newTypes.keys) {
    test(
      '$documentType: install, activate, and the print path finds it',
      () async {
        final entry = (await _catalog()).firstWhere(
          (e) => e.documentType == documentType && e.style == 'classic',
        );
        final context = TemplateResolver.documentContexts[documentType]!;
        expect(
          await TemplatedInvoiceService.hasDefaultTemplate(
            db,
            context.type,
            category: context.category,
            documentType: documentType,
          ),
          isFalse,
          reason: 'nothing prints from a template before activation',
        );

        final id = await db.installReadyDesign(entry, loadAsset: _disk);
        expect(await db.getBindingsForTemplate(id), isEmpty);
        expect((await db.getTemplateById(id))!.isDefault, isFalse);
        await db.activateBinding(
          templateId: id,
          documentType: documentType,
          locale: 'ar',
        );

        expect(
          await TemplatedInvoiceService.hasDefaultTemplate(
            db,
            context.type,
            category: context.category,
            documentType: documentType,
          ),
          isTrue,
        );
        final resolved = await db.resolveTemplateFor(
          documentType: documentType,
          category: context.category,
          paperType: context.type,
          locale: 'ar',
        );
        expect(resolved.templateId, id);
        expect(
          (await db.readReadyInstallRegistry())[entry.id]!.revision,
          expectedReadyRevision(entry.id),
        );
      },
    );
  }

  test(
    'activating a new design never touches the sales-invoice binding',
    () async {
      final entries = await _catalog();
      final sales = entries.firstWhere((e) => e.id == 'ready_a4_sales_classic');
      final salesId = await db.installReadyDesign(sales, loadAsset: _disk);
      await db.activateBinding(
        templateId: salesId,
        documentType: 'sales_invoice',
        locale: 'ar',
      );
      final other = entries.firstWhere(
        (e) => e.documentType == 'sales_return' && e.paper == '80mm',
      );
      final otherId = await db.installReadyDesign(other, loadAsset: _disk);

      final cancelled = await db.activateBinding(
        templateId: otherId,
        documentType: 'sales_return',
        locale: 'ar',
      );

      expect(cancelled, isEmpty);
      expect(
        (await db.getBindingsForTemplate(salesId)).map((b) => b.documentType),
        ['sales_invoice'],
      );
    },
  );
}
