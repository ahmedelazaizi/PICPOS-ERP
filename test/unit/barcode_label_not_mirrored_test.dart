// بلاغ المالك: الباركود يخرج معكوساً على الملصق (سياق RTL).
//
// هذا الاختبار يقيس القضبان الفعلية داخل بايتات الـPDF الناتج ويقارنها
// بالمرجع `Barcode.make` ترتيباً (لا مجرد العدد)، وكذلك ترتيب الأرقام المقروءة
// تحت الباركود، على مقاسَي 2×3 و3×4 بوصة، ولكلٍّ من مساري الطباعة:
//   • `BarcodeLabelPrinter`           (Code128، ملصق الأصناف)
//   • `printBarcodeWithTemplate`      (EAN-13 / Code128، قالب الميزان)
// صفحاتُ الاثنين `TextDirection.rtl`. لا مسارَ ESC/POS أو TSPL أو ZPL أو CPCL
// للملصقات في `lib` — انظر `.agents/qa/barcode_mirror_fix.md`.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:barcode/barcode.dart' as bc;
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/printing/barcode_label_printer.dart';
import 'package:picpos_erp/services/printing/barcode_label_spec.dart';
import 'package:picpos_erp/services/printing/label_mirror.dart';
import 'package:picpos_erp/services/printing/label_mirror_setting.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

const _inch = 25.4;
const _sizes = <String, (double, double)>{
  '2×3 in': (2 * _inch, 3 * _inch),
  '3×4 in': (3 * _inch, 4 * _inch),
};

List<String> _contentStreams(Uint8List pdf) {
  final s = latin1.decode(pdf);
  final out = <String>[];
  var from = 0;
  while (true) {
    final k = s.indexOf('stream', from);
    if (k < 0) break;
    var start = k + 6;
    if (s.startsWith('\r\n', start)) {
      start += 2;
    } else if (s.startsWith('\n', start)) {
      start += 1;
    }
    final end = s.indexOf('endstream', start);
    if (end < 0) break;
    final raw = pdf.sublist(start, end);
    try {
      out.add(latin1.decode(ZLibCodec().decode(raw)));
    } catch (_) {
      out.add(latin1.decode(raw));
    }
    from = end + 9;
  }
  return out;
}

/// مراكزُ القضبان المطلقة في الصفحة (يسار→يمين) بعد تطبيق مصفوفات `cm`
/// المتداخلة (`q`/`Q`) — فالقلبُ الأفقيُّ يظهر في `cm` لا في إحداثيات `re`.
List<double> _absBars(Uint8List pdf, double pageW) {
  final tok = RegExp(
    r'(?:(-?[\d.]+) (-?[\d.]+) (-?[\d.]+) (-?[\d.]+) (-?[\d.]+) (-?[\d.]+) cm)'
    r'|(?:(-?[\d.]+) (-?[\d.]+) (-?[\d.]+) (-?[\d.]+) re)'
    r'|(?:(?<![\w])(q|Q)(?![\w]))',
  );
  final xs = <double>[];
  for (final st in _contentStreams(pdf)) {
    // CTM مختصرة: (a, e) فقط — x' = a·x + e (لا دوران في هذه الملصقات).
    final stack = <(double, double)>[];
    var a = 1.0, e = 0.0;
    for (final m in tok.allMatches(st)) {
      if (m.group(11) == 'q') {
        stack.add((a, e));
      } else if (m.group(11) == 'Q') {
        if (stack.isNotEmpty) (a, e) = stack.removeLast();
      } else if (m.group(1) != null) {
        final ca = double.parse(m.group(1)!);
        final ce = double.parse(m.group(5)!);
        e = a * ce + e;
        a = a * ca;
      } else {
        final x = double.parse(m.group(7)!);
        final w = double.parse(m.group(9)!);
        final h = double.parse(m.group(10)!);
        if (h >= 5 && w < pageW * 0.5) xs.add(a * (x + w / 2) + e);
      }
    }
  }
  return xs..sort();
}

List<double> _pdfBars(Uint8List pdf, double pageW) =>
    _norm(_absBars(pdf, pageW));

List<double> _norm(List<double> xs) {
  if (xs.length < 2) return xs;
  final span = xs.last - xs.first;
  return [for (final x in xs) (x - xs.first) / span];
}

List<double> _expected(bc.Barcode b, String data) => _norm([
  for (final e in b
      .make(data, width: 200, height: 30, drawText: false)
      .whereType<bc.BarcodeBar>()
      .where((e) => e.black))
    e.left + e.width / 2,
]);

