import 'dart:async';

import '../../core/i18n/tr.dart';
import '../../core/permissions/permission_codes.dart';
import '../../domain/models/delivery_note_draft.dart';
import '../../domain/repositories/delivery_note_port.dart';
import '../../services/delivery_note_service.dart';
import '../../services/server_proxy.dart';
import '../../services/server_rejected_exception.dart';
import '../database/database.dart';
import '../database/document_sequence_allocator.dart';
import 'delivery_note_json.dart';

/// على المضيف/المستقل: تنفيذٌ محليٌّ بقواعد [DeliveryNoteService] نفسِها (وبوابةُ
/// الصلاحية **بفرع الفاتورة** أولاً). على عميل الشبكة: المضيفُ مباشرةً عبر HTTP
/// (الكتابةُ على المضيف فقط، **بلا صفٍّ في الصندوق الصادر**).
///
/// 🔴 لا أثرَ مخزنيّاً ولا ماليّاً: لا يستدعي هذا الملفُّ المخزونَ ولا القيود.
class DeliveryNoteRepositoryImpl implements DeliveryNotePort {
  DeliveryNoteRepositoryImpl(
    this._db, {
    required this.actorId,
    required this.viaHost,
  }) : _service = DeliveryNoteService(_db);

  final AppDatabase _db;
  final DeliveryNoteService _service;
  final int actorId;

  /// `true` على عميل الشبكة.
  final bool viaHost;

  @override
  bool get supportsPreview => false;

  // ── المحلي ────────────────────────────────────────────────────────────
  Future<void> _require(String code, int? branchId) async {
    if (!await _db.userHasPermission(actorId, code, branchId: branchId)) {
      throw DeliveryNoteRejected(tr('ليس لديك صلاحية تنفيذ هذه العملية'));
    }
  }

