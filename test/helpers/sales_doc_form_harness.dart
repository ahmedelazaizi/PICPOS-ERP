// عُدّةُ اختبار شاشتَي طلب البيع وعرض السعر: بياناتٌ ثابتة، وضخٌّ بعرض حاويةٍ
// ومقياسِ خطٍّ واتجاهٍ، وجمعُ أخطاء الفيض، ولقطاتُ PNG (عند
// `SCHEMA201_UI_SNAPSHOTS=1`) إلى `D:\qa\schema201_ui\...`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/domain/models/sales_document_line.dart';
import 'package:picpos_erp/presentation/sales_orders_picpos/picpos_doc_lookups.dart';

import 'screenshot_fonts.dart';

const kSnapshotRoot = r'D:\qa\schema201_ui';

/// حدٌّ يلفّ التطبيقَ كلَّه (الحوارات تعيش في Navigator خارج home).
final GlobalKey kDocRootShot = GlobalKey();

/// Cairo الحقيقيّ + أيقونات Phosphor وMaterial (فلا تظهر مربّعاتٍ في اللقطات).
Future<void> loadDocFonts() => loadScreenshotFonts();

PicPosDocLookups docLookups({bool inclusive = false}) => PicPosDocLookups(
  systemPricesIncludeTax: inclusive,
  customers: const [
    PicPosPartyOption(id: 7, name: 'مؤسسة الدور التجارية', meta: '0791234567'),
    PicPosPartyOption(id: 8, name: 'مؤسسة الرمال التجارية', meta: '0797654321'),
  ],
  warehouses: const [
    PicPosWarehouseOption(id: 2, name: 'مخزن المبيعات', branchName: 'الفرع الرئيسي'),
  ],
  reps: const [PicPosNamedOption(id: 4, name: 'أحمد العلي')],
  currencies: const [
    PicPosCurrencyOption(id: 1, code: 'JOD', name: 'دينار أردني'),
  ],
  priceLists: const [PicPosNamedOption(id: 5, name: 'سعر الجملة')],
  products: [
    for (var i = 1; i <= 12; i++)
      PicPosProductOption(
        id: i,
        name: 'صنف رقم $i',
        salePrice: 10.0 + i,
        costPrice: 5,
        taxRate: 16,
        barcode: '${6000 + i}',
      ),
  ],
);

final kDocLookups = docLookups();

/// الأسطرُ المرجعيّةُ (ص٦): ٥٠٠ + ٣٠٠ بخصم ٥٪ + ١٠٦٥، بضريبة ١٦٪.
List<SalesDocumentLine> sampleDocLines() => const [
      SalesDocumentLine(
        productId: 1,
        productName: 'أرز بسمتي فاخر 5 كغم',
        sku: 'ITEM-001245',
        quantity: 20,
        unitPrice: 25,
        unitName: 'كيس',
        taxRate: 16,
      ),
      SalesDocumentLine(
        productId: 2,
        productName: 'سكر أبيض 1 كغم',
        sku: 'ITEM-001118',
        quantity: 30,
        unitPrice: 10,
        unitName: 'كيس',
        discountPercent: 5,
        taxRate: 16,
      ),
      SalesDocumentLine(
        productId: 3,
        productName: 'زيت دوار الشمس 4 لتر',
        sku: 'ITEM-001367',
        quantity: 15,
        unitPrice: 71,
        unitName: 'عبوة',
        taxRate: 16,
      ),
    ];

/// يضخّ [form] داخل حاويةٍ بعرض [width] وارتفاع [height] ومقياس خطٍّ واتجاه.
/// أخطاءُ الفيض تُجمَع في [overflows] بدل أن تُسقط الاختبار.
Future<GlobalKey> pumpDocForm(
  WidgetTester tester,
  Widget form, {
  double width = 1166,
  double height = 700,
  double textScale = 1.0,
  TextDirection direction = TextDirection.rtl,
  List<String>? overflows,
}) async {
  tester.view.physicalSize = Size(width + 200, height + 100);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final previous = FlutterError.onError;
  if (overflows != null) {
    FlutterError.onError = (d) {
      final s = d.toString();
      if (s.contains('overflowed')) {
        overflows.add(s
            .split('\n')
            .where((l) => l.contains('overflowed by') || l.contains('.dart:'))
            .take(3)
            .join(' | '));
      } else {
        previous?.call(d);
      }
    };
    addTearDown(() => FlutterError.onError = previous);
  }
  final shot = GlobalKey();
  await tester.pumpWidget(MaterialApp(
    // الثيمةُ الرسمية (لا ThemeData الافتراضية) كي تطابق اللقطاتُ هويةَ التطبيق.
    theme: AppTheme.lightTheme,
    builder: (context, child) => RepaintBoundary(
      key: kDocRootShot,
      child: MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(textDirection: direction, child: child!),
      ),
    ),
    home: Scaffold(
      body: Align(
        alignment: AlignmentDirectional.centerStart,
        child: RepaintBoundary(
          key: shot,
          child: SizedBox(width: width, height: height, child: form),
        ),
      ),
    ),
  ));
  await tester.pump();
  return shot;
}

/// يلتقط [shot] إلى `<kSnapshotRoot>\مجلّد وملفّ PNG` عند تفعيل المتغيّر.
Future<void> snapDoc(
  WidgetTester tester,
  GlobalKey shot,
  String folder,
  String name,
) async {
  if (Platform.environment['SCHEMA201_UI_SNAPSHOTS'] != '1') return;
  // إطاران إضافيان كي يرسم Scrollbar ذو thumbVisibility مقبضَه.
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.runAsync(() async {
    final b = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1.0);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    final f = File('$kSnapshotRoot\\$folder\\$name.png');
    await f.parent.create(recursive: true);
    await f.writeAsBytes(data!.buffer.asUint8List());
  });
}

/// لقطةُ التطبيق كاملاً (تشمل الحوارات المفتوحة) إلى مجلّد وملفّ PNG.
Future<void> snapDocRoot(WidgetTester tester, String folder, String name) =>
    snapDoc(tester, kDocRootShot, folder, name);
