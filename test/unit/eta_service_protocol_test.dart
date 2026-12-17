// بروتوكولُ ETA في الخدمة — الحمولةُ المرسَلةُ فعلاً على السلك، والتوقيعُ
// الإلزاميّ، وقراءةُ الاستجابة، ومقارنةُ الحالة. بخادمٍ وهميّ (`MockClient`)
// يلتقط **جسمَ الطلب نفسَه** — لا الحمولةَ الداخليّةَ.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:picpos_erp/services/e_invoicing/e_invoice_service_wrapper.dart';
import 'package:picpos_erp/services/e_invoicing/eta_canonical_serializer.dart';
import 'package:picpos_erp/services/e_invoicing/eta_decimal.dart';
import 'package:picpos_erp/services/e_invoicing/eta_document_builder.dart';
import 'package:picpos_erp/services/e_invoicing/eta_json.dart';
import 'package:picpos_erp/services/e_invoicing/eta_service.dart';
import 'package:picpos_erp/services/e_invoicing/eta_signer.dart';

import '../helpers/fake_eta_signer.dart';

const _addr = EtaAddress(
  governate: 'Cairo',
  regionCity: 'Nasr City',
  street: '580 Clementina Key',
  buildingNumber: 'Bldg. 0',
);

EtaConfig cfg({
  String version = '1.0',
  bool prod = false,
  String coding = 'EGS',
  String? issuerName = 'Issuer Company',
  EtaAddress? address = _addr,
}) =>
    EtaConfig(
      clientId: 'cid',
      clientSecret: 'secret',
      registrationNumber: '100-200-300',
      activityCode: '4620',
      branchId: '0',
      documentVersion: version,
      codingSystem: coding,
      isProduction: prod,
      issuerName: issuerName,
      issuerAddress: address,
    );

Map<String, dynamic> payload({
  String type = 'invoice',
  String? original,
  String itemType = 'EGS',
  num price = 10.5,
  num qty = 3,
  num discount = 5,
}) =>
    {
      'internalId': 'INV-9',
      'documentType': type,
      'issueDate': '2026-09-01T07:30:00.000Z',
      'seller': {'registrationNumber': '100-200-300', 'activityCode': '4620'},
      'buyer': {'name': 'Receiver', 'taxNumber': '313717919', 'address': 'Dokki'},
      'items': [
        {
          'description': 'صنف',
          'itemType': itemType,
          'itemCode': 'EG-100200300-1',
          'unitType': 'EA',
          'quantity': qty,
          'unitPrice': price,
          'discount': discount,
          'taxType': 'T1',
          'taxSubtype': 'V009',
          'taxRate': 14,
        },
      ],
      'originalInvoiceId': ?original,
    };

class _Gateway {
  final List<http.Request> requests = [];
  Map<String, dynamic> submissionResponse = {
    'submissionUUID': 'SUB-UUID-1',
    'acceptedDocuments': [
      {'uuid': 'DOC-1', 'longId': 'LONG-1', 'internalId': 'INV-9'},
    ],
    'rejectedDocuments': [],
  };
  Map<String, dynamic> detailsResponse = {};

