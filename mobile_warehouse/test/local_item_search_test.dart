import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_warehouse/widgets/item_suggest.dart';

void main() {
  test('RC1 previously loaded warehouse items match Arabic variants/code/barcode instantly offline', () async {
    var offline = false;
    final engine = ItemSuggestEngine(search: (_) async {
      if (offline) throw ApiError.network('offline');
      return const [WhItem(id: 1, code: 'ABC-MIDDLE-X', barcode: '987654321',
        name: 'أَمَانَة هدى ١٢', stock: [])];
    });
    addTearDown(engine.dispose);
    await engine.flush('أمانة');
    expect(engine.items.single.id, 1);
    offline = true;
    for (final query in ['امانه هدي 12', 'middle', '٥٤']) {
      engine.onText(query);
      expect(engine.items.single.id, 1, reason: 'local result appears before debounce/network');
      await engine.flush(query);
      expect(engine.items.single.id, 1);
      expect(engine.fromCache, isTrue);
    }
  });
}
