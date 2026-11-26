// إذن التسليم من الطرف إلى الطرف على المضيف (schema_201_spec_v2 §2، P3-ج1).
//
// مصدرُ القواعد الوحيد: يستعمله مسارُ المضيف (`ApiDeliveryNotesHandler`) والمستودعُ
// المحليُّ (مضيف/مستقل) فلا تتفاوت القواعدُ بين الطريقين.
//
// ═══ ما تفعله ═══
//  • **الإصدار** `issue`: يخصّص `DO-` تسلسلياً داخل المعاملة، ويقفل صفَّ الفاتورة
//    (`FOR UPDATE` على PG)، ويعيد حسابَ المتبقي، ويرفض التجاوزَ والفاتورةَ
//    الملغاةَ/المرتجعَ وغيابَ سطرٍ موجب.
//  • **التأكيد** `confirm`: يعيد الفحصَ (قد يقع مرتجعٌ بعد الإصدار) ويرفض إن
//    تجاوز المتبقي — والحلُّ إلغاءُ الإذن وإعادةُ الإصدار.
//  • **الإلغاء** `cancel`: لغير المسلَّم فقط وبسببٍ إلزاميّ؛ أعمدةٌ مستقلة
//    والحالةُ تبقى `not_delivered`.
//
// 🔴 **لا أثرَ مخزنيّاً ولا ماليّاً أبداً**: لا يمسّ هذا الملفُّ المخزونَ ولا
// حركاتِه ولا القيودَ ولا الأرصدةَ ولا الخزائن. ويحرسه اختبارٌ يعدّ الصفوفَ
// قبل وبعد (`delivery_note_no_effect_test`) واختبارٌ نصيٌّ يمسح الملف.
import 'package:drift/drift.dart';

import '../core/utils/uuid_v7.dart';
import '../data/database/database.dart';
import '../data/database/document_sequence_allocator.dart';
import '../domain/models/delivery_note_draft.dart';

/// رفضٌ من الخدمة: [status] رمزُ HTTP، و[code] رمزٌ ثابتٌ للآلة، و[message]
/// عربيةٌ تُعرَض كما هي.
class DeliveryNoteException implements Exception {
  const DeliveryNoteException(this.status, this.code, this.message);
  final int status;
  final String code;
  final String message;

  @override
  String toString() => message;
}

/// أكوادُ الرفض.
const kDeliveryNoInvoice = 'invoice_not_found';
const kDeliveryNoNote = 'note_not_found';
const kDeliveryBadRequest = 'invalid_request';
const kDeliveryInvoiceVoided = 'invoice_voided';
const kDeliveryInvoiceReturn = 'invoice_return';
const kDeliveryExceeds = 'exceeds_remaining';
const kDeliveryAlreadyConfirmed = 'already_confirmed';
const kDeliveryAlreadyCancelled = 'already_cancelled';
const kDeliveryDeliveredNoCancel = 'delivered_cannot_cancel';

/// أقصى طولٍ لسبب الإلغاء وللملاحظات والعنوان.
const int kDeliveryReasonMax = 500;

/// كميةٌ مطلوبةٌ في الإصدار: سطرُ فاتورةٍ وكميتُه بوحدته.
class DeliveryIssueLine {
  const DeliveryIssueLine(this.invoiceItemId, this.qty);
  final int invoiceItemId;
  final double qty;
}

class _LineState {
  _LineState(this.item, this.required, this.counted);
  final SalesInvoiceItem item;
  final double required;
  final double counted;

  double get remaining {
    final v = normalizeDeliveryQty(required - counted);
    return v < 0 ? 0.0 : v;
  }
}

class DeliveryNoteService {
  DeliveryNoteService(this.db);
  final AppDatabase db;

  // ═══════════════════════ القراءة ═══════════════════════

