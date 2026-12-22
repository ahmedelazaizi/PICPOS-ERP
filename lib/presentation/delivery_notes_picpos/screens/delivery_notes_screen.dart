// شاشةُ «أذون التسليم» تحت «إدارة المندوبين» (قرارُ المالك): قائمةُ الأذون بتصفية
// نصيةٍ وتقدّمِ تسليم فاتورةِ كلٍّ منها، وزرُّ «إذن جديد»، وفتحُ إذنٍ للعرض
// (تأكيدُ/إلغاءُ غير المسلَّم). النموذجُ نفسُه [DeliveryNoteForm] على
// [DeliveryNotePort] الحقيقيّ (مستودعٌ محليٌّ أو عبر المضيف).
//
// الصلاحياتُ بـ[PermissionGuard]: العرضُ `delivery_notes_view`، والإصدارُ
// `_issue`، والتأكيدُ `_confirm`، والإلغاءُ `_cancel` (والمضيفُ هو الحَكَم بفرع
// الفاتورة). 🔴 لا أثرَ مخزنيّاً ولا ماليّاً: الشاشةُ لا تعرف إلا الميناء.
//
// الشاشةُ لا تستورد `data/database` (حارسُ `presentation_db_import_guard`).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/models/delivery_note_draft.dart';
import '../../../domain/models/picpos_invoice_draft.dart' show PicPosNamedOption;
import '../../../domain/repositories/delivery_note_port.dart';
import '../../distribution_picpos/distribution_picpos_providers.dart';
import '../../picpos_shell/picpos_screen_scaffold.dart';
import '../../widgets/permission_guard.dart';
import '../delivery_note_form.dart';
import '../delivery_note_format.dart';

class DeliveryNotesPicPosScreen extends ConsumerStatefulWidget {
  const DeliveryNotesPicPosScreen({super.key});

  @override
  ConsumerState<DeliveryNotesPicPosScreen> createState() =>
      _DeliveryNotesPicPosScreenState();
}

