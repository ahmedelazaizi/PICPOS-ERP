// QaWorld — واجهةٌ رقيقة فوق ScenarioWorld لسيناريوهات الاختبار الشامل
// (MST/INT). الكتابة دائماً عبر نفس المنسّقات والمستودعات والخدمات التي
// تستعملها الشاشات؛ SQL هنا للقراءة والتحقق فقط.
//
// ما تضيفه فوق ScenarioWorld:
//   • بذر كتالوج (مستودع/تصنيف/أصناف بباركود وتكلفة وسعر) وسند افتتاحي حقيقي.
//   • مستخدمون بأدوار RoleGrantMatrix الافتراضية (كاشير/محاسب/مدير/مدير النظام)
//     مع grant/revoke لكود واحد. ⚠ الصلاحيات في هذا النظام على مستوى الدور،
//     فالمنح/السحب يسري على كل مستخدمي الدور في هذا العالم (قاعدة كل اختبار
//     جديدة، فلا تسرّب بين الاختبارات).
//   • ورديات: فتح/إغلاق، وبيع/مرتجع/استبدال/شراء/تحويل بهوية مستخدم محدّد.
//   • مساعدات التأكيد: مخزون، تكلفة، توازن القيود، رصيد حساب/خزنة/طرف،
//     ملخص الوردية، أرقام التقارير، سجل التدقيق، لقطة «لا أثر».
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/exchange_repository_impl.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/domain/usecases/treasury/create_voucher_usecase.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_desk_transfers.dart';
import 'package:picpos_erp/services/purchase_return_cancel_service.dart';

import '../scenarios/scenario_world.dart';
import '../helpers/shift_drawer_fixture.dart';

export '../scenarios/scenario_world.dart';
export 'package:picpos_erp/domain/entities/cart_item_entity.dart' show CartItemEntity;
export 'package:picpos_erp/domain/repositories/sales_repository.dart' show SaleResult;
export 'package:picpos_erp/data/repositories/exchange_repository_impl.dart' show ExchangeResult;

/// دور افتراضي من RoleGrantMatrix.
enum QaRole {
  cashier('كاشير'),
  seniorCashier('كاشير متقدم'),
  accountant('محاسب'),
  branchManager('مدير فرع'),
  warehouseKeeper('مخزني'),
  warehouseSupervisor('مشرف مخزن'),
  admin('مدير النظام');

  const QaRole(this.arabicName);
  final String arabicName;
}

class QaUser {
  const QaUser(this.id, this.username, this.role, this.roleId);
  final int id;
  final String username;
  final QaRole role;
  final int roleId;
}

class QaCatalog {
  const QaCatalog({
    required this.warehouseId,
    required this.categoryId,
    required this.a,
    required this.b,
  });
  final int warehouseId;
  final int categoryId;

  /// صنف A: سعر 100، تكلفة 60، باركود `QA-A`.
  final int a;

  /// صنف B: سعر 80، تكلفة 50 (الكتالوج يقول B=80/50/30)، باركود `QA-B`.
  final int b;
}

/// أرقام التقارير من نفس الاستعلامات التي تستعملها شاشات التقارير.
class QaReportTotals {
  const QaReportTotals({
    required this.salesTotal,
    required this.salesCount,
    required this.cogs,
    required this.grossProfit,
    required this.returnsTotal,
    required this.returnsCount,
    required this.ledgerSalesReturns,
    required this.ledgerNetRevenue,
    required this.ledgerNetProfit,
  });
  final double salesTotal;
  final int salesCount;
  final double cogs;
  final double grossProfit;
  final double returnsTotal;
  final int returnsCount;
  final double ledgerSalesReturns;
  final double ledgerNetRevenue;
  final double ledgerNetProfit;
}

/// لقطة أثر لاستعمالها مع العمليات الممنوعة: لا تغيّر في أي شيء.
class QaEffect {
  const QaEffect({
    required this.stock,
    required this.journalLines,
    required this.journalDebit,
    required this.safes,
    required this.parties,
    required this.invoices,
    required this.movements,
  });
  final Map<int, double> stock;
  final int journalLines;
  final double journalDebit;
  final Map<int, double> safes;
  final Map<int, double> parties;
  final int invoices;
  final int movements;
}

