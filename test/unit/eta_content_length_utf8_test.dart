import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:picpos_erp/services/e_invoicing/eta_service.dart';

void main() {
  test('ETA submission Content-Length matches Arabic UTF-8 request bytes', () async {
    var checkedSubmission = false;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/connect/token')) {
        return http.Response(
          jsonEncode({'access_token': 'test-token', 'expires_in': 3600}),
          200,
        );
      }
      if (request.url.path.endsWith('/documentsubmissions')) {
        checkedSubmission = true;
        expect(request.body, contains('فاتورة عربية'));
        expect(
          request.headers['content-length'],
          utf8.encode(request.body).length.toString(),
        );
        expect(request.bodyBytes, utf8.encode(request.body));
        return http.Response(
          jsonEncode({'submissionId': 'sub-1', 'acceptedDocuments': []}),
          202,
        );
      }
      return http.Response('{}', 404);
    });
    final service = EtaService(
      config: const EtaConfig(
        clientId: 'client',
        clientSecret: 'secret',
        registrationNumber: '123',
      ),
      httpClient: client,
    );
    addTearDown(service.dispose);

    final result = await service.submitInvoice({
      'internalId': 'INV-1',
      'seller': {'name': 'شركة تجريبية'},
      'items': [
        {'description': 'فاتورة عربية', 'quantity': 1, 'unitPrice': 10},
      ],
    });

    expect(result.success, isTrue);
    expect(checkedSubmission, isTrue);
  });
}
