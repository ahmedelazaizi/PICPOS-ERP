// ═══════════════════════════════════════════════════════════════════════════
// ت-0 — اختبار «تجميد السلوك» لمحرك التكلفة الحالي (قبل توليد المخطط 202).
// ═══════════════════════════════════════════════════════════════════════════
//
// المرجع: .agents/qa/w1_gate_analysis.md القسم (د) «د-1 إلى د-5»؛ والمواصفة:
// D:\qa\replies_30_11b\cost_engine.txt «اختبار رقمي إلزامي» و«مصفوفة اختبارات
// إضافية».
//
// القاعدة (د-4): كل توقّع هنا هو **ما يفعله الكود اليوم حرفياً** ولو خالف
// المواصفة. وكل سيناريو يخالف المواصفة يُكتب مرتين:
//   • اختبار تجميد ملزم (أخضر اليوم)؛
//   • اختبار المواصفة بأرقامها، متخطّى بسبب صريح `skip: 'ت-1: ...'`.
// وحين يُنفَّذ المحرك الجديد يُقلب الأول ويُفعَّل الثاني، بلا حذف.
//
// لا تغيير في lib/ ولا في اختبار قائم. كل توقّع رقمي ثُبّت بعد **تشغيله**؛
// ويجد القارئ الفرق عن وثيقة التحليل في .agents/qa/w1_gate_report.md.
//
// «الفرع» أدناه يحمل مرجع الكود المسؤول (ملف:سطر) على شجرة commit 62eccf35.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/purchases_repository_impl.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';

// مراجع الكود (ملف:سطر) المسؤولة عن السلوك المجمَّد:
const _wacIn = 'inventory_dao.dart:678-726 updateProductWAC';
const _wacOut = 'inventory_dao.dart:771-814 reverseProductWAC';
const _recalc = 'inventory_dao.dart:819-937 recalculateProductWAC';
const _moveCost = 'inventory_dao.dart:276 unitCost ?? product.costPrice';
const _moveDate = 'inventory_dao.dart:183,281 movementDate ?? now';
const _editFlow = 'purchase_update_dao.dart:144-166,409-429';

// أسباب التخطّي (ت-1): اختبار المواصفة بأرقامها ينتظر المحرك الجديد.
const _skip1 =
    'ت-1: المواصفة (cost_engine.txt ص125-138) تتطلب إعادة تسعير حركة العكس '
    'بتكلفة السطر الأصلية وإعادة تشغيل التسلسل؛ المحرك الحالي لا يفعل.';

