// PUR-1 — «لا أستطيع كتابة سعر الصنف في فاتورة الشراء».
//
// ما يكتبه المستخدمُ في سطر الفاتورة هو ما يُحفَظ، بأيّ طريقةٍ غادر الحقل:
// Enter أو Tab أو نقرةٍ خارجه أو F9 مباشرةً. والنصفُ الثاني على قاعدةٍ حقيقيّة:
// السعرُ المكتوب (لا سعرُ البطاقة) هو سعرُ السطر والقيدُ ومتوسّطُ التكلفة.
import 'package:drift/drift.dart' hide isNull, isNotNull, Column;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart'
    show databaseProvider, purchasesRepositoryProvider;
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';

typedef _Save = ({List<Map<String, dynamic>> items, double net, double paid});

const _price = ValueKey('price_1');
const _qty = ValueKey('qty_1');
const _discount = ValueKey('discount_1');

/// طرقُ مغادرة الحقل ثمّ الحفظ.
enum _Leave { enter, tab, clickOutside, f9, saveButton }

Future<List<_Save>> _pump(
  WidgetTester tester, {
  int productId = 1,
  double costPrice = 60,
  bool costEditable = true,
  PicPosInvoiceKind kind = PicPosInvoiceKind.purchase,
  List<PicPosInvoiceLine>? lines,
}) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final saves = <_Save>[];
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) =>
        Directionality(textDirection: TextDirection.rtl, child: child!),
    home: Scaffold(
      body: PicPosInvoiceForm(
        kind: kind,
        purchaseCostEditable: costEditable,
        parties: const [PicPosPartyOption(id: 5, name: 'مورد', meta: '')],
        products: [
          PicPosProductOption(
              id: productId,
              name: 'صنف تجريبي',
              salePrice: 100,
              costPrice: costPrice),
        ],
        warehouses: const [PicPosWarehouseOption(id: 1, name: 'المخزن')],
        costCenters: const [],
        systemTaxRate: 0,
        invoiceNumberPreview: 'PUR-1',
        onCancel: () {},
        initial: PicPosInvoiceInitial(
          partyId: 5,
          warehouseId: 1,
          paymentMethod: 'credit',
          lines: lines ??
              [
                PicPosInvoiceLine(
                    productId: productId,
                    productName: 'صنف تجريبي',
                    quantity: 1,
                    unitPrice: costPrice),
              ],
        ),
        onSave: ({
          required partyId,
          required supplierInvoiceNumber,
          required date,
          required subtotal,
          required discount,
          required tax,
          required net,
          required paid,
          required notes,
          required items,
          required warehouseId,
          required costCenterId,
          required paymentMethod,
          required printAfterSave,
          required sourceOrderId,
        }) async =>
            saves.add((items: items, net: net, paid: paid)),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return saves;
}

/// يكتب ثمّ يرسم إطاراً — كما يقع بين يدِ المستخدم ونقرتِه التالية.
Future<void> _type(WidgetTester tester, Finder field, String text) async {
  await tester.enterText(field, text);
  await tester.pump();
}

Future<void> _leave(WidgetTester tester, _Leave how) async {
  switch (how) {
    case _Leave.enter:
      await tester.testTextInput.receiveAction(TextInputAction.done);
    case _Leave.tab:
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    case _Leave.clickOutside:
      await tester.tapAt(tester.getCenter(find.text('فاتورة مشتريات')));
    case _Leave.f9:
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    case _Leave.saveButton:
      break;
  }
  await tester.pumpAndSettle();
}

/// يحفظ بالزرّ — إلّا حين كانت المغادرةُ نفسُها هي F9.
Future<void> _save(WidgetTester tester, _Leave how) async {
  if (how == _Leave.f9) return;
  await tester.tap(find.byKey(const Key('picpos_invoice_approve')));
  await tester.pumpAndSettle();
}

String _text(WidgetTester tester, Key key) {
  final finder = find.descendant(
      of: find.byKey(key), matching: find.byType(EditableText), matchRoot: true);
  return tester.widget<EditableText>(finder.first).controller.text;
}

void main() {
  group('المكتوبُ في السطر يُحفَظ', () {
    for (final how in _Leave.values) {
      testWidgets('السعر — ${how.name}', (tester) async {
        final saves = await _pump(tester);
        await _type(tester, find.byKey(_price), '75.5');
        await _leave(tester, how);
        // التثبيتُ وقع عند المغادرة نفسِها لا عند زرّ الحفظ.
        if (how != _Leave.saveButton && how != _Leave.f9) {
          expect(_text(tester, _price),
              75.5.toStringAsFixed(AppConstants.decimalPlaces));
        }
        await _save(tester, how);
        expect(saves.single.items.single['unitCost'], 75.5);
        expect(saves.single.net, 75.5);
      });

      testWidgets('الكمّيّة — ${how.name}', (tester) async {
        final saves = await _pump(tester);
        await _type(tester, find.byKey(_qty), '7');
        await _leave(tester, how);
        await _save(tester, how);
        expect(saves.single.items.single['quantity'], 7);
      });

      testWidgets('الخصم — ${how.name}', (tester) async {
        final saves = await _pump(tester);
        await _type(tester, find.byKey(_discount), '10');
        await _leave(tester, how);
        await _save(tester, how);
        expect(saves.single.items.single['discount'], 10);
        expect(saves.single.net, 50);
      });
    }

    testWidgets('سعرُ البيع — F9', (tester) async {
      final saves = await _pump(tester, kind: PicPosInvoiceKind.sales);
      await _type(tester, find.byKey(_price), '75.5');
      await _leave(tester, _Leave.f9);
      expect(saves.single.items.single['unitPrice'], 75.5);
    });

    testWidgets('الأرقامُ العربيّةُ والفاصلةُ العربيّة', (tester) async {
      final saves = await _pump(tester);
      await _type(tester, find.byKey(_price), '٧٥٫٥');
      await _leave(tester, _Leave.tab);
      await _type(tester, find.byKey(_discount), '٥٫٥');
      await _leave(tester, _Leave.f9);
      expect(saves.single.items.single['unitCost'], 75.5);
      expect(saves.single.items.single['discount'], 5.5);
    });

    testWidgets('خصمٌ بالنسبة يُلتزم بلا Enter', (tester) async {
      final saves = await _pump(tester);
      await tester.tap(find.byKey(const ValueKey('discount_mode_1')));
      await tester.pump();
      await _type(tester, find.byKey(_discount), '10');
      await _leave(tester, _Leave.f9);
      expect(saves.single.items.single['discount'], 6);
    });

    testWidgets('إعادةُ الرسم أثناء الكتابة لا تمحو المكتوبَ ولا تنقل المؤشّر',
        (tester) async {
      await _pump(tester);
      await tester.tap(find.byKey(_price));
      await tester.pump();
      tester.testTextInput.updateEditingValue(const TextEditingValue(
          text: '7.', selection: TextSelection.collapsed(offset: 1)));
      await tester.pump();
      // حقلٌ آخرُ في الشاشة يعيد رسمَ النموذج كلِّه.
      tester.widget<TextField>(find.byKey(
          const Key('picpos_invoice_discount_field'))).controller!.text = '1';
      await tester.pump();
      final field = tester.widget<TextField>(find.byKey(_price));
      expect(field.controller!.text, '7.');
      expect(field.controller!.selection.baseOffset, 1);
    });

    testWidgets('مغادرةٌ بلا كتابةٍ لا تقرّب السعرَ المخزَّن', (tester) async {
      final saves = await _pump(tester, costPrice: 12.3456789);
      await tester.tap(find.byKey(_price));
      await tester.pump();
      await _leave(tester, _Leave.enter);
      await _save(tester, _Leave.enter);
      expect(saves.single.items.single['unitCost'], 12.3456789);
    });

    testWidgets('نصٌّ لا يُقرأ يعود إلى السعر السابق', (tester) async {
      final saves = await _pump(tester);
      await _type(tester, find.byKey(_price), '');
      await _leave(tester, _Leave.tab);
      expect(_text(tester, _price),
          60.0.toStringAsFixed(AppConstants.decimalPlaces));
      await _save(tester, _Leave.tab);
      expect(saves.single.items.single['unitCost'], 60);
    });

    testWidgets('حذفُ سطرٍ سابقٍ لا ينقل قيمَه إلى التالي', (tester) async {
      final saves = await _pump(tester, lines: const [
        PicPosInvoiceLine(
            productId: 2, productName: 'أ', quantity: 1, unitPrice: 5),
        PicPosInvoiceLine(
            productId: 1, productName: 'ب', quantity: 1, unitPrice: 60),
      ]);
      await _type(tester, find.byKey(_price), '75');
      final trash = find.descendant(
          of: find.byKey(const ValueKey('picpos_line_row_2')),
          matching: find.byKey(const ValueKey('remove_line_2')));
      await tester.tap(trash);
      await tester.pumpAndSettle();
      expect(_text(tester, _price),
          75.0.toStringAsFixed(AppConstants.decimalPlaces));
      await _save(tester, _Leave.saveButton);
      expect(saves.single.items.single['unitCost'], 75);
    });
  });

  group('نقرةٌ في السطر لا تمحو المكتوبَ ولا تسبقه', () {
    testWidgets('«+» بعد كتابة الكمّيّة', (tester) async {
      final saves = await _pump(tester);
      await _type(tester, find.byKey(_qty), '5');
      await tester.tap(find.descendant(
          of: find.byKey(const ValueKey('picpos_line_row_1')),
          matching: find.byIcon(PhosphorIconsBold.plus)));
      await tester.pumpAndSettle();
      await _save(tester, _Leave.saveButton);
      expect(saves.single.items.single['quantity'], 6);
    });

    testWidgets('حذفُ السطرِ الذي يُكتَب فيه', (tester) async {
      await _pump(tester, lines: const [
        PicPosInvoiceLine(
            productId: 2, productName: 'أ', quantity: 1, unitPrice: 5),
        PicPosInvoiceLine(
            productId: 1, productName: 'ب', quantity: 1, unitPrice: 60),
      ]);
      await _type(tester, find.byKey(_price), '75');
      await tester.tap(find.byKey(const ValueKey('remove_line_1')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_text(tester, const ValueKey('price_2')),
          5.0.toStringAsFixed(AppConstants.decimalPlaces));
    });

    testWidgets('سطرانِ لصنفٍ واحدٍ يبقى كلٌّ بسعره', (tester) async {
      final saves = await _pump(tester, lines: const [
        PicPosInvoiceLine(
            productId: 1, productName: 'أ', quantity: 1, unitPrice: 60),
        PicPosInvoiceLine(
            productId: 1, productName: 'أ', quantity: 2, unitPrice: 61),
      ]);
      await _type(tester, find.byKey(_price).last, '75');
      await _leave(tester, _Leave.f9);
      expect(saves.single.items.map((i) => i['unitCost']), [60, 75]);
    });
  });

  group('بلا صلاحية `purchases_cost_edit`', () {
    testWidgets('قفلٌ وتلميحٌ يسمّي الصلاحيةَ — لا صمت', (tester) async {
      await _pump(tester, costEditable: false);
      expect(find.byKey(const Key('picpos_price_locked_1')), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(_price)).readOnly, isTrue);
      await tester.tap(find.byKey(_price));
      await tester.pumpAndSettle();
      expect(find.textContaining('purchases_cost_edit'), findsOneWidget);
    });

    testWidgets('ومن يملكها لا قفلَ عنده', (tester) async {
      await _pump(tester);
      expect(find.byKey(const Key('picpos_price_locked_1')), findsNothing);
    });

    testWidgets('والمبيعاتُ لا قفلَ فيها', (tester) async {
      await _pump(tester,
          costEditable: false, kind: PicPosInvoiceKind.sales);
      expect(find.byKey(const Key('picpos_price_locked_1')), findsNothing);
    });
  });

  group('على قاعدةٍ حقيقيّة', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting());
    tearDown(() => db.close());

    testWidgets('السعرُ المكتوبُ هو سعرُ السطر والقيدِ ومتوسّطِ التكلفة',
        (tester) async {
      final container = ProviderContainer(
          overrides: [databaseProvider.overrideWithValue(db)]);
      addTearDown(container.dispose);
      late int product, supplier, warehouse, admin;

      Future<int> buy(double qty, double cost) =>
          container.read(purchasesRepositoryProvider).createInvoice(
                CreatePurchaseInvoiceParams(
                  supplierId: supplier,
                  warehouseId: warehouse,
                  paid: 0,
                  paymentMethod: 'credit',
                  userId: admin,
                  items: [
                    PurchaseItemParams(
                        productId: product,
                        quantity: qty,
                        unitCost: cost,
                        salePrice: 0,
                        taxRate: 0,
                        taxAmount: 0),
                  ],
                ),
              );

      await tester.runAsync(() async {
        await db.syncDefaultAccounts();
        warehouse = (await db.getDefaultWarehouse())!.id;
        admin = (await db
                .customSelect(
                    "SELECT id FROM users WHERE username = 'admin' LIMIT 1")
                .getSingle())
            .read<int>('id');
        supplier = await db.into(db.parties).insert(PartiesCompanion.insert(
            name: 'مورد', isSupplier: const Value(true)));
        product = await db.insertProduct(ProductsCompanion.insert(
          code: 'PUR1',
          name: 'صنف تجريبي',
          salePrice: const Value(100),
          costPrice: const Value(60),
          currentStock: const Value(0),
          trackInventory: const Value(true),
        ));
        await buy(10, 60);
      });

      // البطاقةُ تقول 60، والمستخدمُ يكتب 80 ويضغط F9 والمؤشّرُ في الحقل.
      final saves = await _pump(tester, productId: product);
      final key = ValueKey('price_$product');
      await _type(tester, find.byKey(ValueKey('qty_$product')), '10');
      await _type(tester, find.byKey(key), '80');
      await _leave(tester, _Leave.f9);
      final item = saves.single.items.single;

      await tester.runAsync(() async {
        final id = await buy(item['quantity'] as double,
            item['unitCost'] as double);
        final row = await (db.select(db.purchaseInvoiceItems)
              ..where((i) => i.invoiceId.equals(id)))
            .getSingle();
        expect(row.unitCost, 80);

        final entry = await (db.select(db.journalEntries)
              ..where((e) =>
                  e.referenceType.equals('purchase_invoice') &
                  e.referenceId.equals(id)))
            .getSingle();
        final jeLines = await (db.select(db.journalEntryLines)
              ..where((l) => l.entryId.equals(entry.id)))
            .get();
        expect(jeLines.fold<double>(0, (s, l) => s + l.debit), 800);
        expect(jeLines.fold<double>(0, (s, l) => s + l.credit), 800);

        // (10×60 + 10×80) ÷ 20.
        expect((await db.getProductById(product))!.costPrice,
            closeTo(70, 0.000001));
      });
    });
  });
}
