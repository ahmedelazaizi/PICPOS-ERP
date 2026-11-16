import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:picpos_pos/scan/product_scan_feed.dart';
import 'package:picpos_pos/scan/product_scanner_page.dart';
import 'package:picpos_pos/screens/sale_page.dart';

import 'fake_desktop.dart';
import 'support.dart';

/// A camera stand-in: tests push detections into [emit].
class FakeScanFeed implements ProductScanFeed {
  final _codes = StreamController<String>.broadcast();
  @override
  final ValueNotifier<ScanProblem?> problem = ValueNotifier<ScanProblem?>(null);
  @override
  final ValueNotifier<bool> torchOn = ValueNotifier<bool>(false);
  int torchToggles = 0;
  bool disposed = false;

  void emit(String code) => _codes.add(code);

  @override
  Stream<String> get codes => _codes.stream;

  @override
  Future<void> toggleTorch() async {
    torchToggles++;
    torchOn.value = !torchOn.value;
  }

  @override
  Widget buildPreview(BuildContext context) => const ColoredBox(
    color: Color(0xFF101010), // dark-ok: test preview stand-in
    child: SizedBox.expand(),
  );

  @override
  void dispose() {
    disposed = true;
    unawaited(_codes.close());
  }
}

/// One camera detection, delivered and rendered.
Future<void> hit(WidgetTester tester, FakeScanFeed feed, String code) async {
  feed.emit(code);
  await tester.pump();
  await tester.pump();
}

