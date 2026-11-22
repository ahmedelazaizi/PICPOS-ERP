// لقطاتُ المراجعة البصريّة لواجهة سند التسليم (S6A.1) — بنمط لقطات الفاتورة
// (`invoice_in_content_area_test.dart`): تُنتَج فقط حين يُضبَط
// `DELIVERY_NOTE_SNAPSHOTS=1`، وبغيره تمرّ الاختباراتُ بلا كتابة.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/delivery_note_harness.dart';
import '../helpers/real_cairo_font.dart';

final bool _kSnapshots = Platform.environment['DELIVERY_NOTE_SNAPSHOTS'] == '1';
const _kShotDir = r'D:\qa\schema201_ui\delivery_note';
final _shotKey = GlobalKey();

Future<void> _snap(WidgetTester tester, String name) async {
  if (!_kSnapshots) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_shotKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_kShotDir\\$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    await loadRealCairoFont();
    // أيقوناتُ Phosphor لا تُحمَّل في اختبارات الودجت افتراضياً (تظهر مربّعات)؛
    // تُحمَّل هنا للّقطات فقط — وإن تعذّر الأصلُ تبقى اللقطةُ بلا أيقونات.
    try {
      final loader = FontLoader('packages/phosphor_flutter/PhosphorBold')
        ..addFont(rootBundle
            .load('packages/phosphor_flutter/lib/fonts/Phosphor-Bold.ttf'));
      await loader.load();
    } catch (_) {}
  });

  Future<void> shot(
    WidgetTester tester,
    String name, {
    double width = 1366,
    double textScale = 1.0,
    bool withInvoice = true,
    bool over = false,
    bool deliverSome = false,
    bool rtl = true,
  }) async {
    final overflows = <String>[];
    await pumpDeliveryForm(
      tester,
      width: width,
      height: 800,
      textScale: textScale,
      rtl: rtl,
      boundaryKey: _shotKey,
      initialInvoice: withInvoice ? sampleInvoice() : null,
      overflows: overflows,
    );
    if (deliverSome) {
      await enterDelivered(tester, 101, '5');
      await enterDelivered(tester, 102, '10');
      await enterDelivered(tester, 104, '1.4');
    }
    if (over) {
      await enterDelivered(tester, 101, '5');
      await enterDelivered(tester, 102, '12');
      await enterDelivered(tester, 105, '1');
    }
    expect(overflows, isEmpty, reason: overflows.join('\n'));
    await _snap(tester, name);
  }

  testWidgets(
    'لقطة: مسودّةٌ فارغة 1366',
    (t) => shot(t, '01_empty_1366', withInvoice: false),
  );
  testWidgets(
    'لقطة: أسطرٌ وعدّةُ أذونٍ سابقة 1366',
    (t) => shot(t, '02_lines_prior_notes_1366', deliverSome: true),
  );
  testWidgets(
    'لقطة: تجاوزُ المتبقي 1366',
    (t) => shot(t, '03_over_remaining_1366', over: true),
  );
  testWidgets(
    'لقطة: أسطرٌ 1024',
    (t) => shot(t, '04_lines_1024', width: 1024, deliverSome: true),
  );
  testWidgets(
    'لقطة: خطّ 1.3 على 1366',
    (t) => shot(t, '05_lines_1366_font1p3', textScale: 1.3, deliverSome: true),
  );
  testWidgets(
    'لقطة: تجاوزُ المتبقي 1024 وخطّ 1.3',
    (t) => shot(
      t,
      '06_over_1024_font1p3',
      width: 1024,
      textScale: 1.3,
      over: true,
    ),
  );
  testWidgets(
    'لقطة: أسطرٌ 824',
    (t) => shot(t, '07_lines_824', width: 824, deliverSome: true),
  );
  testWidgets(
    'لقطة: LTR (English) 1366',
    (t) => shot(t, '08_lines_1366_ltr', rtl: false, deliverSome: true),
  );
}
