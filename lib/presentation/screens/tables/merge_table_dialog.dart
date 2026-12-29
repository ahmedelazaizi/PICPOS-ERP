import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/database/database.dart';
import '../../../services/table_merge_discount.dart';
import '../../tables_picpos/widgets/restaurant_style.dart' show money;
import 'package:picpos_erp/presentation/picpos_shell/picpos_surface.dart';

/// إجماليُّ طلبٍ وما دُفع منه، كما يُعرضان قبل تأكيد الدمج.
typedef MergeAmounts = ({double total, double paid});

/// Dialog to select a target table for merging orders.
///
/// عند تمرير [previewDiscount] تظهر خطوةُ تأكيدٍ بعد اختيار الطاولة تعرض الخصمَ
/// النهائيَّ الذي سيُطبَّق على الطاولة المدمجة (قرار المالك: يُنقل خصمُ المصدر).
/// بدونه يُنفَّذ الدمجُ مباشرةً كما كان.
class MergeTableDialog extends StatefulWidget {
  final RestaurantTable sourceTable;
  final List<RestaurantTable> otherOccupiedTables;
  final Function(RestaurantTable targetTable) onMerge;
  final Future<MergeDiscountPlan> Function(RestaurantTable targetTable)?
      previewDiscount;

  /// مبالغُ المصدر والهدف في خطوة التأكيد.
  final Future<MergeAmounts?> Function(RestaurantTable table)? amountsOf;

  const MergeTableDialog({
    super.key,
    required this.sourceTable,
    required this.otherOccupiedTables,
    required this.onMerge,
    this.previewDiscount,
    this.amountsOf,
  });

  @override
  State<MergeTableDialog> createState() => _MergeTableDialogState();
}

class _MergeTableDialogState extends State<MergeTableDialog> {
  RestaurantTable? _pending;
  MergeDiscountPlan? _plan;
  List<(RestaurantTable, MergeAmounts)> _amounts = const [];

  RestaurantTable get sourceTable => widget.sourceTable;
  List<RestaurantTable> get otherOccupiedTables => widget.otherOccupiedTables;

  Future<void> _select(RestaurantTable table) async {
    final preview = widget.previewDiscount;
    if (preview == null) return widget.onMerge(table);
    final plan = await preview(table);
    final amounts = [
      for (final t in [sourceTable, table])
        if (await widget.amountsOf?.call(t) case final a?) (t, a),
    ];
    if (!mounted) return;
    setState(() {
      _pending = table;
      _plan = plan;
      _amounts = amounts;
    });
  }

  /// سطرُ ما سيحدث للخصم عند الدمج.
  String _discountSummary(MergeDiscountPlan plan, RestaurantTable target) {
    if (!plan.hasDiscount) return tr('لا خصم على الطاولتين');
    final amount = plan.amount.toStringAsFixed(3);
    if (!plan.sourceHadDiscount) {
      return tr('خصم {p0} ({p1}) يبقى كما هو', {'p0': target.name, 'p1': plan.label});
    }
    return tr('سيُنقل خصم {p0} إلى الطاولة المدمجة — الخصم النهائي: {p1} (= {p2})', {'p0': sourceTable.name, 'p1': plan.label, 'p2': amount});
  }

  Widget _confirmBody(BuildContext context, RestaurantTable target, MergeDiscountPlan plan) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('سيتم دمج {p0} في {p1}', {'p0': sourceTable.name, 'p1': target.name}), key: const Key('merge-confirm-text')),
        const SizedBox(height: 12),
        for (final (table, a) in _amounts)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              tr('{p0}: الإجمالي {p1} · المدفوع {p2} · المتبقي {p3}', {
                'p0': table.name,
                'p1': money(a.total),
                'p2': money(a.paid),
                'p3': money(a.total - a.paid),
              }),
              key: Key('merge-amounts-${table.id}'),
            ),
          ),
        Text(_discountSummary(plan, target), key: const Key('merge-discount-summary'), style: const TextStyle(fontWeight: FontWeight.bold)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final pending = _pending;
    final plan = _plan;
    if (pending != null && plan != null) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(tr('تأكيد الدمج')),
          content: _confirmBody(context, pending, plan),
          actions: [
            TextButton(
              onPressed: () => setState(() => _pending = null),
              child: Text(tr('رجوع')),
            ),
            ElevatedButton(
              key: const Key('merge-confirm-button'),
              onPressed: () => widget.onMerge(pending),
              child: Text(tr('تأكيد الدمج')),
            ),
          ],
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title:  Row(
          children: [
            const Icon(PhosphorIconsBold.intersect, color: AppColors.warning),
            const SizedBox(width: 8),
            Text(tr('دمج الطاولات')),
          ],
        ),
        content: SizedBox(
          width: 400,
          height: 400,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('سيتم نقل جميع أصناف "{p0}" إلى الطاولة التي ستختارها:', {'p0': sourceTable.name}),
                style: TextStyle(
                  fontSize: FontScale.body,
                  color: context.picposMuted,
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: otherOccupiedTables.isEmpty
                    ?  Center(
                        child: Text(tr('لا توجد طاولات مشغولة أخرى للدمج معها')),
                      )
                    : ListView.separated(
                        itemCount: otherOccupiedTables.length,
                        separatorBuilder: (_, _) => const Divider(),
                        itemBuilder: (context, index) {
                          final table = otherOccupiedTables[index];
                          return ListTile(
                            leading: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.error.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                PhosphorIconsBold.circlesThree,
                                color: AppColors.error,
                                size: IconScale.medium,
                              ),
                            ),
                            title: Text(
                              table.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Text(tr('السعة: {p0} أشخاص', {'p0': table.capacity})),
                            // ⚠️ **طردٌ واحدٌ لا اثنان — و[onMerge] هو من
                            // يطرد.**
                            //
                            // كان هنا `Navigator.pop(context)` قبل النداء،
                            // والمُنادي يمرّر `onMerge: (t) => Navigator.pop
                            // (ctx, t)`. فيقع طردان: الأوّلُ يُغلق الحوارَ بلا
                            // نتيجة (‏`showDialog` يعيد `null` فلا دمجَ يقع)،
                            // والثاني لا يجد حواراً فيَطرد **الشاشةَ التي
                            // تحته** — ولا شيءَ تحتها، فسوادٌ وجمود.
                            //
                            // والطردُ فعلٌ مشروعٌ لا يرمي استثناءً، ولهذا لم
                            // يكتب اللوجُ حرفاً. بلاغُ المالك 2026-09-18.
                            onTap: () => _select(table),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child:  Text(tr('إلغاء')),
          ),
        ],
      ),
    );
  }
}
