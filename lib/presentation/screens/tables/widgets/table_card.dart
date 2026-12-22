import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/design_system/type_scale.dart';
import '../../../../core/theme/table_status_palette.dart';
import '../../../../core/theme/table_status_style.dart';
import '../../../../data/providers/providers.dart';
import '../../../../domain/repositories/restaurant_repository.dart';
import '../providers/tables_state_provider.dart';
import 'table_section_chip.dart';
import 'table_status_info.dart';

/// بطاقةُ الطاولة — تعبئةٌ قويّةٌ + إطارٌ + أيقونةٌ + نصٌّ بتباينٍ ≥ 4.5:1
/// (`TableStatusStyle`) في الفاتح والداكن. تعرض: الاسم، شارةَ الحالة، مدّةَ
/// الإشغال، عددَ الضيوف، وإجماليَّ الطلب الحاليّ للطاولة المشغولة.
class TableCard extends ConsumerWidget {
  final RestaurantTable table;
  final IRestaurantRepository restaurantRepo;
  final Function(RestaurantTable) onInteraction;

  /// اسمُ قسم الطاولة — يُرسَم شريحةً صغيرةً تحت الاسم. null = لا شريحة.
  final String? sectionName;

  /// طاولةٌ لا تطابق الحالةَ المميَّزة: تُعتَّم (لا تُخفى).
  final bool dimmed;

  /// طاولةٌ تطابق الحالةَ المميَّزة: إطارٌ بارزٌ.
  final bool highlighted;

  const TableCard({
    super.key,
    required this.table,
    required this.restaurantRepo,
    required this.onInteraction,
    this.sectionName,
    this.dimmed = false,
    this.highlighted = false,
  });

  /// مفتاحُ علامة «محدَّدة» على البطاقة المختارة.
  static ValueKey<String> selectedMarkKey(int tableId) =>
      ValueKey<String>('table_card_selected_$tableId');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uiState = ref.watch(tablesUIProvider);
    final brightness = Theme.of(context).brightness;
    final statusInfo = tableStatusInfoOf(context, table.status);
    final style = TableStatusStyle.of(brightness, table.status);
    final fg = style.foreground;
    final isSelected = uiState.selectedTableId == table.id;
    final isActive = table.status != 'available' &&
        table.status != 'reserved' &&
        table.status != 'cleaning' &&
        table.status != 'out_of_service';

    // مدّةُ الإشغال
    final elapsed = DateTime.now().difference(table.lastStatusAt);
    final elapsedStr = elapsed.inMinutes > 0
        ? tr('{p0}{p1}د', {
            'p0': elapsed.inHours > 0
                ? tr('{p0}س ', {'p0': elapsed.inHours})
                : '',
            'p1': elapsed.inMinutes % 60,
          })
        : tr('الآن');

    final emphasised = isSelected || highlighted;
    final radius = BorderRadius.circular(table.capacity <= 4 ? 28 : 18);
    final nameStyle = GoogleFonts.cairo(
      fontSize: 17,
      fontWeight: FontWeight.w800,
      color: fg,
    );
    final smallStyle = GoogleFonts.cairo(
      fontSize: FontScale.caption,
      fontWeight: FontWeight.w700,
      color: fg,
    );