void main() {
  late AppDatabase db;
  late int wh;
  late int branchId;
  late int supplierId;
  late int productId;
  late int editorId;

  // تاريخ فاتورة ثابت داخل فترة مفتوحة وليس «الآن» (ليظهر أن حركات التعديل
  // تُؤرَّخ الآن لا بتاريخ الفاتورة).
  final now0 = DateTime.now();
  final oldDate = DateTime(now0.year, now0.month == 1 ? 2 : 1, 15, 10);

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    final w = await db.getDefaultWarehouse();
    wh = w!.id;
    branchId = w.branchId ?? 1;
    supplierId = await db.into(db.parties).insert(PartiesCompanion.insert(
          name: 'مورّد ت-0',
          isSupplier: const Value(true),
          isCustomer: const Value(false),
          globalId: const Value('gid-supplier-t0'),
        ));
    productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'T0-P',
      name: 'صنف ت-0',
      salePrice: const Value(20.0),
      costPrice: const Value(0.0),
      trackInventory: const Value(true),
    ));
    editorId = (await db
            .customSelect("SELECT id FROM users WHERE username = 'admin' LIMIT 1")
            .getSingle())
        .read<int>('id');
    await db.setSetting('enable_negative_sales', 'false');
  });

  tearDown(() => db.close());

  // ── أدوات ────────────────────────────────────────────────────────────────
  Future<int> buy(double qty, double cost,
      {int? product, int? warehouse, DateTime? date, double paid = 0}) {
    final p = product ?? productId;
    return db.createPurchaseInvoice(
      supplierId: supplierId,
      warehouseId: warehouse ?? wh,
      paid: paid,
      paymentMethod: 'credit',
      invoiceDate: date ?? oldDate,
      items: [
        PurchaseInvoiceItemsCompanion.insert(
          invoiceId: 0,
          productId: p,
          quantity: qty,
          unitCost: cost,
          total: qty * cost,
        ),
      ],
    );
  }

  Future<void> edit(int invoiceId, double qty, double cost,
      {int? product, int? userId}) {
    return db.updatePurchaseInvoice(
      invoiceId: invoiceId,
      supplierId: supplierId,
      warehouseId: wh,
      paid: 0,
      paymentMethod: 'credit',
      userId: userId ?? editorId,
      items: [
        PurchaseInvoiceItemsCompanion.insert(
          invoiceId: invoiceId,
          productId: product ?? productId,
          quantity: qty,
          unitCost: cost,
          total: qty * cost,
        ),
      ],
    );
  }

  Future<int> sell(double qty, {int? product, int? warehouse, double price = 20}) {
    return db.createSalesInvoice(
      invoiceNumber: 'T0-S-${DateTime.now().microsecondsSinceEpoch}',
      warehouseId: warehouse ?? wh,
      userId: editorId,
      subtotal: qty * price,
      discount: 0,
      tax: 0,
      total: qty * price,
      paid: qty * price,
      paymentMethod: 'نقدي',
      branchId: branchId,
      items: [
        SalesInvoiceItemsCompanion.insert(
          invoiceId: 0,
          productId: product ?? productId,
          quantity: qty,
          unitPrice: price,
          total: qty * price,
          sortOrder: const Value(1),
        ),
      ],
    );
  }

  Future<double> glNet(String code) async {
    final r = await db.customSelect(
      'SELECT COALESCE(SUM(l.debit - l.credit),0) n FROM journal_entry_lines l '
      'JOIN journal_entries e ON e.id = l.entry_id '
      'JOIN accounts a ON a.id = l.account_id '
      'WHERE e.is_deleted = 0 AND a.code = ?',
      variables: [Variable<String>(code)],
    ).getSingle();
    return (r.data['n'] as num).toDouble();
  }

  Future<_Snap> snap({int? product}) async {
    final p = product ?? productId;
    final pr = (await db.getProductById(p))!;
    final book = (await db.customSelect(
      'SELECT COALESCE(SUM(quantity*unit_cost),0) b FROM stock_movements '
      'WHERE product_id = ? AND deleted_at IS NULL',
      variables: [Variable<int>(p)],
    ).getSingle())
        .data['b'] as num;
    final rec = await db.getInventoryGlReconciliation();
    final moves = (await db.customSelect(
            'SELECT COUNT(*) c FROM stock_movements WHERE product_id = ?',
            variables: [Variable<int>(p)])
        .getSingle())
        .data['c'] as int;
    final jes = (await db
            .customSelect('SELECT COUNT(*) c FROM journal_entries')
            .getSingle())
        .data['c'] as int;
    return _Snap(
      cost: pr.costPrice,
      stock: pr.currentStock,
      book: book.toDouble(),
      inv: await glNet('1136'),
      cogs: await glNet('5211'),
      delta: rec!.delta,
      glBalance: rec.glBalance,
      moves: moves,
      jes: jes,
      supplier: (await db.getPartyById(supplierId))!.balance,
    );
  }

  void log(String tag, _Snap s) {
    // ignore: avoid_print
    print('[T0] $tag $s');
  }

  /// يعيد الاستثناء الذي رمته العملية، أو null إن نجحت.
  Future<Object?> attempt(Future<void> Function() op) async {
    try {
      await op();
      return null;
    } catch (e) {
      return e;
    }
  }

  /// ت0-1: 100×10، 100×14، بيع 120. يعيد رقم فاتورة الشراء الأولى.
  Future<int> scenario1() async {
    final first = await buy(100, 10);
    await buy(100, 14);
    await sell(120);
    return first;
  }

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-1 المثال الإلزامي قبل التصحيح (cost_engine.txt:131-133)', () {
    test('يطابق المواصفة: 12 / 1,440 / 960', () async {
      await scenario1();
      final s = await snap();
      log('ت0-1', s);
      // المواصفة «متوسط قبل»: تكلفة 12 · تكلفة مبيعات 1,440 · مخزون 960.
      // الكود: (1000+1400)/200=12 ($_wacIn) ثم لقطة التكلفة على حركة البيع ($_moveCost).
      expect(s.cost, closeTo(12, 0.001));
      expect(s.stock, closeTo(80, 0.001));
      expect(s.book, closeTo(960, 0.001), reason: 'دفتر الحركات');
      expect(s.inv, closeTo(960, 0.001), reason: 'حساب المخزون 1136');
      expect(s.cogs, closeTo(1440, 0.001), reason: 'تكلفة المبيعات 5211');
      expect(s.delta, closeTo(0, 0.001), reason: 'التقييم = الأستاذ');
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-2 تصحيح الأول إلى 12 بلا سماح بالسالب', () {
    test('تجميد: التعديل يُرفض كله والقيم كما هي', () async {
      final first = await scenario1();
      final before = await snap();
      await db.setSetting('enable_negative_sales', 'false');
      final err = await attempt(() => edit(first, 100, 12));
      // ignore: avoid_print
      print('[T0] ت0-2 error=$err');
      expect(err, isNotNull,
          reason: 'عكس الشراء الأول يدفع الرصيد إلى -20 ويرفضه حارس المستودع '
              '($_editFlow)');
      final after = await snap();
      log('ت0-2 after', after);
      expect(after.toString(), before.toString(),
          reason: 'تراجعت المعاملة كلها: لا حركة ولا قيد ولا تغيير متوسط');
    });

    test('المواصفة (متخطّى): التصحيح يُطبَّق 13 / 1,560 / 1,040', () async {
      final first = await scenario1();
      await edit(first, 100, 12);
      final s = await snap();
      expect(s.cost, closeTo(13, 0.001));
      expect(s.cogs, closeTo(1560, 0.001));
      expect(s.book, closeTo(1040, 0.001));
      expect(s.delta, closeTo(0, 0.001));
    }, skip: _skip1);
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-3 التصحيح نفسه بسماح بالسالب', () {
    test('تجميد: 12 / 1,440 / 960 والأستاذ يختلف عن الدفتر', () async {
      final first = await scenario1();
      await db.setSetting('enable_negative_sales', 'true');
      final err = await attempt(() => edit(first, 100, 12));
      // ignore: avoid_print
      print('[T0] ت0-3 error=$err');
      expect(err, isNull);
      final s = await snap();
      log('ت0-3', s);
      // القيم الفعلية مثبّتة أدناه بعد التشغيل (انظر التقرير للفرق عن الوثيقة).
      expect(s.cost, closeTo(_t03.cost, 0.001), reason: _wacIn);
      expect(s.stock, closeTo(_t03.stock, 0.001));
      expect(s.book, closeTo(_t03.book, 0.001), reason: _wacOut);
      expect(s.inv, closeTo(_t03.inv, 0.001), reason: 'قيد الشراء حُذف وأُعيد');
      expect(s.cogs, closeTo(_t03.cogs, 0.001),
          reason: 'البيع لا يُمس ($_editFlow)');
      expect(s.delta, closeTo(_t03.delta, 0.001),
          reason: 'الوثيقة: انحراف 200؛ الفعلي ${_t03.delta} (الكمية×التكلفة 960 '
              'مقابل الأستاذ 1,120)');
      expect(s.gap, closeTo(-160, 0.001), reason: 'دفتر الحركات − الأستاذ');
      expect(s.moves, 5, reason: '3 + حركتا العكس والإدخال ($_editFlow)');
      // قيد تسوية التكلفة السالبة الذي أغفلته الوثيقة: مدين 5211 / دائن 1136 بمبلغ 40.
      final adj = await db.customSelect(
        "SELECT e.reference_type rt, a.code c, l.debit d, l.credit cr "
        'FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id '
        'JOIN accounts a ON a.id = l.account_id '
        "WHERE e.reference_type LIKE '%negative%' AND e.is_deleted = 0",
      ).get();
      // ignore: avoid_print
      print('[T0] ت0-3 negative-adjustment lines=${adj.map((r) => r.data).toList()}');
      expect(adj, isNotEmpty, reason: 'قيد التسوية موجود: مصدر فرق 40 عن الوثيقة');
    });

    test('المواصفة (متخطّى): 13 / 1,560 / 1,040 / انحراف 0', () async {
      final first = await scenario1();
      await db.setSetting('enable_negative_sales', 'true');
      await edit(first, 100, 12);
      final s = await snap();
      expect(s.cost, closeTo(13, 0.001));
      expect(s.cogs, closeTo(1560, 0.001));
      expect(s.book, closeTo(1040, 0.001));
      expect(s.delta, closeTo(0, 0.001));
    }, skip: _skip1);
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-4 شراءان ثم تعديل الأول 10←12 بلا بيع', () {
    test('تجميد: العيب القائم — حركة العكس تُسعَّر بالمتوسط اللحظي', () async {
      final first = await buy(100, 10);
      await buy(100, 14);
      await edit(first, 100, 12);
      final s = await snap();
      log('ت0-4', s);
      expect(s.cost, closeTo(_t04.cost, 0.001), reason: '$_wacOut + $_wacIn');
      expect(s.stock, closeTo(200, 0.001));
      expect(s.book, closeTo(_t04.book, 0.001),
          reason: 'حركة العكس @المتوسط اللحظي لا @10 ($_moveCost)');
      expect(s.inv, closeTo(_t04.inv, 0.001));
      expect(s.delta, closeTo(_t04.delta, 0.001),
          reason: 'getInventoryGlReconciliation أعمى لهذا الانحراف: يقارن '
              'الكمية×التكلفة (2,600) لا دفتر الحركات (2,200)');
      expect(s.gap, closeTo(-400, 0.001),
          reason: 'الوثيقة: انحراف 400 — يطابق، لكنه يُقاس بدفتر الحركات لا '
              'بدالة المصالحة');
    });

    test('المواصفة (متخطّى): 13 / دفتر 2,600 / انحراف 0', () async {
      final first = await buy(100, 10);
      await buy(100, 14);
      await edit(first, 100, 12);
      final s = await snap();
      expect(s.cost, closeTo(13, 0.001));
      expect(s.book, closeTo(2600, 0.001));
      expect(s.delta, closeTo(0, 0.001));
    }, skip: _skip1);
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-5 تعديل كمية سطر قديم (100←90) بعد بيع', () {
    test('تجميد + حركتا التعديل مؤرَّختان «الآن» لا بتاريخ الفاتورة', () async {
      final first = await scenario1();
      await db.setSetting('enable_negative_sales', 'true');
      final err = await attempt(() => edit(first, 90, 10));
      // ignore: avoid_print
      print('[T0] ت0-5 error=$err');
      expect(err, isNull);
      final s = await snap();
      log('ت0-5', s);
      expect(s.cost, closeTo(_t05.cost, 0.001));
      expect(s.stock, closeTo(_t05.stock, 0.001));
      expect(s.book, closeTo(_t05.book, 0.001));
      expect(s.inv, closeTo(_t05.inv, 0.001));
      expect(s.cogs, closeTo(1440, 0.001), reason: 'البيع لا يُعاد تسعيره');
      expect(s.delta, closeTo(_t05.delta, 0.001));
      expect(s.gap, closeTo(-200, 0.001));

      final inv = await db.getPurchaseInvoiceById(first);
      expect(inv!.invoiceDate.month, oldDate.month);
      final mv = await (db.select(db.stockMovements)
            ..where((m) =>
                m.referenceType.equals('purchase_invoice') &
                m.referenceId.equals(first))
            ..orderBy([(m) => OrderingTerm.asc(m.id)]))
          .get();
      // ignore: avoid_print
      print('[T0] ت0-5 moves=${[
        for (final m in mv)
          '${m.movementType}:${m.quantity}@${m.unitCost} ${m.createdAt}'
      ]}');
      // الحركة الأولى (الشراء الأصلي): الكود لا يمرّر movementDate ($_moveDate).
      for (final m in mv) {
        expect(
            DateTime.now().difference(m.createdAt).inMinutes.abs() < 5, isTrue,
            reason: 'كل حركات المستند مؤرَّخة «الآن» وليس ${oldDate.toIso8601String()} '
                '($_moveDate)');
      }
      // قيود المستند الأصلي: تاريخها.
      final jeDates = await db.customSelect(
        "SELECT reference_type rt, entry_date d, is_deleted del FROM journal_entries "
        "WHERE reference_id = ? AND reference_type IN ('purchase','purchase_invoice')",
        variables: [Variable<int>(first)],
      ).get();
      // ignore: avoid_print
      print('[T0] ت0-5 purchase JEs=${jeDates.map((r) => r.data).toList()}');
    });

    test('المواصفة (متخطّى): إعادة تشغيل بالتسلسل (cost_engine.txt:142)', () async {
      final first = await scenario1();
      await db.setSetting('enable_negative_sales', 'true');
      await edit(first, 90, 10);
      // بعد إعادة التشغيل بالتسلسل: المخزون 70 بمتوسط (900+1400)/190=12.105
      // وتكلفة البيع تُعاد من نقطة الشراء الأولى: 100@10 + 20@14 = 1,280.
      final s = await snap();
      expect(s.cogs, closeTo(1280, 0.001));
      expect(s.delta, closeTo(0, 0.001));
    }, skip: _skip1);
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-6 تعديل تاريخ فاتورة قديمة', () {
    test('تجميد: لا واجهة لتعديل تاريخ الفاتورة؛ إعادة حفظ بلا تغيير تحرّك '
        'الحركات «الآن» وتُبقي تاريخ الفاتورة', () async {
      final first = await buy(100, 10);
      await buy(100, 14);
      final before = await snap();
      // `updatePurchaseInvoice` بلا معامل `invoiceDate` (purchase_update_dao.dart:7-31).
      final err = await attempt(() => edit(first, 100, 10));
      expect(err, isNull);
      final after = await snap();
      log('ت0-6 before', before);
      log('ت0-6 after', after);
      final inv = await db.getPurchaseInvoiceById(first);
      expect(inv!.invoiceDate, oldDate, reason: 'التاريخ لا يتغير');
      expect(after.stock, closeTo(before.stock, 0.001));
      expect(after.cost, closeTo(_t06.cost, 0.001),
          reason: 'حتى بلا تغيير سعر: عكس وإعادة يحرّكان المتوسط ($_editFlow)');
      expect(after.book, closeTo(_t06.book, 0.001),
          reason: 'الوثيقة توقّعت «لا أثر على التكلفة»؛ الفعلي: الدفتر ينزل 400 '
              'بإعادة حفظ بلا تغيير (عكس @14 ثم إدخال @10)');
      expect(after.inv, closeTo(_t06.inv, 0.001));
      expect(after.delta, closeTo(_t06.delta, 0.001));
      expect(after.gap, closeTo(-400, 0.001));
      final recent = await db.customSelect(
        'SELECT COUNT(*) c FROM stock_movements WHERE reference_id = ? '
        "AND movement_type IN ('adjustment','purchase') AND notes LIKE 'تعديل%'",
        variables: [Variable<int>(first)],
      ).getSingle();
      expect(recent.data['c'], 2, reason: 'حركتان جديدتان (عكس + إدخال)');
    });

    test('المواصفة (متخطّى): إعادة حفظ بلا تغيير لا تحرّك الدفتر ولا الأستاذ',
        () async {
      final first = await buy(100, 10);
      await buy(100, 14);
      final before = await snap();
      await edit(first, 100, 10);
      final after = await snap();
      expect(after.book, closeTo(before.book, 0.001));
      expect(after.cost, closeTo(before.cost, 0.001));
      expect(after.gap, closeTo(0, 0.001));
    }, skip: _skip1);
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-7 إلغاء آخر شراء ومرتجع شراء', () {
    test('تجميد: إلغاء آخر شراء (بلا بيع) يعيد المتوسط والأستاذ', () async {
      await buy(100, 10);
      final second = await buy(100, 14);
      await db.voidPurchaseInvoice(second, reason: 't0', deletedBy: editorId);
      final s = await snap();
      log('ت0-7 void', s);
      expect(s.cost, closeTo(_t07v.cost, 0.001), reason: _recalc);
      expect(s.stock, closeTo(100, 0.001));
      expect(s.book, closeTo(_t07v.book, 0.001));
      expect(s.inv, closeTo(_t07v.inv, 0.001));
      expect(s.delta, closeTo(_t07v.delta, 0.001));
    });

    test('تجميد: إلغاء آخر شراء بعد بيع جزء من مخزونه (سالب مسموح)', () async {
      await buy(100, 10);
      final second = await buy(100, 14);
      await sell(120);
      await db.setSetting('enable_negative_sales', 'true');
      final err = await attempt(() =>
          db.voidPurchaseInvoice(second, reason: 't0', deletedBy: editorId));
      // ignore: avoid_print
      print('[T0] ت0-7 void-after-sale error=$err');
      final s = await snap();
      log('ت0-7 void-after-sale', s);
      expect(err == null, _t07vs.ok);
      expect(s.cost, closeTo(_t07vs.cost, 0.001));
      expect(s.stock, closeTo(_t07vs.stock, 0.001));
      expect(s.book, closeTo(_t07vs.book, 0.001));
      expect(s.inv, closeTo(_t07vs.inv, 0.001));
      expect(s.delta, closeTo(_t07vs.delta, 0.001));
    });

    test('تجميد: مرتجع شراء بعد تغيّر المتوسط (PUR-11، cost_engine.txt:143)',
        () async {
      final stubs = _Stubs();
      final repo = PurchasesRepositoryImpl(
          db,
          AccountingService(DriftAccountingRepository(db), stubs.parties,
              stubs.treasury, stubs.product, stubs.inventory, stubs.settings,
              stubs.audit));
      final id1 = await buy(10, 60);
      await buy(10, 90); // المتوسط 75
      final invoice = (await db.getPurchaseInvoiceById(id1))!;
      final it = (await db.getPurchaseInvoiceItems(id1)).single;
      Object? err;
      try {
        await repo.processPurchaseReturn(
          invoice: invoice,
          reason: 't0',
          returnItems: [
            PurchaseReturnItem(
              itemId: it.id,
              productId: productId,
              returnQuantity: 5,
              unitCost: it.unitCost,
              taxAmount: 0,
              originalQuantity: it.quantity,
            ),
          ],
        );
      } catch (e) {
        err = e;
      }
      // ignore: avoid_print
      print('[T0] ت0-7 return error=$err');
      final s = await snap();
      log('ت0-7 return', s);
      expect(err == null, _t07r.ok);
      expect(s.cost, closeTo(_t07r.cost, 0.001), reason: _wacOut);
      expect(s.stock, closeTo(_t07r.stock, 0.001));
      expect(s.book, closeTo(_t07r.book, 0.001));
      expect(s.inv, closeTo(_t07r.inv, 0.001));
      expect(s.delta, closeTo(_t07r.delta, 0.001));
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-8 تحويل بين مستودعين ثم بيع', () {
    test('تجميد: التحويل لا يغيّر المتوسط العام؛ والبيع بلقطة العام', () async {
      final whB = await db
          .into(db.warehouses)
          .insert(WarehousesCompanion.insert(name: 'مستودع ب ت-0'));
      await buy(100, 10); // المستودع الافتراضي
      await buy(100, 14, warehouse: whB);
      final costBefore = (await db.getProductById(productId))!.costPrice;
      final err = await attempt(() async {
        await db.transferStock(
          fromWarehouseId: wh,
          toWarehouseId: whB,
          items: [
            {'productId': productId, 'quantity': 50.0}
          ],
        );
      });
      // ignore: avoid_print
      print('[T0] ت0-8 transfer error=$err');
      expect(err, isNull);
      final afterTransfer = await snap();
      log('ت0-8 transfer', afterTransfer);
      expect((await db.getProductById(productId))!.costPrice,
          closeTo(costBefore, 0.001),
          reason: 'transferStock لا يستدعي updateProductWAC '
              '(inventory_transfers_dao.dart:167-197)');
      final avgs = await db.customSelect(
        'SELECT warehouse_id w, quantity q, average_cost a FROM inventory_balances '
        'WHERE product_id = ? ORDER BY warehouse_id',
        variables: [Variable<int>(productId)],
      ).get();
      // ignore: avoid_print
      print('[T0] ت0-8 balances=${avgs.map((r) => r.data).toList()}');
      final cogsBefore = await glNet('5211');
      await sell(20, warehouse: whB);
      final cogsAfter = await glNet('5211');
      final saleMove = await db.customSelect(
        "SELECT unit_cost c FROM stock_movements WHERE movement_type='sale' "
        'AND product_id = ?',
        variables: [Variable<int>(productId)],
      ).getSingle();
      // ignore: avoid_print
      print('[T0] ت0-8 cogsDelta=${cogsAfter - cogsBefore} '
          'saleUnitCost=${saleMove.data['c']}');
      expect(saleMove.data['c'] as num, closeTo(costBefore, 0.001),
          reason: 'لقطة المتوسط العام لا average_cost للمستودع ($_moveCost)');
      expect(cogsAfter - cogsBefore, closeTo(20 * costBefore, 0.001));
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-9 خامة ← تصنيع ← بيع المنتج ← تعديل سعر الخامة', () {
    test('تجميد: تكلفة المنتج لا تتحرك بعد تعديل سعر الخامة', () async {
      final raw = await db.insertProduct(ProductsCompanion.insert(
        code: 'T0-RAW',
        name: 'خامة ت-0',
        salePrice: const Value(0),
        costPrice: const Value(0),
        trackInventory: const Value(true),
      ));
      final fin = await db.insertProduct(ProductsCompanion.insert(
        code: 'T0-FIN',
        name: 'منتج نهائي ت-0',
        salePrice: const Value(100),
        costPrice: const Value(0),
        trackInventory: const Value(true),
      ));
      final rawInvoice = await buy(100, 20, product: raw);
      final bomId = await db.createBOM(
        finishedProductId: fin,
        bomCode: 'T0-BOM',
        expectedQuantity: 1.0,
        components: [
          {'rawMaterialId': raw, 'quantity': 2.0}
        ],
      );
      final orderId = await db.createManufacturingOrder(
          bomId: bomId,
          orderedQty: 4.0,
          warehouseId: wh,
          startDate: DateTime.now());
      await db.startProduction(orderId);
      await db.completeProduction(orderId, actualProducedQty: 4.0);
      final finAfterMfg = (await db.getProductById(fin))!;
      // ignore: avoid_print
      print('[T0] ت0-9 fin after mfg cost=${finAfterMfg.costPrice} '
          'stock=${finAfterMfg.currentStock}');
      await sell(2, product: fin, price: 100);
      final cogsBefore = await glNet('5211');
      await db.setSetting('enable_negative_sales', 'true');
      final err = await attempt(() => edit(rawInvoice, 100, 30, product: raw));
      // ignore: avoid_print
      print('[T0] ت0-9 raw edit error=$err');
      final finAfterEdit = (await db.getProductById(fin))!;
      final rawAfter = (await db.getProductById(raw))!;
      // ignore: avoid_print
      print('[T0] ت0-9 raw cost=${rawAfter.costPrice} stock=${rawAfter.currentStock} '
          'fin cost=${finAfterEdit.costPrice} cogs=${await glNet('5211') - cogsBefore}');
      expect(finAfterMfg.costPrice, closeTo(_t09.finCostAfterMfg, 0.001),
          reason: 'completeProduction: manufacturing_dao.dart:510-591');
      expect(finAfterEdit.costPrice, closeTo(finAfterMfg.costPrice, 0.001),
          reason: 'تعديل سعر الخامة لا يعيد تسعير المنتج المصنَّع');
      expect(err == null, _t09.editOk);
      expect(rawAfter.costPrice, closeTo(_t09.rawCostAfterEdit, 0.001));
      expect(await glNet('5211') - cogsBefore, closeTo(_t09.cogsDrift, 0.001),
          reason: 'تعديل سعر الخامة بعد استهلاكها بالتصنيع يرحّل قيد «تسوية '
              'تكلفة مخزون سالب» وهمياً (8 وحدات × فرق 10) إلى 5211: الرصيد لم '
              'يُبَع سالباً بل استُهلك بالتصنيع ($_editFlow)');
    });

    test('المواصفة (متخطّى): تعديل سعر الخامة لا يحرّك تكلفة المبيعات '
        'ولا تكلفة المنتج المصنَّع', () async {
      final raw = await db.insertProduct(ProductsCompanion.insert(
          code: 'T0-RAW2',
          name: 'خامة 2',
          salePrice: const Value(0),
          costPrice: const Value(0),
          trackInventory: const Value(true)));
      final fin = await db.insertProduct(ProductsCompanion.insert(
          code: 'T0-FIN2',
          name: 'منتج 2',
          salePrice: const Value(100),
          costPrice: const Value(0),
          trackInventory: const Value(true)));
      final rawInvoice = await buy(100, 20, product: raw);
      final bomId = await db.createBOM(
          finishedProductId: fin,
          bomCode: 'T0-BOM2',
          expectedQuantity: 1.0,
          components: [
            {'rawMaterialId': raw, 'quantity': 2.0}
          ]);
      final orderId = await db.createManufacturingOrder(
          bomId: bomId,
          orderedQty: 4.0,
          warehouseId: wh,
          startDate: DateTime.now());
      await db.startProduction(orderId);
      await db.completeProduction(orderId, actualProducedQty: 4.0);
      await sell(2, product: fin, price: 100);
      final cogsBefore = await glNet('5211');
      await db.setSetting('enable_negative_sales', 'true');
      await edit(rawInvoice, 100, 30, product: raw);
      expect(await glNet('5211') - cogsBefore, closeTo(0, 0.001));
      expect((await db.getProductById(raw))!.costPrice, closeTo(30, 0.001));
    }, skip: _skip1);
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-10 استهلاك وصفة مطعم ثم تعديل سعر الخامة', () {
    test('تجميد: sale_bom_consumptions.unit_cost_at_sale ثابت', () async {
      final raw = await db.insertProduct(ProductsCompanion.insert(
        code: 'T0-MEAT',
        name: 'لحمة ت-0',
        salePrice: const Value(0),
        costPrice: const Value(0),
        trackInventory: const Value(true),
        allowNegativeSale: const Value(true),
      ));
      final meal = await db.insertProduct(ProductsCompanion.insert(
        code: 'T0-MEAL',
        name: 'وجبة ت-0',
        salePrice: const Value(50),
        // createSalesInvoice يرفض بيع صنف متعقَّب بتكلفة صفرية، فتكلفة الوجبة
        // رمزية (20) كما في auto_deplete_for_sale_test؛ والتكلفة الفعلية من الخامة.
        costPrice: const Value(20),
        trackInventory: const Value(true),
        allowNegativeSale: const Value(true),
      ));
      final rawInvoice = await buy(100, 10, product: raw);
      final bomId = await db.createBOM(
        finishedProductId: meal,
        bomCode: 'T0-RECIPE',
        expectedQuantity: 1.0,
        components: [
          {'rawMaterialId': raw, 'quantity': 1.0, 'wastagePercent': 0.0}
        ],
      );
      await (db.update(db.billOfMaterials)..where((b) => b.id.equals(bomId)))
          .write(const BillOfMaterialsCompanion(
        autoDepleteOnSale: Value(true),
        depletionPolicy: Value('always_auto_deplete'),
      ));
      const gid = 'gid-t0-recipe-sale';
      final saleId = await db.createSalesInvoice(
        invoiceNumber: 'T0-RECIPE-1',
        warehouseId: wh,
        userId: editorId,
        subtotal: 250,
        discount: 0,
        tax: 0,
        total: 250,
        paid: 250,
        paymentMethod: 'نقدي',
        branchId: branchId,
        globalId: gid,
        items: [
          SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: meal,
            quantity: 5,
            unitPrice: 50,
            total: 250,
            sortOrder: const Value(1),
          ),
        ],
      );
      final saleItem = (await db.getSalesInvoiceItems(saleId)).first;
      await db.transaction(() async {
        await db.applyAutoDepleteForSale(
          saleInvoiceId: saleId,
          saleGlobalId: gid,
          branchId: branchId,
          shortagePolicy: 'allow_negative',
          items: [
            SaleLineRef(
                saleItemId: saleItem.id,
                productId: meal,
                qty: 5,
                warehouseId: wh),
          ],
        );
      });
      Future<List<double>> costsAtSale() async => [
            for (final r in await db.select(db.saleBomConsumptions).get())
              r.unitCostAtSale
          ];
      final before = await costsAtSale();
      await db.setSetting('enable_negative_sales', 'true');
      final err = await attempt(() => edit(rawInvoice, 100, 25, product: raw));
      // ignore: avoid_print
      print('[T0] ت0-10 raw edit error=$err before=$before '
          'after=${await costsAtSale()} '
          'rawCost=${(await db.getProductById(raw))!.costPrice}');
      expect(before, [10.0], reason: 'لقطة تكلفة الخامة وقت البيع');
      expect(await costsAtSale(), before,
          reason: 'تعديل سعر الخامة لا يمس لقطة الاستهلاك '
              '(manufacturing_dao.dart:1301-1311)');
      expect(err == null, _t10.editOk);
      expect((await db.getProductById(raw))!.costPrice,
          closeTo(_t10.rawCostAfterEdit, 0.001));
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-11 فترة مقفلة', () {
    Future<void> closeMonth(DateTime d) async {
      final n = await (db.update(db.accountingPeriods)
            ..where((p) => p.month.equals(d.month) & p.year.equals(d.year)))
          .write(const AccountingPeriodsCompanion(isClosed: Value(true)));
      expect(n, greaterThan(0), reason: 'فترة الشهر مزروعة في forTesting');
    }

    test('تجميد: فاتورة تاريخها في شهر مقفل ⇒ التعديل يُرفض بلا أثر', () async {
      final first = await buy(100, 10);
      await buy(100, 14);
      final before = await snap();
      await closeMonth(oldDate);
      final err = await attempt(() => edit(first, 100, 12));
      // ignore: avoid_print
      print('[T0] ت0-11a error=$err');
      expect(err, isNotNull, reason: 'purchase_update_dao.dart:125-128');
      expect((await snap()).toString(), before.toString());
    });

    test('تجميد: الشهر الحالي مقفل ⇒ حركة «الآن» ترفض التعديل بلا أثر', () async {
      final first = await buy(100, 10);
      await buy(100, 14);
      final before = await snap();
      await closeMonth(DateTime.now());
      final err = await attempt(() => edit(first, 100, 12));
      // ignore: avoid_print
      print('[T0] ت0-11b error=$err');
      expect(err, isNotNull,
          reason: 'inventory_dao.dart:193-203: الفحص بتاريخ الحركة (الآن) '
              'وليس بتاريخ الفاتورة');
      expect(err.toString(), contains('فترة محاسبية مغلقة'));
      expect((await snap()).toString(), before.toString());
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-12 الصلاحيات', () {
    test('تجميد: مستخدم بلا purchases_edit، وهوية فارغة ⇒ رفض بلا أثر',
        () async {
      final first = await buy(100, 10);
      final roleId = await db.into(db.roles).insert(RolesCompanion.insert(
          name: 'دور بلا تعديل ت-0', isSystemRole: const Value(false)));
      final plain = await db.createUser(
          username: 't0plain',
          password: 'pw-t0-plain',
          displayName: 'مستخدم بلا صلاحية',
          roleId: roleId);
      final before = await snap();
      final e1 = await attempt(() => edit(first, 100, 12, userId: plain));
      // ignore: avoid_print
      print('[T0] ت0-12 plain=$e1');
      expect(e1, isNotNull, reason: 'purchase_update_dao.dart:75-81');
      final e2 = await attempt(() => db.updatePurchaseInvoice(
            invoiceId: first,
            supplierId: supplierId,
            warehouseId: wh,
            paid: 0,
            paymentMethod: 'credit',
            items: [
              PurchaseInvoiceItemsCompanion.insert(
                  invoiceId: first,
                  productId: productId,
                  quantity: 100,
                  unitCost: 12,
                  total: 1200),
            ],
          ));
      // ignore: avoid_print
      print('[T0] ت0-12 null user=$e2');
      expect(e2, isNotNull, reason: 'userId == null يُرفض');
      expect((await snap()).toString(), before.toString());
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-13 فشل في منتصف التعديل', () {
    test('تجميد: الذرّية — استثناء بعد عكس المخزون القديم يتراجع كل شيء',
        () async {
      final exp = await db.insertProduct(ProductsCompanion.insert(
        code: 'T0-EXP',
        name: 'صنف بصلاحية ت-0',
        salePrice: const Value(20),
        costPrice: const Value(0),
        trackInventory: const Value(true),
        trackExpiry: const Value(true),
      ));
      final first = await buy(100, 10);
      await buy(100, 14);
      final before = await snap();
      final movesAll = (await db.customSelect(
              'SELECT COUNT(*) c FROM stock_movements').getSingle())
          .data['c'];
      final party = (await db.getPartyById(supplierId))!.balance;
      // سطر جديد لصنف يتتبع الصلاحية بلا دفعة: يرمي StateError بعد عكس
      // المخزون القديم وكتابة الترويسة (purchase_update_dao.dart:389-396).
      final err = await attempt(() => db.updatePurchaseInvoice(
            invoiceId: first,
            supplierId: supplierId,
            warehouseId: wh,
            paid: 0,
            paymentMethod: 'credit',
            userId: editorId,
            items: [
              PurchaseInvoiceItemsCompanion.insert(
                  invoiceId: first,
                  productId: exp,
                  quantity: 5,
                  unitCost: 7,
                  total: 35),
            ],
          ));
      // ignore: avoid_print
      print('[T0] ت0-13 error=$err');
      expect(err, isA<StateError>());
      final after = await snap();
      expect(after.toString(), before.toString());
      expect((await db.customSelect('SELECT COUNT(*) c FROM stock_movements')
              .getSingle())
          .data['c'], movesAll);
      expect((await db.getPartyById(supplierId))!.balance, closeTo(party, 0.001));
      expect((await db.getPurchaseInvoiceItems(first)).single.unitCost,
          closeTo(10, 0.001),
          reason: 'سطر الفاتورة الأصلي سليم');
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-14 بيع من رصيد سالب ثم شراء (PUR-04)', () {
    test('تجميد: ما يحدث فعلاً لمتوسط التكلفة وقيد التسوية', () async {
      await buy(1, 10);
      await db.setSetting('enable_negative_sales', 'true');
      await sell(6); // رصيد -5 بتكلفة 10
      final mid = await snap();
      log('ت0-14 mid', mid);
      await buy(10, 12);
      final s = await snap();
      log('ت0-14 after', s);
      final adj = await db.customSelect(
        "SELECT COUNT(*) c FROM journal_entries WHERE reference_type "
        "LIKE '%negative%'",
      ).getSingle();
      // ignore: avoid_print
      print('[T0] ت0-14 negative-adjustment JEs=${adj.data['c']}');
      expect(mid.stock, closeTo(-5, 0.001));
      expect(s.stock, closeTo(5, 0.001));
      expect(s.cost, closeTo(_t14.cost, 0.001), reason: _wacIn);
      expect(s.book, closeTo(_t14.book, 0.001));
      expect(s.inv, closeTo(_t14.inv, 0.001));
      expect(s.delta, closeTo(_t14.delta, 0.001));
      expect(adj.data['c'], _t14.adjJes);
    });

    test('المواصفة PUR-04 (متخطّى): WAC=12 و1136 = 5×12 = 60', () async {
      await buy(1, 10);
      await db.setSetting('enable_negative_sales', 'true');
      await sell(6);
      await buy(10, 12);
      final s = await snap();
      expect(s.cost, closeTo(12, 0.001));
      expect(s.inv, closeTo(60, 0.05));
    }, skip: _skip1);
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-17 مرآة العميل', () {
    test('عميل يسحب products وstock_movements بعد ت0-3 ويطابق المضيف', () async {
      final first = await scenario1();
      await db.setSetting('enable_negative_sales', 'true');
      await edit(first, 100, 12);
      final host = await snap();

      final client = AppDatabase.forTesting();
      addTearDown(client.close);
      final handler = ApiHandler(db);
      DeltaPullService.instance.initialize(client);

      Future<List<Map<String, dynamic>>> pull(String table) async {
        final r = await Future.value(handler.buildRouter().call(shelf.Request(
          'GET',
          Uri.parse('http://localhost/api/sync/pull?table=$table'),
          headers: {'x-client-schema': '${db.schemaVersion}'},
          context: {ApiUserCtx.userIdKey: editorId},
        )));
        final text = await r.readAsString();
        expect(r.statusCode, 200, reason: text);
        final b = jsonDecode(text) as Map<String, dynamic>;
        expect(b['hasMore'], false, reason: '$table في صفحة واحدة');
        return (b['rows'] as List).cast<Map<String, dynamic>>();
      }

      for (final t in const ['products', 'stock_movements']) {
        for (final row in await pull(t)) {
          await DeltaPullService.instance.upsertRowForTest(t, row);
        }
      }

      final cp = await client
          .customSelect('SELECT cost_price c, current_stock s FROM products '
              "WHERE code = 'T0-P'")
          .getSingle();
      final cbook = (await client
              .customSelect('SELECT COALESCE(SUM(quantity*unit_cost),0) b, '
                  'COUNT(*) n FROM stock_movements')
              .getSingle())
          .data;
      // ignore: avoid_print
      print('[T0] ت0-17 host cost=${host.cost} stock=${host.stock} '
          'book=${host.book} moves=${host.moves} | client cost=${cp.data['c']} '
          'stock=${cp.data['s']} book=${cbook['b']} moves=${cbook['n']}');
      expect(cp.data['c'] as num, closeTo(host.cost, 0.001));
      expect(cp.data['s'] as num, closeTo(host.stock, 0.001));
      expect(cbook['b'] as num, closeTo(host.book, 0.001));
      expect(cbook['n'], host.moves);
      // حركة بحركة، بالمعرّف العالمي: الكمية وتكلفة الوحدة.
      final hostMoves = await db.customSelect(
          'SELECT global_id g, quantity q, unit_cost u FROM stock_movements '
          'ORDER BY global_id').get();
      final clientMoves = await client.customSelect(
          'SELECT global_id g, quantity q, unit_cost u FROM stock_movements '
          'ORDER BY global_id').get();
      expect([for (final r in clientMoves) '${r.data['g']}|${r.data['q']}|${r.data['u']}'],
          [for (final r in hostMoves) '${r.data['g']}|${r.data['q']}|${r.data['u']}']);
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  group('ت0-15 تكلفة محمَّلة بعد بيع جزء', () {
    test('تجميد: 100 محمَّلة على دفعة بيع 60% منها: الكل للباقي', () async {
      final inv = await buy(100, 10);
      await sell(60);
      final before = await snap();
      final freight = await db.insertParty(PartiesCompanion.insert(
          name: 'شحن ت-0',
          isCustomer: const Value(false),
          isSupplier: const Value(true)));
      final sheet = await db.createLandedCostSheet(
          purchaseInvoiceId: inv, sheetNumber: 'T0-LC-1');
      await db.addLandedCostItem(
          sheetId: sheet,
          costType: 'freight',
          description: 'شحن',
          amount: 100,
          supplierPartyId: freight);
      await db.calculateAllocations(sheet);
      await db.applyLandedCost(sheet);
      final s = await snap();
      log('ت0-15 before', before);
      log('ت0-15 after', s);
      // المواصفة (cost_engine.txt:272): 60/40 ⇒ تكلفة مبيعات 600+60=660، مخزون 400+40.
      // الكود: يُوزَّع على الموجود الحالي وحده (inventory_dao.dart:735-766).
      expect(s.cogs - before.cogs, closeTo(0, 0.001),
          reason: 'لا شيء لتكلفة المبيعات: 0 بدل 60');
      expect(s.inv - before.inv, closeTo(100, 0.001), reason: 'كلها للمخزون: 100 بدل 40');
      expect(s.cost, closeTo(_t15.cost, 0.001));
      expect(s.book, closeTo(before.book, 0.001),
          reason: 'لا حركة كمية: الدفتر لا يتغير');
      expect(s.delta, closeTo(_t15.delta, 0.001));
    });

    test('المواصفة (متخطّى): 60 لتكلفة المبيعات و40 للمخزون', () async {
      final inv = await buy(100, 10);
      await sell(60);
      final before = await snap();
      final sheet = await db.createLandedCostSheet(
          purchaseInvoiceId: inv, sheetNumber: 'T0-LC-2');
      await db.addLandedCostItem(
          sheetId: sheet,
          costType: 'freight',
          description: 'شحن',
          amount: 100,
          supplierPartyId: null);
      await db.calculateAllocations(sheet);
      await db.applyLandedCost(sheet);
      final s = await snap();
      expect(s.cogs - before.cogs, closeTo(60, 0.001));
      expect(s.inv - before.inv, closeTo(40, 0.001));
    }, skip: _skip1);
  });
}

// ═══════════════════════════════════════════════════════════════════════════
// القيم المثبَّتة بعد التشغيل (تُملأ من التشغيل الفعلي؛ انظر التقرير).
// ═══════════════════════════════════════════════════════════════════════════
// ملاحظة: الوثيقة توقّعت في ت0-3 أستاذاً ≈1,160 وتكلفة مبيعات 1,440 وانحرافاً 200؛
// الفعلي 1,120 / 1,480 / -160 لأن تعديل الفاتورة يرحّل قيد «تسوية تكلفة المخزون
// السالب» (40) لم تحسبه الوثيقة (purchase_update_dao.dart:199-210,516-525).
const _t03 = _Exp(cost: 12, stock: 80, book: 960, inv: 1120, cogs: 1480, delta: -160);
const _t04 = _Exp(cost: 13, book: 2200, inv: 2600, delta: 0);
const _t05 = _Exp(
    cost: 9.428571428571429, stock: 70, book: 660, inv: 860, delta: -200);
const _t06 = _Exp(cost: 12, stock: 200, book: 2000, inv: 2400, delta: 0);
const _t07v = _Exp(cost: 10, book: 1000, inv: 1000, delta: 0);
const _t07vs =
    _Exp(ok: true, cost: 12, stock: -20, book: -440, inv: -440, delta: 200);
const _t07r = _Exp(ok: true, cost: 80, stock: 15, book: 1200, inv: 1200, delta: 0);
const _t09 = _Exp(
    finCostAfterMfg: 40,
    editOk: true,
    rawCostAfterEdit: 30.869565217391305,
    cogsDrift: 80);
const _t10 = _Exp(editOk: true, rawCostAfterEdit: 2450 / 95);
const _t14 = _Exp(cost: 14, book: 70, inv: 60, cogs: 70, delta: 10, adjJes: 1);
const _t15 = _Exp(cost: 12.5, delta: 0);

class _Exp {
  const _Exp({
    this.ok = false,
    this.editOk = false,
    this.cost = 0,
    this.stock = 0,
    this.book = 0,
    this.inv = 0,
    this.cogs = 0,
    this.delta = 0,
    this.finCostAfterMfg = 0,
    this.rawCostAfterEdit = 0,
    this.cogsDrift = 0,
    this.adjJes = 0,
  });
  final bool ok;
  final bool editOk;
  final double cost, stock, book, inv, cogs, delta;
  final double finCostAfterMfg, rawCostAfterEdit, cogsDrift;
  final int adjJes;
}

class _Snap {
  _Snap({
    required this.cost,
    required this.stock,
    required this.book,
    required this.inv,
    required this.cogs,
    required this.delta,
    required this.glBalance,
    required this.moves,
    required this.jes,
    required this.supplier,
  });
  final double cost, stock, book, inv, cogs, delta, glBalance, supplier;
  final int moves, jes;

  /// انحراف دفتر الحركات عن حساب المخزون في الأستاذ (ما سمّته الوثيقة «انحراف»).
  /// ≠ `delta` الذي تعيده `getInventoryGlReconciliation` (= الكمية × التكلفة − الأستاذ).
  double get gap => book - inv;
  @override
  String toString() =>
      'cost=${cost.toStringAsFixed(4)} stock=$stock book=${book.toStringAsFixed(3)} '
      'inv1136=${inv.toStringAsFixed(3)} cogs5211=${cogs.toStringAsFixed(3)} '
      'delta=${delta.toStringAsFixed(3)} gap(book-inv)=${gap.toStringAsFixed(3)} '
      'gl=${glBalance.toStringAsFixed(3)} '
      'moves=$moves jes=$jes supplier=${supplier.toStringAsFixed(3)}';
}

class _Stubs {
  final parties = _StubParties();
  final treasury = _StubTreasury();
  final product = _StubProduct();
  final inventory = _StubInventory();
  final settings = _StubSettings();
  final audit = _StubAudit();
}

class _StubParties implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('stub: ${inv.memberName}');
}

class _StubTreasury implements ITreasuryRepository {
  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(
          String referenceType, int referenceId) async =>
      [];
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('stub: ${inv.memberName}');
}

class _StubProduct implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('stub: ${inv.memberName}');
}

class _StubInventory implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('stub: ${inv.memberName}');
}

class _StubSettings implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('stub: ${inv.memberName}');
}

class _StubAudit implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('stub: ${inv.memberName}');
}
