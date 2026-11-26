// أدواتُ اختبار واجهة سند التسليم (S6A.1): مستودعٌ مزيَّفٌ يسجّل نداءاته،
// وفاتورةٌ نموذجيّة بعدّة أذونٍ سابقة ومرتجعٍ جزئيّ، ودالّةُ تركيبٍ بمقاس
// الحاوية ومقياس الخطّ والاتّجاه.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart' show Employee;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/delivery_notes_picpos/screens/delivery_notes_screen.dart';
import 'package:picpos_erp/presentation/distribution_picpos/distribution_picpos_providers.dart';
import 'package:picpos_erp/core/navigation/dirty_screens_registry.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/domain/models/delivery_note_draft.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart'
    show PicPosNamedOption;
import 'package:picpos_erp/domain/repositories/delivery_note_port.dart';
import 'package:picpos_erp/presentation/delivery_notes_picpos/delivery_note_form.dart';

/// مستودعٌ مزيَّف **يعرّف طرائقَ الواجهة المجرّدة لا غير** — فلو أُضيفت إليها
/// طريقةٌ (مخزنٌ مثلاً) لما تركّب هذا الصنفُ أصلاً.
class FakeDeliveryPort implements DeliveryNotePort {
  FakeDeliveryPort({
    Map<int, DeliveryInvoiceInfo>? invoices,
    this.rejectWith,
    this.conflictOnce = false,
    this.afterConflict,
    this.networkFailures = 0,
    this.gate,
    this.supportsPreview = false,
    Map<int, DeliveryNoteDraft>? notes,
    List<DeliveryNoteListItem>? list,
  }) : invoices = invoices ?? {1: sampleInvoice()},
       notes = notes ?? {},
       list = list ?? [];

  final Map<int, DeliveryInvoiceInfo> invoices;
  final Map<int, DeliveryNoteDraft> notes;
  final List<DeliveryNoteListItem> list;

  @override
  final bool supportsPreview;

  /// يرفض الإصدار برسالة (محاكاةُ فحص الخادم داخل المعاملة).
  final String? rejectWith;

  /// يرفض أوّلَ إصدارٍ بـ[DeliveryNoteConflict] (تغيّر المتبقي) ثمّ يقبل،
  /// وقبل الرفض يُحدِّث [invoices] بـ[afterConflict] (حالةُ الخادم الجديدة).
  final bool conflictOnce;
  final Map<int, DeliveryInvoiceInfo>? afterConflict;
  bool _conflictRaised = false;

  /// عددُ الإخفاقات الشبكيّة (استثناءٌ عامّ) قبل أن ينجح الإصدار.
  int networkFailures;

  /// يعلّق الإصدار حتّى يكتمل (لاختبار النقر المزدوج).
  final Completer<void>? gate;

  /// أسماءُ كلّ ما نودي به، بالترتيب.
  final calls = <String>[];

  /// مفتاحُ `clientRequestId` في كلّ محاولةِ إصدار، بالترتيب.
  final issueRequestIds = <String>[];
  final cancelled = <(int, String)>[];
  final confirmed = <int>[];
  DeliveryNoteDraft? issued;

  /// يرفض التأكيدَ بتعارضٍ (المتبقي تغيّر بعد الإصدار).
  String? confirmConflict;

  @override
  Future<List<DeliveryInvoiceSummary>> searchInvoices(String query) async {
    calls.add('searchInvoices');
    final q = query.toLowerCase();
    return [
      for (final i in invoices.values)
        if (q.isEmpty ||
            i.invoiceNumber.toLowerCase().contains(q) ||
            i.partyName.contains(query))
          DeliveryInvoiceSummary(
            invoiceId: i.invoiceId,
            invoiceNumber: i.invoiceNumber,
            partyName: i.partyName,
            invoiceDate: i.invoiceDate,
            total: i.total,
          ),
    ];
  }

  @override
  Future<DeliveryInvoiceInfo?> loadInvoice(int invoiceId) async {
    calls.add('loadInvoice');
    return invoices[invoiceId];
  }

  @override
  Future<String> peekNoteNumber() async {
    calls.add('peekNoteNumber');
    return 'DO-0000874';
  }

