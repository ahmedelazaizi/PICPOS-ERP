// ═══════════════════════════════════════════════════════════════════════════
// المفتاحُ الرئيسيّ مطفأ ⇒ البيعُ والطباعةُ والمرتجعُ والإقفالُ **تعمل** والفوترةُ
// الإلكترونيّةُ لا تفعل شيئاً: لا إرسالَ ولا رمزَ ضريبيّ ولا حالةَ فعّالة.
// ═══════════════════════════════════════════════════════════════════════════
//
// القرارُ الملزم: مفتاحٌ رئيسيّ يلغي الفوترةَ وحدَها ويبقى كلُّ شيءٍ آخر يعمل
// دون توقّفٍ تماماً. مسارٌ حقيقيٌّ على SQLite في الذاكرة: بيعٌ نقديّ ← إيصال ←
// مرتجعٌ كاملٌ ← إقفالُ الوردية.
//
// ثلاثةُ تثبيتات:
//   1) بلا أيّ إعداد (التثبيتُ القائم قبل هذه الدفعة) — انحدار: يعمل كما كان.
//   2) أردنيٌّ بكلّ ما يُغري بالإرسال: `show_jofotara_einvoice=true` وصفُّ
//      JoFotara مفعَّلٌ (المرآةُ `einvoice_enabled=true`) والمفتاحُ مطفأ.
//   3) أردنيٌّ فُعِّل مفتاحُه (الشروطُ تعمل) — ولا إرسالَ لأنّ الخدمةَ معطَّلةٌ بقرار.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/einvoice_gate.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/drift_product_repository.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/data/services/receipt_qr_resolver.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/receipt_qr_decision.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_master_exporter.dart';
import 'package:picpos_erp/services/e_invoicing/e_invoice_submission_worker.dart';
import 'package:picpos_erp/services/e_invoicing/einvoice_gate_reader.dart';
import 'package:picpos_erp/services/e_invoicing/einvoice_master_switch.dart';

