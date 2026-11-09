// «معرض القوالب الجاهزة»: المرشّحات، التثبيت، التثبيت مع التفعيل، شارة «مُثبّت»،
// ومدخلُ الزرّ في شاشة المكتبة. الخدمةُ مزيَّفةٌ تحفظ ما نُودي عليه؛ والتكاملُ
// مع القاعدة مغطّى في `ready_catalog_deployment_test`.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/ready_gallery_providers.dart';
import 'package:picpos_erp/data/providers/template_library_providers.dart';
import 'package:picpos_erp/domain/models/picpos_template_card.dart';
import 'package:picpos_erp/domain/models/ready_gallery.dart';
import 'package:picpos_erp/presentation/template_library_picpos/screens/template_library_picpos_screen.dart';
import 'package:picpos_erp/presentation/template_library_picpos/widgets/ready_gallery_card.dart';
import 'package:picpos_erp/presentation/template_library_picpos/widgets/ready_gallery_sheet.dart';

class _FakeService implements ReadyGalleryService {
  _FakeService({this.failInstall = false, this.allPapers = false});

  final bool failInstall;

  /// Adds an A5 and a 58 mm design after the A4 and 80 mm ones.
  final bool allPapers;
  final Map<String, int> installed = {'a4_modern': 7};
  final List<String> installCalls = [];
  final List<(int, String)> activateCalls = [];
  int cancelled = 0;

  static const _specs = <(String, String, String, String, String)>[
    ('a4_classic', 'فاتورة كلاسيكي A4', 'A4', 'كلاسيكي', 'sales_invoice'),
    ('a4_modern', 'فاتورة عصري A4', 'A4', 'عصري', 'sales_invoice'),
    ('mm80_classic', 'فاتورة كلاسيكي 80', '80mm', 'كلاسيكي', 'sales_invoice'),
    ('a4_return', 'مرتجع بسيط A4', 'A4', 'بسيط', 'sales_return'),
  ];

  static const _extraSpecs = <(String, String, String, String, String)>[
    ('a5_classic', 'فاتورة كلاسيكي A5', 'A5', 'كلاسيكي', 'sales_invoice'),
    ('mm58_classic', 'فاتورة كلاسيكي 58', '58mm', 'كلاسيكي', 'sales_invoice'),
  ];

  @override
  Future<List<ReadyDesign>> designs({ReadyThemeChoice? choice}) async => [
    for (final s in [..._specs, if (allPapers) ..._extraSpecs])
      ReadyDesign(
        id: s.$1,
        name: s.$2,
        paper: s.$3,
        style: s.$1,
        styleName: s.$4,
        documentType: s.$5,
        thumbnail: TemplateThumbnail.empty,
        installedTemplateId: installed[s.$1],
      ),
  ];

  @override
  Future<int> install(String designId, {ReadyThemeChoice? choice}) async {
    installCalls.add(designId);
    if (failInstall) throw StateError('disk full');
    return installed.putIfAbsent(designId, () => 100 + installed.length);
  }

  @override
  Future<int> activate({
    required int templateId,
    required String documentType,
  }) async {
    activateCalls.add((templateId, documentType));
    return cancelled;
  }
}

Future<void> _pumpSheet(WidgetTester tester, _FakeService service) async {
  tester.view.physicalSize = const Size(1200, 900);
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

Finder _card(String id) => find.byKey(Key('ready-card-$id'));

String _message(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('ready-message'))).data!;