    return AnimatedOpacity(
      // التعتيمُ لا يُلغي النقرَ: الطاولةُ المعتَّمةُ تبقى قابلةً للفتح.
      opacity: dimmed ? TableStatusPalette.dimmedOpacity : 1,
      duration: const Duration(milliseconds: 200),
      child: Semantics(
        button: true,
        selected: isSelected,
        label: '${table.name} ${statusInfo.label}',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onInteraction(table),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minWidth: 96, minHeight: 96),
            decoration: BoxDecoration(
              color: style.fill,
              borderRadius: radius,
              border: Border.all(
                color: style.border,
                width: emphasised ? 4 : 2,
              ),
              boxShadow: [
                if (!dimmed && emphasised)
                  BoxShadow(
                    color: style.border.withValues(alpha: 0.55),
                    blurRadius: 16,
                    spreadRadius: 2,
                  ),
              ],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _content(
                      context,
                      ref,
                      style: style,
                      statusInfo: statusInfo,
                      nameStyle: nameStyle,
                      smallStyle: smallStyle,
                      isActive: isActive,
                      elapsedStr: elapsedStr,
                    ),
                  ),
                ),
                if (isSelected)
                  PositionedDirectional(
                    top: 6,
                    start: 6,
                    child: Icon(
                      PhosphorIconsFill.checkCircle,
                      key: selectedMarkKey(table.id),
                      size: IconScale.medium,
                      color: style.border,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    WidgetRef ref, {
    required TableStatusStyle style,
    required TableStatusInfo statusInfo,
    required TextStyle nameStyle,
    required TextStyle smallStyle,
    required bool isActive,
    required String elapsedStr,
  }) {
    final fg = style.foreground;
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(table.name, style: nameStyle, textAlign: TextAlign.center),
        if (sectionName != null && sectionName!.isNotEmpty)
          TableSectionChip(
            key: Key('table_card_section_${table.id}'),
            name: sectionName!,
            color: fg,
          ),
        const SizedBox(height: 4),
        // شارةُ الحالة: أيقونةٌ + نصٌّ فوق تعبئةٍ أعمق.
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: style.badgeFill,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: style.border, width: 1.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(statusInfo.icon, size: IconScale.compact, color: fg),
              const SizedBox(width: 4),
              Text(statusInfo.label, style: smallStyle),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(PhosphorIconsBold.users, size: 13, color: fg),
            const SizedBox(width: 3),
            Text('${table.capacity}', key: Key('table_card_capacity_${table.id}'),
                style: smallStyle),
            if (isActive) ...[
              const SizedBox(width: 10),
              Icon(PhosphorIconsBold.clock, size: 13, color: fg),
              const SizedBox(width: 3),
              Text(elapsedStr,
                  key: Key('table_card_elapsed_${table.id}'),
                  style: smallStyle),
            ],
          ],
        ),
        if (isActive)
          FutureBuilder<TableOrder?>(
            future: restaurantRepo.getActiveOrderForTable(table.id),
            builder: (context, snap) {
              final order = snap.data;
              if (order == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (order.guestCount > 0) ...[
                      Icon(PhosphorIconsBold.userCircle, size: 13, color: fg),
                      const SizedBox(width: 3),
                      Text(
                        tr('{p0} ضيف', {'p0': order.guestCount}),
                        key: Key('table_card_guests_${table.id}'),
                        style: smallStyle,
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (order.total > 0)
                      Text(
                        order.total.toStringAsFixed(AppConstants.decimalPlaces),
                        key: Key('table_card_total_${table.id}'),
                        style: GoogleFonts.cairo(
                          fontSize: FontScale.bodyLarge,
                          fontWeight: FontWeight.w800,
                          color: fg,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        // «دُفع X من Y» — دفعةٌ جزئيةٌ فقط تبقي الطاولة 🔵 (المدفوعةُ
        // بالكامل تصير 🟠 من تلقائها)، فهذا العرضُ محصورٌ بحالة `occupied`.
        if (table.status == 'occupied')
          FutureBuilder<_PaidProgress?>(
            future: _paidProgress(ref, restaurantRepo, table.id),
            builder: (context, snap) {
              final progress = snap.data;
              if (progress == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  tr('دُفع {p0} من {p1}', {
                    'p0': progress.paid
                        .toStringAsFixed(AppConstants.decimalPlaces),
                    'p1': progress.effective
                        .toStringAsFixed(AppConstants.decimalPlaces),
                  }),
                  style: smallStyle,
                ),
              );
            },
          ),
      ],
    );
  }
}

/// ما دُفع وما هو مستحقٌّ على الطاولة — لسطر «دُفع س من ص».
class _PaidProgress {
  const _PaidProgress(this.paid, this.effective);
  final double paid;
  final double effective;
}

/// كانت هنا نسخةٌ من قاعدة الخصم تحسب بـ`double` عارية — واحدةٌ من أربع
/// نسخٍ متطابقة. وبدخول الضريبة صار الحسابُ يحتاج **بنودَ** الطلب لا صفَّه
/// وحدَه (لكلّ بندٍ نسبتُه)، فما عاد يُنسَخ في ودجت أصلاً. الحسابُ الآن في
/// `TableSessionService.effectiveTotal` وحدَها، ومن ورائها `TableOrderTotals`.
Future<_PaidProgress?> _paidProgress(
  WidgetRef ref,
  IRestaurantRepository repo,
  int tableId,
) async {
  final order = await repo.getActiveOrderForTable(tableId);
  if (order == null || order.paidAmount <= 0) return null;
  final effective =
      await ref.read(tableSessionServiceProvider).effectiveTotal(order.id);
  return _PaidProgress(order.paidAmount, effective);
}
