import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/time_display.dart';
import '../../services/admin/data_wipe_service.dart';
import '../../services/maintenance/maintenance_log.dart';
import '../../services/maintenance/maintenance_tables.dart';
import '../picpos_shell/picpos_danger_confirm.dart';
import '../picpos_shell/picpos_surface.dart';

/// What the operator reads about one operation.
class _OperationText {
  const _OperationText({
    required this.icon,
    required this.title,
    required this.detail,
    required this.typedWord,
    required this.remains,
  });

  final IconData icon;
  final String title;
  final String detail;
  final String typedWord;
  final List<String> remains;
}

_OperationText _textOf(MaintenanceOperation op) => switch (op) {
      MaintenanceOperation.deleteSales => _OperationText(
          icon: PhosphorIconsBold.receipt,
          title: tr('حذف كل فواتير البيع'),
          detail: tr('فواتير البيع ومرتجعاتها، ومعها قيودها وحركات مخزونها وما قُبض أو رُدّ عليها.'),
          typedWord: tr('حذف المبيعات'),
          remains: [
            tr('المشتريات وقيودها وأرصدة الموردين'),
            tr('سندات القبض والصرف والمصاريف'),
            tr('الأرصدة الافتتاحية'),
          ],
        ),
      MaintenanceOperation.deletePurchases => _OperationText(
          icon: PhosphorIconsBold.truck,
          title: tr('حذف كل فواتير المشتريات'),
          detail: tr('فواتير المشتريات ومرتجعاتها والتكاليف الواردة عليها، ومعها قيودها وحركات مخزونها وما دُفع عليها.'),
          typedWord: tr('حذف المشتريات'),
          remains: [
            tr('المبيعات وقيودها وأرصدة العملاء'),
            tr('سندات القبض والصرف والمصاريف'),
            tr('الأرصدة الافتتاحية'),
          ],
        ),
      MaintenanceOperation.deleteUnusedCatalog => _OperationText(
          icon: PhosphorIconsBold.package,
          title: tr('حذف الأصناف والتصنيفات غير المستعملة'),
          detail: tr('الصنف الذي ظهر في أي مستند أو حركة أو رصيد لا يُحذف. ثم تُحذف التصنيفات التي بقيت فارغة.'),
          typedWord: tr('حذف غير المستعمل'),
          remains: [
            tr('كل صنف استُعمل ولو مرة'),
            tr('التصنيف الافتراضي والتصنيفات المقفلة'),
          ],
        ),
      MaintenanceOperation.zeroData => _OperationText(
          icon: PhosphorIconsBold.eraser,
          title: tr('زيرو داتا'),
          detail: tr('كل المستندات والحركات والقيود، والعملاء والموردون، وكل الأرصدة تصير صفراً.'),
          typedWord: tr('زيرو داتا'),
          remains: [
            tr('الأصناف والتصنيفات والوحدات والباركود والأسعار'),
            tr('الإعدادات والمستخدمون والصلاحيات'),
            tr('الفروع والمستودعات والصناديق ودليل الحسابات'),
            tr('عدّادات أرقام المستندات (لا يُعاد الترقيم)'),
          ],
        ),
      MaintenanceOperation.zeroStock => _OperationText(
          icon: PhosphorIconsBold.scales,
          title: tr('تصفير المخزون بسند جرد'),
          detail: tr('جرد لكل مستودع بكمية صفر، وفرقه قيد تسوية بتاريخ اليوم. لا تُحذف أي حركة.'),
          typedWord: tr('تصفير المخزون'),
          remains: [
            tr('كل الفواتير والحركات والقيود السابقة'),
          ],
        ),
    };

/// Counts as lines: the tables an operator knows by name, the rest together.
List<String> maintenanceCountLines(Map<String, int> counts) {
  var others = 0;
  final lines = <String>[];
  for (final MapEntry(key: table, value: label)
      in kMaintenanceTableLabels.entries) {
    final n = counts[table];
    if (n != null) lines.add('${tr(label)}: $n');
  }
  for (final e in counts.entries) {
    if (!kMaintenanceTableLabels.containsKey(e.key)) others += e.value;
  }
  if (others > 0) lines.add(tr('صفوف تابعة أخرى: {n}', {'n': others}));
  return lines;
}

class MaintenanceScreen extends StatefulWidget {
  const MaintenanceScreen({super.key, required this.service});
  final DataWipeService service;

  @override
  State<MaintenanceScreen> createState() => _MaintenanceScreenState();
}

class _MaintenanceScreenState extends State<MaintenanceScreen> {
  /// What is running now, for the progress line; null when idle.
  String? _progress;
  List<MaintenanceLogEntry> _log = const [];

  @override
  void initState() {
    super.initState();
    _loadLog();
  }

  Future<void> _loadLog() async {
    final log = await widget.service.log();
    if (mounted) setState(() => _log = log.reversed.toList());
  }