class QaWorld {
  QaWorld._(this.w);

  final ScenarioWorld w;
  final _users = <String, QaUser>{};
  int _seq = 0;

  AppDatabase get db => w.db;
  int get warehouseId => w.warehouseId;
  int get cashSafeId => w.cashSafeId;

  static Future<QaWorld> create({bool invoiceEditsOpen = true}) async =>
      QaWorld._(await ScenarioWorld.create(
          openShift: false, invoiceEditsOpen: invoiceEditsOpen));

  Future<void> dispose() => w.dispose();

  // ───────────────────────── بذر ─────────────────────────
  /// مستودع + تصنيف + صنفان A/B + سند افتتاحي (A=[stockA], B=[stockB]) عبر
  /// `InventoryService.createOpeningBalanceBond` (قيد حقيقي على المخزون).
  Future<QaCatalog> seedCatalog({
    double stockA = 50,
    double stockB = 30,
    double priceA = 100,
    double costA = 60,
    double priceB = 80,
    double costB = 50,
  }) async {
    final cat = await db
        .into(db.categories)
        .insert(CategoriesCompanion.insert(name: 'فئة QA'));
    Future<int> product(String code, double price, double cost) =>
        db.insertProduct(ProductsCompanion.insert(
            code: code,
            name: 'صنف $code',
            barcode: Value('QA-$code'),
            categoryId: Value(cat),
            salePrice: Value(price),
            costPrice: Value(cost),
            trackInventory: const Value(true)));
    final a = await product('A', priceA, costA);
    final b = await product('B', priceB, costB);
    final svc = w.container.read(inventoryServiceProvider);
    await svc.createOpeningBalanceBond(
      warehouseId: warehouseId,
      userId: w.userId,
      items: [
        InventoryBondItemsCompanion.insert(
            bondId: 0, productId: a, quantity: stockA, unitCost: Value(costA)),
        InventoryBondItemsCompanion.insert(
            bondId: 0, productId: b, quantity: stockB, unitCost: Value(costB)),
      ],
    );
    return QaCatalog(warehouseId: warehouseId, categoryId: cat, a: a, b: b);
  }

  Future<int> addCustomer(String name, {double creditLimit = 0}) async {
    final id = await w.addCustomer(name);
    if (creditLimit > 0) {
      await (db.update(db.parties)..where((p) => p.id.equals(id)))
          .write(PartiesCompanion(creditLimit: Value(creditLimit)));
    }
    return id;
  }

  Future<int> addSupplier(String name) => w.addSupplier(name);

  // ───────────────────────── مستخدمون وصلاحيات ─────────────────────────
  /// مستخدم بالدور الافتراضي [role] كما بذرته القاعدة (RoleGrantMatrix).
  Future<QaUser> user(QaRole role, {String? username}) async {
    final name = username ?? '${role.name}_${_seq++}';
    final r = await (db.select(db.roles)
          ..where((x) => x.name.equals(role.arabicName)))
        .getSingle();
    final id = await db.createUser(
        username: name,
        password: 'qa-pw-${_seq++}-$name',
        displayName: 'QA $name',
        roleId: r.id);
    final u = QaUser(id, name, role, r.id);
    _users[name] = u;
    return u;
  }

  Future<bool> can(QaUser u, String code) =>
      db.userHasPermission(u.id, code);

  Future<void> grant(QaUser u, String code) => w.grant(code, forUser: u.id);

