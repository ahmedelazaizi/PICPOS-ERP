import 'package:picpos_erp/core/i18n/tr.dart';
// لوحة «نقل أرصدة المخزون بين الحسابات» في أدوات المطوّر (DEFECT-096).
//
// تُركَّب داخل `DeveloperToolsPanels` أي خلف `DeveloperPasswordGate`، وفوق
// ذلك لا تظهر ولا تعمل إلا لمن يملك صلاحية `inventory_reclassify` — كلمةُ
// مرور المطوّر وحدها لا تكفي. الخطوات: معاينة (قراءة فقط) ثم تأكيد بحوارٍ
// يطلب كلمة «نقل» وسبباً إلزامياً يُسجَّل في سجل النشاط.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/permissions/permission_codes.dart';
import '../../core/theme/app_colors.dart';
import '../../data/providers/auth_providers.dart'
    show authProvider, hasPermissionProvider;
import '../../services/admin/inventory_reclass_gateway.dart';
import '../picpos_shell/picpos_surface.dart';

/// عنوان اللوحة — يُستعمل أيضاً لترشيح البحث في `DeveloperToolsPanels`.
String reclassPanelTitle() => tr('نقل أرصدة المخزون بين الحسابات');

String _n(double v) => v.toStringAsFixed(3);

String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

String _failureText(ReclassGatewayException e) => switch (e.kind) {
      ReclassGatewayFailure.clientMode => tr(
          'غير متاح على جهاز عميل شبكة: القيد يُرحَّل على السيرفر نفسه. نفّذ النقل من الجهاز الرئيسي.'),
      ReclassGatewayFailure.permissionDenied =>
        tr('لا تملك صلاحية نقل أرصدة المخزون بين الحسابات.'),
      ReclassGatewayFailure.notConfirmed =>
        tr('لم يُؤكَّد النقل صراحةً — لم يُرحَّل أي قيد.'),
      ReclassGatewayFailure.periodClosed => tr(
          'تاريخ اليوم داخل فترة محاسبية مقفلة — لا يُرحَّل القيد. افتح الفترة أو انتظر فترةً مفتوحة.'),
      ReclassGatewayFailure.stalePreview =>
        tr('تغيّرت الأرقام منذ المعاينة — أعد المعاينة ثم أكّد.'),
      ReclassGatewayFailure.noGeneralAccount =>
        tr('حساب المخزون العام غير مربوط في دليل الحسابات.'),
      ReclassGatewayFailure.unknown => tr('تعذّر تنفيذ العملية.'),
    };

/// يُرجع السبب المكتوب إن أكّد المستخدم، وإلا `null`.
Future<String?> _askConfirmation(BuildContext context) =>
    showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _ReclassConfirmDialog(),
    );

class InventoryReclassDevPanel extends ConsumerStatefulWidget {
  const InventoryReclassDevPanel({super.key});

  @override
  ConsumerState<InventoryReclassDevPanel> createState() =>
      _InventoryReclassDevPanelState();
}

