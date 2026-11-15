import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:test/test.dart';

typedef P = ({String name, String code, List<String> barcodes});

ProductSearchIndex<P> build(List<P> items) => ProductSearchIndex<P>(
  items,
  name: (p) => p.name,
  code: (p) => p.code,
  barcodes: (p) => p.barcodes,
);

P p(String name, {String code = '', List<String> barcodes = const []}) =>
    (name: name, code: code, barcodes: barcodes);

void main() {
  group('normalizeSearchText', () {
    test('folds tashkeel, hamza, ta marbuta, alef maksura, digits, case', () {
      expect(normalizeSearchText('  أَحْمَد  '), 'احمد');
      expect(normalizeSearchText('إبريق آلة'), 'ابريق اله');
      expect(normalizeSearchText('مدرسة'), 'مدرسه');
      expect(normalizeSearchText('هدى'), 'هدي');
      expect(normalizeSearchText('مـــاء'), 'ماء');
      expect(normalizeSearchText('٠١٢٣٤٥٦٧٨٩'), '0123456789');
      expect(normalizeSearchText('COLA  Zero'), 'cola zero');
    });
  });

  group('search', () {
    final items = [
      p('كولا زيرو 330 مل', code: 'C1', barcodes: ['6001']),
      p('مياه معدنية صغيرة', code: 'W1', barcodes: ['7001234']),
      p('عصير برتقال', code: 'J1', barcodes: ['8001']),
      p('Pepsi Cola', code: 'P1', barcodes: ['9001']),
      p('أرز مصري', code: 'R1', barcodes: ['5551']),
      p('شاي أحمر', code: 'T1'),
    ];
    final index = build(items);

    test('matches Arabic ignoring variants (ة/ه, أ/ا, ى/ي)', () {
      expect(index.search('ارز').single.name, 'أرز مصري');
      expect(index.search('مياه معدنيه').single.code, 'W1');
      expect(index.search('احمر').single.code, 'T1');
    });

    test('Arabic-Indic digits in query match ASCII barcode and name', () {
      expect(index.search('٧٠٠١').single.code, 'W1');
      expect(index.search('٣٣٠').single.code, 'C1');
    });

    test('Latin is case-insensitive', () {
      expect(index.search('PEPSI').single.code, 'P1');
      expect(index.search('cOLa').single.code, 'P1');
    });

    test('multi-word AND matching, any order', () {
      expect(index.search('زيرو كولا').single.code, 'C1');
      expect(index.search('كولا معدنية'), isEmpty);
    });

    test('ranking: exact barcode > name prefix > word prefix > substring', () {
      final r = build([
        p('xxcolaxx', code: 'sub'),
        p('big cola', code: 'word'),
        p('cola big', code: 'prefix'),
        p('other', code: 'barcode', barcodes: ['cola']),
      ]);
      expect(r.search('cola').map((e) => e.code), [
        'barcode',
        'prefix',
        'word',
        'sub',
      ]);
      final hits = r.searchHits('cola');
      expect(hits.first.kind, ProductMatchKind.exactBarcode);
      expect(hits.last.kind, ProductMatchKind.nameSubstring);
    });

    test('barcode prefix and product code match', () {
      expect(index.search('70012').single.code, 'W1');
      expect(index.search('R1').single.code, 'R1');
      expect(index.searchHits('R1').single.kind, ProductMatchKind.exactCode);
    });

    test('RC1 partial product codes and short barcode fragments match locally', () {
      final partial = build([p('أَمَانَة هدى', code: 'ABC-MIDDLE-XYZ', barcodes: ['987654321'])]);
      expect(partial.search('middle').single.code, 'ABC-MIDDLE-XYZ');
      expect(partial.searchHits('middle').single.kind, ProductMatchKind.codeSubstring);
      expect(partial.search('٥٤').single.code, 'ABC-MIDDLE-XYZ');
      expect(partial.search('امانه هدي').single.code, 'ABC-MIDDLE-XYZ');
    });

    test('empty, blank and too-short queries return nothing', () {
      expect(index.search(''), isEmpty);
      expect(index.search('   '), isEmpty);
      expect(index.search('ك'), isEmpty);
      expect(index.search('كو'), isNotEmpty);
    });

    test('unknown text and limit', () {
      expect(index.search('zzzzqq'), isEmpty);
      final many = build([for (var i = 0; i < 50; i++) p('item $i')]);
      expect(many.search('item').length, 8);
      expect(many.search('item', limit: 3).length, 3);
    });

    test('shorter name wins a tie, then catalog order', () {
      final r = build([p('cola large bottle', code: 'a'), p('cola s', code: 'b')]);
      expect(r.search('cola').map((e) => e.code), ['b', 'a']);
    });
  });

  test('7000 products: 100 queries finish in < 200 ms', () {
    // Realistic catalog: names built from a 300-word vocabulary (Arabic and
    // Latin) so queries are as selective as in a real shop.
    final vocab = [
      for (var i = 0; i < 150; i++) 'كلمة${String.fromCharCodes([0x0627 + i % 20, 0x0628 + (i ~/ 20) % 20])}$i',
      for (var i = 0; i < 150; i++) 'word${String.fromCharCodes([97 + i % 26, 97 + (i ~/ 26) % 26])}$i',
    ];
    final products = [
      for (var i = 0; i < 7000; i++)
        p(
          '${vocab[i % 300]} ${vocab[(i * 7 + 3) % 300]} ${vocab[(i * 13 + 5) % 300]} $i',
          code: 'SKU$i',
          barcodes: ['${600000000 + i}'],
        ),
    ];
    final index = build(products);
    final queries = [
      products[10].name.split(' ').first,
      '${vocab[4]} ${vocab[10]}',
      vocab[200].substring(0, 6),
      'sku123',
      '6000012',
      'ك',
    ];
    for (final q in queries) {
      index.search(q); // warm-up (JIT) so the bound measures steady state
    }
    // Best of three rounds: robust against a busy CI machine's scheduling.
    var best = 1 << 30;
    var found = 0;
    for (var round = 0; round < 3; round++) {
      final watch = Stopwatch()..start();
      found = 0;
      for (var i = 0; i < 100; i++) {
        found += index.search(queries[i % queries.length]).length;
      }
      watch.stop();
      if (watch.elapsedMilliseconds < best) best = watch.elapsedMilliseconds;
    }
    expect(found, greaterThan(0));
    expect(best, lessThan(200));
  });
}