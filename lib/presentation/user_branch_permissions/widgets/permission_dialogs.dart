import 'package:flutter/material.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/models/user_branch_permissions.dart';
import '../../../domain/repositories/user_branch_permissions_repository.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'permission_code_list.dart';

/// حوار السبب الإلزامي لكل تغيير. يعيد السبب (مقصوصاً) أو `null` عند الإلغاء.
Future<String?> showGrantReasonDialog(
  BuildContext context, {
  required String title,
  required String summary,
  Color accent = AppColors.primary,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _ReasonDialog(title: title, summary: summary, accent: accent),
  );
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog(
      {required this.title, required this.summary, required this.accent});
  final String title;
  final String summary;
  final Color accent;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok = _c.text.trim().isNotEmpty;
    return PicPosDialog(
      icon: Icons.edit_note_rounded,
      title: widget.title,
      accent: widget.accent,
      width: 480,
      body: [
        PicPosDialogBanner(
          icon: Icons.info_outline_rounded,
          text: widget.summary,
          color: widget.accent,
        ),
        PicPosDialogField(
          label: tr('سبب التغيير'),
          required: true,
          boxed: false,
          child: TextField(
            key: const Key('ubp-reason-field'),
            controller: _c,
            autofocus: true,
            maxLength: 500,
            maxLines: 2,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: tr('اكتب سبب هذا التغيير (يُسجَّل في سجل التدقيق)'),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
      ],
      onCancel: () => Navigator.of(context).pop(),
      primaryAction: PicPosDialogAction(
        label: tr('تأكيد'),
        icon: Icons.check_rounded,
        color: widget.accent,
        onPressed: ok ? () => Navigator.of(context).pop(_c.text.trim()) : null,
      ),
    );
  }
}

/// «الصلاحية الفعلية» لمستخدم/فرع: كل كود مع سبب منحه أو حجبه.
Future<void> showEffectivePermissionsDialog(
  BuildContext context, {
  required String userName,
  required String branchName,
  required List<EffectiveEntry> report,
  required List<PermissionCatalogEntry> catalog,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _EffectiveDialog(
        userName: userName,
        branchName: branchName,
        report: report,
        catalog: catalog),
  );
}

/// نص سبب الكود في التقرير (دالة لا `switch` تحت `tr()`).
String effectiveSourceLabel(EffectiveEntry e) {
  if (e.source == EffectiveSource.individualDeny) {
    return tr('محجوب بمنع فردي (deny)');
  }
  if (e.source == EffectiveSource.individualAllow) {
    return tr('مسموح فردياً (allow)');
  }
  if (e.source == EffectiveSource.branchGroup) return tr('من مجموعة الفرع');
  if (e.source == EffectiveSource.systemAdmin) return tr('مدير النظام');
  return tr('من المجموعة العامة');
}

class _EffectiveDialog extends StatefulWidget {
  const _EffectiveDialog({
    required this.userName,
    required this.branchName,
    required this.report,
    required this.catalog,
  });
  final String userName;
  final String branchName;
  final List<EffectiveEntry> report;
  final List<PermissionCatalogEntry> catalog;

  @override
  State<_EffectiveDialog> createState() => _EffectiveDialogState();
}

class _EffectiveDialogState extends State<_EffectiveDialog> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final names = {for (final c in widget.catalog) c.code: c.name};
    final q = _q.trim().toLowerCase();
    final rows = [
      for (final e in widget.report)
        if (q.isEmpty ||
            e.code.toLowerCase().contains(q) ||
            (names[e.code] ?? '').toLowerCase().contains(q))
          e,
    ];
    final granted = widget.report.where((e) => e.granted).length;
    final blocked = widget.report.length - granted;
    return PicPosDialog(
      icon: Icons.fact_check_outlined,
      title: tr('الصلاحية الفعلية'),
      subtitle: '${widget.userName} — ${widget.branchName}',
      width: 640,
      scrollable: false,
      onCancel: () => Navigator.of(context).pop(),
      cancelLabel: tr('إغلاق'),
      headerChips: [
        PicPosDialogChip(
            icon: Icons.check_circle_outline,
            label: '${tr('ممنوح')} $granted',
            tint: AppColors.success),
        PicPosDialogChip(
            icon: Icons.block_rounded,
            label: '${tr('محجوب')} $blocked',
            tint: AppColors.error),
      ],
      body: [
        SizedBox(
          height: 420,
          child: Column(
            children: [
              TextField(
                key: const Key('ubp-effective-search'),
                onChanged: (v) => setState(() => _q = v),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search, size: IconScale.action),
                  hintText: tr('بحث في الأكواد'),
                  border:
                      OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: rows.isEmpty
                    ? PicPosEmptyState(
                        icon: Icons.rule_folder_outlined,
                        title: tr('لا أكواد مطابقة'),
                        hint: tr('الصلاحية الفعلية فارغة لهذا الفرع أو لا يطابق البحث شيئاً'),
                      )
                    : ListView.separated(
                        key: const Key('ubp-effective-list'),
                        itemCount: rows.length,
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, color: context.picposHairline),
                        itemBuilder: (_, i) => _EffectiveRow(
                            entry: rows[i], name: names[rows[i].code]),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EffectiveRow extends StatelessWidget {
  const _EffectiveRow({required this.entry, this.name});
  final EffectiveEntry entry;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final color = entry.granted ? AppColors.success : AppColors.error;
    return Padding(
      key: Key('ubp-eff-${entry.code}'),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Row(children: [
        Icon(entry.granted ? Icons.check_circle : Icons.block_rounded,
            size: IconScale.small, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name ?? entry.code,
                style:
                    const TextStyle(fontSize: FontScale.compat125, fontWeight: FontWeight.w700)),
            Text(entry.code,
                textDirection: TextDirection.ltr,
                style: TextStyle(fontSize: FontScale.compat105, color: context.picposMuted)),
          ]),
        ),
        Text(effectiveSourceLabel(entry),
            style: TextStyle(
                fontSize: FontScale.micro, fontWeight: FontWeight.w700, color: color)),
      ]),
    );
  }
}

/// «نسخ صلاحيات فرع إلى فرع»: ينسخ المنح الفردية من [fromBranch] إلى فرع آخر.
Future<CopyGrantsReport?> showCopyBranchGrantsDialog(
  BuildContext context, {
  required IUserBranchPermissionsRepository repo,
  required UserBranchPermissionsSnapshot snapshot,
  required BranchChoiceSet branches,
}) {
  return showDialog<CopyGrantsReport>(
    context: context,
    builder: (_) =>
        _CopyDialog(repo: repo, snapshot: snapshot, branches: branches),
  );
}

/// الفرع المصدر + الفروع المتاحة للنسخ إليها (id → اسم).
class BranchChoiceSet {
  const BranchChoiceSet({required this.fromId, required this.targets});
  final int fromId;
  final Map<int, String> targets;
}

class _CopyDialog extends StatefulWidget {
  const _CopyDialog(
      {required this.repo, required this.snapshot, required this.branches});
  final IUserBranchPermissionsRepository repo;
  final UserBranchPermissionsSnapshot snapshot;
  final BranchChoiceSet branches;

  @override
  State<_CopyDialog> createState() => _CopyDialogState();
}

class _CopyDialogState extends State<_CopyDialog> {
  int? _to;
  final _reason = TextEditingController();
  bool _busy = false;
  CopyGrantsReport? _report;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() => _busy = true);
    final r = await copyBranchGrants(
      widget.repo,
      snapshot: widget.snapshot,
      fromBranchId: widget.branches.fromId,
      toBranchId: _to!,
      reason: _reason.text.trim(),
    );
    if (mounted) {
      setState(() {
        _busy = false;
        _report = r;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.snapshot.grantsOf(widget.branches.fromId).length;
    final report = _report;
    final canRun = !_busy &&
        report == null &&
        _to != null &&
        count > 0 &&
        _reason.text.trim().isNotEmpty;
    return PicPosDialog(
      icon: Icons.copy_all_rounded,
      title: tr('نسخ صلاحيات فرع إلى فرع'),
      width: 520,
      onCancel: () => Navigator.of(context).pop(report),
      cancelLabel: report == null ? null : tr('إغلاق'),
      primaryAction: report != null
          ? null
          : PicPosDialogAction(
              label: tr('نسخ'),
              icon: Icons.copy_rounded,
              busy: _busy,
              onPressed: canRun ? _run : null,
            ),
      body: [
        PicPosDialogBanner(
          icon: Icons.info_outline_rounded,
          color: AppColors.info,
          text: count == 0
              ? tr('لا منح فردية في الفرع الحالي لنسخها')
              : tr('سيُنسخ {p0} منحة فردية بنفس الأثر والسبب. لا يُحذف شيء من الفرع الهدف.',
                  {'p0': '$count'}),
        ),
        if (report == null) ...[
          PicPosDialogField(
            label: tr('نسخ إلى الفرع'),
            required: true,
            boxed: false,
            child: DropdownButtonFormField<int>(
              key: const Key('ubp-copy-target'),
              initialValue: _to,
              isExpanded: true,
              decoration: InputDecoration(
                isDense: true,
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              items: [
                for (final e in widget.branches.targets.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _to = v),
            ),
          ),
          PicPosDialogField(
            label: tr('سبب النسخ'),
            required: true,
            boxed: false,
            child: TextField(
              key: const Key('ubp-copy-reason'),
              controller: _reason,
              maxLength: 500,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
        ] else
          _CopyReportView(report: report),
      ],
    );
  }
}

class _CopyReportView extends StatelessWidget {
  const _CopyReportView({required this.report});
  final CopyGrantsReport report;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('ubp-copy-report'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('تم نسخ {p0} · دون تغيير {p1} · فشل {p2}', {
            'p0': '${report.copied.length}',
            'p1': '${report.unchanged.length}',
            'p2': '${report.failed.length}',
          }),
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: FontScale.bodySmall),
        ),
        for (final e in report.failed.entries)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${e.key}: ${e.value}',
                style: const TextStyle(fontSize: FontScale.compat115, color: AppColors.error)),
          ),
      ],
    );
  }
}
