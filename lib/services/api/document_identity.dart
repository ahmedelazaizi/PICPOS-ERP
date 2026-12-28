// Which row of the main a device's write names (PO-1).
//
// A device numbers its own documents: a row it created offline keeps its local
// id for good (`remote_id_mappings`), so that number can be nobody's on the
// main, or another document's. The global id is the only name both share.
import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:shelf/shelf.dart';

import '../../data/database/database.dart';
import '../id_namespace_service.dart';

const String kDocumentNotFoundCode = 'document_not_found';

/// The main's id of the document of [table] a request names, or `null`.
///
/// * With a [globalId]: that document or none. The number in the path is never
///   tried instead.
/// * Without one (a device not updated yet): the number, unless it is from the
///   range devices number their own rows in ([IdNamespaceService.clientIdFloor]).
Future<int?> resolveDocumentId(
    AppDatabase db, String table, String pathId, Object? globalId) async {
  if (hasGlobalId(globalId)) {
    final row = await db.customSelect(
      'SELECT id FROM $table WHERE global_id = ? LIMIT 1',
      variables: [Variable<String>((globalId! as String).trim())],
    ).getSingleOrNull();
    return row?.read<int>('id');
  }
  final number = int.tryParse(pathId);
  if (number == null || number >= IdNamespaceService.clientIdFloor) return null;
  final row = await db.customSelect(
    'SELECT id FROM $table WHERE id = ? LIMIT 1',
    variables: [Variable<int>(number)],
  ).getSingleOrNull();
  return row?.read<int>('id');
}

bool hasGlobalId(Object? globalId) =>
    globalId is String && globalId.trim().isNotEmpty;

/// The JSON body of a request that may have none (a DELETE of an old device).
Future<Map<String, dynamic>> optionalJsonBody(Request request) async {
  final raw = await request.readAsString();
  if (raw.trim().isEmpty) return const {};
  return json.decode(raw) as Map<String, dynamic>;
}

/// 404 with a reason the operator can read.
Response documentNotFound(String message) => Response(404,
    body: json.encode({
      'success': false,
      'error': message,
      'code': kDocumentNotFoundCode,
    }),
    headers: const {'Content-Type': 'application/json'});
