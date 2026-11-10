// Ready-design catalog: install registry, auto-install policy, revision upgrades.
//
// Real in-memory database and the real generated assets; only the revision is
// bumped through a loader wrapper to simulate a future release.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/ready_catalog.dart';
import 'package:picpos_erp/data/database/ready_catalog_deployment.dart';
import 'package:picpos_erp/data/database/ready_template_deployment.dart';
import 'package:picpos_erp/data/providers/ready_gallery_providers.dart';

import '../helpers/ready_revisions.dart';

const _a4 = 'ready_a4_sales_classic';
const _a5 = 'ready_a5_sales_classic';
const _mm80 = 'ready_80mm_sales_classic';
const _mm58 = 'ready_58mm_sales_classic';

Future<String> _disk(String f) =>
    File('assets/invoice_templates/$f').readAsString();

/// A loader publishing [revision] of every design (the shipped catalog is at
/// revision 6 now, so revision 1 is a simulated first release); revisions
/// above 1 also edit the first text element so an in-place replacement is
/// observable.
ReadyAssetLoader _release(int revision) => (file) async {
  final raw = await _disk(file);
  final data = jsonDecode(raw) as Map<String, dynamic>;
  if (file == kReadyCatalogFile) {
    for (final d in data['designs'] as List) {
      (d as Map<String, dynamic>)['revision'] = revision;
    }
  } else if (revision == 1) {
    return raw;
  } else {
    final text = (data['elements'] as List).cast<Map<String, dynamic>>();
    text.firstWhere((e) => e['type'] == 'text')['content'] = 'REV$revision';
  }
  return jsonEncode(data);
};

Future<int> _insert(
  AppDatabase db, {
  required String name,
  required String type,
  required String category,
  required double width,
  bool isDefault = false,
}) => db.importTemplateFromJson(
  jsonEncode({
    'schemaVersion': 2,
    'name': name,
    'type': type,
    'templateCategory': category,
    'paperWidth': width,
    'isDefault': isDefault,
    'elements': <Object>[],
  }),
);

/// A database whose only template belongs to neither design group.
Future<AppDatabase> _baseDb() async {
  final db = AppDatabase.forTesting();
  // Opening already ran the real startup (seeds + catalog deployment): start
  // from a blank library so each test controls what exists.
  await db.customStatement('DELETE FROM template_bindings');
  for (final t in await db.getAllTemplates()) {
    await db.deleteTemplate(t.id);
  }
  await db.setSetting(kReadyTemplatesInstalledKey, '{}');
  await _insert(
    db,
    name: 'مطبخ',
    type: 'kitchen',
    category: 'kitchen',
    width: 80,
  );
  return db;
}

Future<String> _snapshot(AppDatabase db, int id) async {
  final d = (await db.getTemplateWithData(id))!;
  return readyTemplateSnapshotFingerprint(
    d.template,
    d.elements,
    d.tableSettings,
  );
}