void main() {
  testWidgets('lists every design with its paper and style chips', (
    tester,
  ) async {
    await _pumpSheet(tester, _FakeService());

    expect(find.byType(ReadyGalleryCard), findsNWidgets(4));
    expect(
      tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const Key('ready-paper-mm80_classic')),
              matching: find.byType(Text),
            ),
          )
          .data,
      '80mm',
    );
    expect(
      tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const Key('ready-style-a4_modern')),
              matching: find.byType(Text),
            ),
          )
          .data,
      'عصري',
    );
  });

  testWidgets('paper filter narrows the grid and "all" restores it', (
    tester,
  ) async {
    await _pumpSheet(tester, _FakeService());

    await tester.tap(find.byKey(const Key('ready-filter-paper-80mm')));
    await tester.pumpAndSettle();
    expect(find.byType(ReadyGalleryCard), findsOneWidget);
    expect(_card('mm80_classic'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ready-filter-paper-A4')));
    await tester.pumpAndSettle();
    expect(find.byType(ReadyGalleryCard), findsNWidgets(3));
    expect(_card('mm80_classic'), findsNothing);

    await tester.tap(find.byKey(const Key('ready-filter-paper-all')));
    await tester.pumpAndSettle();
    expect(find.byType(ReadyGalleryCard), findsNWidgets(4));
  });

  testWidgets('paper chips cover A5 and 58mm, largest sheet first', (
    tester,
  ) async {
    await _pumpSheet(tester, _FakeService(allPapers: true));

    final chips = tester
        .widgetList<ChoiceChip>(find.byType(ChoiceChip))
        .take(5)
        .toList();
    expect(chips.map((c) => (c.key as ValueKey<String>).value), [
      'ready-filter-paper-all',
      'ready-filter-paper-A4',
      'ready-filter-paper-A5',
      'ready-filter-paper-80mm',
      'ready-filter-paper-58mm',
    ]);
    expect(chips.map((c) => (c.label as Text).data), [
      'الكل',
      'A4',
      'A5 · نصف صفحة',
      'حراري 80mm',
      'حراري 58mm',
    ]);

    await tester.tap(find.byKey(const Key('ready-filter-paper-A5')));
    await tester.pumpAndSettle();
    expect(find.byType(ReadyGalleryCard), findsOneWidget);
    expect(_card('a5_classic'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ready-filter-paper-58mm')));
    await tester.pumpAndSettle();
    expect(find.byType(ReadyGalleryCard), findsOneWidget);
    expect(_card('mm58_classic'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ready-filter-paper-all')));
    await tester.pumpAndSettle();
    expect(_card('a4_classic'), findsOneWidget);
  });

  testWidgets('document filter combines with the paper filter', (tester) async {
    await _pumpSheet(tester, _FakeService());

    await tester.tap(find.byKey(const Key('ready-filter-doc-sales_return')));
    await tester.pumpAndSettle();
    expect(find.byType(ReadyGalleryCard), findsOneWidget);
    expect(_card('a4_return'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ready-filter-paper-80mm')));
    await tester.pumpAndSettle();
    expect(find.byType(ReadyGalleryCard), findsNothing);
    expect(find.byKey(const Key('ready-message')), findsNothing);
  });

  testWidgets(
    'only the installed design shows the badge and no install buttons',
    (tester) async {
      await _pumpSheet(tester, _FakeService());

      expect(
        find.byKey(const Key('ready-installed-a4_modern')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('ready-installed-a4_classic')), findsNothing);
      expect(find.byKey(const Key('ready-use-a4_modern')), findsNothing);
      expect(
        find.byKey(const Key('ready-use-activate-a4_modern')),
        findsNothing,
      );
      expect(find.byKey(const Key('ready-use-a4_classic')), findsOneWidget);
      expect(
        find.byKey(const Key('ready-use-activate-a4_classic')),
        findsOneWidget,
      );
    },
  );

  testWidgets('«استخدم» installs without activating, then shows the badge', (
    tester,
  ) async {
    final service = _FakeService();
    await _pumpSheet(tester, service);

    await tester.tap(find.byKey(const Key('ready-use-a4_classic')));
    await tester.pumpAndSettle();

    expect(service.installCalls, ['a4_classic']);
    expect(service.activateCalls, isEmpty);
    expect(_message(tester), contains('فاتورة كلاسيكي A4'));
    expect(_message(tester), isNot(contains('فُعّل')));
    expect(find.byKey(const Key('ready-installed-a4_classic')), findsOneWidget);
    expect(find.byKey(const Key('ready-use-a4_classic')), findsNothing);
  });

  testWidgets('«استخدم وفعّل» installs then activates for the document', (
    tester,
  ) async {
    final service = _FakeService()..cancelled = 2;
    await _pumpSheet(tester, service);

    await tester.tap(find.byKey(const Key('ready-use-activate-mm80_classic')));
    await tester.pumpAndSettle();

    expect(service.installCalls, ['mm80_classic']);
    expect(service.activateCalls, [
      (service.installed['mm80_classic']!, 'sales_invoice'),
    ]);
    expect(_message(tester), contains('فُعّل'));
    expect(_message(tester), contains('2'));
    expect(
      find.byKey(const Key('ready-installed-mm80_classic')),
      findsOneWidget,
    );
  });

  testWidgets('an installed design can still be activated', (tester) async {
    final service = _FakeService();
    await _pumpSheet(tester, service);

    await tester.tap(find.byKey(const Key('ready-activate-a4_modern')));
    await tester.pumpAndSettle();

    expect(service.activateCalls, [(7, 'sales_invoice')]);
  });

  testWidgets('an install failure is reported, not swallowed', (tester) async {
    final service = _FakeService(failInstall: true);
    await _pumpSheet(tester, service);

    await tester.tap(find.byKey(const Key('ready-use-a4_classic')));
    await tester.pumpAndSettle();

    expect(_message(tester), contains('disk full'));
    expect(service.activateCalls, isEmpty);
    expect(find.byKey(const Key('ready-installed-a4_classic')), findsNothing);
  });

  testWidgets('the library screen opens the gallery from its header button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          templateCardsProvider.overrideWith((ref) async => <TemplateCard>[]),
          readyGalleryServiceProvider.overrideWithValue(_FakeService()),
        ],
        child: const MaterialApp(
          locale: Locale('ar'),
          home: TemplateLibraryPicposScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ReadyGallerySheet), findsNothing);

    await tester.tap(find.byKey(const Key('library-ready-gallery')));
    await tester.pumpAndSettle();

    expect(find.byType(ReadyGallerySheet), findsOneWidget);
    expect(find.byType(ReadyGalleryCard), findsNWidgets(4));
  });
}
