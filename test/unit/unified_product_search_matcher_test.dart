import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

class _Item {
  const _Item(this.name, this.barcode);
  final String name, barcode;
}

ProductSearchIndex<_Item> _idx(List<_Item> l) => ProductSearchIndex<_Item>(l,
    name: (p) => p.name, barcodes: (p) => [p.barcode]);

void main() {
  test('Arabic normalisation: tashkeel, hamza, ta marbuta, alef maqsura, digits',
      () {
    expect(normalizeSearchText('أَرُزّ'), normalizeSearchText('ارز'));
    expect(normalizeSearchText('إِبْرَة'), 'ابره');
    expect(normalizeSearchText('مَدرسة'), normalizeSearchText('مدرسه'));
    expect(normalizeSearchText('عيسى'), 'عيسي');
    expect(normalizeSearchText('٠١٢٣'), '0123');
  });

  test('ranking: exact barcode > barcode prefix > name prefix > substring', () {
    final idx = _idx(const [
      _Item('حليب نادك', '9990'),
      _Item('سكر', '123456'),
      _Item('شاي 123', '777'),
      _Item('123 حلوى', '888'),
    ]);
    final hits = idx.searchHits('123456');
    expect(hits.first.kind, ProductMatchKind.exactBarcode);
    final byPrefix = idx.searchHits('1234');
    expect(byPrefix.first.product.name, 'سكر');
  });

  test('multi-word AND matching', () {
    final idx = _idx(const [
      _Item('لبن كامل الدسم', '1'),
      _Item('لبن خالي الدسم', '2'),
      _Item('أرز', '3'),
    ]);
    expect(idx.search('لبن كامل').map((p) => p.barcode), ['1']);
    expect(idx.search('لبن الدسم').length, 2);
    expect(idx.search('لبن ارز'), isEmpty);
  });

  test('7000 products: build + query stay fast', () {
    final items = [
      for (var i = 0; i < 7000; i++)
        _Item('صنف رقم $i نوع ${i % 37}', '${6220000000000 + i}'),
    ];
    final sw = Stopwatch()..start();
    final idx = _idx(items);
    final build = sw.elapsedMilliseconds;
    sw.reset();
    for (var i = 0; i < 50; i++) {
      idx.search('صنف نوع ${i % 37}');
      idx.search('${6220000000000 + i * 100}');
    }
    final perQuery = sw.elapsedMilliseconds / 100;
    expect(idx.length, 7000);
    expect(build, lessThan(5000));
    expect(perQuery, lessThan(50));
  });
}

