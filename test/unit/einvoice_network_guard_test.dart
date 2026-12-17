import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:picpos_erp/services/e_invoicing/e_invoice_service_wrapper.dart';
import 'package:picpos_erp/services/e_invoicing/eta_service.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara_service.dart';
import 'package:picpos_erp/services/e_invoicing/e_invoice_transmission_blocked.dart';

void main() {
  const secret = 'dummy-secret-never-log';
  const jo = JofotaraConfig(clientId: 'id', clientSecret: secret, registrationNumber: '1');
  const eg = EtaConfig(clientId: 'id', clientSecret: secret, registrationNumber: '1');

  for (final platform in EInvoicePlatform.values) {
    test('$platform blocked gate prevents connection and status requests', () async {
      var requests = 0;
      final wrapper = EInvoiceServiceWrapper();
      wrapper.transmitGate = () async => false;
      wrapper.configure(
          platform: platform,
          etaConfig: platform == EInvoicePlatform.eta ? eg : null,
          jofotaraConfig: platform == EInvoicePlatform.jofotara ? jo : null,
          httpClient: MockClient((request) async {
            requests++;
            return http.Response('{"access_token":"token"}', 200);
          }),
        );
      expect(await wrapper.testConnection(), isFalse);
      final status = await wrapper.checkStatus('document');
      expect(status.status, 'unavailable');
      expect(status.toString(), isNot(contains(secret)));
      expect(requests, 0);
      wrapper.dispose();
    });
  }

  test('direct Jordan access is blocked by default without exposing secret', () async {
    var requests = 0;
    final service = JofotaraService(config: jo, httpClient: MockClient((request) async {
      requests++;
      return http.Response('{"access_token":"token"}', 200);
    }));
    try {
      await service.getAccessToken();
      fail('expected transmission block');
    } on EInvoiceTransmissionBlocked catch (error) {
      expect(error.toString(), isNot(contains(secret)));
    }
    expect(requests, 0);
    service.dispose();
  });

  test('explicit permission allows a mocked Jordan request', () async {
    var requests = 0;
    final service = JofotaraService(config: jo, allowNetwork: true, httpClient: MockClient((request) async {
      requests++;
      return http.Response('{"access_token":"token"}', 200);
    }));
    expect(await service.getAccessToken(), 'token');
    expect(requests, 1);
    service.dispose();
  });
}
