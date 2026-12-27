// ServerProxy - the raw call behind the table commands (services/tables_net).
part of '../server_proxy.dart';

extension ServerProxyTables on ServerProxy {
  /// One request: the main's status and body, whatever they are.
  ///
  /// Never retried here: a lost connection or a timeout is thrown, because only
  /// the caller knows what the unanswered command means.
  Future<(int, String)> sendTableRequest(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? idempotencyKey,
    String? approvalProof,
    required Duration timeout,
  }) async {
    final url = Uri.parse('$_baseUrl$path');
    final headers = {
      ..._authHeaders,
      'X-Idempotency-Key': ?idempotencyKey,
      'X-Approval-Proof': ?approvalProof,
    };
    final client = TlsTrust.httpClient();
    final response = await (method == 'GET'
            ? client.get(url, headers: headers)
            : client.post(url, headers: headers, body: json.encode(body)))
        .timeout(timeout);
    return (response.statusCode, response.body);
  }
}
