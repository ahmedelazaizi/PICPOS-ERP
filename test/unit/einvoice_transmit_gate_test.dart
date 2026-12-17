// المُرسِلُ التلقائيّ والغلافُ لا يُخرجان طلباً من الجهاز ما دام المفتاحُ الرئيسيّ
// لا يسمح — أيّاً كان المنادي (خُطّافُ البيع، العاملُ، زرٌّ يدويّ).
//
// مرساةٌ مقابلة: بالسماح يخرج الطلبُ فعلاً (وإلّا كان الاختبارُ يمرّ على بوّابةٍ
// معطوبة لسببٍ آخر).
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/drift_e_invoice_repository.dart';
import 'package:picpos_erp/services/e_invoicing/e_invoice_auto_submitter.dart';
import 'package:picpos_erp/services/e_invoicing/e_invoice_service_wrapper.dart';
import 'package:picpos_erp/services/e_invoicing/eta_document_builder.dart'
    show EtaAddress;
import 'package:picpos_erp/services/e_invoicing/eta_service.dart';
import 'package:picpos_erp/services/secure_storage_service.dart';

import '../helpers/fake_eta_signer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  late AppDatabase db;
  late int whId;
  late List<String> hits;
  late EInvoiceServiceWrapper wrapper;
  late DriftEInvoiceRepository repo;

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureChannel, (call) async {
      if (call.method == 'readAll') return <String, String>{};
      return null;
    });
    hits = [];
    db = AppDatabase.forTesting();
    await db.saveEInvoiceConfig(
      platform: 'eta',
      clientId: 'cid',
      clientSecret: 'secret',
      registrationNumber: '100-200-300',
      isEnabled: true,
    );
    final branchId = await db.into(db.branches).insert(
        BranchesCompanion.insert(name: 'ف', globalId: const Value('br-tg')));
    whId = await db.into(db.warehouses).insert(WarehousesCompanion.insert(
        name: 'م', branchId: Value(branchId), globalId: const Value('wh-tg')));
    repo = DriftEInvoiceRepository(db, SecureStorageService());
    wrapper = EInvoiceServiceWrapper()
      ..configure(
        platform: EInvoicePlatform.eta,
        // تعديل (الدفعة أ): مُصدِرٌ كاملٌ ومُوقِّعٌ وهميٌّ — مستندُ v1.0 لا يُبنى
        // ولا يُرسَل بدونهما، والمقصودُ هنا حكمُ المفتاح لا بناءُ الحمولة.
        etaConfig: const EtaConfig(
          clientId: 'cid',
          clientSecret: 'secret',
          registrationNumber: '100-200-300',
          activityCode: '4620',
          branchId: '0',
          issuerName: 'شركة',
          issuerAddress: EtaAddress(
              governate: 'Cairo',
              regionCity: 'Nasr City',
              street: 'S',
              buildingNumber: '1'),
        ),
        etaSigner: FakeEtaSigner(),
        httpClient: MockClient((req) async {
          hits.add(req.url.path);
          if (req.url.path.contains('/connect/token')) {
            return http.Response(
                jsonEncode({'access_token': 't', 'expires_in': 3600}), 200);
          }
          return http.Response(
              jsonEncode({
                'submissionId': 'S',
                'acceptedDocuments': [
                  {'uuid': 'U', 'longId': 'L', 'internalId': 'INV-TG'}
                ],
                'rejectedDocuments': [],
              }),
              202);
        }),
      );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureChannel, null);
    await db.close();
  });

  Future<int> seedSale() async {
    final productId = await db.into(db.products).insert(
        ProductsCompanion.insert(
            code: 'P-TG', name: 'صنف', taxRate: const Value(14)));
    final saleId = await db.into(db.salesInvoices).insert(
        SalesInvoicesCompanion.insert(
      invoiceNumber: 'INV-TG',
      warehouseId: whId,
      userId: 1,
      invoiceDate: DateTime(2026, 12, 1),
      subtotal: const Value(100),
      tax: const Value(14),
      total: const Value(114),
    ));
    await db.into(db.salesInvoiceItems).insert(SalesInvoiceItemsCompanion.insert(
          invoiceId: saleId,
          productId: productId,
          quantity: 1,
          unitPrice: 100,
          total: 100,
          taxRate: const Value(14),
          taxAmount: const Value(14),
        ));
    return saleId;
  }

  EInvoiceAutoSubmitter submitter(bool allow) => EInvoiceAutoSubmitter(
      repo: repo, wrapper: wrapper, canTransmit: () async => allow);

  test('مرساة: بالسماح يخرج الطلبُ ويُكتب صفُّ التقديم', () async {
    wrapper.transmitGate = () async => true;
    final saleId = await seedSale();

    expect(await submitter(true).isEnabled, isTrue);
    await submitter(true).submitSaleInvoice(saleId);

    expect(hits.any((p) => p.contains('documentsubmissions')), isTrue);
    expect(await db.getSubmissionBySaleId(saleId), isNotNull);
  });

  test('🔴 المفتاحُ لا يسمح ⇒ لا صفَّ ولا طلبَ شبكة', () async {
    final saleId = await seedSale();

    expect(await submitter(false).isEnabled, isFalse);
    await submitter(false).submitSaleInvoice(saleId);
    await submitter(false).submitCreditNote(saleId);

    expect(hits, isEmpty, reason: 'لا طلبَ يخرج من الجهاز');
    expect(await db.select(db.eInvoiceSubmissions).get(), isEmpty);
  });

  group('الغلاف: آخرُ خطِّ دفاعٍ قبل الشبكة', () {
    UnifiedInvoice invoice() => UnifiedInvoice.fromPayload({
          'internalId': 'INV-TG',
          'seller': {'registrationNumber': '1'},
          'issueDate': '2026-12-01T10:00:00Z',
          // تعديل (الدفعة أ): v1.0 تُرفَض بلا سطرٍ ولا كودِ صنف (كان `items: []`).
          'items': <Object>[
            {
              'description': 'صنف',
              'itemCode': 'EG-1-1',
              'quantity': 1,
              'unitPrice': 100,
              'taxRate': 14,
            },
          ],
        });

    test('🔴 transmitGate مطفأ ⇒ نتيجةٌ فاشلةٌ بلا شبكة', () async {
      wrapper.transmitGate = () async => false;

      final r = await wrapper.submitInvoice(invoice(), system: true);

      expect(r.success, isFalse);
      expect(r.errorMessage, contains('غير مفعّلة'));
      expect(hits, isEmpty);
    });

    test('ومفتوحٌ ⇒ يمرّ إلى الشبكة كما كان', () async {
      wrapper.transmitGate = () async => true;

      final r = await wrapper.submitInvoice(invoice(), system: true);

      expect(r.success, isTrue);
      expect(hits, isNotEmpty);
    });

    test('وبلا حارسٍ يُمنع الإرسال افتراضياً', () async {
      final r = await wrapper.submitInvoice(invoice(), system: true);

      expect(r.success, isFalse);
      expect(hits, isEmpty);
    });
  });
}
