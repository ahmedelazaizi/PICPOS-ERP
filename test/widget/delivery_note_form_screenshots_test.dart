// لقطاتُ المراجعة البصريّة لواجهة إذن التسليم (P3-ج1) — بنمط لقطات الفاتورة
// (`invoice_in_content_area_test.dart`): تُنتَج فقط حين يُضبَط
// `DELIVERY_NOTE_SNAPSHOTS=1` (إلى D:\qa\screens\p3c1)، وبغيره تمرّ الاختباراتُ
// بلا كتابة.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/delivery_note_draft.dart';

import '../helpers/delivery_note_harness.dart';
import '../helpers/screenshot_fonts.dart';

final bool _kSnapshots = Platform.environment['DELIVERY_NOTE_SNAPSHOTS'] == '1';
const _kShotDir = r'D:\qa\screens\p3c1';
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
  // Cairo + أيقونات Phosphor/Material فعلية (لا مربّعات) — انظر screenshot_fonts.dart.
  setUpAll(loadScreenshotFonts);

  Future<void> shot(
    WidgetTester tester,
    String name, {
    double width = 1366,
    double textScale = 1.0,
    bool withInvoice = true,
    bool over = false,
    bool deliverSome = false,
    bool rtl = true,
    bool big = false,
    bool scrollRows = false,
    DeliveryNoteStatus? savedStatus,
    bool savedCancelled = false,
    bool cancelDialog = false,
    bool conflict = false,
    bool scrollBody = false,
  }) async {
    final overflows = <String>[];
    FakeDeliveryPort? port;
    if (conflict) {
      // يُحدَّث المتبقي في 101 بعد أن أصدر موظفٌ آخرُ إذناً بـ3 كيس.
      final base = sampleInvoice();
      port = FakeDeliveryPort(
        conflictOnce: true,
        afterConflict: {
          1: DeliveryInvoiceInfo(
            invoiceId: base.invoiceId,
            invoiceNumber: base.invoiceNumber,
            invoiceDate: base.invoiceDate,
            total: base.total,
            partyId: base.partyId,
            partyName: base.partyName,
            warehouseId: base.warehouseId,
            warehouseName: base.warehouseName,
            repEmployeeId: base.repEmployeeId,
            lines: base.lines,
            returnedBaseByProduct: base.returnedBaseByProduct,
            priorEntries: [
              ...base.priorEntries,
              DeliveryPriorEntry(
                noteId: 6,
                noteNumber: 'DO-0000106',
                noteDate: DateTime(2026, 11, 20),
                status: DeliveryNoteStatus.notDelivered,
                invoiceItemId: 101,
                qty: 3,
              ),
            ],
          ),
        },
      );
    }
    DeliveryNoteDraft? note;
    if (savedStatus != null) {
      final d = DeliveryNoteDraft.forInvoice(sampleInvoice());
      note = d.copyWith(
        status: savedStatus,
        cancelled: savedCancelled,
        cancelReason: savedCancelled ? 'كمية خاطئة في الإذن' : null,
        noteId: 9,
        noteNumber: 'DO-0000874',
        deliveryAddress: 'عمّان - شارع الجامعة',
        lines: [
          for (final l in d.lines)
            l.copyWith(
              deliveredNow: l.invoiceItemId == 101
                  ? 5
                  : (l.invoiceItemId == 104 ? 1.4 : 0),
            ),
        ],
      );
    }
    await pumpDeliveryForm(
      tester,
      width: width,
      height: 800,
      textScale: textScale,
      rtl: rtl,
      boundaryKey: _shotKey,
      port: port,
      initialNote: note,
      initialInvoice: note != null
          ? null
          : (big ? bigInvoice(100) : (withInvoice ? sampleInvoice() : null)),
      overflows: overflows,
    );
    if (conflict) {
      await enterDelivered(tester, 101, '5');
      await enterDelivered(tester, 103, '4');
      await tester.tap(find.byKey(const Key('delivery_note_issue')));
      await tester.pumpAndSettle();
    }
    if (cancelDialog) {
      await tester.tap(find.byKey(const Key('delivery_note_cancel')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('delivery_note_cancel_reason')),
        'كمية خاطئة في الإذن',
      );
      await tester.pumpAndSettle();
    }
    if (scrollBody) {
      // أسفلُ الصفحة: يظهر شريطُ التمرير الأفقيّ أسفل بطاقة الجدول.
      await tester.ensureVisible(find.byKey(const Key('delivery_note_rules')));
      await tester.pumpAndSettle();
    }
    if (big) {
      await tester.ensureVisible(
        find.byKey(const Key('delivery_note_table_header')),
      );
      await tester.pumpAndSettle();
      await enterDelivered(tester, 1001, '4');
      await enterDelivered(tester, 1002, '10');
      await enterDelivered(tester, 1003, '11'); // مخالف
      if (scrollRows) {
        final list = find.byKey(const Key('delivery_note_rows_list'));
        for (var i = 0; i < 40; i++) {
          await tester.drag(list, const Offset(0, -2000));
          await tester.pump();
        }
        await tester.pumpAndSettle();
      }
    }
    if (deliverSome) {
      await tester.enterText(
        find.byKey(const Key('delivery_note_address')),
        'عمّان - شارع الجامعة\nبناية 5 - الطابق الثاني',
      );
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
  testWidgets(
    'لقطة: خطّ 1.5 على 824',
    (t) => shot(
      t,
      '09_lines_824_font1p5',
      width: 824,
      textScale: 1.5,
      deliverSome: true,
    ),
  );
  testWidgets(
    'لقطة: خطّ 1.5 على 1024',
    (t) => shot(
      t,
      '10_lines_1024_font1p5',
      width: 1024,
      textScale: 1.5,
      deliverSome: true,
    ),
  );
  testWidgets(
    'لقطة: خطّ 1.5 على 1366',
    (t) => shot(
      t,
      '11_lines_1366_font1p5',
      textScale: 1.5,
      deliverSome: true,
    ),
  );
  testWidgets(
    'لقطة: 100 سطر (أعلى الجدول) 1366',
    (t) => shot(t, '12_100_lines_top_1366', big: true),
  );
  testWidgets(
    'لقطة: 100 سطر بعد تمرير الأسطر للأسفل 1366',
    (t) => shot(t, '13_100_lines_scrolled_1366', big: true, scrollRows: true),
  );
  testWidgets(
    'لقطة: إذنٌ مسلَّمٌ (تم التسليم) للقراءة فقط 1366',
    (t) => shot(
      t,
      '14_delivered_readonly_1366',
      savedStatus: DeliveryNoteStatus.delivered,
    ),
  );
  testWidgets(
    'لقطة: إذنٌ ملغى بسببه للقراءة فقط 1024',
    (t) => shot(
      t,
      '15_cancelled_readonly_1024',
      width: 1024,
      savedStatus: DeliveryNoteStatus.notDelivered,
      savedCancelled: true,
    ),
  );
  // ── لقطاتُ P3-ج1 المطلوبة (D:\qa\screens\p3c1) ──
  testWidgets(
    'لقطة: تأكيد التسليم (إذنٌ صادرٌ لم يُسلَّم) 1366',
    (t) => shot(
      t,
      '20_confirm_1366',
      savedStatus: DeliveryNoteStatus.notDelivered,
    ),
  );
  testWidgets(
    'لقطة: تأكيد التسليم 1920',
    (t) => shot(
      t,
      '21_confirm_1920',
      width: 1920,
      savedStatus: DeliveryNoteStatus.notDelivered,
    ),
  );
  testWidgets(
    'لقطة: الإلغاء بسببٍ إلزاميّ (الحوار) 1366',
    (t) => shot(
      t,
      '22_cancel_with_reason_1366',
      savedStatus: DeliveryNoteStatus.notDelivered,
      cancelDialog: true,
    ),
  );
  testWidgets(
    'لقطة: إصدارُ إذنٍ جزئيّ 1920',
    (t) => shot(t, '23_issue_partial_1920', width: 1920, deliverSome: true),
  );
  testWidgets(
    'لقطة: رفضُ التجاوز 1920',
    (t) => shot(t, '24_over_remaining_1920', width: 1920, over: true),
  );
  testWidgets(
    'لقطة: الأذونُ السابقة للفاتورة وتقدّمُ التسليم 1366',
    (t) => shot(t, '25_prior_notes_progress_1366'),
  );
  testWidgets(
    'لقطة: الشاشةُ الرئيسية (قائمةُ الأذون) 1366',
    (t) async {
      await pumpDeliveryScreen(
        t,
        port: FakeDeliveryPort(list: sampleNoteList()),
        boundaryKey: _shotKey,
      );
      await _snap(t, '26_main_screen_list_1366');
    },
  );
  testWidgets(
    'لقطة: الشاشةُ الرئيسية 1920',
    (t) async {
      await pumpDeliveryScreen(
        t,
        port: FakeDeliveryPort(list: sampleNoteList()),
        width: 1920,
        height: 900,
        boundaryKey: _shotKey,
      );
      await _snap(t, '27_main_screen_list_1920');
    },
  );
  testWidgets(
    'لقطة: حالةُ الفراغ (لا أذون) 1366',
    (t) async {
      await pumpDeliveryScreen(t, port: FakeDeliveryPort(), boundaryKey: _shotKey);
      await _snap(t, '28_empty_state_1366');
    },
  );
  testWidgets(
    'لقطة: رفضُ التعارض (المتبقي تحدّث) 1366',
    (t) => shot(t, '16_conflict_1366', conflict: true),
  );
  testWidgets(
    'لقطة: LTR بخطّ 1.5 على 824',
    (t) => shot(
      t,
      '17_lines_824_font1p5_ltr',
      width: 824,
      textScale: 1.5,
      rtl: false,
      deliverSome: true,
    ),
  );
  testWidgets(
    'لقطة: 824 أسفل الصفحة (شريطُ التمرير الأفقيّ ظاهر)',
    (t) => shot(
      t,
      '19_lines_824_bottom_hscrollbar',
      width: 824,
      deliverSome: true,
      scrollBody: true,
    ),
  );
  testWidgets(
    'لقطة: 100 سطر 824 بخطّ 1.5 بعد التمرير',
    (t) => shot(
      t,
      '18_100_lines_824_font1p5',
      width: 824,
      textScale: 1.5,
      big: true,
      scrollRows: true,
    ),
  );
}