  MockClient get client => MockClient((req) async {
        requests.add(req);
        if (req.url.path.contains('/connect/token')) {
          return http.Response(
              jsonEncode({'access_token': 't', 'expires_in': 3600}), 200);
        }
        if (req.url.path.endsWith('/documentsubmissions')) {
          return http.Response(jsonEncode(submissionResponse), 202,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
        if (req.method == 'GET') {
          return http.Response(jsonEncode(detailsResponse), 200);
        }
        return http.Response('{}', 404);
      });

  List<http.Request> get submissions => requests
      .where((r) => r.url.path.endsWith('/documentsubmissions'))
      .toList();

  Map<String, Object?> sentDocument([int index = 0]) {
    final body = EtaJson.parse(submissions.last.body) as Map<String, Object?>;
    return ((body['documents'] as List)[index] as Map).cast<String, Object?>();
  }
}

String lit(Object? v) => (v as EtaJsonNumber).literal;

void main() {
  group('النسخةُ والتوقيعُ الإلزاميّ', () {
    test('🔴 النسخةُ الافتراضيّةُ في EtaConfig هي 1.0', () {
      expect(
          const EtaConfig(clientId: 'a', clientSecret: 'b', registrationNumber: '1')
              .documentVersion,
          '1.0');
    });

    test('🔴 1.0 بلا مُوقِّع ⇒ signer_not_configured، ولا طلبَ شبكةٍ إطلاقاً', () async {
      final gw = _Gateway();
      final service = EtaService(allowNetwork: true, config: cfg(), httpClient: gw.client);

      final r = await service.submitInvoice(payload());

      expect(r.success, isFalse);
      expect(r.errorCode, kEtaSignerNotConfigured);
      expect(r.errorCode, 'signer_not_configured');
      expect(r.errorMessage, startsWith('signer_not_configured'));
      expect(gw.requests, isEmpty,
          reason: 'لا مصادقةَ ولا إرسال: مستندٌ بلا توقيعٍ لا يخرج من الجهاز');
    });

    test('🔴 مع مُوقِّعٍ: الجسمُ يحمل signatures (I) والموقَّعُ هو التسلسلُ '
        'القانونيُّ للمستند المرسَل نفسِه', () async {
      final gw = _Gateway();
      final signer = FakeEtaSigner();
      final service =
          EtaService(allowNetwork: true, config: cfg(), httpClient: gw.client, signer: signer);

      final r = await service.submitInvoice(payload());
      expect(r.success, isTrue, reason: r.errorMessage);

      final doc = gw.sentDocument();
      final sigs = doc['signatures'] as List;
      expect(sigs, hasLength(1));
      expect((sigs.single as Map)['signatureType'], 'I');
      expect((sigs.single as Map)['value'], isNotEmpty);
      expect(doc['documentTypeVersion'], '1.0');

      // ما وُقِّع = تسلسلُ المستند المرسَل بلا signatures، بالبايت.
      final withoutSig = {...doc}..remove('signatures');
      expect(signer.signed, hasLength(1));
      expect(signer.signed.single,
          orderedEquals(EtaCanonicalSerializer.canonicalBytes(withoutSig)));
      // والتوقيعُ الوهميُّ يحمل هشَّ تلك البايتات.
      final decoded = utf8.decode(base64.decode((sigs.single as Map)['value'] as String));
      expect(decoded,
          'FAKE-CADES-BES:${EtaCanonicalSerializer.sha256Hex(signer.signed.single)}');
    });

    test('فشلُ المُوقِّع ⇒ signing_failed بلا تسريب نصِّ الاستثناء ولا شبكة',
        () async {
      final gw = _Gateway();
      final service = EtaService(allowNetwork: true,
          config: cfg(),
          httpClient: gw.client,
          signer: FakeEtaSigner(failWith: StateError('PIN=1234 wrong')));

      final r = await service.submitInvoice(payload());

      expect(r.success, isFalse);
      expect(r.errorCode, 'signing_failed');
      expect(r.errorMessage, isNot(contains('1234')));
      expect(gw.requests, isEmpty);
    });

    test('0.9 على preprod: بلا توقيعٍ (التحقّقُ منه معطَّلٌ رسمياً) وبنيةٌ واحدة',
        () async {
      final gw = _Gateway();
      final service = EtaService(allowNetwork: true, config: cfg(version: '0.9'), httpClient: gw.client);

      final r = await service.submitInvoice(payload());

      expect(r.success, isTrue, reason: r.errorMessage);
      final doc = gw.sentDocument();
      expect(doc['documentTypeVersion'], '0.9');
      expect(doc.containsKey('signatures'), isFalse);
    });

    test('🔴 0.9 مرفوضةٌ على الإنتاج', () async {
      final gw = _Gateway();
      final service =
          EtaService(allowNetwork: true, config: cfg(version: '0.9', prod: true), httpClient: gw.client);

      final r = await service.submitInvoice(payload());

      expect(r.errorCode, 'document_version_not_allowed_in_production');
      expect(gw.requests, isEmpty);
    });

    test('نسخةٌ غريبةٌ مرفوضة', () async {
      final r = await EtaService(allowNetwork: true,
              config: cfg(version: '2.0'), httpClient: _Gateway().client)
          .submitInvoice(payload());
      expect(r.errorCode, 'document_version_unsupported');
    });
  });

  group('حمولةُ السلك', () {
    Future<Map<String, Object?>> sent(Map<String, dynamic> p, {EtaConfig? c}) async {
      final gw = _Gateway();
      final r = await EtaService(allowNetwork: true,
              config: c ?? cfg(), httpClient: gw.client, signer: FakeEtaSigner())
          .submitInvoice(p);
      expect(r.success, isTrue, reason: r.errorMessage);
      return gw.sentDocument();
    }

    test('🔴 total بعد الضريبة والخصمُ مرّةً واحدة (كودُ اليوم: total=salesTotal)',
        () async {
      final doc = await sent(payload());
      final l = ((doc['invoiceLines'] as List).single as Map);
      // 3 × 10.5 = 31.5 · −5 = 26.5 · ق.م.م 14% = 3.71 · total 30.21
      expect(lit(l['salesTotal']), '31.5');
      expect(lit(l['netTotal']), '26.5');
      expect(lit(l['total']), '30.21');
      expect(lit(l['itemsDiscount']), '0');
      expect(lit((l['discount'] as Map)['amount']), '5');
      expect(lit(doc['totalAmount']), '30.21');
      expect(lit(doc['totalDiscountAmount']), '5');
      expect(lit(doc['totalItemsDiscountAmount']), '0');
    });

    test('المُصدِر كاملاً: الاسمُ والعنوانُ ورقمُ التسجيل بلا شرطاتٍ وbranchID',
        () async {
      final doc = await sent(payload());
      final issuer = doc['issuer'] as Map;
      expect(issuer['id'], '100200300');
      expect(issuer['name'], 'Issuer Company');
      expect((issuer['address'] as Map)['branchID'], '0');
      expect((issuer['address'] as Map)['governate'], 'Cairo');
      expect(doc['documentType'], 'i');
      expect(doc['internalID'], 'INV-9');
      expect(doc['dateTimeIssued'], '2026-09-01T07:30:00Z');
    });

    test('🔴 مُصدِرٌ بلا اسمٍ أو عنوان ⇒ فشلٌ صريحٌ لا مستندٌ فارغ العنوان',
        () async {
      for (final c in [cfg(issuerName: null), cfg(address: null)]) {
        final gw = _Gateway();
        final r = await EtaService(allowNetwork: true, config: c, httpClient: gw.client, signer: FakeEtaSigner())
            .submitInvoice(payload());
        expect(r.success, isFalse);
        expect(r.errorCode, anyOf('issuer_incomplete', 'issuer_address_incomplete'));
        expect(gw.requests, isEmpty);
      }
    });

    test('🔴 itemType GPC مرفوضٌ في الحمولة وفي الإعداد', () async {
      final gw = _Gateway();
      final r1 = await EtaService(allowNetwork: true,
              config: cfg(), httpClient: gw.client, signer: FakeEtaSigner())
          .submitInvoice(payload(itemType: 'GPC'));
      expect(r1.errorCode, 'unsupported_item_type');

      final r2 = await EtaService(allowNetwork: true,
              config: cfg(coding: 'GPC'),
              httpClient: gw.client,
              signer: FakeEtaSigner())
          .submitInvoice(payload());
      expect(r2.errorCode, 'unsupported_item_type');
      expect(gw.requests, isEmpty);

      // GS1 مقبول.
      final doc = await sent(payload(itemType: 'GS1'));
      expect(((doc['invoiceLines'] as List).single as Map)['itemType'], 'GS1');
    });

    test('🔴 الإشعارُ الدائن: documentType=c وreferences بـuuid الأصل', () async {
      final doc = await sent(payload(type: 'credit_note', original: 'ORIG-UUID-1'));
      expect(doc['documentType'], 'c');
      expect(doc['references'], ['ORIG-UUID-1']);
    });

    test('🔴 إشعارٌ دائنٌ بلا مرجعٍ ⇒ references_required ولا إرسال', () async {
      final gw = _Gateway();
      final r = await EtaService(allowNetwork: true,
              config: cfg(), httpClient: gw.client, signer: FakeEtaSigner())
          .submitInvoice(payload(type: 'credit_note'));
      expect(r.errorCode, 'references_required');
      expect(gw.requests, isEmpty);
    });

    test('تصديرٌ وإيصالٌ لا يُرسَلان كفاتورة (كان يُحوَّلان إلى EX وR)', () async {
      for (final t in ['export', 'receipt']) {
        final r = await EtaService(allowNetwork: true,
                config: cfg(), httpClient: _Gateway().client, signer: FakeEtaSigner())
            .submitInvoice(payload(type: t));
        expect(r.errorCode, 'unsupported_document_type', reason: t);
      }
    });

    test('المستلمُ: رقمٌ قوميٌّ 14 خانةً ⇒ P، ورقمُ تسجيلٍ ⇒ B', () async {
      final b = await sent(payload());
      expect((b['receiver'] as Map)['type'], 'B');
      final p = payload();
      (p['buyer'] as Map)['taxNumber'] = '29001011234567';
      expect(((await sent(p))['receiver'] as Map)['type'], 'P');
    });
  });

  group('استجابةُ الإرسال', () {
    Future<EtaSubmissionResult> run(Map<String, dynamic> response) async {
      final gw = _Gateway()..submissionResponse = response;
      return EtaService(allowNetwork: true,
              config: cfg(), httpClient: gw.client, signer: FakeEtaSigner())
          .submitInvoice(payload());
    }

    test('🔴 submissionUUID يُقرأ (الرسميّ)', () async {
      final r = await run({
        'submissionUUID': 'TZRKK8MFZCPSTW9XCYWBMKME10',
        'acceptedDocuments': [
          {'uuid': 'U', 'longId': 'L', 'internalId': 'INV-9'}
        ],
        'rejectedDocuments': [],
      });
      expect(r.submissionId, 'TZRKK8MFZCPSTW9XCYWBMKME10');
      expect(r.acceptedDocuments.single.uuid, 'U');
    });

    test('المفتاحُ القديمُ submissionId يُقبَل للقراءة فقط، وsubmissionUUID يغلبه',
        () async {
      final legacy = await run({
        'submissionId': 'OLD-1',
        'acceptedDocuments': [
          {'uuid': 'U', 'internalId': 'INV-9'}
        ],
      });
      expect(legacy.submissionId, 'OLD-1');
      final both = await run({
        'submissionUUID': 'NEW-1',
        'submissionId': 'OLD-1',
        'acceptedDocuments': [
          {'uuid': 'U', 'internalId': 'INV-9'}
        ],
      });
      expect(both.submissionId, 'NEW-1');
    });

    test('🔴 المرفوضُ بسببه: code/message/target/details', () async {
      final r = await run({
        'submissionUUID': 'S',
        'acceptedDocuments': [],
        'rejectedDocuments': [
          {
            'internalId': 'INV-9',
            'error': {
              'code': 'Standard',
              'message': 'Validation failed',
              'target': 'document',
              'details': [
                {'code': 'CF317', 'message': 'branch required', 'target': 'issuer.address.branchID'},
                {'code': 'CV302', 'message': 'bad unit', 'target': 'unitType'},
              ],
            },
          }
        ],
      });
      expect(r.success, isFalse);
      expect(r.rejectedDocuments.single.internalId, 'INV-9');
      final reason = r.rejectedDocuments.single.errorMessage!;
      expect(reason, contains('Standard: Validation failed (document)'));
      expect(reason, contains('CF317: branch required (issuer.address.branchID)'));
      expect(reason, contains('CV302'));
      expect(r.errorMessage, contains('CF317'),
          reason: 'السببُ يصل المستخدمَ في رسالة الفشل لا يبقى في rawResponse');
    });

    test('سببُ رفضٍ نصيٌّ (شكلٌ قديم) يُقرأ أيضاً', () async {
      final r = await run({
        'rejectedDocuments': [
          {'internalId': 'INV-9', 'error': 'حقلٌ ناقص'}
        ],
      });
      expect(r.errorMessage, contains('حقلٌ ناقص'));
    });

    test('الغلافُ يمرّر السببَ والمعرّفَ للواجهة', () async {
      final gw = _Gateway()
        ..submissionResponse = {
          'submissionUUID': 'WRAP-SUB',
          'acceptedDocuments': [
            {'uuid': 'WRAP-DOC', 'longId': 'WRAP-LONG', 'internalId': 'INV-9'}
          ],
        };
      final wrapper = EInvoiceServiceWrapper()
        ..transmitGate = (() async => true)
        ..configure(
          platform: EInvoicePlatform.eta,
          etaConfig: cfg(),
          httpClient: gw.client,
          etaSigner: FakeEtaSigner(),
        );
      final res = await wrapper
          .submitInvoice(UnifiedInvoice.fromPayload(payload()), system: true);
      expect(res.success, isTrue, reason: res.errorMessage);
      expect(res.submissionId, 'WRAP-SUB');
      expect(res.documentUuid, 'WRAP-DOC');

      final noSigner = EInvoiceServiceWrapper()
        ..transmitGate = (() async => true)
        ..configure(
            platform: EInvoicePlatform.eta,
            etaConfig: cfg(),
            httpClient: _Gateway().client);
      final fail = await noSigner
          .submitInvoice(UnifiedInvoice.fromPayload(payload()), system: true);
      expect(fail.success, isFalse);
      expect(fail.errorMessage, startsWith('signer_not_configured'));
    });
  });

  group('مقارنةُ الحالة بلا حساسيةٍ لحالة الأحرف', () {
    test('etaStatusIs', () {
      expect(etaStatusIs('Valid', 'valid'), isTrue);
      expect(etaStatusIs('valid', 'Valid'), isTrue);
      expect(etaStatusIs(' VALID ', 'valid'), isTrue);
      expect(etaStatusIs('invalid', 'valid'), isFalse);
      expect(etaStatusIs(null, 'valid'), isFalse);
    });

    test('🔴 خطواتُ التحقّق `valid` بالأحرف الصغيرة ليست أخطاءً', () async {
      final gw = _Gateway()
        ..detailsResponse = {
          'status': 'valid',
          'validationResults': {
            'status': 'Valid',
            'validationSteps': [
              {'name': 'Structure', 'status': 'valid'},
              {'name': 'Signature', 'status': 'Valid'},
              {'name': 'Code', 'status': 'invalid', 'error': {'message': 'bad'}},
            ],
          },
        };
      final s = await EtaService(allowNetwork: true, config: cfg(), httpClient: gw.client)
          .checkDocumentStatus('U');
      expect(s.status, 'valid');
      expect(s.validationErrors, hasLength(1));
      expect(s.validationErrors.single['step'], 'Code');
    });

    test('والغلافُ يحكم `valid`/`Valid` سواء', () {
      for (final v in ['valid', 'Valid', 'VALID']) {
        expect(
            UnifiedDocumentStatus(status: v, platform: EInvoicePlatform.eta)
                .isValid,
            isTrue);
      }
    });
  });
}