class _DeliveryNotesPicPosScreenState
    extends ConsumerState<DeliveryNotesPicPosScreen> {
  final _search = TextEditingController();
  String _query = '';

  /// `null` ⇒ القائمة؛ وإلا النموذجُ: [_newNote] إذنٌ جديد، أو [_note] محفوظ.
  bool _inForm = false;
  DeliveryNoteDraft? _note;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _back() {
    setState(() {
      _inForm = false;
      _note = null;
    });
    ref.invalidate(deliveryNotesListProvider);
  }

  Future<void> _open(int noteId) async {
    final port = ref.read(deliveryNotePortProvider);
    try {
      final note = await port.loadNote(noteId);
      if (!mounted) return;
      if (note == null) {
        _toast(tr('إذن التسليم غير موجود'));
        return;
      }
      setState(() {
        _inForm = true;
        _note = note;
      });
    } on DeliveryNoteRejected catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast(tr('تعذّر فتح إذن التسليم'));
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// نفسُ مصدر `PermissionGuard` (صلاحياتُ المستخدم الحالي)؛ والمضيفُ هو الحَكَم
  /// النهائيُّ بفرع الفاتورة.
  bool _can(String code) {
    final p = ref.watch(currentUserPermissionsProvider).value;
    if (p == null) return false;
    return p.contains('system_admin') || p.contains('*') || p.contains(code);
  }

  @override
  Widget build(BuildContext context) {
    final disabled = ref.watch(deliveryNotesDisabledReasonProvider);
    final employees = ref.watch(dmEmployeesProvider).value;
    final reps = [
      if (employees != null)
        for (final e in employees) PicPosNamedOption(id: e.id, name: e.name),
    ];
    return PicPosScreenScaffold(
      title: tr('أذون التسليم'),
      subtitle: tr('إصدار إذن من فاتورة، تأكيد التسليم، أو الإلغاء بسبب'),
      icon: PhosphorIconsBold.truck,
      bodyPadding: _inForm ? EdgeInsets.zero : const EdgeInsets.all(16),
      body: PermissionGuard(
        permission: PermissionCodes.deliveryNotesView,
        fallback: Center(
          child: Text(
            tr('لا تملك صلاحية عرض أذون التسليم'),
            key: const Key('delivery_notes_no_access'),
          ),
        ),
        child: disabled != null
            ? Center(
                child: Text(
                  tr('تتطلب ترقية الخادم إلى 201'),
                  key: const Key('delivery_notes_host_old'),
                ),
              )
            : (_inForm ? _form(reps) : _list()),
      ),
    );
  }

  Widget _form(List<PicPosNamedOption> reps) {
    final note = _note;
    return DeliveryNoteForm(
      key: ValueKey(note?.noteId ?? 'new'),
      port: ref.watch(deliveryNotePortProvider),
      reps: reps,
      initialNote: note,
      canIssue: _can(PermissionCodes.deliveryNotesIssue),
      canConfirm: _can(PermissionCodes.deliveryNotesConfirm),
      canCancel: _can(PermissionCodes.deliveryNotesCancel),
      onCancel: _back,
      onOpenNote: _open,
      onSaved: (_) => ref.invalidate(deliveryNotesListProvider),
    );
  }

  Widget _list() {
    final async = ref.watch(deliveryNotesListProvider(_query));
    final muted = deliveryMuted(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('delivery_notes_search'),
                controller: _search,
                onSubmitted: (v) => setState(() => _query = v.trim()),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass, size: IconScale.small),
                  hintText: tr('بحث برقم الإذن أو الفاتورة أو العميل'),
                ),
              ),
            ),
            const SizedBox(width: 12),
            PermissionGuard(
              permission: PermissionCodes.deliveryNotesIssue,
              child: FilledButton.icon(
                key: const Key('delivery_notes_new'),
                onPressed: () => setState(() {
                  _inForm = true;
                  _note = null;
                }),
                icon: const Icon(PhosphorIconsBold.plus, size: IconScale.small),
                label: Text(tr('إذن تسليم جديد')),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: async.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(
              child: Text(
                tr('تعذّر تحميل أذون التسليم'),
                key: const Key('delivery_notes_error'),
              ),
            ),
            data: (items) {
              if (items.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(PhosphorIconsBold.truck, size: 40, color: muted),
                      const SizedBox(height: 8),
                      Text(
                        tr('لا توجد أذون تسليم بعد'),
                        key: const Key('delivery_notes_empty'),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                );
              }
              return ListView.separated(
                key: const Key('delivery_notes_list'),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, i) => _row(items[i]),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _row(DeliveryNoteListItem n) {
    final theme = Theme.of(context);
    final muted = deliveryMuted(context);
    final color = deliveryStatusColor(n.status, cancelled: n.cancelled);
    return InkWell(
      key: Key('delivery_notes_row_${n.noteId}'),
      borderRadius: BorderRadius.circular(12),
      onTap: () => _open(n.noteId),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: theme.cardColor,
          border: Border.all(color: theme.dividerColor),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 120,
              child: Text(
                n.noteNumber,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            SizedBox(
              width: 96,
              child: Text(fmtDeliveryDate(n.noteDate),
                  style: TextStyle(color: muted)),
            ),
            Expanded(
              child: Text(
                '${n.invoiceNumber} · ${n.partyName.isEmpty ? '—' : n.partyName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            SizedBox(
              width: 130,
              child: Row(
                children: [
                  Icon(deliveryStatusIcon(n.status, cancelled: n.cancelled),
                      size: IconScale.compact, color: color),
                  const SizedBox(width: 4),
                  Text(
                    deliveryStatusLabel(n.status, cancelled: n.cancelled),
                    key: Key('delivery_notes_status_${n.noteId}'),
                    style: TextStyle(fontWeight: FontWeight.w800, color: color),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 150,
              child: Row(
                children: [
                  Expanded(
                    child: LinearProgressIndicator(
                      value: n.invoiceProgress.clamp(0.0, 1.0),
                      color: AppColors.success,
                      backgroundColor: theme.dividerColor,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    fmtDeliveryProgress(n.invoiceProgress),
                    key: Key('delivery_notes_progress_${n.noteId}'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