  @override
  Future<List<DeliveryNoteListItem>> listNotes({String query = ''}) async {
    calls.add('listNotes');
    return list;
  }

  @override
  Future<DeliveryNoteSaveResult> issue(DeliveryNoteDraft draft) async {
    calls.add('issue');
    issueRequestIds.add(draft.clientRequestId);
    if (gate != null) await gate!.future;
    if (networkFailures > 0) {
      networkFailures--;
      throw Exception('network down');
    }
    if (conflictOnce && !_conflictRaised) {
      _conflictRaised = true;
      if (afterConflict != null) invoices.addAll(afterConflict!);
      throw const DeliveryNoteConflict(
        'تغيّر المتبقي لهذه الفاتورة منذ فتحتَ الإذن — راجع الكميات.',
      );
    }
    if (rejectWith != null) throw DeliveryNoteRejected(rejectWith!);
    issued = draft;
    return const DeliveryNoteSaveResult(noteId: 9, noteNumber: 'DO-0000874');
  }

  @override
  Future<void> previewPrint(DeliveryNoteDraft draft) async {
    calls.add('previewPrint');
  }

  @override
  Future<DeliveryNoteDraft?> loadNote(int noteId) async {
    calls.add('loadNote');
    return notes[noteId];
  }

  @override
  Future<DeliveryNoteSaveResult> confirm(int noteId) async {
    calls.add('confirm');
    if (confirmConflict != null) throw DeliveryNoteConflict(confirmConflict!);
    confirmed.add(noteId);
    return DeliveryNoteSaveResult(noteId: noteId, noteNumber: 'DO-0000874');
  }

  @override
  Future<void> cancel(int noteId, String reason) async {
    calls.add('cancel');
    cancelled.add((noteId, reason));
  }
}

DeliveryPriorEntry _prior(
  int note,
  int item,
  double qty, {
  DeliveryNoteStatus status = DeliveryNoteStatus.delivered,
  bool cancelled = false,
  bool deleted = false,
}) => DeliveryPriorEntry(
  noteId: note,
  noteNumber: 'DO-000010$note',
  noteDate: DateTime(2026, 11, 10 + note),
  status: status,
  invoiceItemId: item,
  qty: qty,
  cancelled: cancelled,
  deleted: deleted,
);
/// فاتورةٌ بـ[n] سطراً (كلُّ سطرٍ 10 «كيس» ولا مسلَّمَ سابقاً) — لاختبار 100 سطر.
DeliveryInvoiceInfo bigInvoice(int n) => DeliveryInvoiceInfo(
  invoiceId: 1,
  invoiceNumber: 'SI-BIG',
  invoiceDate: DateTime(2026, 11, 14),
  total: 10.0 * n,
  partyName: 'عميل كبير',
  warehouseName: 'المخزن الرئيسي',
  lines: [
    for (var i = 1; i <= n; i++)
      DeliveryInvoiceLineInfo(
        invoiceItemId: 1000 + i,
        productId: i,
        productName: 'صنف $i',
        productCode: 'ITM-$i',
        barcode: '9$i',
        quantity: 10,
        unitName: 'كيس',
        sortOrder: i,
      ),
  ],
);