  /// بحثُ الفواتير القابلةِ لإصدار إذنٍ (غيرِ الملغاة ولا المرتجعة).
  Future<List<Map<String, dynamic>>> searchInvoices(String query) async {
    final q = query.trim();
    final stmt = db.select(db.salesInvoices).join([
      leftOuterJoin(
        db.parties,
        db.parties.id.equalsExp(db.salesInvoices.customerId),
      ),
    ]);
    var where = db.salesInvoices.deletedAt.isNull() &
        db.salesInvoices.isDeleted.equals(false) &
        db.salesInvoices.saleType.equals('return').not() &
        db.salesInvoices.status.isNotIn(const ['voided', 'returned']);
    if (q.isNotEmpty) {
      where = where &
          (db.salesInvoices.invoiceNumber.like('%$q%') |
              db.parties.name.like('%$q%'));
    }
    stmt
      ..where(where)
      ..orderBy([OrderingTerm.desc(db.salesInvoices.id)])
      ..limit(30);
    final rows = await stmt.get();
    return [
      for (final r in rows)
        {
          'id': r.readTable(db.salesInvoices).id,
          'invoiceNumber': r.readTable(db.salesInvoices).invoiceNumber,
          'invoiceDate':
              r.readTable(db.salesInvoices).invoiceDate.toIso8601String(),
          'total': r.readTable(db.salesInvoices).total,
          'partyName': r.readTableOrNull(db.parties)?.name ?? '',
        },
    ];
  }

  /// الفاتورةُ بأسطرها والمرتجعِ منها والأذونِ السابقة غير المحذوفة (الملغاةُ
  /// منها بعلامتها). `null` إن غابت.
  Future<Map<String, dynamic>?> loadInvoice(int invoiceId) async {
    final inv = await (db.select(db.salesInvoices)
          ..where((i) => i.id.equals(invoiceId)))
        .getSingleOrNull();
    if (inv == null) return null;
    final items = await _invoiceItems(invoiceId);
    final returned = await db.getReturnedQuantitiesForInvoice(invoiceId);
    final party = inv.customerId == null
        ? null
        : await (db.select(db.parties)
              ..where((p) => p.id.equals(inv.customerId!)))
            .getSingleOrNull();
    final wh = await (db.select(db.warehouses)
          ..where((w) => w.id.equals(inv.warehouseId)))
        .getSingleOrNull();
    final lines = <Map<String, dynamic>>[];
    for (final it in items) {
      final p = await (db.select(db.products)
            ..where((x) => x.id.equals(it.productId)))
          .getSingleOrNull();
      lines.add({
        'invoiceItemId': it.id,
        'productId': it.productId,
        'productName': p?.name ?? '#${it.productId}',
        'productCode': p?.code ?? '',
        'barcode': p?.barcode ?? '',
        'quantity': it.quantity,
        'unitName': it.unitName,
        'quantityInBase': it.quantityInBase,
        'sortOrder': it.sortOrder,
        'lineTotal': it.total,
      });
    }
    final prior = await _priorEntries(invoiceId);
    final info = _infoFromJson(
      returned: returned,
      lines: lines,
      prior: prior,
    );
    return {
      'id': inv.id,
      'invoiceNumber': inv.invoiceNumber,
      'invoiceDate': inv.invoiceDate.toIso8601String(),
      'total': inv.total,
      'partyId': inv.customerId,
      'partyName': party?.name ?? '',
      'warehouseId': inv.warehouseId,
      'warehouseName': wh?.name ?? '',
      'branchId': inv.branchId,
      'repEmployeeId': await _repOf(inv),
      'voided': _isVoided(inv),
      'isReturn': _isReturn(inv),
      'lines': lines,
      'returnedBaseByProduct': {
        for (final e in returned.entries) '${e.key}': e.value,
      },
      'priorEntries': prior,
      'deliveryProgress': info.deliveryProgress,
    };
  }