class _InventoryReclassDevPanelState
    extends ConsumerState<InventoryReclassDevPanel> {
  ReclassPreviewView? _preview;
  String? _error;
  int? _postedEntryId;
  bool _noWorkDone = false;

  /// حارسٌ متزامن ضد الضغط المزدوج (يُرفع قبل أي `await`).
  bool _busy = false;
  bool _loadingPreview = false;
  bool _posting = false;

  Future<void> _runPreview() async {
    if (_busy) return;
    final user = ref.read(authProvider).user;
    if (user == null) return;
    _busy = true;
    setState(() {
      _loadingPreview = true;
      _error = null;
      _postedEntryId = null;
      _noWorkDone = false;
    });
    try {
      final p = await ref
          .read(inventoryReclassGatewayProvider)
          .preview(userId: user.id);
      if (!mounted) return;
      setState(() => _preview = p);
    } on ReclassGatewayException catch (e) {
      if (!mounted) return;
      setState(() {
        _preview = null;
        _error = _failureText(e);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _preview = null;
        _error = tr('تعذّر تنفيذ العملية.');
      });
    } finally {
      _busy = false;
      if (mounted) setState(() => _loadingPreview = false);
    }
  }

  Future<void> _confirm() async {
    if (_busy) return;
    final p = _preview;
    final user = ref.read(authProvider).user;
    if (p == null || user == null || !p.hasWork || p.periodClosed) return;
    _busy = true;
    try {
      final reason = await _askConfirmation(context);
      if (reason == null || !mounted) return;
      setState(() {
        _posting = true;
        _error = null;
      });
      try {
        final id = await ref.read(inventoryReclassGatewayProvider).confirm(
              userId: user.id,
              userName: user.displayName,
              previewToken: p.token,
              reason: reason,
            );
        if (!mounted) return;
        setState(() {
          _preview = null;
          _postedEntryId = id;
          _noWorkDone = id == null;
        });
      } on ReclassGatewayException catch (e) {
        if (!mounted) return;
        setState(() {
          _error = _failureText(e);
          // معاينة قديمة أو فترة مقفلة: لا يبقى زر تأكيد على أرقام لا تصحّ.
          if (e.kind == ReclassGatewayFailure.stalePreview ||
              e.kind == ReclassGatewayFailure.periodClosed) {
            _preview = null;
          }
        });
      } catch (_) {
        if (!mounted) return;
        setState(() => _error = tr('تعذّر تنفيذ العملية.'));
      }
    } finally {
      _busy = false;
      if (mounted) setState(() => _posting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final allowed = ref
            .watch(hasPermissionProvider(PermissionCodes.inventoryReclassify))
            .value ??
        false;
    // الصلاحية شرطٌ إضافيٌّ لكلمة مرور المطوّر: بلا صلاحية لا شيء يُرسم.
    if (!allowed) return const SizedBox.shrink();

    final p = _preview;
    final canConfirm = p != null && p.hasWork && !p.periodClosed;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(PhosphorIconsBold.arrowsLeftRight,
                    color: AppColors.primary, size: IconScale.medium),
                const SizedBox(width: 8),
                Text(
                  reclassPanelTitle(),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: FontScale.body,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              tr('ينقل رصيد كل حساب مخزون ليساوي قيمة أصناف نوعه بالتكلفة المتوسطة الحالية، بقيد واحد متزن بتاريخ اليوم، دون مساس بالقيود السابقة أو الفترات المقفلة. المعاينة للقراءة فقط.'),
              style: TextStyle(
                  fontSize: FontScale.caption, height: 1.6, color: context.picposMuted),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('reclass-preview-btn'),
                  onPressed: (_loadingPreview || _posting) ? null : _runPreview,
                  icon: _loadingPreview
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(PhosphorIconsBold.magnifyingGlass, size: IconScale.small),
                  label: Text(tr('معاينة')),
                ),
                if (canConfirm)
                  FilledButton.icon(
                    key: const ValueKey('reclass-confirm-btn'),
                    onPressed: (_loadingPreview || _posting) ? null : _confirm,
                    style: FilledButton.styleFrom(
                        backgroundColor: AppColors.error),
                    icon: const Icon(PhosphorIconsBold.checkCircle, size: IconScale.small),
                    label: Text(tr('تأكيد النقل')),
                  ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              _Notice(
                key: const ValueKey('reclass-error'),
                text: _error!,
                color: AppColors.error,
                icon: PhosphorIconsBold.warningCircle,
              ),
            ],
            if (_postedEntryId != null) ...[
              const SizedBox(height: 12),
              _Notice(
                key: const ValueKey('reclass-success'),
                text: tr('تم نقل الأرصدة. رقم القيد: {id}',
                    {'id': _postedEntryId}),
                color: AppColors.success,
                icon: PhosphorIconsBold.checkCircle,
              ),
            ],
            if (_noWorkDone) ...[
              const SizedBox(height: 12),
              _Notice(
                key: const ValueKey('reclass-no-diff'),
                text: tr('لا فروق: لا حاجة لقيد نقل.'),
                color: AppColors.warning,
                icon: PhosphorIconsBold.info,
              ),
            ],
            if (p != null) ...[
              const SizedBox(height: 12),
              _PreviewBody(preview: p),
            ],
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  final String text;
  final Color color;
  final IconData icon;
  const _Notice(
      {super.key, required this.text, required this.color, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: IconScale.small, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: FontScale.caption, height: 1.5, color: color)),
          ),
        ],
      ),
    );
  }
}

/// خليّة رقمية: دائماً LTR كي لا تنقلب علامة الناقص ولا الفاصلة في RTL.
Widget _num(String s, {bool bold = false, Color? color}) => Directionality(
      textDirection: TextDirection.ltr,
      child: Text(
        s,
        textAlign: TextAlign.end,
        style: TextStyle(
          fontSize: FontScale.caption,
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          color: color,
        ),
      ),
    );