  /// دور «كاشير» الافتراضي بيعٌ فقط (قرار المالك 2026-12-16): اختبارات منطق
  /// المرتجع/الاستبدال تمنح الصلاحيتين صراحةً، كما يفعل المدير من شاشة الأدوار.
  Future<void> grantReturns(QaUser u) async {
    await grant(u, PermissionCodes.posReturn);
    await grant(u, PermissionCodes.posExchange);
  }
  Future<void> revoke(QaUser u, String code) async {
    final p = await (db.select(db.permissions)
          ..where((x) => x.code.equals(code))
          ..limit(1))
        .getSingle();
    await db.removePermissionFromRole(u.roleId, p.id);
  }

  // ───────────────────────── ورديات ─────────────────────────
  Future<int> openShift(QaUser u, {double opening = 0}) async {
    await giveTill(db, u.id);
    return db.openShift(u.id, opening);
  }

  Future<Shift> shiftRow(int id) =>
      (db.select(db.shifts)..where((s) => s.id.equals(id))).getSingle();

  /// إغلاق الوردية بالمسار نفسه الذي يستدعيه `pos_closing_controller`.
  Future<Shift> closeShift(int shiftId, {required double counted, String? notes}) async {
    await db.closeShiftWithAudit(shiftId, counted, notes: notes);
    return shiftRow(shiftId);
  }

  /// ما تعرضه شاشة الإغلاق (نفس الاستعلام).
  Future<ShiftClosingAggregates> shiftTotals(int shiftId, {required QaUser forUser}) async {
    final s = await shiftRow(shiftId);
    return db.getShiftClosingAggregates(
      userId: forUser.id,
      includeAllUsers: false,
      shiftStart: s.startTime,
      shiftEnd: s.endTime,
      openingBalance: s.openingBalance,
      branchId: s.branchId,
      shiftId: shiftId, // same call the close dialog makes (DEFECT-027)
    );
  }

  // ───────────────────────── بيع ─────────────────────────
  CartItemEntity line(int productId, double qty, double price,
          {double discountPercent = 0}) =>
      CartItemEntity(
          productId: productId,
          productName: 'p$productId',
          productCode: 'c$productId',
          quantity: qty,
          unitPrice: price,
          discountPercent: discountPercent);

  Future<int> _bankSafe() async =>
      (await db.getDefaultSafeByType('bank'))!.id;

  /// بيع عبر `SalesTransactionOrchestrator.completeSalesTransaction` كما يفعل
  /// POS تماماً. [method]: cash | card | mixed | credit. لا يفترض النجاح.
  Future<SaleResult> sellRaw(QaUser u, List<CartItemEntity> items,
      {String method = 'cash',
      int? customerId,
      double? paid,
      double? cash,
      double? bank,
      bool tax = false,
      double taxPercent = 14,
      DateTime? date}) async {
    final total = items.fold<double>(
        0, (s, i) => s + i.quantity * (i.customPrice ?? i.unitPrice) * (1 - i.discountPercent / 100));
    final grand = tax ? total * (1 + taxPercent / 100) : total;
    final effPaid = paid ??
        (method == 'cash' || method == 'card' || method == 'mixed' ? grand : 0);
    return w.sales.completeSalesTransaction(SaleRequest(
      items: items,
      customerId: customerId,
      warehouseId: warehouseId,
      userId: u.id,
      paymentMethod: method,
      paidAmount: effPaid,
      cashAmount: method == 'cash' ? effPaid : cash,
      bankAmount: method == 'card' ? effPaid : bank,
      taxEnabled: tax,
      taxPercent: taxPercent,
      cashSafeId: cashSafeId,
      bankSafeId: (method == 'card' || method == 'mixed') ? await _bankSafe() : null,
      invoiceDate: date,
    ));
  }

  /// كـ[sellRaw] مع اشتراط النجاح؛ يعيد رقم الفاتورة.
  Future<int> sell(QaUser u, List<CartItemEntity> items,
      {String method = 'cash',
      int? customerId,
      double? paid,
      double? cash,
      double? bank,
      bool tax = false,
      double taxPercent = 14}) async {
    final r = await sellRaw(u, items,
        method: method,
        customerId: customerId,
        paid: paid,
        cash: cash,
        bank: bank,
        tax: tax,
        taxPercent: taxPercent);
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    return r.invoiceId!;
  }


