// RC1 gate (Arabic data path) - QA harness, opt-in: RC1_ARABIC=1.
//
// Real ApiHandler router + auth middleware over a real loopback socket (the
// same LanHost harness the HTTP suites use), driven through the PRODUCTION
// HTTP API as a paired device. Creates a product, customer and supplier with
// Arabic names (hamza forms, taa marbuta, alef maqsura, Arabic-Indic digits,
// a very long name), issues a purchase (stock), a sales invoice and a receipt
// voucher, then checks the text in the API responses, the database and the
// generated PDFs. Writes evidence to RC1_OUT.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/printing/printing_models.dart';
import 'package:picpos_erp/services/printing/report_pdf_generator.dart';
import 'package:picpos_erp/services/printing/thermal_receipt_generator.dart';

import '../helpers/arabic_pdf_text.dart';
import '../helpers/lan_host_harness.dart';
import '../helpers/pdf_probe.dart';

const _product = 'مُنتَجٌ أُنموذجيّ إسماعيل ٣٣ ة ى ئ ؤ لإنشاء ١٢٣٤٥٦٧٨٩٠';
final _longName =
    'صنف بإسمٍ طويلٍ جداً يختبر القصّ والالتفاف في الفاتورة والإيصال '
    '${List.generate(3, (i) => 'مُؤسَّسةُ الإخوةِ للتجارةِ والإستيراد ${i + 1}').join(' ')}';