  /// قائمةُ الأذون (الأحدثُ أولاً) مع تقدّم تسليم فاتورة كلٍّ منها.
  Future<List<Map<String, dynamic>>> listNotes({String query = ''}) async {
    final q = query.trim();
    final stmt = db.select(db.deliveryNotes).join([
      innerJoin(
        db.salesInvoices,
        db.salesInvoices.id.equalsExp(db.deliveryNotes.invoiceId),
      ),
      leftOuterJoin(
        db.parties,
        db.parties.id.equalsExp(db.deliveryNotes.partyId),
      ),
    ]);
    var where = db.deliveryNotes.deletedAt.isNull();
    if (q.isNotEmpty) {
      where = where &
          (db.deliveryNotes.noteNumber.like('%$q%') |
              db.salesInvoices.invoiceNumber.like('%$q%') |
              db.parties.name.like('%$q%'));
    }
    stmt
      ..where(where)
      ..orderBy([OrderingTerm.desc(db.deliveryNotes.id)])
      ..limit(200);
    final rows = await stmt.get();
    final progress = <int, double>{};
    final out = <Map<String, dynamic>>[];
    for (final r in rows) {
      final n = r.readTable(db.deliveryNotes);
      final inv = r.readTable(db.salesInvoices);
      progress[inv.id] ??= await _progressOf(inv.id);
      final count = await (db.selectOnly(db.deliveryNoteItems)
            ..addColumns([db.deliveryNoteItems.id.count()])
            ..where(db.deliveryNoteItems.noteId.equals(n.id) &
                db.deliveryNoteItems.deletedAt.isNull()))
          .map((x) => x.read(db.deliveryNoteItems.id.count()) ?? 0)
          .getSingle();
      out.add({
        'id': n.id,
        'noteNumber': n.noteNumber,
        'noteDate': n.noteDate.toIso8601String(),
        'status': n.status,
        'cancelled': n.cancelledAt != null,
        'invoiceId': inv.id,
        'invoiceNumber': inv.invoiceNumber,
        'partyName': r.readTableOrNull(db.parties)?.name ?? '',
        'itemCount': count,
        'invoiceProgress': progress[inv.id],
      });
    }
    return out;
  }

  /// الإذنُ بأسطره وبفاتورته الكاملة (للعرض)، أو `null`.
  Future<Map<String, dynamic>?> loadNote(int noteId) async {
    final n = await (db.select(db.deliveryNotes)
          ..where((x) => x.id.equals(noteId) & x.deletedAt.isNull()))
        .getSingleOrNull();
    if (n == null) return null;
    final items = await (db.select(db.deliveryNoteItems)
          ..where((i) => i.noteId.equals(noteId) & i.deletedAt.isNull())
          ..orderBy([(i) => OrderingTerm.asc(i.sortOrder)]))
        .get();
    final invoice = await loadInvoice(n.invoiceId);
    return {
      'id': n.id,
      'noteNumber': n.noteNumber,
      'noteDate': n.noteDate.toIso8601String(),
      'invoiceId': n.invoiceId,
      'branchId': n.branchId,
      'status': n.status,
      'cancelled': n.cancelledAt != null,
      'cancelReason': n.cancelReason,
      'cancelledAt': n.cancelledAt?.toIso8601String(),
      'deliveredAt': n.deliveredAt?.toIso8601String(),
      'deliveredBy': n.deliveredBy,
      'notes': n.notes ?? '',
      'deliveryAddress': n.deliveryAddress ?? '',
      'repEmployeeId': n.repEmployeeId,
      'items': [
        for (final i in items)
          {
            'invoiceItemId': i.invoiceItemId,
            'qty': i.qty,
            'orderedQty': i.orderedQty,
          },
      ],
      'invoice': invoice,
    };
  }

  /// فرعُ الفاتورة (لفحص الصلاحية بفرع المستند).
  Future<int?> invoiceBranch(int invoiceId) async {
    final r = await (db.select(db.salesInvoices)
          ..where((i) => i.id.equals(invoiceId)))
        .getSingleOrNull();
    return r?.branchId;
  }

  /// فرعُ الإذن؛ وإن خلا فرعُ فاتورته.
  Future<int?> noteBranch(int noteId) async {
    final n = await (db.select(db.deliveryNotes)
          ..where((x) => x.id.equals(noteId)))
        .getSingleOrNull();
    if (n == null) return null;
    return n.branchId ?? await invoiceBranch(n.invoiceId);
  }

  // ═══════════════════════ الكتابة ═══════════════════════

