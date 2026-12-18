import 'package:picpos_api_client/picpos_api_client.dart';

/// The transfers list together with who requested each transfer.
///
/// The office sends `createdBy` (user id) on every document, but `WhDoc` does
/// not carry it; this reads the same `GET` once and keeps both, so the page can
/// hide «approve» from the requester (the office refuses `self_approval`).
class TransferList {
  const TransferList(this.docs, this.creators);
  final List<WhDoc> docs;

  /// document global id → user id of the requester (absent when not sent).
  final Map<String, int> creators;

  /// True only when the office said [userId] requested [globalId].
  bool createdBy(String globalId, int? userId) => userId != null && creators[globalId] == userId;
}

Future<TransferList> loadTransfers(WarehouseLanClient client) async {
  final res = await client.transport.send(
    ApiRequest('GET', WhDocPaths.transfers, headers: client.headers.build(client.credentials)),
  );
  final body = res.json;
  // Same contract as `WhOpsClient.transfers`: a non-object answer is an error.
  if (body is! Map) throw const FormatException('response is not an object');
  final raw = body['docs'];
  final docs = <WhDoc>[];
  final creators = <String, int>{};
  for (final item in raw is List ? raw : const []) {
    if (item is! Map) continue;
    final doc = WhDoc.fromJson(item.cast<String, Object?>());
    docs.add(doc);
    final by = item['createdBy'];
    if (by is num) creators[doc.globalId] = by.toInt();
  }
  return TransferList(docs, creators);
}
