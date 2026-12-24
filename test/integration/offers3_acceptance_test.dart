// OFFERS-3 — اختباراتُ القبول ١–١٨ بأرقام `.agents/qa/refs/offers_logic_study.md`
// (الجدول ٤.٣): سلّةٌ حقيقيّة، قاعدةٌ حقيقيّة، وبيعٌ عبر المنسّق بدور «كاشير»
// الافتراضيّ. القبولُ ١٩ («لايت») في `lite_edition_screen_entries_test.dart`.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/material.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/mappers/product_mapper.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/sale_permission_gate.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_offer_messages.dart';
import 'package:picpos_erp/services/printing/printing_models.dart';
import 'package:picpos_erp/services/printing/thermal_receipt_generator.dart';

import '../helpers/arabic_pdf_text.dart';
import '../helpers/pdf_probe.dart';
import '../qa_e2e/qa_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QaWorld q;
  late QaUser cashier;
  late CartController cart;
  late int tea;
  late int sugar;
  late int milk;
  late int breakfast;
  late int milkOffer;

  AppDatabase db() => q.db;
  CartState state() => q.w.container.read(cartControllerProvider);
  List<CartItemEntity> items() => state().items;
  double total() =>
      items().fold(0, (s, i) => s + i.quantity * i.effectivePrice);

  Future<int> offer(String name, double price, List<(int, double)> of,
      {int? maxUses, bool active = true, DateTime? end}) async {
    final id = await db().into(db().offers).insert(OffersCompanion.insert(
        name: name,
        offerPrice: price,
        maxUses: Value(maxUses),
        isActive: Value(active),
        endDate: Value(end)));
    for (final (product, quantity) in of) {
      await db().into(db().offerItems).insert(OfferItemsCompanion.insert(
          offerId: id, productId: product, quantity: quantity));
    }
    return id;
  }

  /// ينتظر استقرارَ جولة العروض (تقرأ القاعدةَ فعلاً).
  Future<void> settle() async {
    for (var i = 0; i < 120; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<ApplyOfferOutcome> request(int offerId) async =>
      cart.applyOffer((await db().getOfferById(offerId))!);

  Future<void> scan(int productId, [double quantity = 1]) async {
    cart.addItem((await db().getProductById(productId))!.toEntity(),
        quantity: quantity);
    await settle();
  }

  int indexOf(int productId, {bool? inOffer}) => items().indexWhere((i) =>
      i.productId == productId &&
      (inOffer == null || (i.offerId != null) == inOffer));

  /// «صنف: كمية × سعر» مرتّبةً، لتُقارَن السلالُ بلا اعتبارٍ لترتيب السطور.
  List<String> lines() => [
        for (final i in items())
          '${i.productId == tea ? 'شاي' : i.productId == sugar ? 'سكر' : 'حليب'}'
              ' ${i.quantity.toStringAsFixed(0)} × '
              '${i.effectivePrice.toStringAsFixed(3)}'
      ]..sort();

  Future<SaleResult> sell({
    double paid = 0,
    bool tax = false,
    bool inclusive = false,
    double headerPercent = 0,
    List<CartItemEntity>? of,
  }) =>
      q.w.sales.completeSalesTransaction(SaleRequest(
        items: of ?? items(),
        warehouseId: q.warehouseId,
        userId: cashier.id,
        paymentMethod: 'cash',
        paidAmount: paid,
        cashAmount: paid,
        taxEnabled: tax,
        taxPercent: 16,
        pricesIncludeTax: inclusive,
        discountPercent: headerPercent,
        cashSafeId: q.cashSafeId,
      ));

  Future<SalesInvoiceData> saved(SaleResult r) async {
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    return (await db().getSalesInvoiceById(r.invoiceId!))!;
  }

  Future<double> refunded() async {
    final rows = await (db().select(db().safeTransactions)
          ..where((t) => t.category.equals('sales_return')))
        .get();
    return rows.fold<double>(0, (s, t) => s + t.amount);
  }

  setUp(() async {
    q = await QaWorld.create();
    cashier = await q.user(QaRole.cashier);
    await q.openShift(cashier, opening: 500);
    tea = await q.w.addProduct('شاي', price: 10, cost: 4, stock: 100);
    sugar = await q.w.addProduct('سكر', price: 5, cost: 2, stock: 100);
    milk = await q.w.addProduct('حليب', price: 6, cost: 3, stock: 100);
    breakfast = await offer('عرض الفطور', 12, [(tea, 1), (sugar, 1)]);
    milkOffer = await offer('عرض الحليب', 12.8, [(tea, 1), (milk, 1)]);
    // المستمعُ يُبقي المزوّدَ حيّاً طولَ الاختبار.
    q.w.container.listen(cartControllerProvider, (_, _) {});
    cart = q.w.container.read(cartControllerProvider.notifier);
    expect(await q.can(cashier, PermissionCodes.posPriceEdit), isFalse,
        reason: 'الكاشيرُ الأساسيّ بلا تعديل سعر — وإلا لا معنى لما يلي');
  });

  tearDown(() => q.dispose());

  test('١) طلبُ عرض الفطور مرّة = 12.000', () async {
    expect(await request(breakfast), ApplyOfferOutcome.added);
    expect(lines(), ['سكر 1 × 4.000', 'شاي 1 × 8.000']);
    expect(total(), closeTo(12, 1e-9));
    expect(items().map((i) => i.note).toSet(), {'عرض: عرض الفطور'});
  });

  test('٢) الطلبُ الثاني يزيد طقماً = 24.000 برسالةٍ تذكر العدد', () async {
    await request(breakfast);
    expect(await request(breakfast), ApplyOfferOutcome.added);
    expect(lines(), ['سكر 2 × 4.000', 'شاي 2 × 8.000']);
    expect(total(), closeTo(24, 1e-9));
    expect(items().map((i) => i.note).toSet(), {'عرض: عرض الفطور x2'});
    expect(
      offerAddedMessage((await db().getOfferById(breakfast))!, state()),
      startsWith('عرض الفطور × 2 = 24.000'),
    );
  });

  test('٣) ثلاثُ مرّات = 36.000', () async {
    for (var i = 0; i < 3; i++) {
      await request(breakfast);
    }
    expect(lines(), ['سكر 3 × 4.000', 'شاي 3 × 8.000']);
    expect(total(), closeTo(36, 1e-9));
  });

  test('٤) عرضان يشتركان في الشاي = 24.800 بأيّ ترتيب', () async {
    await request(breakfast);
    await request(milkOffer);
    expect(total(), closeTo(24.8, 1e-9));
    expect(items().where((i) => i.productId == tea), hasLength(2));
    final forward = lines();

    cart.clearCart();
    await request(milkOffer);
    await request(breakfast);
    expect(lines(), forward);
  });

  for (final (number, offerFirst) in [('٥', true), ('٦', false)]) {
    test(
        '$number) الفطورُ وشايٌ مفرد (${offerFirst ? 'العرضُ أوّلاً' : 'الشايُ أوّلاً'})'
        ' = 22.000', () async {
      if (offerFirst) await request(breakfast);
      await scan(tea);
      if (!offerFirst) await request(breakfast);
      expect(lines(), ['سكر 1 × 4.000', 'شاي 1 × 10.000', 'شاي 1 × 8.000']);
      expect(total(), closeTo(22, 1e-9));
    });
  }

  test('ترتيبُ المسح والطلب لا يغيّر السلّة', () async {
    final steps = <Future<void> Function()>[
      () => request(breakfast),
      () => request(milkOffer),
      () => scan(tea),
      () => scan(sugar),
    ];
    final seen = <String>{};
    for (final order in [
      [0, 1, 2, 3],
      [3, 2, 1, 0],
      [2, 0, 3, 1],
      [1, 3, 0, 2],
    ]) {
      cart.clearCart();
      for (final i in order) {
        await steps[i]();
      }
      seen.add(lines().join(' | '));
    }
    expect(seen, hasLength(1), reason: seen.join('\n'));
  });

  test('٧) الفطور ×2 ثم إنقاصُ السكر إلى 1 = 22.000', () async {
    await request(breakfast);
    await request(breakfast);
    cart.updateQuantity(indexOf(sugar), 1);
    await settle();
    expect(lines(), ['سكر 1 × 4.000', 'شاي 1 × 10.000', 'شاي 1 × 8.000']);
    expect(total(), closeTo(22, 1e-9));
    expect(items()[indexOf(tea, inOffer: true)].note, 'عرض: عرض الفطور');
  });

  test('٨) حذفُ السكر يعيد الشايَ إلى 10.000 بلا اسم عرض', () async {
    await request(breakfast);
    cart.removeFromCart(indexOf(sugar));
    await settle();
    expect(lines(), ['شاي 1 × 10.000']);
    expect(items().single.offerId, isNull);
    expect(items().single.note, isNull);
  });

  for (final (number, label, inclusive, grand, tax) in [
    ('٩', 'مضافة', false, 27.84, 3.84),
    ('١٠', 'شاملة', true, 24.0, 3.310),
  ]) {
    test('$number) الفطور ×2 بضريبة 16% $label = ${grand.toStringAsFixed(3)}',
        () async {
      await request(breakfast);
      await request(breakfast);
      final inv =
          await saved(await sell(paid: grand, tax: true, inclusive: inclusive));
      expect(inv.total, closeTo(grand, 1e-9));
      expect(inv.tax, closeTo(tax, 1e-9));
    });
  }

  test('١١) خصمُ فاتورة 10% = 10.800؛ المرتجعُ 7.200 ثم 3.600 لا أكثر', () async {
    await q.grant(cashier, PermissionCodes.posDiscount);
    await q.grant(cashier, PermissionCodes.posReturn);
    await request(breakfast);
    final inv = await saved(await sell(paid: 10.8, headerPercent: 10));
    expect(inv.total, closeTo(10.8, 1e-9));

    expect(await q.returnInvoice(cashier, inv.id, {tea: 1}), isTrue);
    expect(await refunded(), closeTo(7.2, 1e-9));
    expect(await q.returnInvoice(cashier, inv.id, {sugar: 1}), isTrue);
    expect(await refunded(), closeTo(10.8, 1e-9));
  });

  group('مرتجعُ صنفٍ على سطرين (في العرض ومفرداً) — المدفوع 22.000', () {
    late SalesInvoiceData inv;
    late SalesInvoiceItem offerTea;
    late SalesInvoiceItem plainTea;
    late SalesInvoiceItem offerSugar;

    Future<bool> giveBack(SalesInvoiceItem line) async =>
        q.w.container.read(returnsRepositoryProvider).processSalesReturn(
          invoice: (await db().getSalesInvoiceById(inv.id))!,
          returnQuantities: {line.id: 1},
          productCache: {
            line.productId:
                (await db().getProductById(line.productId))!.toEntity()
          },
          userId: cashier.id,
          userName: 'كاشير',
        );

    setUp(() async {
      await q.grant(cashier, PermissionCodes.posReturn);
      await request(breakfast);
      await scan(tea);
      inv = await saved(await sell(paid: 22));
      final sold = await db().getSalesInvoiceItems(inv.id);
      offerTea = sold.firstWhere((i) => i.unitPrice == 8);
      plainTea = sold.firstWhere((i) => i.unitPrice == 10);
      offerSugar = sold.firstWhere((i) => i.unitPrice == 4);
    });

    test('سطراً سطراً بأيّ ترتيبٍ يردّ 22.000 بالضبط', () async {
      for (final line in [offerTea, plainTea, offerSugar]) {
        expect(await giveBack(line), isTrue);
      }
      expect(await refunded(), closeTo(22, 1e-9));
    });

    test('إرجاعُ السطر الأغلى مرّتين لا يفتح ردّاً فوق المدفوع', () async {
      await giveBack(plainTea);
      await giveBack(plainTea);
      await expectLater(giveBack(offerSugar), throwsA(anything));
      expect(await refunded(), closeTo(20, 1e-9));
    });

    test('بعد إلغاء المرتجع يُحسَب ما تلاه وحدَه، بلا حجبٍ ولا زيادة', () async {
      await q.grant(cashier, PermissionCodes.salesReturnDelete);
      await giveBack(plainTea);
      await q.w.container.read(returnsRepositoryProvider).cancelSalesReturn(
            invoice: (await db().getSalesInvoiceById(inv.id))!,
            userId: cashier.id,
            userName: 'كاشير',
          );

      expect(await giveBack(plainTea), isTrue);
      expect(await giveBack(plainTea), isTrue);
      await expectLater(giveBack(offerSugar), throwsA(anything),
          reason: '20.000 + 4.000 فوق المدفوع');
      final logged = await (db().select(db().activityLogs)
            ..where((l) => l.action.equals('refund')))
          .get();
      expect(logged.skip(1).fold<double>(0, (s, l) => s + l.amount!),
          closeTo(20, 1e-9));
    });
  });

  group('مجموعُ الأطقم = سعر العرض بثلاث خانات', () {
    test('١٢) ثلاثةُ أصنافٍ بـ5.000 وعرضٌ بـ10.000 مرّتين = 20.000', () async {
      final trio = [
        for (final c in ['X', 'Y', 'Z'])
          await q.w.addProduct(c, price: 5, cost: 1, stock: 50)
      ];
      final id = await offer('ثلاثي', 10, [for (final p in trio) (p, 1)]);
      await request(id);
      await request(id);
      expect(total(), closeTo(20, 1e-9));
      expect((await saved(await sell(paid: 20))).total, closeTo(20, 1e-9));
    });

    test('صنفٌ واحدٌ كميتُه 3 بـ10.000: سطران، والمرتجعُ الجزئيّ لا يزيد',
        () async {
      await q.grant(cashier, PermissionCodes.posReturn);
      final p = await q.w.addProduct('X', price: 5, cost: 1, stock: 50);
      final id = await offer('3 بعشرة', 10, [(p, 3)]);
      await request(id);
      expect(items().map((i) => i.effectivePrice).toSet(), {3.333, 3.334});
      expect(total(), closeTo(10, 1e-9));
      final inv = await saved(await sell(paid: 10));
      expect(inv.total, closeTo(10, 1e-9));

      final sold = await db().getSalesInvoiceItems(inv.id);
      for (final line in sold) {
        await q.w.container.read(returnsRepositoryProvider).processSalesReturn(
          invoice: (await db().getSalesInvoiceById(inv.id))!,
          returnQuantities: {line.id: line.quantity},
          productCache: {p: (await db().getProductById(p))!.toEntity()},
          userId: cashier.id,
          userName: 'كاشير',
        );
        expect(await refunded(), lessThanOrEqualTo(10 + 1e-9));
      }
      expect(await refunded(), closeTo(10, 1e-9));
    });
  });

  test('١٣) مسحُ شاي، سكر، شاي، سكر = 24.000 و«x2»', () async {
    for (final p in [tea, sugar, tea, sugar]) {
      await scan(p);
    }
    expect(lines(), ['سكر 2 × 4.000', 'شاي 2 × 8.000']);
    expect(items().map((i) => i.note).toSet(), {'عرض: عرض الفطور x2'});
  });

  test('١٤) كاشيرٌ بلا pos_price_edit يبيع ×2: المخزونُ والقيدُ والعدّاد',
      () async {
    await request(breakfast);
    await request(breakfast);
    final inv = await saved(await sell(paid: 24));
    expect(inv.total, closeTo(24, 1e-9));
    expect(await q.w.stock(tea), 98);
    expect(await q.w.stock(sugar), 98);
    expect(await q.w.unbalancedEntries(), isEmpty);
    expect((await db().getOfferById(breakfast))!.currentUses, 2,
        reason: 'كلُّ طقمٍ استخدام');
  });

  group('١٥) لا ثغرةَ في سعر العرض', () {
    Future<void> refused(List<CartItemEntity> forged, String why) async {
      final before = await q.snapshot();
      final r = await sell(of: forged, paid: 0);
      expect(permissionDeniedCodeOf(r.errorMessage),
          PermissionCodes.posPriceEdit,
          reason: '$why: ${r.errorMessage}');
      await q.expectNoEffect(before, why: why);
      expect((await db().getOfferById(breakfast))!.currentUses, 0);
    }

    test('تعديلُ سعر سطر العرض إلى 1.000 من الشاشة يُرفَض عند الحفظ', () async {
      await request(breakfast);
      cart.updatePrice(indexOf(tea), 1);
      await settle();
      expect(items()[indexOf(tea)].effectivePrice, 1);
      expect(items()[indexOf(sugar)].effectivePrice, 5,
          reason: 'انكسر الطقمُ فعاد السكرُ لسعره');
      await refused(items(), 'سعرٌ يدويّ');
    });

    test('سعرٌ مزوّر يحمل معرّفَ عرضٍ ساري', () async {
      await request(breakfast);
      final good = items();
      final t = good[indexOf(tea)];
      final s = good[indexOf(sugar)];
      await refused([t.copyWith(customPrice: 1), s], 'سعرٌ أقلّ');
      await refused([t], 'نصفُ طقم');
      await refused([t.copyWith(quantity: 2), s], 'كميةٌ زائدة بسعر العرض');
      await refused(
          [t.copyWith(customPrice: 7), s.copyWith(customPrice: 4)], 'مجموعٌ أقلّ');
      await refused([
        for (final i in good) i.copyWith(clearOffer: true)
      ], 'ملاحظةُ العرض بلا معرّفه');
      await refused(
          [for (final i in good) i.copyWith(offerId: 999)], 'عرضٌ غيرُ موجود');
      await refused(
          [for (final i in good) i.copyWith(offerId: milkOffer)], 'عرضٌ آخر');
      expect((await sell(paid: 12)).isSuccess, isTrue, reason: 'السليمُ يمرّ');
    });

    test('عرضٌ أُوقف أو رُفع سعرُه بعد وضعه في السلّة', () async {
      await request(breakfast);
      final inCart = items();
      await db().toggleOfferStatus(breakfast, false);
      await refused(inCart, 'موقوف');
      await db().toggleOfferStatus(breakfast, true);
      await (db().update(db().offers)..where((o) => o.id.equals(breakfast)))
          .write(const OffersCompanion(offerPrice: Value(13)));
      await refused(inCart, 'تغيّر السعر');
    });
  });

  group('١٦) عرضٌ لا يسري يُرفَض بسببه والسلّةُ لا تتغيّر', () {
    test('موقوفٌ ومنتهٍ', () async {
      await scan(milk);
      final before = lines();
      final stopped = await offer('موقوف', 9, [(tea, 1)], active: false);
      final ended = await offer('قديم', 9, [(tea, 1)],
          end: DateTime.now().subtract(const Duration(days: 3)));
      for (final (id, outcome, text) in [
        (stopped, ApplyOfferOutcome.inactive, 'موقوف'),
        (ended, ApplyOfferOutcome.expired, 'انتهى'),
      ]) {
        final got = await request(id);
        expect(got, outcome);
        expect(offerRefusalMessage((await db().getOfferById(id))!, got),
            contains(text));
        expect(lines(), before);
      }
    });

    test('الحدُّ الأقصى يُعَدّ بالطقم: 3 يسمح بثلاثةٍ لا بأربعة', () async {
      await (db().update(db().offers)..where((o) => o.id.equals(breakfast)))
          .write(const OffersCompanion(maxUses: Value(3)));
      await request(breakfast);
      await request(breakfast);
      await saved(await sell(paid: 24));
      cart.clearCart();

      expect(await request(breakfast), ApplyOfferOutcome.added);
      expect(await request(breakfast), ApplyOfferOutcome.exhausted);
      await scan(tea);
      await scan(sugar);
      expect(total(), closeTo(27, 1e-9),
          reason: 'طقمٌ واحدٌ باقٍ، والباقي بسعره');
      await saved(await sell(paid: 27));
      expect((await db().getOfferById(breakfast))!.currentUses, 3);
    });
  });

  test('١٧) تعليقُ ×2 ثم استرجاعُها: 24.000، ويزيد عليها طقمٌ ثالث', () async {
    await request(breakfast);
    await request(breakfast);
    expect(await cart.holdOrder(), isNotNull);
    expect(items(), isEmpty);
    final held = await db().select(db().heldOrders).get();
    await cart.retrieveHeldOrder(held.single.id);
    await settle();
    expect(lines(), ['سكر 2 × 4.000', 'شاي 2 × 8.000']);
    expect(items().map((i) => i.note).toSet(), {'عرض: عرض الفطور x2'});
    await request(breakfast);
    expect(total(), closeTo(36, 1e-9));
    await saved(await sell(paid: 36));
  });

  test('١٨) الواجهةُ الإنجليزيّة: عرضٌ ثم شايٌ مفرد = 22.000 ويُباع', () async {
    I18nCatalog.setCatalog(Map<String, String>.from(
        jsonDecode(File('assets/i18n/en.json').readAsStringSync()) as Map));
    I18nCatalog.setLocale(const Locale('en'));
    addTearDown(() => I18nCatalog.setLocale(const Locale('ar', 'EG')));
    await request(breakfast);
    await scan(tea);
    expect(lines(), ['سكر 1 × 4.000', 'شاي 1 × 10.000', 'شاي 1 × 8.000']);
    expect(items()[indexOf(sugar)].note, 'Offer: عرض الفطور');
    expect((await saved(await sell(paid: 22))).total, closeTo(22, 1e-9));
  });

  test('الإيصالُ الحراريّ: سطورُ الأصناف واسمُ العرض وعددُ مرّاته', () async {
    await request(breakfast);
    await request(breakfast);
    final inv = await saved(await sell(paid: 24));
    final data = (await q.w.container
        .read(salesRepositoryProvider)
        .getSalesPrintData(inv.id))!;
    final printed = await ThermalReceiptGenerator.printThermalReceipt(
      invoiceNumber: data.invoiceNumber,
      date: data.date,
      items: [
        for (final i in data.items)
          InvoiceItem(
              name: i.name,
              quantity: i.quantity,
              price: i.price,
              total: i.total,
              note: i.note)
      ],
      total: data.total,
      paid: data.paid,
      change: 0,
      debugBuildOnly: true,
    );
    final paper = deshapeArabic(
        probePdf(printed.bytes).allTexts.map((t) => t.text).join(' '));
    expect(paper, contains('الفطور'));
    expect(RegExp('x2').allMatches(paper), hasLength(2), reason: paper);
    for (final amount in ['8.000', '16.000', '4.000', '24.000']) {
      expect(paper, contains(amount));
    }
  });
}
