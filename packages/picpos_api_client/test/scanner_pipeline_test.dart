import 'dart:async';

import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:test/test.dart';

void main() {
  for (final suffix in ['\r', '\n', '\t', '\r\n']) {
    test('fast Arabic digit burst with ${suffix.codeUnits} emits once', () {
      final assembler = BarcodeBurstAssembler();
      final completed = <String>[];
      var timestamp = Duration.zero;
      for (final character in '٠٠١٢٣٤٥٦٧٨٩$suffix'.split('')) {
        completed.addAll(assembler.feed(character, timestamp));
        timestamp += const Duration(milliseconds: 5);
      }
      expect(completed, ['00123456789']);
      expect(assembler.flush(timestamp + const Duration(seconds: 1)), isEmpty);
    });
  }

  test('idle suffix completes a burst, never a slowly typed fragment', () {
    final assembler = BarcodeBurstAssembler();
    var timestamp = Duration.zero;
    for (final character in '1234567890123'.split('')) {
      expect(assembler.feed(character, timestamp), isEmpty);
      timestamp += const Duration(milliseconds: 5);
    }
    expect(assembler.flush(timestamp), isEmpty);
    expect(assembler.flush(timestamp + const Duration(milliseconds: 80)), [
      '1234567890123',
    ]);
    for (final character in '123456'.split('')) {
      timestamp += const Duration(milliseconds: 200);
      expect(assembler.feed(character, timestamp), isEmpty);
    }
    expect(assembler.feed('\n', timestamp), isEmpty);
  });

  test(
    'back-to-back identical scans and gap-separated scans stay distinct',
    () {
      final assembler = BarcodeBurstAssembler();
      expect(assembler.feed('1234\r\n1234\t', Duration.zero), ['1234', '1234']);
      expect(assembler.feed('5678', const Duration(milliseconds: 10)), isEmpty);
      expect(assembler.feed('9012', const Duration(milliseconds: 100)), [
        '5678',
      ]);
      expect(assembler.feed('\n', const Duration(milliseconds: 120)), ['9012']);
    },
  );

  test(
    'ten scans captured in 200ms await a slow lookup in FIFO order',
    () async {
      final queue = SerialScanQueue();
      final lookup = Completer<void>();
      final captured = <int>[];
      final added = <int>[];
      final completions = <Future<void>>[];
      final assembler = BarcodeBurstAssembler();
      for (var scan = 0; scan < 10; scan++) {
        final barcode = '${1000 + scan}';
        final emitted = assembler.feed(
          '$barcode\n',
          Duration(milliseconds: scan * 20),
        );
        expect(emitted, [barcode]);
        captured.add(scan);
        completions.add(
          queue.submit(() async {
            await lookup.future;
            added.add(scan);
          }),
        );
      }
      await Future<void>.delayed(Duration.zero);
      expect(captured, List.generate(10, (i) => i));
      expect(added, isEmpty);
      lookup.complete();
      await Future.wait(completions).timeout(const Duration(seconds: 5));
      expect(added, captured);
    },
  );

  test('a failed scan reports its error without wedging later scans', () async {
    final queue = SerialScanQueue();
    final failed = queue.submit(() => throw StateError('lookup failed'));
    final added = <String>[];
    final next = queue.submit(() => added.add('next'));
    await expectLater(failed, throwsStateError);
    await next;
    expect(added, ['next']);
  });

  test(
    'catalog index refresh removes edited keys and preserves exact zeros',
    () {
      final product = <String, Object?>{'id': 1, 'barcode': '001234'};
      final page = M1PosCatalogPage(
        items: [product],
        page: 0,
        pageSize: 1,
        hasMore: false,
      );
      expect(page.findByBarcode('٠٠١٢٣٤\r')?['id'], 1);
      expect(page.findByBarcode('1234'), isNull);
      product['barcode'] = '009999';
      page.refreshBarcodeIndex();
      expect(page.findByBarcode('001234'), isNull);
      expect(page.findByBarcode('009999')?['id'], 1);
    },
  );

  test('7000 product snapshot resolves 1000 indexed lookups within 50ms', () {
    final index = ProductBarcodeIndex<int>();
    index.refresh(List.generate(7000, (i) => i), (id) => ['${10000000 + id}']);
    // Warm normalization/JIT independently from index construction.
    for (var i = 0; i < 1000; i++) {
      expect(index.lookup('${10000000 + i}'), i);
    }
    final watch = Stopwatch()..start();
    var sum = 0;
    for (var i = 0; i < 1000; i++) {
      sum += index.lookup('${10000000 + i}')!;
    }
    watch.stop();
    expect(sum, 499500);
    expect(index.lookup('absent'), isNull);
    expect(watch.elapsedMilliseconds, lessThan(50));
  });
}