void main() {
  setUpAll(loadTestFonts);

  group('ProductScanSession (no widgets, fake clock)', () {
    late DateTime now;
    late List<String> resolved;
    late ProductScanSession session;
    setUp(() {
      now = DateTime(2026, 11, 8, 12);
      resolved = [];
      session = ProductScanSession(
        now: () => now,
        resolve: (raw) {
          resolved.add(raw);
          return raw == '111'
              ? const ScanOutcome.added('Tea')
              : ScanOutcome.notFound(raw);
        },
      );
    });

    test('a hit is resolved once; the same code within 1.2 s is ignored', () {
      expect(session.offer('111')?.kind, ScanOutcomeKind.added);
      now = now.add(const Duration(milliseconds: 300));
      expect(session.offer('111'), isNull);
      now = now.add(const Duration(milliseconds: 800));
      expect(session.offer('111'), isNull, reason: 'still seeing the same label');
      expect(resolved, ['111']);
      expect(session.added, 1);
    });

    test('the same code again after the window is a new scan', () {
      session.offer('111');
      now = now.add(const Duration(milliseconds: 1300));
      expect(session.offer('111')?.kind, ScanOutcomeKind.added);
      expect(session.added, 2);
    });

    test('another code is never treated as a duplicate', () {
      session.offer('111');
      now = now.add(const Duration(milliseconds: 100));
      expect(session.offer('999')?.kind, ScanOutcomeKind.notFound);
      expect(session.notFound, 1);
      expect(resolved, ['111', '999']);
    });

    test('manual entry is deliberate: repeated codes always count', () {
      session.offer('111', manual: true);
      expect(session.offer('111', manual: true)?.kind, ScanOutcomeKind.added);
      expect(session.added, 2);
    });

    test('blank codes are ignored', () {
      expect(session.offer('  '), isNull);
      expect(resolved, isEmpty);
    });
  });

  test('product formats cover EAN/UPC/Code128/Code39/ITF/QR and no more', () {
    expect(productBarcodeFormats, containsAll([
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code128,
      BarcodeFormat.code39,
      BarcodeFormat.qrCode,
    ]));
    expect(productBarcodeFormats.contains(BarcodeFormat.itf14), isTrue);
    expect(productBarcodeFormats.contains(BarcodeFormat.all), isFalse);
  });

  group('ProductScannerPage', () {
    final haptics = <String>[];
    setUp(() {
      haptics.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'HapticFeedback.vibrate') haptics.add('${call.arguments}');
            return null;
          });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    Future<(FakeScanFeed, ValueNotifier<int>, List<String>)> openScanner(
      WidgetTester tester, {
      Future<bool> Function()? openSettings,
    }) async {
      setSurface(tester, kPhone);
      final feed = FakeScanFeed();
      final count = ValueNotifier<int>(0);
      final adds = <String>[];
      await pumpSale(
        tester,
        () => ProductScannerPage(
          feed: feed,
          cartCount: count,
          openSettings: openSettings ?? () async => true,
          now: tester.binding.clock.now,
          resolve: (raw) {
            if (raw == '111') {
              adds.add(raw);
              count.value++;
              return const ScanOutcome.added('Tea');
            }
            return ScanOutcome.notFound(raw);
          },
        ),
      );
      await tester.pump();
      return (feed, count, adds);
    }

    testWidgets('a hit adds the product, vibrates and flashes the name; the same '
        'code inside 1.2 s adds nothing more', (tester) async {
      final (feed, count, adds) = await openScanner(tester);
      await hit(tester, feed, '111');

      expect(adds, ['111']);
      expect(find.text('Added: Tea'), findsOneWidget);
      expect(find.byKey(const Key('scan.added')), findsOneWidget);
      expect(find.text('In cart: 1'), findsOneWidget, reason: 'mini cart count');
      expect(haptics, ['HapticFeedbackType.mediumImpact']);

      feed.emit('111');
      feed.emit('111');
      await tester.pump(const Duration(milliseconds: 200));
      expect(adds, ['111'], reason: 'duplicate ignored');
      expect(count.value, 1);

      await tester.pump(const Duration(seconds: 2)); // banner fades
      expect(find.byKey(const Key('scan.added')), findsNothing);
      expect(find.byKey(const Key('scan.close')), findsOneWidget, reason: 'stays open');
    });

    testWidgets('an unknown barcode vibrates harder, says so and keeps scanning', (
      tester,
    ) async {
      final (feed, _, adds) = await openScanner(tester);
      await hit(tester, feed, '999');

      expect(find.text('Not found: 999'), findsOneWidget);
      expect(find.byKey(const Key('scan.notFound')), findsOneWidget);
      expect(haptics, ['HapticFeedbackType.heavyImpact']);
      expect(adds, isEmpty);

      await hit(tester, feed, '111');
      expect(adds, ['111'], reason: 'a later hit still works');
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('torch toggle drives the feed', (tester) async {
      final (feed, _, _) = await openScanner(tester);
      expect(find.byIcon(Icons.flash_off), findsOneWidget);
      await tester.tap(find.byKey(const Key('scan.torch')));
      await tester.pump();
      expect(feed.torchToggles, 1);
      expect(find.byIcon(Icons.flash_on), findsOneWidget);
    });

    testWidgets('manual entry works without the camera', (tester) async {
      final (_, count, adds) = await openScanner(tester);
      await tester.enterText(find.byKey(const Key('scan.manual')), '111');
      await tester.tap(find.byKey(const Key('scan.manualAdd')));
      await tester.pump();
      expect(adds, ['111']);
      expect(count.value, 1);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('camera permission denied: explanation, settings button, manual '
        'entry still there', (tester) async {
      var settingsOpened = 0;
      final (feed, _, _) = await openScanner(
        tester,
        openSettings: () async {
          settingsOpened++;
          return true;
        },
      );
      expect(find.byKey(const Key('scan.problem')), findsNothing);
      feed.problem.value = ScanProblem.permissionDenied;
      await tester.pump();

      expect(find.byKey(const Key('scan.problem')), findsOneWidget);
      expect(find.textContaining('Camera access is denied'), findsOneWidget);
      await tester.tap(find.byKey(const Key('scan.openSettings')));
      expect(settingsOpened, 1);
      expect(find.byKey(const Key('scan.manual')), findsOneWidget);
    });

    testWidgets('a missing camera says so without a settings button', (tester) async {
      final (feed, _, _) = await openScanner(tester);
      feed.problem.value = ScanProblem.unavailable;
      await tester.pump();
      expect(find.text('The camera is not available. Type the barcode.'), findsOneWidget);
      expect(find.byKey(const Key('scan.openSettings')), findsNothing);
    });

    testWidgets('the close button returns to the previous screen', (tester) async {
      setSurface(tester, kPhone);
      final feed = FakeScanFeed();
      await pumpSale(
        tester,
        () => Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => ProductScannerPage(
                  feed: feed,
                  cartCount: ValueNotifier(0),
                  resolve: (raw) => ScanOutcome.notFound(raw),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('scan.close')), findsOneWidget);
      await tester.tap(find.byKey(const Key('scan.close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('scan.close')), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });
  });

  group('from the sale page', () {
    testWidgets('the camera button in the search field opens the scanner and every '
        'hit uses the live barcode index and adds to the cart', (tester) async {
      setSurface(tester, kPhone);
      final desktop = FakeDesktop();
      final feeds = <FakeScanFeed>[];
      await pumpSale(
        tester,
        () => SalePage(
          apiOverride: desktop.api(),
          scanFeedFactory: () => FakeScanFeed().also(feeds.add),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('sale.scanCamera')));
      await tester.pumpAndSettle();
      expect(feeds, hasLength(1));
      expect(find.byKey(const Key('scan.close')), findsOneWidget);

      await hit(tester, feeds.single, '222'); // Coffee
      expect(find.text('Added: Coffee'), findsOneWidget);
      expect(find.text('In cart: 1'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1300));
      await hit(tester, feeds.single, '٢٢٢'); // Arabic-Indic digits normalise to the same code
      expect(find.text('In cart: 1'), findsOneWidget, reason: 'same product, qty 2');
      await hit(tester, feeds.single, '000');
      expect(find.text('Not found: 000'), findsOneWidget);

      await tester.tap(find.byKey(const Key('scan.close')));
      await tester.pumpAndSettle();
      expect(feeds.single.disposed, isTrue);
      expect(find.text('1 items — total 100.00'), findsOneWidget, reason: '2 × Coffee');
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('the camera button is disabled until the catalog is loaded', (
      tester,
    ) async {
      setSurface(tester, kPhone);
      final desktop = FakeDesktop()..bootstrapFailures.add(Exception('down'));
      await pumpSale(tester, () => SalePage(apiOverride: desktop.api()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final button = tester.widget<IconButton>(find.byKey(const Key('sale.scanCamera')));
      expect(button.onPressed, isNull);
    });
  });
}

extension<T> on T {
  T also(void Function(T) f) {
    f(this);
    return this;
  }
}
