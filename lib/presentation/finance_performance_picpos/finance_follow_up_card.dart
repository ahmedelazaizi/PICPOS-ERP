// «مؤشرات المتابعة»: ما يتوفّر اليوم محصوراً بفروع المستخدم — مجاميعُ الذمم
// المدينة/الدائنة (لقطةٌ حاليّة) والقيودُ المنتظرةُ للاعتماد.
//
// الشيكاتُ المستحقّة خلال ٧ أيام: `commercial_papers.branch_id` (v200) يُحصَر بنطاق
// المستخدم؛ الأوراقُ بلا فرعٍ تظهر في «كل الفروع» فقط.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../data/providers/finance_dashboard_providers.dart';
import '../../domain/models/due_cheques_summary.dart';
import '../../domain/models/finance_dashboard_models.dart';
import '../../domain/models/finance_dashboard_rows.dart';
import '../picpos_shell/picpos_surface.dart';
import 'finance_format.dart';
import 'finance_section.dart';

class FinanceFollowUpCard extends ConsumerWidget {
  const FinanceFollowUpCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cheques = ref.watch(financeDueChequesProvider).asData?.value;
    final due = cheques is FinanceData<DueChequesSummary>
        ? cheques.value
        : DueChequesSummary.empty;
    return FinanceCard(
      title: tr('مؤشرات المتابعة'),
      icon: PhosphorIconsBold.listChecks,
      child: FinanceAsync<FinanceFollowUp>(
        value: ref.watch(financeFollowUpProvider),
        onRetry: () => ref.invalidate(financeFollowUpProvider),
        height: 170,
        emptyLabel: tr('لا بيانات'),
        isEmpty: (f) =>
            f.parties.receivables == 0 &&
            f.parties.payables == 0 &&
            f.pendingApprovals == 0 &&
            due.count == 0,
        builder: (f) {
          final p = f.parties;
          final review = <Widget>[
            if (p.overdueReceivables > 0)
              _Row(
                icon: PhosphorIconsBold.warning,
                tint: AppColors.warning,
                label: tr('ذمم متأخرة'),
                value: fmtMoney(p.overdueReceivables),
              ),
            if (f.pendingApprovals > 0)
              _Row(
                icon: PhosphorIconsBold.hourglassMedium,
                tint: AppColors.warning,
                label: tr('قيود بانتظار الاعتماد'),
                value: '${f.pendingApprovals}',
              ),
          ];
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Row(
                icon: PhosphorIconsBold.arrowDownLeft,
                tint: AppColors.success,
                label: tr('الذمم المدينة'),
                value: fmtMoney(p.receivables),
                sub: tr('متأخرة السداد: {p0}',
                    {'p0': fmtAmount(p.overdueReceivables)}),
              ),
              _Row(
                icon: PhosphorIconsBold.arrowUpRight,
                tint: AppColors.error,
                label: tr('الذمم الدائنة'),
                value: fmtMoney(p.payables),
                sub: tr('متأخرة السداد: {p0}',
                    {'p0': fmtAmount(p.overduePayables)}),
              ),
              _Row(
                icon: PhosphorIconsBold.checkCircle,
                tint: AppColors.info,
                label: tr('قيود بانتظار الاعتماد'),
                value: '${f.pendingApprovals}',
              ),
              _Row(
                key: const Key('finance_due_cheques_row'),
                icon: PhosphorIconsBold.money,
                tint: AppColors.warning,
                label: tr('شيكات مستحقة خلال 7 أيام'),
                value: '${due.count}',
                sub: due.count == 0 ? null : fmtMoney(due.total),
              ),
              if (review.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  tr('يحتاج مراجعة'),
                  style: TextStyle(
                    fontSize: FontScale.caption,
                    fontWeight: FontWeight.w800,
                    color: context.picposText,
                  ),
                ),
                ...review,
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.icon,
    required this.tint,
    required this.label,
    required this.value,
    this.sub,
  });

  final IconData icon;
  final Color tint;
  final String label;
  final String value;
  final String? sub;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(icon, size: IconScale.small, color: finReadable(context, tint)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: FontScale.compat125,
                          fontWeight: FontWeight.w700,
                          color: context.picposText)),
                  if (sub != null)
                    Text(sub!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: FontScale.micro, color: context.picposMuted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(value,
                    style: TextStyle(
                        fontSize: FontScale.compat135,
                        fontWeight: FontWeight.w800,
                        color: context.picposText,
                        fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            ),
          ],
        ),
      );
}