  // ───────────────────────── سندات ─────────────────────────
  CreateVoucherUseCase get _vouchers =>
      CreateVoucherUseCase(w.container.read(treasuryRepositoryProvider));

  /// سند قبض من عميل (يمنح `treasury_receipts_create` لدور المستخدم إن لزم).
  Future<void> receiptFromCustomer(QaUser by, int customerId, double amount) async {
    await grant(by, PermissionCodes.treasuryReceiptsCreate);
    await _vouchers.createReceipt(
        amount: amount,
        category: 'customers',
        safeId: cashSafeId,
        partyId: customerId,
        userId: by.id);
  }

  /// سند صرف لمورد.
  Future<void> paymentToSupplier(QaUser by, int supplierId, double amount) async {
    await grant(by, PermissionCodes.treasuryPaymentsCreate);
    await _vouchers.createPayment(
        amount: amount,
        category: 'suppliers',
        safeId: cashSafeId,
        partyId: supplierId,
        userId: by.id);
  }
  // ───────────────────────── مرتجع / استبدال ─────────────────────────
  ProductEntity _entity(Product p) => ProductEntity(
      id: p.id,
      name: p.name,
      code: p.code,
      salePrice: p.salePrice,
      costPrice: p.costPrice,
      currentStock: p.currentStock,
      minStock: p.minStock,
      trackInventory: p.trackInventory);

  /// مرتجع مرتبط بفاتورة (المسار الحي لشاشة المردودات).
  /// يعيد `false` لو رفضه المستودع، ويرمي ما يرميه (مثل ShiftRequiredException).
  Future<bool> returnInvoice(QaUser u, int invoiceId, Map<int, double> qtyByProduct,
      {bool full = false, bool damaged = false}) async {
    final items = await db.getSalesInvoiceItems(invoiceId);
    final qty = <int, double>{};
    final cache = <int, ProductEntity>{};
    for (final e in qtyByProduct.entries) {
      final it = items.firstWhere((i) => i.productId == e.key);
      qty[it.id] = e.value;
      cache[e.key] = _entity((await db.getProductById(e.key))!);
    }
    return w.container.read(returnsRepositoryProvider).processSalesReturn(
          invoice: (await db.getSalesInvoiceById(invoiceId))!,
          returnQuantities: qty,
          productCache: cache,
          reason: 'QA',
          userId: u.id,
          userName: u.username,
          isFullReturn: full,
          isDamaged: damaged,
        );
  }

  /// مرتجع سريع بلا فاتورة (نفس مسار «المرتجع السريع»).
  Future<SaleResult> quickReturn(QaUser u, int productId, double qty, double price,
      {String method = 'cash'}) {
    final total = qty * price;
    return w.sales.completeSalesTransaction(SaleRequest(
      items: [line(productId, qty, price)],
      warehouseId: warehouseId,
      userId: u.id,
      paymentMethod: method,
      paidAmount: total,
      cashAmount: total,
      taxEnabled: false,
      isReturn: true,
      saleType: 'return',
      cashSafeId: cashSafeId,
    ));
  }

  ExchangeRepositoryImpl get _exchange => ExchangeRepositoryImpl(
      db,
      w.container.read(returnsRepositoryProvider) as ReturnsRepositoryImpl,
      w.sales);

  /// استبدال بفاتورة أصلية: يرجع [back] (productId→qty) ويأخذ [out].
  Future<ExchangeResult> exchange(QaUser u, int invoiceId,
      {required Map<int, double> back,
      required List<CartItemEntity> out,
      Set<int> damagedProducts = const {},
      bool tax = false}) async {
    final inv = (await db.getSalesInvoiceById(invoiceId))!;
    final items = await db.getSalesInvoiceItems(invoiceId);
    final qty = <int, double>{};
    final cache = <int, ProductEntity>{};
    final damagedItemIds = <int>{};
    for (final e in back.entries) {
      final it = items.firstWhere((i) => i.productId == e.key);
      qty[it.id] = e.value;
      cache[e.key] = _entity((await db.getProductById(e.key))!);
      if (damagedProducts.contains(e.key)) damagedItemIds.add(it.id);
    }
    return _exchange.processExchange(
      originalInvoice: inv,
      returnQuantities: qty,
      returnProductCache: cache,
      replacementItems: out,
      warehouseId: warehouseId,
      userId: u.id,
      userName: u.username,
      damagedItemIds: damagedItemIds,
      taxEnabled: tax,
    );
  }

