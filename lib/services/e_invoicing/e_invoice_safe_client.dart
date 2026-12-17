import 'dart:convert';

import 'package:http/http.dart' as http;

/// Keeps credentials and untrusted transport errors out of service results.
class EInvoiceSafeClient extends http.BaseClient {
  EInvoiceSafeClient(this._inner, this._secret);

  final http.Client _inner;
  final String _secret;

  String _sanitize(String text) {
    var safe = text.replaceAll(RegExp('secret-key', caseSensitive: false), '[redacted]');
    if (_secret.isNotEmpty) {
      safe = safe.replaceAll(_secret, '[redacted]');
      final escaped = jsonEncode(_secret);
      safe = safe.replaceAll(escaped.substring(1, escaped.length - 1), '[redacted]');
    }
    return safe;
  }

  Future<http.Response> _response(Future<http.Response> Function() send) async {
    try {
      final response = await send();
      final text = utf8.decode(response.bodyBytes, allowMalformed: true);
      final safeText = _sanitize(text);
      if (safeText == text) return response;
      return http.Response.bytes(utf8.encode(safeText), response.statusCode,
          headers: response.headers, request: response.request,
          isRedirect: response.isRedirect, persistentConnection: response.persistentConnection,
          reasonPhrase: response.reasonPhrase == null ? null : _sanitize(response.reasonPhrase!));
    } catch (error) {
      throw EInvoiceNetworkException(error.runtimeType.toString());
    }
  }

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) =>
      _response(() => _inner.get(url, headers: headers));

  @override
  Future<http.Response> post(Uri url, {Map<String, String>? headers, Object? body, Encoding? encoding}) =>
      _response(() => _inner.post(url, headers: headers, body: body, encoding: encoding));

  @override
  Future<http.Response> put(Uri url, {Map<String, String>? headers, Object? body, Encoding? encoding}) =>
      _response(() => _inner.put(url, headers: headers, body: body, encoding: encoding));

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final http.StreamedResponse response;
    try {
      response = await _inner.send(request);
    } catch (error) {
      throw EInvoiceNetworkException('transport ${error.runtimeType}');
    }
    try {
      final bytes = await response.stream.toBytes();
      final text = utf8.decode(bytes, allowMalformed: true);
      final sanitized = _sanitize(text);
      final safeBytes = sanitized == text ? bytes : utf8.encode(sanitized);
      return http.StreamedResponse(
        http.ByteStream.fromBytes(safeBytes),
        response.statusCode,
        contentLength: safeBytes.length,
        request: response.request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
        reasonPhrase: response.reasonPhrase == null ? null : _sanitize(response.reasonPhrase!),
      );
    } catch (error) {
      throw EInvoiceNetworkException(error.runtimeType.toString());
    }
  }

  @override
  void close() => _inner.close();
}

class EInvoiceNetworkException implements Exception {
  const EInvoiceNetworkException(this.kind);

  final String kind;

  @override
  String toString() => 'EInvoiceNetworkException: $kind';
}