/// القلبُ الأفقيُّ للقيم المطبَّعة: أقصى اليمين يصير أقصى اليسار.
List<double> _flip(List<double> xs) => [for (final x in xs.reversed) 1 - x];

void _expectSameOrder(List<double> got, List<double> want,
    {bool mirrored = false}) {
  final target = mirrored ? _flip(want) : want;
  expect(got.length, want.length, reason: 'عدد القضبان');
  for (var k = 0; k < want.length; k++) {
    expect(got[k], closeTo(target[k], 0.01), reason: 'القضيب $k');
  }
  // حارسٌ: المرجع غير متماثل فالعكسُ كان سيفشل أعلاه.
  final flippedWant = _flip(want);
  var same = true;
  for (var k = 0; k < want.length; k++) {
    if ((flippedWant[k] - want[k]).abs() > 0.01) same = false;
  }
  expect(same, isFalse, reason: 'الباركود المختار متماثل فلا يكشف العكس');
}

/// نمطُ تكرار الأحرف: [0,1,1,2,...] — يُكشف به عكسُ ترتيب سلسلة من الغلافات.
List<int> _pattern(List<String> glyphs) {
  final seen = <String, int>{};
  return [for (final g in glyphs) seen.putIfAbsent(g, () => seen.length)];
}

/// هل في الـPDF سلسلةُ غلافاتٍ (Tj) بطول [code] بنفس نمط تكرارها (بالترتيب)؟
bool _hasDigitsInOrder(Uint8List pdf, String code) {
  final want = _pattern(code.split(''));
  final hex = RegExp(r'<([0-9a-fA-F]+)>');
  for (final st in _contentStreams(pdf)) {
    for (final m in hex.allMatches(st)) {
      final h = m.group(1)!;
      if (h.length % 4 != 0) continue;
      final g = [for (var i = 0; i < h.length; i += 4) h.substring(i, i + 4)];
      if (g.length != code.length) continue;
      final p = _pattern(g);
      var eq = true;
      for (var i = 0; i < p.length; i++) {
        if (p[i] != want[i]) eq = false;
      }
      if (eq) return true;
    }
  }
  return false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('المرجع: نصُّ الباركود تحته هو البيانات بترتيبها', () {
    final texts = bc.Barcode.code128()
        .make('2100123012343',
            width: 200, height: 30, drawText: true, fontHeight: 10)
        .whereType<bc.BarcodeText>()
        .map((e) => e.text)
        .join();
    expect(texts, '2100123012343');
  });


  for (final e in _sizes.entries) {
    final (wMm, hMm) = e.value;
    final pageW = wMm * 72 / _inch;

    Future<Uint8List> itemsPdf({bool? mirror}) async {
      final spec = LabelSpec.roll(id: 't', name: 't', widthMm: wMm, heightMm: hMm);
      const items = [BarcodeLabelItem(name: 'تفاح', barcode: '123456')];
      final pdf = mirror == null
          ? await BarcodeLabelPrinter.buildDocument(items, spec)
          : await BarcodeLabelPrinter.buildDocument(items, spec, mirror: mirror);
      return pdf.save();
    }

    test('ملصق الأصناف RTL — Code128 غير معكوس (${e.key})', () async {
      _expectSameOrder(
        _pdfBars(await itemsPdf(), pageW),
        _expected(bc.Barcode.code128(), '123456'),
      );
    });

    test('ملصق الأصناف — mirror:false مطابقٌ للافتراضي (${e.key})', () async {
      final off = await itemsPdf(mirror: false);
      expect(_absBars(off, pageW), _absBars(await itemsPdf(), pageW));
      // لا مصفوفةَ قلبٍ أفقيّ (a = -1) في أي تدفّق عند التعطيل.
      final flip = RegExp(r'-1(?:\.0+)? 0 0 1 [-\d.]+ [-\d.]+ cm');
      expect(_contentStreams(off).any(flip.hasMatch), isFalse);
    });

    test('ملصق الأصناف — mirror:true تنعكس القضبان حول منتصف الصفحة (${e.key})',
        () async {
      final plain = _absBars(await itemsPdf(mirror: false), pageW);
      final flipped = _absBars(await itemsPdf(mirror: true), pageW);
      _expectSameOrder(
        _norm(flipped),
        _expected(bc.Barcode.code128(), '123456'),
        mirrored: true,
      );
      expect(flipped.length, plain.length);
      for (var k = 0; k < plain.length; k++) {
        expect(
          flipped[k],
          closeTo(pageW - plain[plain.length - 1 - k], 0.05),
          reason: 'القضيب $k حول منتصف الصفحة',
        );
        expect(flipped[k], inInclusiveRange(0, pageW));
      }
    });

    Future<Uint8List> scalePdf(String kind, {bool? mirror}) async {
      final db = AppDatabase.forTesting();
      try {
        await db.seedDefaultTemplates();
        InvoiceTemplate? scale;
        List<InvoiceTemplateElement> elements = const [];
        for (final t in await db.getAllTemplates()) {
          if (t.templateCategory != 'barcode') continue;
          final els = await db.getTemplateElements(t.id);
          if (els.any((x) => x.elementType == 'scale_weight')) {
            scale = t;
            elements = els;
          }
        }
        expect(scale, isNotNull);
        await (db.update(db.invoiceTemplates)
              ..where((t) => t.id.equals(scale!.id)))
            .write(
          InvoiceTemplatesCompanion(
            paperWidth: Value(wMm),
            paperHeight: Value(hMm),
          ),
        );
        final barcodeEl = elements.singleWhere(
          (x) => x.elementType == 'barcode_image',
        );
        await db.updateTemplateElement(
          barcodeEl.id,
          InvoiceTemplateElementsCompanion(content: Value(kind)),
        );
        if (mirror != null) {
          await db.setSetting(kLabelMirrorSettingKey, '$mirror');
        }
        Uint8List? out;
        final ok = await TemplatedInvoiceService.printBarcodeWithTemplate(
          db: db,
          templateId: scale!.id,
          barcodeValue: '2100123012343',
          productName: 'تفاح أحمر',
          productCode: '123',
          price: 2.5,
          weight: 1.234,
          total: 3.085,
          packDate: DateTime(2026, 11, 3),
          directPrint: false,
          pdfSender: (b, _) async {
            out = Uint8List.fromList(b);
            return true;
          },
        );
        expect(ok, isTrue);
        return out!;
      } finally {
        await db.close();
      }
    }

    for (final kind in ['ean13', 'code128']) {
      final type = kind == 'ean13'
          ? bc.BarcodeType.CodeEAN13
          : bc.BarcodeType.Code128;
      const code = '2100123012343';

      test('قالب الميزان RTL — $kind غير معكوس + الأرقام بترتيبها (${e.key})',
          () async {
        final out = await scalePdf(kind);
        _expectSameOrder(
          _pdfBars(out, pageW),
          _expected(bc.Barcode.fromType(type), code),
        );
        if (kind == 'ean13') {
          // الأرقام المقروءة تحت EAN-13 نصٌّ منفصل (`textDirection: ltr`).
          expect(
            _hasDigitsInOrder(out, code),
            isTrue,
            reason: 'الأرقام تحت الباركود ليست بترتيب $code',
          );
        }
      });

      test('قالب الميزان — $kind الإعدادُ false يطابق غيابَه (${e.key})',
          () async {
        final off = _absBars(await scalePdf(kind, mirror: false), pageW);
        final unset = _absBars(await scalePdf(kind), pageW);
        expect(off, unset);
      });

      test('قالب الميزان — $kind الإعدادُ true تنعكس القضبان (${e.key})',
          () async {
        final plain = _absBars(await scalePdf(kind, mirror: false), pageW);
        final flipped = _absBars(await scalePdf(kind, mirror: true), pageW);
        _expectSameOrder(
          _norm(flipped),
          _expected(bc.Barcode.fromType(type), code),
          mirrored: true,
        );
        expect(flipped.length, plain.length);
        for (var k = 0; k < plain.length; k++) {
          expect(
            flipped[k],
            closeTo(pageW - plain[plain.length - 1 - k], 0.05),
            reason: 'القضيب $k حول منتصف الصفحة',
          );
        }
      });
    }
  }

  test('LabelMirror.isEnabled: افتراضه معطّل ويقرأ الإعداد', () async {
    final db = AppDatabase.forTesting();
    try {
      expect(await LabelMirrorSetting.isEnabled(db), isFalse);
      await db.setSetting(kLabelMirrorSettingKey, 'true');
      expect(await LabelMirrorSetting.isEnabled(db), isTrue);
      await db.setSetting(kLabelMirrorSettingKey, 'false');
      expect(await LabelMirrorSetting.isEnabled(db), isFalse);
    } finally {
      await db.close();
    }
  });
}