  // ───────────────────────── مشتريات ─────────────────────────
  PurchasesRepository get _purchases => w.container.read(purchasesRepositoryProvider);

  Future<int> purchase(QaUser u, int supplierId, Map<int, ({double qty, double cost})> lines,
      {double paid = 0, double taxRate = 0}) {
    return _purchases.createInvoice(CreatePurchaseInvoiceParams(
      supplierId: supplierId,
      warehouseId: warehouseId,
      paid: paid,
      paymentMethod: paid > 0 ? 'cash' : 'credit',
      safeId: paid > 0 ? cashSafeId : null,
      userId: u.id,
      items: [
        for (final e in lines.entries)
          PurchaseItemParams(
              productId: e.key,
              quantity: e.value.qty,
              unitCost: e.value.cost,
              salePrice: 0,
              taxRate: taxRate,
              taxAmount: e.value.qty * e.value.cost * taxRate / 100)
      ],
    ));
  }

  Future<double> purchaseReturn(int invoiceId, Map<int, double> qtyByProduct,
      {String reason = 'QA'}) async {
    final inv = (await db.getPurchaseInvoiceById(invoiceId))!;
    final items = await db.getPurchaseInvoiceItemsWithProduct(invoiceId);
    return _purchases.processPurchaseReturn(
      invoice: inv,
      reason: reason,
      returnItems: [
        for (final pi in items)
          if (qtyByProduct.containsKey(pi.item.productId))
            PurchaseReturnItem(
                itemId: pi.item.id,
                productId: pi.item.productId,
                returnQuantity: qtyByProduct[pi.item.productId]!,
                unitCost: pi.item.unitCost,
                // كما تفعل شاشة مرتجع الشراء: ضريبة سطر الفاتورة الأصلي كاملةً (الخدمة تنسّبها)
                taxAmount: pi.item.taxAmount,
                originalQuantity: pi.item.quantity)
      ],
    );
  }

  Future<void> cancelPurchaseReturn(int invoiceId, QaUser u, {String reason = 'QA'}) =>
      PurchaseReturnCancelService(db, _purchases)
          .cancel(invoiceId: invoiceId, reason: reason, userId: u.id, userName: u.username);

  // ───────────────────────── تحويلات ─────────────────────────
  /// تحويل مباشر (المسار القديم): مصدر − ووجهة + في خطوة واحدة.
  Future<int> transferLegacy(int from, int to, Map<int, double> qty, {QaUser? by}) =>
      db.transferStock(
        fromWarehouseId: from,
        toWarehouseId: to,
        userId: by?.id ?? w.userId,
        items: [
          for (final e in qty.entries) {'productId': e.key, 'quantity': e.value}
        ],
      );

  /// فرع + مستودعان داخله + وصول المستخدمين إليهما (كما يبذره WhHarness)،
  /// ليعمل مسار التحويل المرحلي لمستخدمي الأدراج.
  Future<({int branch, int w1, int w2})> stagedTransferSetup(List<QaUser> users) async {
    final branch = await db
        .into(db.branches)
        .insert(BranchesCompanion.insert(name: 'QA-br', code: const Value('QAB')));
    final w1 = await db
        .into(db.warehouses)
        .insert(WarehousesCompanion.insert(name: 'QA-W1', branchId: Value(branch)));
    final w2 = await db
        .into(db.warehouses)
        .insert(WarehousesCompanion.insert(name: 'QA-W2', branchId: Value(branch)));
    for (final u in users) {
      await db
          .into(db.userBranchAccess)
          .insert(UserBranchAccessCompanion.insert(userId: u.id, branchId: branch));
      for (final x in [w1, w2]) {
        await db.into(db.userWarehouseAccess).insert(
            UserWarehouseAccessCompanion.insert(userId: u.id, warehouseId: x));
      }
    }
    return (branch: branch, w1: w1, w2: w2);
  }