/// الفاتورة النموذجية `SI-0002567`:
///  • 101 أرزّ: 30 مباعة، مرتجعٌ 10 ⇒ المطلوب 20؛ على أذون 8+7=15 ⇒ المتبقي 5.
///  • 102 سكّر: 30، على أذون 12+8=20 ⇒ المتبقي 10.
///  • 103 زيت: 15، لا شيءَ على أذون ⇒ المتبقي 15.
///  • 104 قماش (كسري): 2.5، على أذون 1.1 ⇒ المتبقي 1.4.
///  • 105 ملح: 20، على أذون 20 ⇒ المتبقي 0 (أخضر).
/// الأذونُ: (1) **مسلَّم**، و(2) **مفتوح** (لم يتم التسليم) — **يحجز كميتَه**
/// مثل المسلَّم، و(3) **ملغى** على 101 لا يُحسب، و(4) **ملغى** على 103 لا يُحسب،
/// و(5) **محذوف** لا يظهر أصلاً.
DeliveryInvoiceInfo sampleInvoice({bool withPrior = true}) =>
    DeliveryInvoiceInfo(
      invoiceId: 1,
      invoiceNumber: 'SI-0002567',
      invoiceDate: DateTime(2026, 11, 14),
      total: 1972,
      partyId: 7,
      partyName: 'مؤسسة الرمال التجارية',
      warehouseId: 2,
      warehouseName: 'المخزن الرئيسي',
      repEmployeeId: 5,
      lines: const [
        DeliveryInvoiceLineInfo(
          invoiceItemId: 101,
          productId: 1,
          productName: 'أرز بسمتي فاخر 5 كغم',
          productCode: 'ITM-001245',
          barcode: '6001',
          quantity: 30,
          unitName: 'كيس',
          sortOrder: 0,
        ),
        DeliveryInvoiceLineInfo(
          invoiceItemId: 102,
          productId: 2,
          productName: 'سكر أبيض 1 كغم',
          productCode: 'ITM-001118',
          barcode: '6002',
          quantity: 30,
          unitName: 'كيس',
          sortOrder: 1,
        ),
        DeliveryInvoiceLineInfo(
          invoiceItemId: 103,
          productId: 3,
          productName: 'زيت دوار الشمس 4 لتر',
          productCode: 'ITM-001367',
          barcode: '6003',
          quantity: 15,
          unitName: 'عبوة',
          sortOrder: 2,
        ),
        DeliveryInvoiceLineInfo(
          invoiceItemId: 104,
          productId: 4,
          productName: 'قماش تغليف',
          productCode: 'ITM-002001',
          barcode: '6004',
          quantity: 2.5,
          unitName: 'متر',
          sortOrder: 3,
        ),
        DeliveryInvoiceLineInfo(
          invoiceItemId: 105,
          productId: 5,
          productName: 'ملح طعام ناعم',
          productCode: 'ITM-003005',
          barcode: '6005',
          quantity: 20,
          unitName: 'كيس',
          sortOrder: 4,
        ),
      ],
      returnedBaseByProduct: const {1: 10},
      priorEntries: withPrior
          ? [
              _prior(1, 101, 8),
              _prior(2, 101, 7, status: DeliveryNoteStatus.notDelivered),
              _prior(3, 101, 3, cancelled: true),
              _prior(4, 103, 2, cancelled: true),
              _prior(5, 103, 1, deleted: true),
              _prior(1, 102, 12),
              _prior(2, 102, 8, status: DeliveryNoteStatus.notDelivered),
              _prior(1, 104, 1.1),
              _prior(2, 105, 20, status: DeliveryNoteStatus.notDelivered),
            ]
          : const [],
    );

const deliveryReps = [
  PicPosNamedOption(id: 5, name: 'أحمد العلي'),
  PicPosNamedOption(id: 6, name: 'سامي الخطيب'),
];

class DeliveryHarness {
  DeliveryHarness(this.port, this.cancels, this.saved, this.opened);
  final FakeDeliveryPort port;
  final List<int> cancels;
  final List<DeliveryNoteSaveResult> saved;

  /// معرّفاتُ الأذون التي طُلب فتحُها من شرائح الأذون السابقة.
  final List<int> opened;
}