import '../helpers/grant_sales_flow_permissions.dart';
import '../helpers/rounding_inventory_stubs.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  late AppDatabase db;
  late SalesTransactionOrchestrator orch;
  late ReturnsRepositoryImpl returns;
  late int userId;
  late int adminId;
  late int warehouseId;
  late int productId;
  late int shiftId;

  const sale = ReceiptSaleSummary(
    invoiceNumber: 'INV-1',
    issuedAt: '2026-12-06 10:00',
    total: '20.00',
    companyName: 'شركة',
  );

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureChannel, (call) async {
      if (call.method == 'readAll') return <String, String>{};
      return null;
    });
    SyncInterceptor.instance = null;
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    final svc = buildRoundingAccountingService(db);
    orch = SalesTransactionOrchestrator(db, svc);
    returns = ReturnsRepositoryImpl(db, svc);

    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'cashier', isSystemRole: const Value(false)));
    await grantSalesFlowPermissions(db, roleId);
    userId = await db.createUser(
        username: 'cash', password: 'pw123456', displayName: 'كاشير', roleId: roleId);
    final adminRole = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'مدير النظام', isSystemRole: const Value(true)));
    adminId = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'adm',
        passwordHash: 'x',
        displayName: 'مدير',
        roleId: Value(adminRole)));
    warehouseId = (await db.getDefaultWarehouse())!.id;
    productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'EI-1',
      name: 'صنف',
      salePrice: const Value(10),
      costPrice: const Value(6),
      taxRate: const Value(0),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
        productId: productId,
        warehouseId: warehouseId,
        quantity: 100,
        type: 'adjustment',
        unitCost: 6);
    await giveTill(db, userId);
    shiftId = await db.openShift(userId, 0);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureChannel, null);
    SyncInterceptor.instance = null;
    await db.close();
  });

  /// بيعٌ نقديٌّ ← إيصالٌ ← مرتجعٌ كاملٌ ← إقفالُ الوردية. يعيد نتيجةَ الإيصال.
  ///
  /// [afterSale] يعمل **والبيعةُ مكتملةٌ** (قبل المرتجع الذي يقلب حالتَها): وقتَ
  /// كانت الكنسةُ ستلتقطها لولا حكمُ المفتاح.
  Future<ReceiptQr> sellPrintReturnClose({
    Future<void> Function()? afterSale,
  }) async {
    final r = await orch.completeSalesTransaction(SaleRequest(
      items: [
        CartItemEntity(
          productId: productId,
          productName: 'صنف',
          productCode: 'EI-1',
          quantity: 2,
          unitPrice: 10,
        ),
      ],
      warehouseId: warehouseId,
      userId: userId,
      paymentMethod: 'cash',
      paidAmount: 20,
      taxEnabled: false,
      taxPercent: 0,
    ));
    expect(r.isSuccess, isTrue, reason: 'البيعُ يعمل: ${r.errorMessage}');

    // الطباعة: القرارُ يعمل ويُنتج رمزاً (غيرَ ضريبيٍّ موسوم) لا استثناءً ولا فراغاً.
    final qr =
        await resolveReceiptQrForSale(db, saleId: r.invoiceId!, sale: sale);
    await afterSale?.call();

    final inv = await (db.select(db.salesInvoices)
          ..where((s) => s.id.equals(r.invoiceId!)))
        .getSingle();
    final items = await db.getSalesInvoiceItems(inv.id);
    final ok = await returns.processSalesReturn(
      invoice: inv,
      returnQuantities: {for (final i in items) i.id: i.quantity},
      productCache: {
        for (final p
            in await DriftProductRepository(db).getProductsByIds([productId]))
          p.id: p,
      },
      userId: userId,
      userName: 'كاشير',
      isFullReturn: true,
    );
    expect(ok, isTrue, reason: 'المرتجعُ يعمل');

    await db.closeShiftWithAudit(shiftId, 0);
    final shift = await (db.select(db.shifts)
          ..where((s) => s.id.equals(shiftId)))
        .getSingle();
    expect(shift.endTime, isNotNull, reason: 'الإقفالُ يعمل');
    return qr;
  }

  /// لا شيءَ من الفوترة الإلكترونيّة يحدث: لا صفوفَ تقديم، والعاملُ لا يرسل،
  /// ومُصدِّرُ السحابة لا يُعلن فوترةً، والحكمُ المقروءُ للواجهات والتنبيهات مطفأ.
  Future<void> workerSendsNothing({bool expectWorker = true}) async {
    expect(await db.findSalesNeedingEInvoiceSubmission(), isNotEmpty,
        reason: 'مرساة: البيعةُ مكتملةٌ وكانت الكنسةُ ستلتقطها');
    final worker = await EInvoiceSubmissionWorker.forServer(db);
    if (expectWorker) {
      expect(worker, isNotNull, reason: 'مرساة: صفُّ إعدادٍ مفعَّلٌ ⇒ عاملٌ مسلَّح');
    }
    if (worker != null) {
      expect(await worker.runOnce(), 0, reason: 'العاملُ لا يرسل شيئاً');
    }
    expect(await db.select(db.eInvoiceSubmissions).get(), isEmpty,
        reason: 'ولا صفَّ تقديمٍ بعد نبضة العامل');
  }

  Future<void> expectEInvoicingInert() async {
    expect(await db.select(db.eInvoiceSubmissions).get(), isEmpty,
        reason: 'لا تقديمَ ولا صفَّ معلَّق');

    final master = await CloudMasterExporter(db).build();
    expect((master['company'] as Map)['eInvoiceEnabled'], isFalse,
        reason: 'إيصالُ المندوب: لا فوترةَ معلَنة ⇒ رمزٌ بديلٌ لا فراغ');

    final gate = await readEInvoiceGate(db.getSettingValue);
    expect(gate.canTransmit, isFalse);
  }

  test('🔴 انحدار: تثبيتٌ بلا أيّ إعداد يعمل كما كان', () async {
    final qr = await sellPrintReturnClose(
        afterSale: () => workerSendsNothing(expectWorker: false));

    expect(qr.kind, ReceiptQrKind.nonFiscal);
    expect((await readEInvoiceGate(db.getSettingValue)).effective, isFalse);
    expect(await db.getSettingValue(kEInvoiceMasterSettingKey), isNull,
        reason: 'لم نكتب إعداداً من عندنا');
    await expectEInvoicingInert();
  });

  test('🔴 أردنيٌّ بـ show_jofotara_einvoice وصفٍّ مفعَّل والمفتاحُ مطفأ: '
      'كلُّ شيءٍ يعمل ولا فوترة', () async {
    await db.setSetting('system_currency', 'JOD');
    await db.setSetting('show_jofotara_einvoice', 'true');
    await db.saveEInvoiceConfig(
      platform: 'jofotara',
      clientId: 'cid',
      clientSecret: 'secret',
      registrationNumber: '123',
      isEnabled: true,
    );
    expect(await db.getSettingValue(kEInvoiceEnabledSettingKey), 'true',
        reason: 'مرساة: المرآةُ القديمةُ صحيحة — وكانت تكفي لإعلان الفوترة');

    final qr = await sellPrintReturnClose(afterSale: workerSendsNothing);

    expect(qr.kind, ReceiptQrKind.nonFiscal,
        reason: 'الإيصالُ يُطبع برمزٍ بديلٍ موسوم لا بلا رمز');
    expect(qr.disclaimer, isNotEmpty);
    await expectEInvoicingInert();
  });

  test('🔴 أردنيٌّ فُعِّل مفتاحُه: الشروطُ تعمل، والبيعُ يعمل، ولا إرسالَ '
      '(الخدمةُ معطَّلةٌ بقرار)', () async {
    await db.setSetting('system_currency', 'JOD');
    await db.setSetting(kEInvoiceTaxpayerKindSettingKey, 'general_sales');
    await db.saveEInvoiceConfig(
      platform: 'jofotara',
      clientId: 'cid',
      clientSecret: 'secret',
      registrationNumber: '123',
      isEnabled: true,
    );
    final after = await EInvoiceMasterSwitch(db).enable(
      actorUserId: adminId,
      reason: 'بدء التشغيل التجريبي',
      approvalRef: 'موافقة الإدارة 2026-12-06',
      now: DateTime(2026, 1, 1), // قبل فواتير الاختبار
    );
    expect(after.effective, isTrue, reason: 'الشروطُ الأردنيّةُ تعمل');
    expect(after.canTransmit, isFalse);
    expect(after.reason, EInvoiceGateReason.serviceNotConformant);

    // حتى والمفتاحُ مفعَّل: لا إرسالَ لأنّ JoFotara لا تطابق v1.5.
    final qr = await sellPrintReturnClose(afterSale: workerSendsNothing);

    expect(qr.kind, ReceiptQrKind.nonFiscal,
        reason: 'لا إرسالَ فلا رمزَ بوّابةٍ، والإيصالُ يُطبع');
    expect(await db.select(db.eInvoiceSubmissions).get(), isEmpty);
    expect(
        ((await CloudMasterExporter(db).build())['company']
            as Map)['eInvoiceEnabled'],
        isFalse);
  });
}