  /// دورة التحويل المرحلي (طلب ← اعتماد ← إرسال ← استلام ← إغلاق) عبر
  /// `WhDeskTransfers` — الخدمة نفسها التي تستعملها الشاشة.
  late final WhDeskTransfers desk = WhDeskTransfers(db);
  int _key = 0;
  String _k() => 'qa-key-${_key++}-${DateTime.now().microsecondsSinceEpoch}';

  Future<Map<String, Object?>> deskRequest(QaUser u, String gid,
      {required int from, required int to, required int product, required double qty}) async {
    final out = await desk.create(u.id, 'qa-desk', _k(), {
      'globalId': gid,
      'fromWarehouseId': from,
      'toWarehouseId': to,
      'lines': [
        {'lineGlobalId': 'l-$gid', 'productId': product, 'quantity': '$qty'},
      ],
    });
    return (out['doc'] as Map).cast<String, Object?>();
  }

  Future<Map<String, Object?>> deskAct(QaUser u, String gid, String action,
      {Map<String, Object?> body = const {}}) async {
    final out = await desk.act(u.id, 'qa-desk', _k(), gid, action, body);
    return (out['doc'] as Map).cast<String, Object?>();
  }

  Map<String, Object?> deskReceiveBody(String gid, double ok, {double damaged = 0}) => {
        'lines': [
          {'lineGlobalId': 'l-$gid', 'received': '$ok', 'damaged': '$damaged'},
        ],
      };

  // ───────────────────────── قراءات وتأكيدات ─────────────────────────
  Future<double> stockOf(int product, {int? warehouse}) =>
      warehouse == null ? w.stock(product) : w.whQty(product, warehouse);

  Future<double> productCost(int product) async =>
      (await db.getProductById(product))!.costPrice;

  Future<double> accountBalance(String code) => w.accountNet(code);


  /// مجموع حسابات المصروفات/التكلفة (account_type = expense) صافي مدين−دائن.
  Future<double> expenseTotal() async {
    final r = await db.customSelect(
        "select coalesce(sum(l.debit - l.credit),0) n from journal_entry_lines l "
        "join journal_entries e on e.id = l.entry_id join accounts a on a.id = l.account_id "
        "where e.is_deleted = 0 and a.account_type = 'expense'").getSingle();
    return (r.data['n'] as num).toDouble();
  }
  Future<double> safeBalance([int? safeId]) => w.safeBalance(safeId);

  Future<double> customerBalance(int id) => w.partyBalance(id);
  Future<double> supplierBalance(int id) => w.partyBalance(id);

  /// كل قيد متوازن + إجمالي المدين = الدائن + ميزان المراجعة متساوٍ.
  Future<void> journalBalanced() async {
    expect(await w.unbalancedEntries(), isEmpty, reason: 'قيد غير متوازن');
    final t = await w.journalTotals();
    expect(t.debit, closeTo(t.credit, kEps), reason: 'إجمالي المدين ≠ الدائن');
    final tb = await w.trialBalanceTotals();
    expect(tb.debit, closeTo(tb.credit, kEps), reason: 'ميزان المراجعة غير متوازن');
  }

  /// صافي مدين−دائن لأسطر مرجع معيّن على حساب معيّن (للتحقق من الاتجاه).
  Future<({double debit, double credit})> refLines(String refType, int refId, String code) async {
    var d = 0.0, c = 0.0;
    for (final l in await w.linesOf(refType, refId)) {
      if ('${l['code']}'.startsWith(code)) {
        d += (l['debit'] as num).toDouble();
        c += (l['credit'] as num).toDouble();
      }
    }
    return (debit: d, credit: c);
  }