Future<List<String>> _contents(AppDatabase db, int id) async => [
  for (final e in await db.getTemplateElements(id)) e.content ?? '',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUp(() async => db = await _baseDb());
  tearDown(() => db.close());

  test('catalog lists exactly the generated designs with unique ids', () async {
    final entries = parseReadyCatalog(await _disk(kReadyCatalogFile));
    final onDisk = [
      for (final dir in ['a4', 'a5', '80mm', '58mm'])
        for (final f in Directory(
          'assets/invoice_templates/ready/$dir',
        ).listSync())
          'ready/$dir/${f.uri.pathSegments.last}',
    ]..sort();
    expect([for (final e in entries) e.file]..sort(), onDisk);
    expect({for (final e in entries) e.id}.length, entries.length);
    for (final e in entries) {
      final json = jsonDecode(await _disk(e.file)) as Map<String, dynamic>;
      expect(json['id'], e.id);
      expect(json['name'], e.name);
      expect(json['type'], e.type);
      expect(json['templateCategory'], e.category);
      expect(json['paperWidth'], e.paperWidth);
    }
  });

  group('auto-install', () {
    test(
      'fresh install adds one default design per paper and records it',
      () async {
        final report = await db.deployReadyCatalog(loadAsset: _disk);

        expect(report.failed, isEmpty);
        // One classic design per auto-installed paper (A4, 80mm), never a
        // second style; A5 and 58mm are gallery-only.
        const classics = [_a4, _mm80];
        expect(report.installed, unorderedEquals(classics));
        final registry = await db.readReadyInstallRegistry();
        expect(registry.keys, unorderedEquals(classics));
        final revisions = {
          for (final e in parseReadyCatalog(await _disk(kReadyCatalogFile)))
            e.id: e.revision,
        };
        for (final entry in registry.entries) {
          final record = entry.value;
          expect(record.revision, revisions[entry.key], reason: entry.key);
          expect(record.fingerprint, await _snapshot(db, record.templateId));
          final t = (await db.getTemplateById(record.templateId))!;
          expect(t.isDefault, isTrue);
          expect(await db.getBindingsForTemplate(t.id), isEmpty);
        }
        expect((await db.getAllTemplates()).length, 3);
      },
    );

    test('A5 and 58mm are never installed automatically', () async {
      final report = await db.deployReadyCatalog(loadAsset: _disk);

      expect(report.installed, unorderedEquals([_a4, _mm80]));
      final entries = parseReadyCatalog(await _disk(kReadyCatalogFile));
      for (final e in entries.where(
        (e) => e.paper == 'A5' || e.paper == '58mm',
      )) {
        expect(e.autoInstall, isFalse, reason: e.id);
      }
      expect(
        (await db.getAllTemplates()).where(
          (t) => t.paperWidth == 148 || t.paperWidth == 58,
        ),
        isEmpty,
      );
    });

    test('a second boot is idempotent', () async {
      await db.deployReadyCatalog(loadAsset: _release(1));
      final again = await db.deployReadyCatalog(loadAsset: _release(1));

      expect(again.changed, isFalse);
      expect((await db.getAllTemplates()).length, 3);
    });

    test(
      'skips a paper that already has an active template, keeps it untouched',
      () async {
        final own = await _insert(
          db,
          name: 'قالبي',
          type: 'a4',
          category: 'invoice',
          width: 210,
          isDefault: true,
        );
        await db.activateBinding(
          templateId: own,
          documentType: 'sales_invoice',
          locale: 'ar',
        );
        final before = await _snapshot(db, own);
        final bindingsBefore = (await db.getAllBindings())
            .map((b) => b.id)
            .toList();

        final report = await db.deployReadyCatalog(loadAsset: _release(1));

        expect(report.installed, [_mm80]);
        expect(await _snapshot(db, own), before);
        expect((await db.getAllBindings()).map((b) => b.id), bindingsBefore);
        expect(
          (await db.getDefaultTemplateByCategory('a4', 'invoice'))!.id,
          own,
        );
      },
    );

    test(
      'skips a document the resolver already answers through a binding',
      () async {
        final other = await _insert(
          db,
          name: 'إيصال A4',
          type: 'a4',
          category: 'receipt',
          width: 210,
        );
        await db.activateBinding(
          templateId: other,
          documentType: 'sales_invoice',
          locale: 'ar',
        );

        final report = await db.deployReadyCatalog(loadAsset: _release(1));

        expect(report.installed, [_mm80]);
      },
    );

    test(
      'a thermal receipt template already serves the 80mm sales document',
      () async {
        await _insert(
          db,
          name: 'الفاتورة الحرارية',
          type: 'thermal',
          category: 'receipt',
          width: 80,
          isDefault: true,
        );

        final report = await db.deployReadyCatalog(loadAsset: _release(1));

        expect(report.installed, [_a4]);
        expect(
          (await db.getDefaultTemplateByCategory('thermal', 'receipt'))!.name,
          'الفاتورة الحرارية',
        );
      },
    );

    test(
      'never takes over an existing default of the same type and category',
      () async {
        final narrow = await _insert(
          db,
          name: 'حراري 58',
          type: 'thermal',
          category: 'invoice',
          width: 58,
          isDefault: true,
        );

        await db.deployReadyCatalog(loadAsset: _release(1));

        final installed = (await db.readReadyInstallRegistry())[_mm80]!;
        expect(
          (await db.getTemplateById(installed.templateId))!.isDefault,
          isFalse,
        );
        expect(
          (await db.getDefaultTemplateByCategory('thermal', 'invoice'))!.id,
          narrow,
        );
      },
    );

    test('an empty database is left to the seeds', () async {
      for (final t in await db.getAllTemplates()) {
        await db.deleteTemplate(t.id);
      }

      final report = await db.deployReadyCatalog(loadAsset: _release(1));

      expect(report.changed, isFalse);
      expect(await db.getAllTemplates(), isEmpty);
    });
  });

  group('revisions', () {
    test(
      'unmodified install is replaced in place, keeping id and bindings',
      () async {
        await db.deployReadyCatalog(loadAsset: _release(1));
        final record = (await db.readReadyInstallRegistry())[_a4]!;
        await db.activateBinding(
          templateId: record.templateId,
          documentType: 'sales_invoice',
          locale: 'ar',
        );
        final count = (await db.getAllTemplates()).length;

        final report = await db.deployReadyCatalog(loadAsset: _release(2));

        expect(report.upgraded, contains('${record.templateId}:$_a4'));
        expect((await db.getAllTemplates()).length, count);
        expect(await _contents(db, record.templateId), contains('REV2'));
        expect((await db.getBindingsForTemplate(record.templateId)).length, 1);
        final next = (await db.readReadyInstallRegistry())[_a4]!;
        expect(next.templateId, record.templateId);
        expect(next.revision, 2);
        expect(next.fingerprint, await _snapshot(db, record.templateId));
        expect(next.fingerprint, isNot(record.fingerprint));
      },
    );

    test(
      'a modified install stays; the new revision is added beside it',
      () async {
        await db.deployReadyCatalog(loadAsset: _release(1));
        final record = (await db.readReadyInstallRegistry())[_a4]!;
        final first = (await db.getTemplateElements(record.templateId)).first;
        await db.updateTemplateElement(
          first.id,
          InvoiceTemplateElementsCompanion(fontSize: Value(first.fontSize + 3)),
        );
        final edited = await _snapshot(db, record.templateId);
        final count = (await db.getAllTemplates()).length;

        final report = await db.deployReadyCatalog(loadAsset: _release(2));

        expect(await _snapshot(db, record.templateId), edited);
        expect(await _contents(db, record.templateId), isNot(contains('REV2')));
        expect((await db.getAllTemplates()).length, count + 1);
        final next = (await db.readReadyInstallRegistry())[_a4]!;
        expect(next.templateId, isNot(record.templateId));
        expect(next.revision, 2);
        final copy = (await db.getTemplateById(next.templateId))!;
        expect(copy.name, endsWith('— إصدار 2'));
        expect(report.copied, [copy.name]);
        expect(await _contents(db, copy.id), contains('REV2'));
        expect(await db.getBindingsForTemplate(copy.id), isEmpty);
      },
    );

    test('a template the user deleted is never resurrected', () async {
      await db.deployReadyCatalog(loadAsset: _release(1));
      final record = (await db.readReadyInstallRegistry())[_a4]!;
      await db.deleteTemplate(record.templateId);
      final count = (await db.getAllTemplates()).length;

      final same = await db.deployReadyCatalog(loadAsset: _release(1));
      final newer = await db.deployReadyCatalog(loadAsset: _release(2));

      expect(same.changed, isFalse);
      // Only the design the user kept moves to revision 2.
      expect(newer.installed, isEmpty);
      expect(newer.copied, isEmpty);
      expect(newer.upgraded, hasLength(1));
      expect(newer.upgraded.single, endsWith(_mm80));
      expect((await db.getAllTemplates()).length, count);
      expect(await db.readyInstalledTemplateIds(), isNot(contains(_a4)));
    });
  });

  group('catalog revisions 2 and 5 (A5 and 58mm; empty blocks)', () {
    /// The first catalog: only the A4 and 80mm designs, at revision 1.
    Future<String> firstCatalog(String file) async {
      final raw = await _disk(file);
      if (file != kReadyCatalogFile) return raw;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      (data['designs'] as List).removeWhere(
        (d) =>
            (d as Map<String, dynamic>)['paper'] != 'A4' &&
            (d)['paper'] != '80mm',
      );
      for (final d in data['designs'] as List) {
        (d as Map<String, dynamic>)['revision'] = 1;
      }
      return jsonEncode(data);
    }

    test(
      'installed A4 and 80mm classics upgrade in place; new papers wait for the gallery',
      () async {
        final first = await db.deployReadyCatalog(loadAsset: firstCatalog);
        expect(first.installed, unorderedEquals([_a4, _mm80]));
        final before = await db.readReadyInstallRegistry();
        final count = (await db.getAllTemplates()).length;

        final next = await db.deployReadyCatalog(loadAsset: _disk);

        // Revision 5 re-issued the classics (empty blocks collapse): they are
        // unmodified installs, so the registry upgrades them where they are.
        expect(next.upgraded, [
          '${before[_a4]!.templateId}:$_a4',
          '${before[_mm80]!.templateId}:$_mm80',
        ]);
        expect(next.copied, isEmpty);
        expect(next.failed, isEmpty);
        // A5 and 58mm are in the catalog but wait for the gallery.
        expect(next.installed, isEmpty);
        expect((await db.getAllTemplates()).length, count);
        final after = await db.readReadyInstallRegistry();
        for (final id in [_a4, _mm80]) {
          expect(after[id]!.templateId, before[id]!.templateId, reason: id);
          expect(after[id]!.revision, expectedReadyRevision(id), reason: id);
          expect(
            after[id]!.fingerprint,
            await _snapshot(db, after[id]!.templateId),
          );
        }
        final catalog = parseReadyCatalog(await _disk(kReadyCatalogFile));
        for (final id in [_a5, _mm58]) {
          final entry = catalog.singleWhere((e) => e.id == id);
          expect(entry.revision, expectedReadyRevision(id));
          final installed = await db.installReadyDesign(
            entry,
            loadAsset: _disk,
          );
          expect(
            (await db.readReadyInstallRegistry())[id]!.revision,
            expectedReadyRevision(id),
          );
          final t = (await db.getTemplateById(installed))!;
          expect(t.isDefault, isFalse, reason: id);
          expect(await db.getBindingsForTemplate(installed), isEmpty);
        }
      },
    );
  });

  group('catalog revision 5 (empty blocks collapse)', () {
    /// The designs as revision 1-4 shipped them: no collapse flags, and the
    /// bordered logo placeholder instead of nothing.
    Future<String> before(String file) async {
      final raw = await _disk(file);
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (file == kReadyCatalogFile) {
        for (final d in data['designs'] as List) {
          (d as Map<String, dynamic>)['revision'] = 4;
        }
        return jsonEncode(data);
      }
      for (final e in (data['elements'] as List).cast<Map<String, dynamic>>()) {
        final styles = jsonDecode(e['extraStyles'] as String) as Map;
        styles
          ..remove('hideWhenEmpty')
          ..remove('group');
        e['extraStyles'] = jsonEncode(styles);
      }
      return jsonEncode(data);
    }

    Future<bool> carriesFlags(AppDatabase db, int templateId) async => [
      for (final e in await db.getTemplateElements(templateId))
        e.extraStyles ?? '',
    ].any((s) => s.contains('hideWhenEmpty'));

    test('an unmodified auto-installed classic is upgraded in place', () async {
      await db.deployReadyCatalog(loadAsset: before);
      final old = await db.readReadyInstallRegistry();
      expect(old.keys, unorderedEquals([_a4, _mm80]));
      for (final id in [_a4, _mm80]) {
        expect(old[id]!.revision, 4);
        expect(await carriesFlags(db, old[id]!.templateId), isFalse);
      }
      final count = (await db.getAllTemplates()).length;

      final report = await db.deployReadyCatalog(loadAsset: _disk);

      expect(report.upgraded, hasLength(2));
      expect(report.copied, isEmpty);
      expect(report.failed, isEmpty);
      expect((await db.getAllTemplates()).length, count);
      final next = await db.readReadyInstallRegistry();
      for (final id in [_a4, _mm80]) {
        expect(next[id]!.templateId, old[id]!.templateId, reason: id);
        expect(next[id]!.revision, expectedReadyRevision(id), reason: id);
        expect(
          next[id]!.fingerprint,
          await _snapshot(db, next[id]!.templateId),
        );
        expect(next[id]!.fingerprint, isNot(old[id]!.fingerprint));
        expect(
          await carriesFlags(db, next[id]!.templateId),
          isTrue,
          reason: id,
        );
      }
    });

    test(
      'an edited classic keeps its edits; the new design is a copy',
      () async {
        await db.deployReadyCatalog(loadAsset: before);
        final record = (await db.readReadyInstallRegistry())[_mm80]!;
        final first = (await db.getTemplateElements(record.templateId)).first;
        await db.updateTemplateElement(
          first.id,
          InvoiceTemplateElementsCompanion(fontSize: Value(first.fontSize + 2)),
        );
        final edited = await _snapshot(db, record.templateId);

        final report = await db.deployReadyCatalog(loadAsset: _disk);

        expect(await _snapshot(db, record.templateId), edited);
        expect(await carriesFlags(db, record.templateId), isFalse);
        expect(report.copied, hasLength(1));
        final next = (await db.readReadyInstallRegistry())[_mm80]!;
        expect(next.templateId, isNot(record.templateId));
        expect(await carriesFlags(db, next.templateId), isTrue);
        // The A4 classic was untouched and moved in place.
        expect(report.upgraded, hasLength(1));
        expect(report.upgraded.single, endsWith(_a4));
      },
    );
  });

  group('catalog revision 6 (payment card and statements collapse)', () {
    /// The catalog as revision 5 shipped it: every design at revision 5, the
    /// A4/A5 payment rows still in the totals panel's `financial` stack.
    Future<String> revision5(String file) async {
      final raw = await _disk(file);
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (file == kReadyCatalogFile) {
        for (final d in data['designs'] as List) {
          (d as Map<String, dynamic>)['revision'] = 5;
        }
        return jsonEncode(data);
      }
      for (final e in (data['elements'] as List).cast<Map<String, dynamic>>()) {
        final styles = jsonDecode(e['extraStyles'] as String) as Map;
        if (styles['stack'] == 'payments') styles['stack'] = 'financial';
        e['extraStyles'] = jsonEncode(styles);
      }
      return jsonEncode(data);
    }

    Future<Set<String>> stacks(AppDatabase db, int templateId) async => {
      for (final e in await db.getTemplateElements(templateId))
        if (e.extraStyles != null)
          (jsonDecode(e.extraStyles!) as Map)['stack'] as String? ?? '',
    };

    test(
      'only the changed A4 classic is upgraded; the 80mm one stays',
      () async {
        await db.deployReadyCatalog(loadAsset: revision5);
        final old = await db.readReadyInstallRegistry();
        expect(old.keys, unorderedEquals([_a4, _mm80]));
        for (final id in [_a4, _mm80]) {
          expect(old[id]!.revision, 5);
        }
        expect(
          await stacks(db, old[_a4]!.templateId),
          isNot(contains('payments')),
        );
        final count = (await db.getAllTemplates()).length;

        final report = await db.deployReadyCatalog(loadAsset: _disk);

        expect(report.upgraded, ['${old[_a4]!.templateId}:$_a4']);
        expect(report.copied, isEmpty);
        expect(report.failed, isEmpty);
        expect((await db.getAllTemplates()).length, count);
        final next = await db.readReadyInstallRegistry();
        expect(next[_a4]!.templateId, old[_a4]!.templateId);
        expect(next[_a4]!.revision, 6);
        expect(next[_a4]!.fingerprint, isNot(old[_a4]!.fingerprint));
        expect(
          next[_a4]!.fingerprint,
          await _snapshot(db, next[_a4]!.templateId),
        );
        expect(await stacks(db, next[_a4]!.templateId), contains('payments'));
        // Nothing changed for the roll: same install, same revision, same rows.
        expect(next[_mm80]!.templateId, old[_mm80]!.templateId);
        expect(next[_mm80]!.revision, 5);
        expect(next[_mm80]!.fingerprint, old[_mm80]!.fingerprint);
      },
    );

    test(
      'an edited A4 classic keeps its edits; the new design is a copy',
      () async {
        await db.deployReadyCatalog(loadAsset: revision5);
        final record = (await db.readReadyInstallRegistry())[_a4]!;
        final first = (await db.getTemplateElements(record.templateId)).first;
        await db.updateTemplateElement(
          first.id,
          InvoiceTemplateElementsCompanion(fontSize: Value(first.fontSize + 2)),
        );
        final edited = await _snapshot(db, record.templateId);

        final report = await db.deployReadyCatalog(loadAsset: _disk);

        expect(await _snapshot(db, record.templateId), edited);
        expect(
          await stacks(db, record.templateId),
          isNot(contains('payments')),
          reason: 'the edited copy is not rewritten',
        );
        expect(report.upgraded, isEmpty);
        expect(report.copied, hasLength(1));
        final next = (await db.readReadyInstallRegistry())[_a4]!;
        expect(next.templateId, isNot(record.templateId));
        expect(next.revision, 6);
        expect(await stacks(db, next.templateId), contains('payments'));
      },
    );
  });
  group('on-demand install', () {
    late ReadyCatalogEntry modern;
    setUp(() async {
      modern = parseReadyCatalog(
        await _disk(kReadyCatalogFile),
      ).singleWhere((e) => e.id == 'ready_a4_sales_modern');
    });

    test('adds an unbound, non-default copy and is idempotent', () async {
      final id = await db.installReadyDesign(modern);
      final again = await db.installReadyDesign(modern);

      expect(again, id);
      final t = (await db.getTemplateById(id))!;
      expect(t.name, modern.name);
      expect(t.isDefault, isFalse);
      expect(await db.getBindingsForTemplate(id), isEmpty);
      expect((await db.readyInstalledTemplateIds())[modern.id], id);
      expect(
        (await db.getAllTemplates()).where((x) => x.name == modern.name),
        hasLength(1),
      );
    });

    test(
      'is not shown installed after deletion and can be installed again',
      () async {
        final id = await db.installReadyDesign(modern);
        await db.deleteTemplate(id);
        expect(
          await db.readyInstalledTemplateIds(),
          isNot(contains(modern.id)),
        );

        final fresh = await db.installReadyDesign(modern);

        expect(fresh, isNot(id));
        expect((await db.readyInstalledTemplateIds())[modern.id], fresh);
      },
    );

    test('gallery service installs, then activates for the document', () async {
      final service = DbReadyGalleryService(db, loadAsset: _disk);
      final before = await service.designs();
      expect(before.where((d) => d.installed), isEmpty);

      final id = await service.install(modern.id);
      final cancelled = await service.activate(
        templateId: id,
        documentType: modern.documentType,
      );

      expect(cancelled, 0);
      final bindings = await db.getBindingsForTemplate(id);
      expect(bindings.map((b) => (b.documentType, b.locale)), [
        ('sales_invoice', 'ar'),
      ]);
      final after = await service.designs();
      expect(
        after.singleWhere((d) => d.id == modern.id).installedTemplateId,
        id,
      );
      expect(after.where((d) => d.installed), hasLength(1));
    });
  });
}