// > 200 characters: the products.name column limit (observed: HTTP 500).
final _overLong = '$_longName $_longName';
const _customer = 'إبراهيمُ عبدُ اللهِ الحَمَوِيّ ٠١٢ (شركة الأمل ة ى)';
const _supplier = 'مُورِّدُ الأَلبانِ والأجبانِ — أبو الفِدَاءِ ٩٨٧';
const _phone = '٠٥٠١٢٣٤٥٦٧٨';
const _address = 'عمّان، شارع الجامعة، مبنى ٧ — الطابق الثّاني';
const _note = 'دفعةٌ نقدية على الحساب — إيصال رقم ٤٥٦ ى ة ئ';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final enabled = Platform.environment['RC1_ARABIC'] == '1';
  test('Arabic data path over the production API + PDFs', () async {
    HttpOverrides.global = null; // real loopback sockets under the test binding
    final outDir = Directory(Platform.environment['RC1_OUT'] ?? '');
    expect(outDir.path.startsWith(r'D:\qa\'), isTrue,
        reason: 'RC1_OUT must be under D:\\qa\\');
    outDir.createSync(recursive: true);
    final report = <String, Object?>{};
    final checks = <String, bool>{};
    void check(String k, bool v) {
      checks[k] = v;
      // ignore: avoid_print
      print('RC1_CHECK ${v ? "PASS" : "FAIL"} $k');
    }

    final host = await LanHost.start();
    addTearDown(host.close);
    final db = host.db;
    await db.updateUserPassword(userId: 1, newPassword: kHostAdminPw);
    final base = await host.serve();
    final branchId = (await db.select(db.branches).get()).first.id;
    final warehouseId = (await db.select(db.warehouses).get()).first.id;
    final dev = LanDevice(host.overHttp(base), 'rc1-arabic-device',
        name: 'RC1 arabic device');
    final offer = await host.issue(kind: 'client', branchId: branchId);
    expect((await dev.pair(offer.code)).status, 200);
    final login = await dev.login('admin', kHostAdminPw);
    expect(login.status, 200, reason: login.body);

    // ── create the three master records ──
    final p = await dev.post('/api/products', {
      'code': 'RC1-AR-1',
      'name': _product,
      'salePrice': 12.5,
      'costPrice': 7.0,
      'globalId': 'rc1-prod-1',
    });
    expect(p.status, 200, reason: p.body);
    final pLong = await dev.post('/api/products', {
      'code': 'RC1-AR-2',
      'name': _longName,
      'salePrice': 3.0,
      'costPrice': 1.0,
      'globalId': 'rc1-prod-2',
    });
    expect(pLong.status, 200, reason: pLong.body);
    report['longNameLength'] = _longName.runes.length;
    final over = await dev.post('/api/products', {
      'code': 'RC1-AR-OVER',
      'name': _overLong,
      'salePrice': 1.0,
      'globalId': 'rc1-prod-over',
    });
    report['overLongNameStatus'] = over.status;
    report['overLongNameBodyHead'] =
        over.body.substring(0, over.body.length.clamp(0, 160));
    report['overLongNameBodyLength'] = over.body.length;
    final c = await dev.post('/api/parties', {
      'name': _customer,
      'phone': _phone,
      'address': _address,
      'isCustomer': true,
      'isSupplier': false,
      'globalId': 'rc1-cust-1',
    });
    expect(c.status, 200, reason: c.body);
    final s = await dev.post('/api/parties', {
      'name': _supplier,
      'phone': '٠٧٩٨٧٦٥٤٣٢١',
      'address': _address,
      'isCustomer': false,
      'isSupplier': true,
      'globalId': 'rc1-sup-1',
    });
    expect(s.status, 200, reason: s.body);
    final pid = (p.json['serverId'] as num).toInt();
    final pidLong = (pLong.json['serverId'] as num).toInt();
    final cid = (c.json['serverId'] as num).toInt();
    final sid = (s.json['serverId'] as num).toInt();

    // ── purchase (stock) from the Arabic supplier ──
    final pur = await dev.post('/api/purchases', {
      'invoiceNumber': 'RC1-P-1',
      'globalId': 'rc1-pur-1',
      'supplierId': sid,
      'warehouseId': warehouseId,
      'paid': 0.0,
      'paymentMethod': 'credit',
      'items': [
        for (final id in [pid, pidLong])
          {
            'productId': id,
            'quantity': 20.0,
            'unitCost': 5.0,
            'total': 100.0,
            'taxRate': 0.0,
            'taxAmount': 0.0,
          },
      ],
    });
    report['purchase'] = '${pur.status} ${pur.body}';
    expect(pur.status, 200, reason: pur.body);

    // ── sales invoice (Arabic customer, two Arabic lines) ──
    final sale = await dev.post('/api/sales', {
      'invoiceNumber': 'RC1-S-1',
      'globalId': 'rc1-sale-1',
      'customerId': cid,
      'customerName': _customer,
      'warehouseId': warehouseId,
      'branchId': branchId,
      'userId': 1,
      'subtotal': 28.0,
      'discount': 0.0,
      'tax': 0.0,
      'total': 28.0,
      'paid': 28.0,
      'paymentMethod': 'cash',
      'cashAmount': 28.0,
      'notes': _note,
      'items': [
        {
          'productId': pid,
          'quantity': 2.0,
          'unitPrice': 12.5,
          'total': 25.0,
          'costPrice': 7.0
        },
        {
          'productId': pidLong,
          'quantity': 1.0,
          'unitPrice': 3.0,
          'total': 3.0,
          'costPrice': 1.0
        },
      ],
    });
    report['sale'] = '${sale.status} ${sale.body}';
    expect(sale.status, 200, reason: sale.body);

    // ── receipt voucher from the customer (Arabic description) ──
    final safe = (await db.select(db.safes).get()).first;
    final rv = await dev.post('/api/receipts', {
      'amount': 15.0,
      'category': 'customer_payment',
      'description': _note,
      'partyId': cid,
      'safeId': safe.id,
      'userId': 1,
      'globalId': 'rc1-rv-1',
    });
    report['receiptVoucher'] = '${rv.status} ${rv.body}';
    expect(rv.status, 200, reason: rv.body);

    // ── API responses carry the exact Arabic text ──
    final prodList = await dev.get('/api/products');
    final partyList = await dev.get('/api/parties');
    final salesList = await dev.get('/api/sales');
    check('api products: exact Arabic name', prodList.body.contains(_product));
    check('api products: exact long name', prodList.body.contains(_longName));
    check('api parties: customer exact', partyList.body.contains(_customer));
    check('api parties: supplier exact', partyList.body.contains(_supplier));
    check('api parties: Arabic-Indic phone exact',
        partyList.body.contains(_phone));
    check('api parties: address exact', partyList.body.contains(_address));
    check('api sales: note exact', salesList.body.contains(_note));
    // raw body must not contain mojibake/replacement chars
    for (final r in {
      'products': prodList.body,
      'parties': partyList.body,
      'sales': salesList.body
    }.entries) {
      check('api ${r.key}: no U+FFFD / mojibake',
          !r.value.contains('\uFFFD') && !r.value.contains('Ø'));
    }

    // ── database rows ──
    Future<String?> one(String sql) async {
      final rows = await db.customSelect(sql).get();
      return rows.isEmpty ? null : rows.first.data.values.first as String?;
    }

    check('db products.name',
        await one("SELECT name FROM products WHERE id=$pid") == _product);
    check('db products.name long',
        await one("SELECT name FROM products WHERE id=$pidLong") == _longName);
    check('db parties.name customer',
        await one("SELECT name FROM parties WHERE id=$cid") == _customer);
    check('db parties.name supplier',
        await one("SELECT name FROM parties WHERE id=$sid") == _supplier);
    check('db parties.phone',
        await one("SELECT phone FROM parties WHERE id=$cid") == _phone);
    check('db parties.address',
        await one("SELECT address FROM parties WHERE id=$cid") == _address);
    final saleRow = (await db
            .customSelect("SELECT * FROM sales_invoices WHERE invoice_number='RC1-S-1'")
            .get())
        .single
        .data;
    report['saleRow'] = {
      for (final e in saleRow.entries)
        if (e.value is String || e.value is num) e.key: e.value
    };
    check('db sales_invoices.notes', saleRow['notes'] == _note);
    final stText = await one(
        "SELECT description FROM safe_transactions WHERE global_id='rc1-rv-1'");
    check('db safe_transactions.description (receipt voucher)',
        stText == _note || (stText ?? '').contains('٤٥٦'));
    report['receiptDescriptionStored'] = stText;
    final jeText = await db
        .customSelect(
            "SELECT description FROM journal_entries WHERE description LIKE '%RC1%' OR description LIKE '%٤٥٦%' OR description LIKE '%الحَمَوِيّ%' LIMIT 5")
        .get();
    report['journalDescriptions'] = [
      for (final r in jeText) r.data['description']
    ];
    check('db: raw stored Arabic is valid UTF-8 / no replacement char',
        !(await one("SELECT name FROM parties WHERE id=$cid"))!
            .contains('\uFFFD'));

    // ── PDFs: A4 invoice + 80mm thermal receipt ──
    final items = [
      InvoiceItem(name: _product, quantity: 2, price: 12.5, total: 25),
      InvoiceItem(name: _longName, quantity: 1, price: 3, total: 3),
    ];
    final a4 = await ReportPdfGenerator.buildSalesInvoiceDocument(
      invoiceNumber: 'RC1-S-1',
      date: DateTime(2026, 11, 18),
      customerName: _customer,
      items: items,
      subtotal: 28,
      discount: 0,
      tax: 0,
      total: 28,
      paid: 28,
      companyName: 'شركة الأمل للتجارة والإستيراد ة ى',
      companyAddress: _address,
      companyPhone: _phone,
      notes: _note,
    );
    final a4Bytes = await a4.save();
    File('${outDir.path}/invoice_a4_arabic.pdf').writeAsBytesSync(a4Bytes);
    final th = await ThermalReceiptGenerator.printThermalReceipt(
      invoiceNumber: 'RC1-S-1',
      date: DateTime(2026, 11, 18),
      items: items,
      total: 28,
      paid: 30,
      change: 2,
      companyName: 'شركة الأمل للتجارة والإستيراد ة ى',
      companyAddress: _address,
      companyPhone: _phone,
      customerName: _customer,
      customerPhone: _phone,
      notes: _note,
      debugBuildOnly: true,
    );
    File('${outDir.path}/receipt_thermal80_arabic.pdf')
        .writeAsBytesSync(th.bytes);

    String flat(PdfProbe pr) => deshapeArabic(pr.allTexts.map((t) => t.text).join(' '));
    // collapse whitespace; compare letter skeletons (probe un-shapes glyphs,
    // drops harakat and merges alef/hamza forms - see arabic_pdf_text.dart)
    String squash(String x) =>
        deshapeArabic(x).replaceAll(RegExp(r'\s+'), '');
    final a4Probe = probePdf(a4Bytes);
    final thProbe = probePdf(th.bytes);
    final a4Flat = squash(flat(a4Probe));
    final thFlat = squash(flat(thProbe));
    report['a4Pages'] = a4Probe.pages.length;
    report['thermalPages'] = thProbe.pages.length;
    for (final e in {
      'A4': a4Flat,
      'thermal': thFlat,
    }.entries) {
      check('pdf ${e.key}: customer name skeleton present',
          e.value.contains(squash(_customer)) ||
              _wordsPresent(e.value, _customer));
      check('pdf ${e.key}: product name words present',
          _wordsPresent(e.value, _product));
      check('pdf ${e.key}: LONG name words all present (no clipping)',
          _wordsPresent(e.value, _longName));
      check('pdf ${e.key}: not reversed (reversed product string absent)',
          !e.value.contains(squash(_product).split('').reversed.join()));
    }
    report['a4RunsSample'] = [
      for (final t in a4Probe.allTexts.take(40)) t.text
    ];
    report['checks'] = checks;
    File('${outDir.path}/rc1_arabic_results.json').writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(report));
    expect(checks.values.every((v) => v), isTrue,
        reason: 'failed: ${checks.entries.where((e) => !e.value).map((e) => e.key).toList()}');
  },
      timeout: Timeout.none,
      skip: enabled ? false : 'RC1_ARABIC!=1');
}

/// Every Arabic/Latin word of [source] appears (in skeleton form) in [text].
bool _wordsPresent(String text, String source) {
  final words = source
      .split(RegExp(r'[\s—()]+'))
      .where((w) => w.isNotEmpty)
      .map((w) => deshapeArabic(w).replaceAll(RegExp(r'\s+'), ''));
  return words.every(text.contains);
}
