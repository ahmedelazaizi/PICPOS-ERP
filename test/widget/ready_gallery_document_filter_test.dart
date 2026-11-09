// The gallery over the REAL catalog (index.json): the document-type filter
// lists the revision-3 types with Arabic labels, narrows the grid to their
// designs, and «استخدم وفعّل» activates for the card's own document type.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/ready_catalog.dart';
import 'package:picpos_erp/data/providers/ready_gallery_providers.dart';
import 'package:picpos_erp/domain/models/picpos_template_card.dart';
import 'package:picpos_erp/domain/models/ready_gallery.dart';
import 'package:picpos_erp/presentation/template_library_picpos/widgets/ready_gallery_card.dart';
import 'package:picpos_erp/presentation/template_library_picpos/widgets/ready_gallery_sheet.dart';

/// Chip order is the document type string order.
const _labels = <String, String>{
  'party_statement': 'كشف حساب',
  'purchase_invoice': 'فاتورة مشتريات',
  'purchase_return': 'مرتجع مشتريات',
  'sales_invoice': 'فاتورة مبيعات',
  'sales_return': 'مرتجع مبيعات',
};

final _entries = parseReadyCatalog(
  File('assets/invoice_templates/ready/index.json').readAsStringSync(),
);

class _CatalogService implements ReadyGalleryService {
  final List<String> installCalls = [];
  final List<(int, String)> activateCalls = [];

  @override
  Future<List<ReadyDesign>> designs({ReadyThemeChoice? choice}) async => [
    for (final e in _entries)
      ReadyDesign(
        id: e.id,
        name: e.name,
        paper: e.paper,
        style: e.style,
        styleName: e.styleName,
        documentType: e.documentType,
        thumbnail: TemplateThumbnail.empty,
      ),
  ];

  @override
  Future<int> install(String designId, {ReadyThemeChoice? choice}) async {
    installCalls.add(designId);
    return 500;
  }

  @override
  Future<int> activate({
    required int templateId,
    required String documentType,
  }) async {
    activateCalls.add((templateId, documentType));
    return 0;
  }
}

Future<void> _pumpSheet(WidgetTester tester, _CatalogService service) async {
  tester.view.physicalSize = const Size(1400, 9000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [readyGalleryServiceProvider.overrideWithValue(service)],
      child: const MaterialApp(
        locale: Locale('ar'),
        home: Scaffold(body: Dialog(child: ReadyGallerySheet())),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pickDocument(WidgetTester tester, String type) async {
  await tester.tap(find.byKey(Key('ready-filter-doc-$type')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the document filter lists every type with its Arabic label', (
    tester,
  ) async {
    await _pumpSheet(tester, _CatalogService());

    for (final type in _labels.entries) {
      final chip = tester.widget<ChoiceChip>(
        find.byKey(Key('ready-filter-doc-${type.key}')),
      );
      expect((chip.label as Text).data, type.value, reason: type.key);
    }
    final order = tester
        .widgetList<ChoiceChip>(
          find.byWidgetPredicate(
            (w) =>
                w is ChoiceChip &&
                w.key.toString().contains('ready-filter-doc-') &&
                !w.key.toString().contains('doc-all'),
          ),
        )
        .map((c) => (c.label as Text).data)
        .toList();
    expect(order, _labels.values.toList());
  });

  testWidgets('each document type shows exactly its catalog designs', (
    tester,
  ) async {
    await _pumpSheet(tester, _CatalogService());

    // The grid builds lazily, so every (document, paper) pair — at most two
    // cards — is checked on its own. The sales set has its own tests.
    for (final type in _labels.keys.where((t) => t != 'sales_invoice')) {
      await _pickDocument(tester, type);
      final ofType = _entries.where((e) => e.documentType == type).toList();
      for (final paper in {for (final e in ofType) e.paper}) {
        await tester.tap(find.byKey(Key('ready-filter-paper-$paper')));
        await tester.pumpAndSettle();
        final expected = ofType.where((e) => e.paper == paper);
        expect(
          find.byType(ReadyGalleryCard),
          findsNWidgets(expected.length),
          reason: '$type / $paper',
        );
        for (final e in expected) {
          expect(find.byKey(Key('ready-card-${e.id}')), findsOneWidget);
        }
      }
      await tester.tap(find.byKey(const Key('ready-filter-paper-all')));
      await tester.pumpAndSettle();
    }
    expect(_entries.length, 42);
  });

  testWidgets('document and paper filters combine for the new types', (
    tester,
  ) async {
    await _pumpSheet(tester, _CatalogService());

    await _pickDocument(tester, 'purchase_invoice');
    await tester.tap(find.byKey(const Key('ready-filter-paper-58mm')));
    await tester.pumpAndSettle();
    expect(find.byType(ReadyGalleryCard), findsNWidgets(2));
    expect(
      find.byKey(const Key('ready-card-ready_58mm_purchase_classic')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('ready-card-ready_58mm_purchase_modern')),
      findsOneWidget,
    );

    await _pickDocument(tester, 'purchase_return');
    expect(
      find.byType(ReadyGalleryCard),
      findsNothing,
      reason: 'no 58mm return',
    );

    await tester.tap(find.byKey(const Key('ready-filter-paper-80mm')));
    await tester.pumpAndSettle();
    expect(find.byType(ReadyGalleryCard), findsOneWidget);
    expect(
      find.byKey(const Key('ready-card-ready_80mm_purchase_return_classic')),
      findsOneWidget,
    );
  });

  testWidgets('«استخدم وفعّل» on a statement activates party_statement', (
    tester,
  ) async {
    final service = _CatalogService();
    await _pumpSheet(tester, service);
    await _pickDocument(tester, 'party_statement');

    await tester.tap(
      find.byKey(
        const Key('ready-use-activate-ready_a4_statement_supplier_modern'),
      ),
    );
    await tester.pumpAndSettle();

    expect(service.installCalls, ['ready_a4_statement_supplier_modern']);
    expect(service.activateCalls, [(500, 'party_statement')]);
  });

  test('the five labels have English translations', () {
    final en =
        jsonDecode(File('assets/i18n/en.json').readAsStringSync()) as Map;
    final ar =
        jsonDecode(File('assets/i18n/catalog_ar.json').readAsStringSync())
            as Map;
    for (final label in _labels.values) {
      expect(en[label], isA<String>(), reason: 'en.json: $label');
      expect(en[label], isNotEmpty);
      expect(ar.containsKey(label), isTrue, reason: 'catalog_ar.json: $label');
    }
  });
}
