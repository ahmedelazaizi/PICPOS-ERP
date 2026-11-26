// شاشةُ «أذون التسليم» تحت «إدارة المندوبين» (P3-ج1): قائمةٌ بحالتين وعلامةِ
// إلغاء وتقدّمِ تسليم، حالةُ الفراغ، «إذن جديد» بصلاحية الإصدار، فتحُ إذنٍ للعرض،
// والصلاحياتُ بـPermissionGuard (العرضُ يحجب الشاشةَ كلَّها)، والمضيفُ الأقدم.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/delivery_note_draft.dart';

import '../helpers/delivery_note_harness.dart';
import '../helpers/real_cairo_font.dart';

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  setUpAll(loadRealCairoFont);

  testWidgets('القائمة: حالتان وعلامةُ إلغاء وتقدّمُ تسليم لكلّ إذن', (tester) async {
    await pumpDeliveryScreen(tester, port: FakeDeliveryPort(list: sampleNoteList()));
    expect(find.byKey(const Key('delivery_notes_list')), findsOneWidget);
    expect(_text(tester, 'delivery_notes_status_12'), 'لم يتم التسليم');
    expect(_text(tester, 'delivery_notes_status_11'), 'تم التسليم');
    expect(_text(tester, 'delivery_notes_status_10'), 'ملغى');
    expect(_text(tester, 'delivery_notes_progress_12'), '25%');
    expect(_text(tester, 'delivery_notes_progress_11'), '100%');
    expect(find.text('مخبز الأمل', findRichText: true), findsNothing,
        reason: 'الاسمُ مدمجٌ مع رقم الفاتورة في سطرٍ واحد');
    expect(find.textContaining('SI-0002561 · شركة النور'), findsOneWidget);
  });

  testWidgets('حالةُ الفراغ: لا أذون بعد', (tester) async {
    await pumpDeliveryScreen(tester, port: FakeDeliveryPort());
    expect(find.byKey(const Key('delivery_notes_empty')), findsOneWidget);
    expect(find.byKey(const Key('delivery_notes_new')), findsOneWidget);
  });

  testWidgets('«إذن جديد» يفتح النموذجَ، والرجوعُ يعود إلى القائمة', (tester) async {
    final port = FakeDeliveryPort(list: sampleNoteList());
    await pumpDeliveryScreen(tester, port: port);
    await tester.tap(find.byKey(const Key('delivery_notes_new')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delivery_note_header')), findsOneWidget);
    expect(find.byKey(const Key('delivery_note_issue')), findsOneWidget);
    await tester.tap(find.byKey(const Key('delivery_note_back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delivery_notes_list')), findsOneWidget);
  });

  testWidgets('فتحُ إذنٍ من القائمة يحمّله من الميناء للعرض والتأكيد', (tester) async {
    final d = DeliveryNoteDraft.forInvoice(sampleInvoice());
    final note = d.copyWith(
      noteId: 12,
      noteNumber: 'DO-0000012',
      lines: [for (final l in d.lines) l.copyWith(deliveredNow: l.invoiceItemId == 101 ? 5 : 0)],
    );
    final port = FakeDeliveryPort(list: sampleNoteList(), notes: {12: note});
    await pumpDeliveryScreen(tester, port: port);
    await tester.tap(find.byKey(const Key('delivery_notes_row_12')));
    await tester.pumpAndSettle();
    expect(port.calls, contains('loadNote'));
    expect(_text(tester, 'delivery_note_number'), 'DO-0000012');
    expect(find.byKey(const Key('delivery_note_confirm')), findsOneWidget);
    expect(find.byKey(const Key('delivery_note_cancel')), findsOneWidget);
    expect(find.byKey(const Key('delivery_note_issue')), findsNothing);
  });

  testWidgets('بلا صلاحية الإصدار: لا زرَّ «إذن جديد»', (tester) async {
    await pumpDeliveryScreen(
      tester,
      port: FakeDeliveryPort(list: sampleNoteList()),
      permissions: const ['delivery_notes_view'],
    );
    expect(find.byKey(const Key('delivery_notes_list')), findsOneWidget);
    expect(find.byKey(const Key('delivery_notes_new')), findsNothing);
  });

  testWidgets('بلا صلاحية العرض: لا شاشةَ ولا قائمة', (tester) async {
    await pumpDeliveryScreen(
      tester,
      port: FakeDeliveryPort(list: sampleNoteList()),
      permissions: const ['delivery_notes_issue'],
    );
    expect(find.byKey(const Key('delivery_notes_no_access')), findsOneWidget);
    expect(find.byKey(const Key('delivery_notes_list')), findsNothing);
  });

  testWidgets('صلاحياتُ التأكيد والإلغاء تصل إلى النموذج (معطَّلةٌ دونها)', (tester) async {
    final d = DeliveryNoteDraft.forInvoice(sampleInvoice());
    final note = d.copyWith(noteId: 12, noteNumber: 'DO-0000012');
    await pumpDeliveryScreen(
      tester,
      port: FakeDeliveryPort(list: sampleNoteList(), notes: {12: note}),
      permissions: const ['delivery_notes_view'],
    );
    await tester.tap(find.byKey(const Key('delivery_notes_row_12')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ButtonStyleButton>(find.byKey(const Key('delivery_note_confirm')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<ButtonStyleButton>(find.byKey(const Key('delivery_note_cancel')))
          .onPressed,
      isNull,
    );
  });

  testWidgets('مضيفٌ أقدمُ من 201: رسالةٌ بدل الشاشة', (tester) async {
    await pumpDeliveryScreen(
      tester,
      port: FakeDeliveryPort(),
      hostOldReason: 'تتطلب ترقية الخادم إلى 201',
    );
    expect(find.byKey(const Key('delivery_notes_host_old')), findsOneWidget);
    expect(find.byKey(const Key('delivery_notes_list')), findsNothing);
  });
}