  /// يُصدِر إذناً من فاتورة. [clientRequestId] ثابتٌ للمحاولة: تكرارُه (إعادةُ
  /// محاولة بعد انقطاع) يعيد الإذنَ نفسَه لا إذناً ثانياً.
  Future<Map<String, dynamic>> issue({
    required int userId,
    required int invoiceId,
    required List<DeliveryIssueLine> lines,
    DateTime? noteDate,
    String? notes,
    String? deliveryAddress,
    String? clientRequestId,
  }) async {
    final rid = (clientRequestId ?? '').trim();
    final cleanNotes = _clip(notes, 'الملاحظات');
    final cleanAddress = _clip(deliveryAddress, 'عنوان التسليم');
    if (lines.isEmpty) {
      throw const DeliveryNoteException(
        400,
        kDeliveryBadRequest,
        'أدخل كميةً موجبةً في سطرٍ واحدٍ على الأقل',
      );
    }
    final seen = <int>{};
    for (final l in lines) {
      if (l.qty.isNaN || l.qty.isInfinite || l.qty <= 0) {
        throw const DeliveryNoteException(
          400,
          kDeliveryBadRequest,
          'الكمية يجب أن تكون رقماً موجباً',
        );
      }
      if (!seen.add(l.invoiceItemId)) {
        throw const DeliveryNoteException(
          400,
          kDeliveryBadRequest,
          'سطرٌ مكرَّر في الإذن',
        );
      }
    }
    return db.transaction(() async {
      await _lockInvoice(invoiceId);
      if (rid.isNotEmpty) {
        final again = await (db.select(db.deliveryNotes)
              ..where((n) => n.globalId.equals(rid))
              ..limit(1))
            .getSingleOrNull();
        if (again != null && again.invoiceId == invoiceId) {
          return {'id': again.id, 'noteNumber': again.noteNumber, 'replayed': true};
        }
      }
      final inv = await (db.select(db.salesInvoices)
            ..where((i) => i.id.equals(invoiceId)))
          .getSingleOrNull();
      if (inv == null) {
        throw const DeliveryNoteException(
          404,
          kDeliveryNoInvoice,
          'الفاتورة غير موجودة',
        );
      }
      _requireIssuable(inv);
      final state = await _lineStates(inv);
      final byId = {for (final s in state) s.item.id: s};
      for (final l in lines) {
        final s = byId[l.invoiceItemId];
        if (s == null) {
          throw DeliveryNoteException(
            400,
            kDeliveryBadRequest,
            'السطر ${l.invoiceItemId} ليس من هذه الفاتورة',
          );
        }
        if (normalizeDeliveryQty(l.qty) >
            s.remaining + kDeliveryQtyEpsilon) {
          throw DeliveryNoteException(
            409,
            kDeliveryExceeds,
            'الكمية ${_fmt(l.qty)} تتجاوز المتبقي ${_fmt(s.remaining)} '
            'للصنف رقم ${s.item.productId}',
          );
        }
      }
      final number = await allocateDocumentNumber(
        db,
        prefix: 'DO-',
        table: 'delivery_notes',
        column: 'note_number',
        width: 7,
      );
      final rep = await _repOf(inv);
      final id = await db.into(db.deliveryNotes).insert(
            DeliveryNotesCompanion.insert(
              noteNumber: number,
              noteDate: noteDate ?? DateTime.now(),
              invoiceId: invoiceId,
              warehouseId: inv.warehouseId,
              userId: userId,
              partyId: Value(inv.customerId),
              branchId: Value(inv.branchId),
              repEmployeeId: Value(rep),
              notes: Value(cleanNotes),
              deliveryAddress: Value(cleanAddress),
              globalId: Value(rid.isEmpty ? UuidV7.generate() : rid),
            ),
          );
      var order = 0;
      for (final l in lines) {
        final s = byId[l.invoiceItemId]!;
        await db.into(db.deliveryNoteItems).insert(
              DeliveryNoteItemsCompanion.insert(
                noteId: id,
                invoiceItemId: s.item.id,
                productId: s.item.productId,
                orderedQty: s.item.quantity,
                qty: normalizeDeliveryQty(l.qty),
                unitName: Value(s.item.unitName),
                quantityInBase: Value(s.item.quantityInBase),
                sortOrder: Value(order++),
                globalId: Value(UuidV7.generate()),
              ),
            );
      }
      return {'id': id, 'noteNumber': number, 'replayed': false};
    });
  }