  /// أرقام التقارير: مبيعات/ربح من تقرير المبيعات، مرتجعات من تقرير
  /// المرتجعات، و4211/صافي الإيراد/الربح من قائمة الدخل (الأستاذ).
  Future<QaReportTotals> reportTotals({DateTime? from, DateTime? to}) async {
    final f = from ?? DateTime.now().subtract(const Duration(days: 1));
    final t = to ?? DateTime.now().add(const Duration(days: 1));
    final sales = await db.getSalesAnalytics(f, t);
    final returns = await db.getSalesReturnsAnalytics(from: f, to: t);
    final is_ = await db.getIncomeStatement(f, t);
    num n(String k) => (is_[k] as num?) ?? 0;
    return QaReportTotals(
      salesTotal: sales.totalSales,
      salesCount: sales.salesCount,
      cogs: sales.totalCOGS,
      grossProfit: sales.totalGrossProfit,
      returnsTotal: returns.total,
      returnsCount: returns.count,
      ledgerSalesReturns: n('salesReturns').toDouble(),
      ledgerNetRevenue: n('totalRevenue').toDouble(),
      ledgerNetProfit: n('netProfit').toDouble(),
    );
  }

  /// عدد سطور سجل النشاط بهذا الإجراء (اختيارياً لمستخدم).
  Future<int> auditCount(String action, {int? userId}) async {
    final rows = await db.getActivityLogs(limit: 10000, action: action, userId: userId);
    return rows.length;
  }

  Future<bool> auditLogHas(String action, {int? userId}) async =>
      await auditCount(action, userId: userId) > 0;

  /// بطاقة الصنف: حركات المخزون (type, qty, unitCost, balanceAfter).
  Future<List<({String type, double qty, double cost, double balance})>> stockCard(int product) async {
    final r = await db.customSelect(
        'select movement_type t, quantity q, unit_cost c, balance_after b '
        'from stock_movements where product_id = ? order by id',
        variables: [Variable<int>(product)]).get();
    return [
      for (final x in r)
        (
          type: x.data['t'] as String,
          qty: (x.data['q'] as num).toDouble(),
          cost: (x.data['c'] as num).toDouble(),
          balance: (x.data['b'] as num).toDouble()
        )
    ];
  }

  Future<QaEffect> snapshot() async {
    final prods = await db.select(db.products).get();
    final safes = await db.select(db.safes).get();
    final parties = await db.select(db.parties).get();
    Future<num> one(String sql) async =>
        (await db.customSelect(sql).getSingle()).data.values.first as num;
    final totals = await w.journalTotals();
    return QaEffect(
      stock: {for (final p in prods) p.id: p.currentStock},
      journalLines: (await one('select count(*) from journal_entry_lines')).toInt(),
      journalDebit: totals.debit,
      safes: {for (final s in safes) s.id: s.balance},
      parties: {for (final p in parties) p.id: p.balance},
      invoices: (await one('select count(*) from sales_invoices')).toInt(),
      movements: (await one('select count(*) from stock_movements')).toInt(),
    );
  }

  /// يتحقق أن الحالة الحالية مطابقة للقطة (العملية الممنوعة لم تترك أثراً).
  Future<void> expectNoEffect(QaEffect before, {String? why}) async {
    final now = await snapshot();
    final r = why ?? 'عملية ممنوعة تركت أثراً';
    expect(now.stock, before.stock, reason: '$r (مخزون)');
    expect(now.safes, before.safes, reason: '$r (خزائن)');
    expect(now.parties, before.parties, reason: '$r (أرصدة أطراف)');
    expect(now.journalLines, before.journalLines, reason: '$r (قيود)');
    expect(now.invoices, before.invoices, reason: '$r (فواتير)');
    expect(now.movements, before.movements, reason: '$r (حركات مخزون)');
  }

  /// كود صلاحية مألوف للاستعمال في الاختبارات.
  static const overrideCreditLimit = PermissionCodes.overrideCreditLimit;
}