  Future<void> _start(MaintenanceOperation op) async {
    final text = _textOf(op);
    setState(() => _progress = tr('جارٍ حساب ما سيتأثر...'));
    final preview = await widget.service.previewMaintenance(op);
    if (!mounted) return;
    setState(() => _progress = null);
    if (!preview.ok) return _tell(tr('العملية مرفوضة'), [preview.error!]);
    if (preview.deleted.isEmpty) {
      return _tell(text.title, [tr('لا يوجد ما يُنفَّذ: البيانات خالية من ذلك أصلاً.')]);
    }

    final confirmed = await showPicPosDangerConfirm(
      context,
      icon: text.icon,
      title: text.title,
      message: [
        text.detail,
        tr('تؤخذ نسخة احتياطية أولاً، وإن فشلت لا يُنفَّذ شيء.'),
        ...preview.warnings.map((w) => '• $w'),
      ].join('\n'),
      actionLabel: tr('نفّذ'),
      typedWord: text.typedWord,
      willDelete: maintenanceCountLines(preview.deleted),
      willDeleteLabel:
          op == MaintenanceOperation.zeroStock ? tr('سيُسجَّل') : null,
      willRemain: text.remains,
    );
    if (!confirmed || !mounted) return;

    setState(() => _progress =
        tr('جارٍ أخذ النسخة الاحتياطية ثم التنفيذ. لا تغلق الأداة.'));
    final result = await widget.service.runMaintenance(op);
    if (!mounted) return;
    setState(() => _progress = null);
    await _loadLog();
    if (!mounted) return;
    if (!result.ok) return _tell(tr('لم يُنفَّذ شيء'), [result.error!]);
    await _tell(tr('تم التنفيذ'), [
      ...maintenanceCountLines(result.deleted),
      tr('النسخة الاحتياطية: {path}', {'path': result.backupPath}),
    ]);
  }

  Future<void> _tell(String title, List<String> lines) => showDialog<void>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(title),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SingleChildScrollView(
                child: SelectableText(lines.join('\n'),
                    style: const TextStyle(
                        fontSize: FontScale.body, height: 1.6)),
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(tr('حسناً')),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    return Scaffold(
      appBar: AppBar(title: Text(tr('أداة صيانة قاعدة البيانات'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const _NoPeriodDeletionNotice(),
              const SizedBox(height: 16),
              if (progress != null) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 8),
                Text(progress, style: const TextStyle(fontSize: FontScale.body)),
                const SizedBox(height: 16),
              ],
              for (final op in MaintenanceOperation.values)
                _OperationRow(
                  key: Key('maintenance_${op.name}'),
                  text: _textOf(op),
                  onPressed: progress == null ? () => _start(op) : null,
                ),
              const SizedBox(height: 24),
              Text(tr('سجل الصيانة'),
                  style: const TextStyle(
                      fontSize: FontScale.section, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (_log.isEmpty)
                Text(tr('لم تُنفَّذ أي عملية بعد.'),
                    style: TextStyle(
                        fontSize: FontScale.body, color: context.picposMuted)),
              for (final e in _log) _LogRow(entry: e),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fixed on the screen: the tool has no such operation and says what to do.
class _NoPeriodDeletionNotice extends StatelessWidget {
  const _NoPeriodDeletionNotice();

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('maintenance_legal_notice'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.warning.withValues(alpha: 0.10),
          border: Border.all(color: AppColors.warning.withValues(alpha: 0.5)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(PhosphorIconsBold.scales,
                size: IconScale.medium, color: AppColors.warning),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                tr('حذف فواتير صادرة بفترة محددة وإعادة ترقيمها غير متاح: يُعد تلاعباً بالفترات ومخالفة قانونية. البديل: إقفال السنة المالية وأرشفتها وبدء تسلسل جديد'),
                style: const TextStyle(fontSize: FontScale.body, height: 1.6),
              ),
            ),
          ],
        ),
      );
}

class _OperationRow extends StatelessWidget {
  const _OperationRow({super.key, required this.text, required this.onPressed});
  final _OperationText text;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Icon(text.icon, size: IconScale.large, color: context.picposMuted),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text.title,
                      style: const TextStyle(
                          fontSize: FontScale.title,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 2),
                  Text(text.detail,
                      style: TextStyle(
                          fontSize: FontScale.bodySmall,
                          height: 1.5,
                          color: context.picposMuted)),
                ],
              ),
            ),
            const SizedBox(width: 14),
            OutlinedButton(
              onPressed: onPressed,
              child: Text(tr('معاينة ثم تنفيذ')),
            ),
          ],
        ),
      );
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.entry});
  final MaintenanceLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final op = MaintenanceOperation.values
        .where((o) => o.name == entry.operation)
        .firstOrNull;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${formatDateClock(entry.at)} · '
            '${op == null ? entry.operation : _textOf(op).title} · ${entry.by}',
            style: const TextStyle(
                fontSize: FontScale.body, fontWeight: FontWeight.w600),
          ),
          Text(maintenanceCountLines(entry.counts).join('، '),
              style: TextStyle(
                  fontSize: FontScale.caption, color: context.picposMuted)),
        ],
      ),
    );
  }
}