class _PreviewBody extends StatelessWidget {
  final ReclassPreviewView preview;
  const _PreviewBody({required this.preview});

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Text(t,
            style: const TextStyle(fontSize: FontScale.micro, fontWeight: FontWeight.bold)),
      );

  Widget _cell(Widget w) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: w,
      );

  @override
  Widget build(BuildContext context) {
    final p = preview;
    final lines = p.rows.where((r) => r.movement.abs() >= 0.0005).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (p.periodClosed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _Notice(
              key: const ValueKey('reclass-closed'),
              text: tr(
                  'تاريخ اليوم داخل فترة محاسبية مقفلة — لا يُرحَّل القيد. افتح الفترة أو انتظر فترةً مفتوحة.'),
              color: AppColors.error,
              icon: PhosphorIconsBold.lockKey,
            ),
          ),
        if (!p.hasWork)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _Notice(
              key: const ValueKey('reclass-no-diff'),
              text: tr('لا فروق: أرصدة حسابات المخزون مطابقة لقيمة أصنافها.'),
              color: AppColors.warning,
              icon: PhosphorIconsBold.info,
            ),
          ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 560),
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              border: TableBorder(
                horizontalInside: BorderSide(color: context.picposHairline),
                bottom: BorderSide(color: context.picposHairline),
              ),
              children: [
                TableRow(children: [
                  _head(tr('حساب المخزون')),
                  _head(tr('رصيده الفعلي')),
                  _head(tr('قيمة أصناف نوعه بالتكلفة المتوسطة')),
                  _head(tr('الفرق')),
                ]),
                for (final r in p.rows)
                  TableRow(children: [
                    _cell(Text('${r.code} — ${r.name}',
                        style: const TextStyle(fontSize: FontScale.caption))),
                    _cell(_num(_n(r.glBalance))),
                    _cell(_num(_n(r.expectedValue))),
                    _cell(_num(_n(r.movement), bold: true)),
                  ]),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          tr('القيد المقترح بتاريخ {d}', {'d': _day(p.date)}),
          style: const TextStyle(fontSize: FontScale.caption, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        for (final r in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                SizedBox(
                  width: 56,
                  child: Text(
                    r.movement > 0 ? tr('مدين') : tr('دائن'),
                    style: const TextStyle(fontSize: FontScale.caption),
                  ),
                ),
                Expanded(
                  child: Text('${r.code} — ${r.name}',
                      style: const TextStyle(fontSize: FontScale.caption)),
                ),
                _num(_n(r.movement.abs())),
              ],
            ),
          ),
        const Divider(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(tr('المجموع'),
                  style: const TextStyle(
                      fontSize: FontScale.caption, fontWeight: FontWeight.bold)),
            ),
            Text('${tr('مدين')}: ', style: const TextStyle(fontSize: FontScale.caption)),
            _num(_n(p.totalDebit), bold: true),
            const SizedBox(width: 16),
            Text('${tr('دائن')}: ', style: const TextStyle(fontSize: FontScale.caption)),
            _num(_n(p.totalCredit), bold: true),
          ],
        ),
        if (p.residualDrift.abs() >= 0.0005) ...[
          const SizedBox(height: 8),
          Text(
            tr('انجراف لا يعالجه النقل (يبقى ظاهراً في الحساب العام): {v}',
                {'v': _n(p.residualDrift)}),
            style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted),
          ),
        ],
      ],
    );
  }
}

/// حوار التأكيد الصريح: كلمة «نقل» + سبب إلزامي. يُرجع السبب أو `null`.
class _ReclassConfirmDialog extends StatefulWidget {
  const _ReclassConfirmDialog();

  @override
  State<_ReclassConfirmDialog> createState() => _ReclassConfirmDialogState();
}

class _ReclassConfirmDialogState extends State<_ReclassConfirmDialog> {
  final _wordCtl = TextEditingController();
  final _reasonCtl = TextEditingController();
  bool _done = false;

  @override
  void dispose() {
    _wordCtl.dispose();
    _reasonCtl.dispose();
    super.dispose();
  }

  bool _unlocked(String word) =>
      _wordCtl.text.trim() == word && _reasonCtl.text.trim().length >= 3;

  @override
  Widget build(BuildContext context) {
    final word = tr('نقل');
    return AlertDialog(
      title: Text(tr('تأكيد نقل أرصدة المخزون')),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('سيُرحَّل قيد واحد بتاريخ اليوم ولا يُحذف بعده إلا بقيد عكسي. اكتب «{word}» واذكر السبب ليُسجَّل في سجل النشاط.',
                  {'word': word}),
              style: const TextStyle(fontSize: FontScale.caption, height: 1.6),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('reclass-word-field'),
              controller: _wordCtl,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                labelText: tr('كلمة التأكيد'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('reclass-reason-field'),
              controller: _reasonCtl,
              onChanged: (_) => setState(() {}),
              maxLength: 200,
              decoration: InputDecoration(
                isDense: true,
                labelText: tr('السبب (إلزامي)'),
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('reclass-dialog-cancel-btn'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('إلغاء')),
        ),
        FilledButton(
          key: const ValueKey('reclass-dialog-confirm-btn'),
          onPressed: (_unlocked(word) && !_done)
              ? () {
                  _done = true;
                  Navigator.of(context).pop(_reasonCtl.text.trim());
                }
              : null,
          child: Text(tr('تأكيد النقل')),
        ),
      ],
    );
  }
}