/// يركّب النموذجَ بعرض حاوية [width] ومقياس خطّ [textScale] واتّجاه [rtl].
/// [boundaryKey] يلفّ الجذرَ بـRepaintBoundary للّقطات.
Future<DeliveryHarness> pumpDeliveryForm(
  WidgetTester tester, {
  double width = 1166,
  double height = 760,
  double textScale = 1.0,
  bool rtl = true,
  DeliveryInvoiceInfo? initialInvoice,
  DeliveryNoteDraft? initialNote,
  FakeDeliveryPort? port,
  DirtyScreensRegistry? registry,
  bool canIssue = true,
  bool canConfirm = true,
  bool canCancel = true,
  GlobalKey? boundaryKey,
  List<String>? overflows,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final p = port ?? FakeDeliveryPort();
  final cancels = <int>[];
  final saved = <DeliveryNoteSaveResult>[];
  final opened = <int>[];

  final previous = FlutterError.onError;
  if (overflows != null) {
    FlutterError.onError = (d) {
      final s = d.toString();
      if (s.contains('overflowed')) {
        overflows.add(
          s
              .split('\n')
              .where((l) => l.contains('overflowed by') || l.contains('.dart:'))
              .take(3)
              .join(' | '),
        );
      } else {
        previous?.call(d);
      }
    };
  }
  try {
    Widget app = MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: child!,
        ),
      ),
      home: Scaffold(
        body: DeliveryNoteForm(
          port: p,
          reps: deliveryReps,
          initialInvoice: initialInvoice,
          initialNote: initialNote,
          canIssue: canIssue,
          canConfirm: canConfirm,
          canCancel: canCancel,
          dirtyRegistry: registry,
          onCancel: () => cancels.add(1),
          onSaved: saved.add,
          onOpenNote: opened.add,
        ),
      ),
    );
    if (boundaryKey != null) {
      app = RepaintBoundary(key: boundaryKey, child: app);
    }
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
  } finally {
    if (overflows != null) FlutterError.onError = previous;
  }
  return DeliveryHarness(p, cancels, saved, opened);
}

/// يكتب [value] في حقل «المسلَّم الآن» للسطر [itemId].
Future<void> enterDelivered(
  WidgetTester tester,
  int itemId,
  String value,
) async {
  await tester.enterText(find.byKey(Key('delivery_delivered_$itemId')), value);
  await tester.pumpAndSettle();
}

/// لونُ نصّ العنصر ذي المفتاح.
Color? textColorOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).style?.color;

/// الأكواد الأربعة كلُّها (مدير الإذن).
const kAllDeliveryPermissions = [
  'delivery_notes_view',
  'delivery_notes_issue',
  'delivery_notes_confirm',
  'delivery_notes_cancel',
];

/// قائمةٌ نموذجيةٌ لأذونٍ بحالاتها الثلاث المعروضة: لم يتم، تم، ملغى.
List<DeliveryNoteListItem> sampleNoteList() => [
  DeliveryNoteListItem(
    noteId: 12,
    noteNumber: 'DO-0000012',
    noteDate: DateTime(2026, 11, 26),
    status: DeliveryNoteStatus.notDelivered,
    invoiceId: 1,
    invoiceNumber: 'SI-0002567',
    partyName: 'مؤسسة الرمال التجارية',
    itemCount: 3,
    invoiceProgress: 0.25,
  ),
  DeliveryNoteListItem(
    noteId: 11,
    noteNumber: 'DO-0000011',
    noteDate: DateTime(2026, 11, 25),
    status: DeliveryNoteStatus.delivered,
    invoiceId: 2,
    invoiceNumber: 'SI-0002561',
    partyName: 'شركة النور',
    itemCount: 2,
    invoiceProgress: 1,
  ),
  DeliveryNoteListItem(
    noteId: 10,
    noteNumber: 'DO-0000010',
    noteDate: DateTime(2026, 11, 24),
    status: DeliveryNoteStatus.notDelivered,
    cancelled: true,
    invoiceId: 3,
    invoiceNumber: 'SI-0002555',
    partyName: 'مخبز الأمل',
    itemCount: 1,
    invoiceProgress: 0,
  ),
];

/// يركّب شاشةَ «أذون التسليم» الكاملة (قائمة + نموذج) فوق ميناءٍ مزيَّف.
Future<void> pumpDeliveryScreen(
  WidgetTester tester, {
  required FakeDeliveryPort port,
  List<String> permissions = kAllDeliveryPermissions,
  String? hostOldReason,
  double width = 1366,
  double height = 800,
  GlobalKey? boundaryKey,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  Widget app = ProviderScope(
    overrides: [
      deliveryNotePortProvider.overrideWithValue(port),
      deliveryNotesDisabledReasonProvider.overrideWithValue(hostOldReason),
      currentUserPermissionsProvider.overrideWith((ref) async => permissions),
      dmEmployeesProvider.overrideWith((ref) async => <Employee>[]),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const Scaffold(body: DeliveryNotesPicPosScreen()),
    ),
  );
  if (boundaryKey != null) {
    app = RepaintBoundary(key: boundaryKey, child: app);
  }
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}