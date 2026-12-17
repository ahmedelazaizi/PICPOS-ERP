import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:picpos_erp/services/e_invoicing/eta_document_builder.dart' show EtaAddress;
import 'package:picpos_erp/services/e_invoicing/e_invoice_service_wrapper.dart';
import 'package:picpos_erp/services/e_invoicing/eta_service.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara_service.dart';

const secret = 'example-private-credential';
const echoed = 'Secret-Key: $secret';
const jo = JofotaraConfig(clientId: 'id', clientSecret: secret, registrationNumber: '1');
const eg = EtaConfig(clientId: 'id', clientSecret: secret, registrationNumber: '1');

void expectSafe(Object? text) {
  expect('$text', isNot(contains(secret)));
  expect('$text'.toLowerCase(), isNot(contains('secret-key')));
}

void main() {
  for (final egypt in [false, true]) {
    for (final throws in [false, true]) {
      test('${egypt ? 'ETA' : 'Jordan'} auth ${throws ? 'exception' : 'failure body'} is safe', () async {
        final messages = <String>[];
        final previous = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) => messages.add(message ?? '');
        final client = MockClient((request) async {
          if (throws) throw StateError(echoed);
          return http.Response(echoed, 403);
        });
        try {
          final Future<String> Function() authenticate;
          if (egypt) {
            final service = EtaService(config: eg, httpClient: client, allowNetwork: true);
            authenticate = service.getAccessToken;
            addTearDown(service.dispose);
          } else {
            final service = JofotaraService(config: jo, httpClient: client, allowNetwork: true);
            authenticate = service.getAccessToken;
            addTearDown(service.dispose);
          }
          Object? caught;
          try {
            await authenticate();
          } catch (error) {
            caught = error;
          }
          expect(caught, isNotNull);
          expectSafe(caught);
          expectSafe(messages.join('\n'));
        } finally {
          debugPrint = previous;
        }
      });
    }
  }

  test('Jordan response and status errors do not expose credentials', () async {
    final service = JofotaraService(config: jo, allowNetwork: true,
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/auth/token')) {
          return http.Response('{"access_token":"token"}', 200);
        }
        return http.Response(jsonEncode({'error': echoed}), 400);
      }));
    addTearDown(service.dispose);
    final result = await service.submitInvoice({});
    expect(result.success, isFalse);
    expectSafe(result.errorMessage);
    expectSafe(result.rawResponse);
    Object? caught;
    try {
      await service.checkInvoiceStatus('id');
    } catch (error) {
      caught = error;
    }
    expect(caught, isNotNull);
    expectSafe(caught);
  });

  test('ETA rejected response is safe through the wrapper', () async {
    const config = EtaConfig(
      clientId: 'id', clientSecret: secret, registrationNumber: '123',
      documentVersion: '0.9', activityCode: '4620', branchId: '0',
      issuerName: 'Issuer',
      issuerAddress: EtaAddress(governate: 'Cairo', regionCity: 'Cairo', street: 'S', buildingNumber: '1'),
    );
    final wrapper = EInvoiceServiceWrapper();
    wrapper.transmitGate = () async => true;
    wrapper.configure(platform: EInvoicePlatform.eta, etaConfig: config,
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/connect/token')) {
          return http.Response('{"access_token":"token"}', 200);
        }
        return http.Response(jsonEncode({'error': echoed}), 400);
      }));
    addTearDown(wrapper.dispose);
    final result = await wrapper.submitInvoice(UnifiedInvoice.fromPayload({
      'internalId': 'INV-1', 'issueDate': '2026-09-01T07:30:00Z',
      'seller': {'registrationNumber': '123'},
      'items': [{'description': 'Item', 'itemCode': 'EG-123-1', 'quantity': 1, 'unitPrice': 10}],
    }), system: true);
    expect(result.success, isFalse);
    expect(result.errorMessage, contains('400'));
    expectSafe(result.errorMessage);
    expectSafe(result.rawResponse);
  });
}
