import 'dart:convert';

import 'package:shelf/shelf.dart';

// Match the existing storage contracts; unbounded fields remain unbounded.
Response? rejectInvalidText(
  Map payload,
  Map<String, int> limits, {
  String prefix = '',
}) {
  for (final entry in limits.entries) {
    final text = payload[entry.key];
    if (text == null) continue;
    final field = '$prefix${entry.key}';
    if (text is! String)
      return _invalid(field, 'invalid_text', 'يجب أن تكون قيمة الحقل نصاً.');
    if (text.length > entry.value) {
      return _invalid(
        field,
        'text_too_long',
        'يجب ألا يتجاوز طول الحقل ${entry.value} حرفاً.',
      );
    }
  }
  return null;
}

Response _invalid(String field, String code, String message) => Response(
  422,
  body: jsonEncode({
    'success': false,
    'code': code,
    'field': field,
    'error': message,
    'message': message,
  }),
  headers: {'Content-Type': 'application/json'},
);

Response? rejectInvalidProductText(Map<String, dynamic> payload) {
  final invalid = rejectInvalidText(payload, const {
    'name': 200,
    'code': 50,
    'barcode': 100,
    'categoryName': 100,
  });
  if (invalid != null) return invalid;
  return _rejectChildren(payload['units'], const {'unitName': 50}, 'units') ??
      _rejectChildren(payload['barcodes'], const {'barcode': 50}, 'barcodes');
}

Response? _rejectChildren(
  Object? children,
  Map<String, int> limits,
  String field,
) {
  if (children is! List) return null;
  for (var index = 0; index < children.length; index++) {
    final child = children[index];
    if (child is! Map) continue;
    final invalid = rejectInvalidText(child, limits, prefix: '$field[$index].');
    if (invalid != null) return invalid;
  }
  return null;
}

Response? rejectInvalidPartyText(Map<String, dynamic> payload) =>
    rejectInvalidText(payload, const {'name': 200});