  /// يؤكّد التسليم بعد إعادة فحص المتبقي.
  Future<Map<String, dynamic>> confirm({
    required int userId,
    required int noteId,
  }) async {
    return db.transaction(() async {
      final head = await _noteOrThrow(noteId);
      await _lockInvoice(head.invoiceId);
      final n = await _noteOrThrow(noteId);
      if (n.cancelledAt != null) {
        throw const DeliveryNoteException(
          409,
          kDeliveryAlreadyCancelled,
          'الإذن ملغى — لا يُؤكَّد تسليمه',
        );
      }
      if (n.status == 'delivered') {
        throw const DeliveryNoteException(
          409,
          kDeliveryAlreadyConfirmed,
          'تسليم هذا الإذن مؤكَّدٌ سلفاً',
        );
      }
      final inv = await (db.select(db.salesInvoices)
            ..where((i) => i.id.equals(n.invoiceId)))
          .getSingleOrNull();
      if (inv == null) {
        throw const DeliveryNoteException(
          404,
          kDeliveryNoInvoice,
          'الفاتورة غير موجودة',
        );
      }
      _requireIssuable(inv);
      // المتبقي **دون هذا الإذن**: كميتُه محجوزةٌ له، فنقارنها بما بقي لغيره.
      final state = await _lineStates(inv, excludeNoteId: noteId);
      final byId = {for (final s in state) s.item.id: s};
      final items = await (db.select(db.deliveryNoteItems)
            ..where((i) => i.noteId.equals(noteId) & i.deletedAt.isNull()))
          .get();
      for (final i in items) {
        final s = byId[i.invoiceItemId];
        final remaining = s?.remaining ?? 0.0;
        if (i.qty > remaining + kDeliveryQtyEpsilon) {
          throw DeliveryNoteException(
            409,
            kDeliveryExceeds,
            'تغيّر المتبقي منذ الإصدار (مرتجعٌ أو إذنٌ آخر): الكمية '
            '${_fmt(i.qty)} تتجاوز المتبقي ${_fmt(remaining)} للصنف رقم '
            '${i.productId}. ألغِ هذا الإذن وأعد إصداره بالكمية الصحيحة.',
          );
        }
      }
      final changed = await (db.update(db.deliveryNotes)
            ..where((x) =>
                x.id.equals(noteId) &
                x.status.equals('not_delivered') &
                x.cancelledAt.isNull()))
          .write(DeliveryNotesCompanion(
        status: const Value('delivered'),
        deliveredAt: Value(DateTime.now()),
        deliveredBy: Value(userId),
      ));
      if (changed != 1) {
        throw const DeliveryNoteException(
          409,
          kDeliveryAlreadyConfirmed,
          'تغيّرت حالةُ الإذن — أعد تحميله',
        );
      }
      return {'id': noteId, 'noteNumber': n.noteNumber};
    });
  }

  /// يلغي إذناً غيرَ مسلَّم بسببٍ إلزاميّ؛ تبقى حالتُه `not_delivered`.
  Future<Map<String, dynamic>> cancel({
    required int userId,
    required int noteId,
    required String reason,
  }) async {
    final why = reason.trim();
    if (why.isEmpty) {
      throw const DeliveryNoteException(
        400,
        kDeliveryBadRequest,
        'سبب الإلغاء إلزاميّ',
      );
    }
    if (why.length > kDeliveryReasonMax) {
      throw const DeliveryNoteException(
        400,
        kDeliveryBadRequest,
        'سبب الإلغاء أطول من $kDeliveryReasonMax حرفاً',
      );
    }
    return db.transaction(() async {
      final head = await _noteOrThrow(noteId);
      await _lockInvoice(head.invoiceId);
      final n = await _noteOrThrow(noteId);
      if (n.status == 'delivered') {
        throw const DeliveryNoteException(
          409,
          kDeliveryDeliveredNoCancel,
          'لا يُلغى إذنٌ مسلَّم',
        );
      }
      if (n.cancelledAt != null) {
        throw const DeliveryNoteException(
          409,
          kDeliveryAlreadyCancelled,
          'الإذن ملغى سلفاً',
        );
      }
      final changed = await (db.update(db.deliveryNotes)
            ..where((x) =>
                x.id.equals(noteId) &
                x.status.equals('not_delivered') &
                x.cancelledAt.isNull()))
          .write(DeliveryNotesCompanion(
        cancelledAt: Value(DateTime.now()),
        cancelledBy: Value(userId),
        cancelReason: Value(why),
      ));
      if (changed != 1) {
        throw const DeliveryNoteException(
          409,
          kDeliveryAlreadyCancelled,
          'تغيّرت حالةُ الإذن — أعد تحميله',
        );
      }
      return {'id': noteId, 'noteNumber': n.noteNumber};
    });
  }

