import 'transport.dart';
import 'wh_client.dart';
import 'wh_contracts.dart';

extension WarehouseItemCatalogClient on WarehouseLanClient {
  /// Fetches identity-only pages; existing item lookup still owns live stock.
  Future<List<WhItem>> itemCatalog({String path = WhPaths.items}) async {
    final items = <WhItem>[];
    var after = 0;
    while (true) {
      final response = await transport.send(ApiRequest('GET', path,
        query: {'catalog': '1', 'afterId': '$after'},
        headers: headers.build(credentials)));
      final page = (response.json as Map).cast<String, Object?>();
      items.addAll([for (final row in page['items'] as List)
        WhItem.fromJson((row as Map).cast<String, Object?>())]);
      final next = page['nextAfterId'] as num?;
      if (next == null) return items;
      if (next.toInt() <= after) throw const FormatException('invalid catalog cursor');
      after = next.toInt();
    }
  }
}