  Future<T> _local<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on DeliveryNoteException catch (e) {
      throw _mapped(e.status, e.code, e.message);
    }
  }

  // ── البعيد ────────────────────────────────────────────────────────────
  /// رفضُ المضيف يصير [DeliveryNoteRejected]/[DeliveryNoteConflict]؛ وأيُّ إخفاقٍ
  /// آخر (شبكة/مهلة) يُعاد رميه كما هو: نتيجتُه مجهولة فيبقى مفتاحُ الطلب نفسُه.
  Future<T> _remote<T>(Future<T> Function() run) async {
    try {
      return await run();
    } catch (e) {
      final r = serverRejectionOf(e);
      if (r != null) throw _mapped(r.statusCode, r.code ?? '', r.message);
      rethrow;
    }
  }

  DeliveryNoteRejected _mapped(int status, String code, String message) {
    final conflict = status == 409 &&
        (code == kDeliveryExceeds ||
            code == kDeliveryAlreadyConfirmed ||
            code == kDeliveryAlreadyCancelled);
    return conflict
        ? DeliveryNoteConflict(message)
        : DeliveryNoteRejected(message);
  }

  @override
  Future<List<DeliveryInvoiceSummary>> searchInvoices(String query) async {
    if (viaHost) {
      return _remote(() async => deliverySummariesFromJson(
          await ServerProxy.instance.getJson(
              '/api/delivery-notes/invoice-search?q=${Uri.encodeQueryComponent(query)}')));
    }
    await _require(PermissionCodes.deliveryNotesIssue, null);
    return deliverySummariesFromJson(
        {'invoices': await _service.searchInvoices(query)});
  }

  @override
  Future<DeliveryInvoiceInfo?> loadInvoice(int invoiceId) async {
    if (viaHost) {
      return _remote(() async {
        try {
          return deliveryInvoiceFromJson(await ServerProxy.instance
              .getJson('/api/delivery-notes/invoice/$invoiceId'));
        } catch (e) {
          if (serverRejectionOf(e)?.statusCode == 404) return null;
          rethrow;
        }
      });
    }
    await _require(PermissionCodes.deliveryNotesIssue,
        await _service.invoiceBranch(invoiceId));
    final j = await _service.loadInvoice(invoiceId);
    return j == null ? null : deliveryInvoiceFromJson(j);
  }

  @override
  Future<String> peekNoteNumber() => peekDocumentNumber(
        _db,
        prefix: 'DO-',
        table: 'delivery_notes',
        column: 'note_number',
        width: 7,
      );

  @override
  Future<List<DeliveryNoteListItem>> listNotes({String query = ''}) async {
    if (viaHost) {
      return _remote(() async => deliveryListFromJson(await ServerProxy.instance
          .getJson('/api/delivery-notes?q=${Uri.encodeQueryComponent(query)}')));
    }
    await _require(PermissionCodes.deliveryNotesView, null);
    return deliveryListFromJson(
        {'notes': await _service.listNotes(query: query)});
  }

  @override
  Future<DeliveryNoteSaveResult> issue(DeliveryNoteDraft draft) async {
    final invoiceId = draft.invoiceId;
    if (invoiceId == null) {
      throw DeliveryNoteRejected(tr('اختر رقم الفاتورة أولاً — الإذن لا يُحفَظ بدونها'));
    }
    final lines = [
      for (final l in draft.lines)
        if (l.hasPositiveDelivery) DeliveryIssueLine(l.invoiceItemId, l.deliveredNow),
    ];
    if (viaHost) {
      return _remote(() async {
        final r = await ServerProxy.instance.post('/api/delivery-notes', {
          'invoiceId': invoiceId,
          'lines': [
            for (final l in lines) {'invoiceItemId': l.invoiceItemId, 'qty': l.qty},
          ],
          if (draft.deliveryDate != null)
            'noteDate': draft.deliveryDate!.toIso8601String(),
          'notes': draft.notes,
          'deliveryAddress': draft.deliveryAddress,
          'clientRequestId': draft.clientRequestId,
        });
        return DeliveryNoteSaveResult(
          noteId: (r['id'] as num).toInt(),
          noteNumber: '${r['noteNumber']}',
        );
      });
    }
    await _require(PermissionCodes.deliveryNotesIssue,
        await _service.invoiceBranch(invoiceId));
    return _local(() async {
      final r = await _service.issue(
        userId: actorId,
        invoiceId: invoiceId,
        lines: lines,
        noteDate: draft.deliveryDate,
        notes: draft.notes,
        deliveryAddress: draft.deliveryAddress,
        clientRequestId: draft.clientRequestId,
      );
      return DeliveryNoteSaveResult(
        noteId: (r['id'] as num).toInt(),
        noteNumber: '${r['noteNumber']}',
      );
    });
  }

  @override
  Future<void> previewPrint(DeliveryNoteDraft draft) async {
    throw DeliveryNoteRejected(tr('معاينة الطباعة غير متاحة'));
  }

  @override
  Future<DeliveryNoteDraft?> loadNote(int noteId) async {
    if (viaHost) {
      return _remote(() async {
        try {
          return deliveryNoteFromJson(
              await ServerProxy.instance.getJson('/api/delivery-notes/$noteId'));
        } catch (e) {
          if (serverRejectionOf(e)?.statusCode == 404) return null;
          rethrow;
        }
      });
    }
    await _require(
        PermissionCodes.deliveryNotesView, await _service.noteBranch(noteId));
    final j = await _service.loadNote(noteId);
    return j == null ? null : deliveryNoteFromJson(j);
  }

  @override
  Future<DeliveryNoteSaveResult> confirm(int noteId) async {
    if (viaHost) {
      return _remote(() async {
        final r = await ServerProxy.instance
            .post('/api/delivery-notes/$noteId/confirm', {});
        return DeliveryNoteSaveResult(
          noteId: noteId,
          noteNumber: '${r['noteNumber']}',
        );
      });
    }
    await _require(
        PermissionCodes.deliveryNotesConfirm, await _service.noteBranch(noteId));
    return _local(() async {
      final r = await _service.confirm(userId: actorId, noteId: noteId);
      return DeliveryNoteSaveResult(
        noteId: noteId,
        noteNumber: '${r['noteNumber']}',
      );
    });
  }

  @override
  Future<void> cancel(int noteId, String reason) async {
    if (viaHost) {
      await _remote(() => ServerProxy.instance
          .post('/api/delivery-notes/$noteId/cancel', {'reason': reason}));
      return;
    }
    await _require(
        PermissionCodes.deliveryNotesCancel, await _service.noteBranch(noteId));
    await _local(
        () => _service.cancel(userId: actorId, noteId: noteId, reason: reason));
  }
}