  // ═══════════════════════ الحساب والمساعدات ═══════════════════════

  Future<DeliveryNote> _noteOrThrow(int noteId) async {
    final n = await (db.select(db.deliveryNotes)
          ..where((x) => x.id.equals(noteId) & x.deletedAt.isNull()))
        .getSingleOrNull();
    if (n == null) {
      throw const DeliveryNoteException(
        404,
        kDeliveryNoNote,
        'إذن التسليم غير موجود',
      );
    }
    return n;
  }

  /// `SELECT … FOR UPDATE` على صفّ الفاتورة (PG). على SQLite تُسلسل المعاملةُ.
  Future<void> _lockInvoice(int invoiceId) async {
    final lock = db.isPostgres ? ' FOR UPDATE' : '';
    await db.customSelect(
      'SELECT id FROM sales_invoices WHERE id = ?$lock',
      variables: [Variable<int>(invoiceId)],
    ).getSingleOrNull();
  }

  bool _isVoided(SalesInvoiceData inv) =>
      inv.status == 'voided' || inv.isDeleted || inv.deletedAt != null;

  bool _isReturn(SalesInvoiceData inv) =>
      inv.saleType == 'return' || inv.status == 'returned';

  void _requireIssuable(SalesInvoiceData inv) {
    if (_isVoided(inv)) {
      throw const DeliveryNoteException(
        409,
        kDeliveryInvoiceVoided,
        'الفاتورة ملغاة — لا يُصدَر عليها إذن تسليم',
      );
    }
    if (_isReturn(inv)) {
      throw const DeliveryNoteException(
        409,
        kDeliveryInvoiceReturn,
        'هذه فاتورة مرتجع — لا يُصدَر عليها إذن تسليم',
      );
    }
  }

  Future<List<SalesInvoiceItem>> _invoiceItems(int invoiceId) =>
      (db.select(db.salesInvoiceItems)
            ..where((i) => i.invoiceId.equals(invoiceId) & i.deletedAt.isNull())
            ..orderBy([
              (i) => OrderingTerm.asc(i.sortOrder),
              (i) => OrderingTerm.asc(i.id),
            ]))
          .get();

  /// المطلوب والمحسوبُ لكلّ سطر: المطلوب = الكمية − المرتجعُ المخصَّص للسطر
  /// (بالصنف وبالوحدة الأساسية، يوزَّع بترتيب `sort_order`)، والمحسوبُ Σ qty في
  /// الأذون غير الملغاة وغير المحذوفة (مسلَّمةً ومفتوحةً).
  Future<List<_LineState>> _lineStates(
    SalesInvoiceData inv, {
    int? excludeNoteId,
  }) async {
    final items = await _invoiceItems(inv.id);
    final returned = await db.getReturnedQuantitiesForInvoice(inv.id);
    final allocated = allocateReturnedToLines(
      [
        for (final i in items)
          DeliveryInvoiceLineInfo(
            invoiceItemId: i.id,
            productId: i.productId,
            productName: '',
            quantity: i.quantity,
            quantityInBase: i.quantityInBase,
            sortOrder: i.sortOrder,
          ),
      ],
      returned,
    );
    final counted = <int, double>{};
    final rows = await db.customSelect(
      'SELECT i.invoice_item_id AS item_id, i.qty AS qty, n.id AS note_id '
      'FROM delivery_note_items i JOIN delivery_notes n ON n.id = i.note_id '
      'WHERE n.invoice_id = ? AND n.cancelled_at IS NULL '
      'AND n.deleted_at IS NULL AND i.deleted_at IS NULL',
      variables: [Variable<int>(inv.id)],
    ).get();
    for (final r in rows) {
      if (excludeNoteId != null && (r.data['note_id'] as num).toInt() == excludeNoteId) {
        continue;
      }
      final id = (r.data['item_id'] as num).toInt();
      counted[id] = (counted[id] ?? 0) + (r.data['qty'] as num).toDouble();
    }
    return [
      for (final i in items)
        _LineState(
          i,
          deliveryOrderedQty(
            invoiceQty: i.quantity,
            returnedQty: allocated[i.id] ?? 0,
          ),
          normalizeDeliveryQty(counted[i.id] ?? 0),
        ),
    ];
  }

  /// كلُّ أذون الفاتورة غير المحذوفة، سطراً سطراً (الملغاةُ بعلامتها).
  Future<List<Map<String, dynamic>>> _priorEntries(int invoiceId) async {
    final rows = await db.customSelect(
      'SELECT n.id AS note_id, n.note_number AS note_number, '
      'n.note_date AS note_date, n.status AS status, '
      'n.cancelled_at AS cancelled_at, i.invoice_item_id AS item_id, '
      'i.qty AS qty FROM delivery_note_items i '
      'JOIN delivery_notes n ON n.id = i.note_id '
      'WHERE n.invoice_id = ? AND n.deleted_at IS NULL '
      'AND i.deleted_at IS NULL ORDER BY n.id, i.sort_order',
      variables: [Variable<int>(invoiceId)],
      readsFrom: {db.deliveryNotes, db.deliveryNoteItems},
    ).get();
    final notes = await (db.select(db.deliveryNotes)
          ..where((n) => n.invoiceId.equals(invoiceId) & n.deletedAt.isNull()))
        .get();
    final dates = {for (final n in notes) n.id: n.noteDate};
    return [
      for (final r in rows)
        {
          'noteId': (r.data['note_id'] as num).toInt(),
          'noteNumber': r.data['note_number'] as String,
          'noteDate': dates[(r.data['note_id'] as num).toInt()]?.toIso8601String(),
          'status': r.data['status'] as String,
          'cancelled': r.data['cancelled_at'] != null,
          'invoiceItemId': (r.data['item_id'] as num).toInt(),
          'qty': (r.data['qty'] as num).toDouble(),
        },
    ];
  }

  Future<double> _progressOf(int invoiceId) async {
    final json = await loadInvoice(invoiceId);
    return (json?['deliveryProgress'] as num?)?.toDouble() ?? 0.0;
  }

  DeliveryInvoiceInfo _infoFromJson({
    required Map<int, double> returned,
    required List<Map<String, dynamic>> lines,
    required List<Map<String, dynamic>> prior,
  }) => DeliveryInvoiceInfo(
    invoiceId: 0,
    invoiceNumber: '',
    returnedBaseByProduct: returned,
    lines: [
      for (final l in lines)
        DeliveryInvoiceLineInfo(
          invoiceItemId: l['invoiceItemId'] as int,
          productId: l['productId'] as int,
          productName: '',
          quantity: (l['quantity'] as num).toDouble(),
          quantityInBase: (l['quantityInBase'] as num).toDouble(),
          sortOrder: l['sortOrder'] as int,
          lineTotal: (l['lineTotal'] as num?)?.toDouble() ?? 0,
        ),
    ],
    priorEntries: [
      for (final p in prior)
        DeliveryPriorEntry(
          noteId: p['noteId'] as int,
          noteNumber: p['noteNumber'] as String,
          status: DeliveryNoteStatus.fromCode(p['status'] as String?),
          invoiceItemId: p['invoiceItemId'] as int,
          qty: (p['qty'] as num).toDouble(),
          cancelled: p['cancelled'] == true,
        ),
    ],
  );

  /// المندوب: ختمُ الفاتورة عبر طلب البيع المصدر (الفاتورةُ نفسُها بلا عمودٍ له).
  Future<int?> _repOf(SalesInvoiceData inv) async {
    final so = inv.salesOrderId;
    if (so == null) return null;
    final r = await db.customSelect(
      'SELECT rep_employee_id AS r FROM sales_orders WHERE id = ?',
      variables: [Variable<int>(so)],
    ).getSingleOrNull();
    final v = r?.data['r'];
    return v is num ? v.toInt() : null;
  }

  String? _clip(String? v, String label) {
    final t = v?.trim();
    if (t == null || t.isEmpty) return null;
    if (t.length > kDeliveryReasonMax) {
      throw DeliveryNoteException(
        400,
        kDeliveryBadRequest,
        '$label أطول من $kDeliveryReasonMax حرفاً',
      );
    }
    return t;
  }

  String _fmt(double v) {
    var s = v.toStringAsFixed(3);
    if (s.contains('.')) {
      s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    }
    return s;
  }
}
