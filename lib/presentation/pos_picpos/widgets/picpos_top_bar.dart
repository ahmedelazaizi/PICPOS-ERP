import 'package:picpos_erp/core/utils/time_display.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/config/brand.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/enums/app_screen.dart';
import '../../../data/providers/cashier_open_shift_provider.dart';
import '../../../data/providers/providers.dart';
import '../../widgets/notifications/notification_bell.dart';
import 'qs/qs_nav_bar.dart';
import 'qs/qs_tokens.dart';

/// اسمُ الفرع الفعّال، أو `null` حين لا فرعَ مسنداً للمستخدم.
final qsBranchNameProvider = FutureProvider.autoDispose<String?>((ref) async {
  final id = await ref.watch(activeBranchIdProvider.future);
  if (id == null) return null;
  final branches = await ref.watch(allBranchesProvider.future);
  return branches.where((b) => b.id == id).firstOrNull?.name;
});

/// رأسُ البيع السريع: الشريطُ الكحليّ (الهوية · الفرع · الكاشير · الساعة ·
/// الوردية · الإشعارات · المظهر · الإعدادات)، وتحته [QsNavBar].
class PicPosTopBar extends ConsumerWidget {
  /// `null` يعطّل الزرَّ بصرياً (باهتٌ بلا `onTap`) — المهمّة ٧، جولةُ إصلاح
  /// ٢: استرجاعُ فاتورةٍ معلَّقةٍ أثناء وضع المرتجع يحذفها نهائياً من القاعدة
  /// ثم تُمحى مع السلّة عند حفظ المرتجع، فلا سبيلَ لاستعادتها.
  final VoidCallback? onHeldOrders;
  final VoidCallback onBack;
  final bool showBackButton;

  /// إغلاق الوردية — حارسُ الصلاحية (`pos_shift_close` بموافقة المدير) في
  /// [QsNavBar] حول الزرّ نفسِه.
  final VoidCallback onCloseShift;

  /// تحويلُ الجلسة إلى كاشيرٍ آخر بلا خروج: الضغطُ على اسم الكاشير.
  final VoidCallback onSwitchUser;

  /// بندا «العملاء» و«المصاريف» في قائمة «الحوارات»؛ `null` ⇒ لا يظهر البند.
  final VoidCallback? onCustomers;
  final VoidCallback? onExpenses;

  const PicPosTopBar({
    super.key,
    required this.onHeldOrders,
    required this.onBack,
    required this.onCloseShift,
    required this.onSwitchUser,
    this.showBackButton = false,
    this.onCustomers,
    this.onExpenses,
  });

  /// دون هذا العرض يُطوى العنوانُ الفرعيُّ ونصُّ الوردية (يبقى في التلميح).
  static const double _wide = 1050;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).effectiveUser;
    final branch = ref.watch(qsBranchNameProvider).value;
    final canSettings = qsCanOpenScreen(ref, AppScreen.settings);
    final dark = isEffectivelyDark(
      ref.watch(themeModeProvider),
      MediaQuery.platformBrightnessOf(context),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= _wide;
            return Container(
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              color: QsTokens.of(context).navy,
              child: Row(
                children: [
                  if (showBackButton)
                    IconButton(
                      onPressed: onBack,
                      icon: const Icon(
                        PhosphorIconsBold.arrowRight,
                        color: QsTokens.onFill,
                      ),
                      tooltip: tr('رجوع'),
                    ),
                  // الشعارُ من `Brand` فلا يُكتب اسمُ منتجٍ هنا.
                  // ولوحٌ أبيضُ خلفه كالشريط الجانبيّ: أزرقُه لا يُرى على الكحليّ.
                  Container(
                    height: 38,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: QsTokens.onFill,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Image.asset(
                      Brand.logoAsset,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stack) =>
                          const SizedBox.shrink(),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('البيع السريع'),
                        style: _ink(FontScale.title, height: 1.3),
                      ),
                      if (wide)
                        Text(
                          tr('نقطة البيع · جلسة الكاشير'),
                          style: _ink(FontScale.micro, height: 1.3),
                        ),
                    ],
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: Row(
                        children: [
                          if (branch != null)
                            _BarInfo(
                              icon: PhosphorIconsBold.storefront,
                              label: trData(branch),
                              tooltip: tr('الفرع'),
                            ),
                          _switchUserChip(
                            label: user == null
                                ? tr('مستخدم')
                                : trData(user.displayName),
                            onPressed: onSwitchUser,
                          ),
                          const SizedBox(width: 14),
                          const _ClockBlock(),
                          const SizedBox(width: 14),
                          _ShiftStatus(showLabel: wide),
                        ],
                      ),
                    ),
                  ),
                  const _BarBell(),
                  IconButton(
                    key: const Key('qs_theme_toggle'),
                    onPressed: () => ref
                        .read(themeModeProvider.notifier)
                        .toggle(MediaQuery.platformBrightnessOf(context)),
                    icon: Icon(
                      dark ? PhosphorIconsRegular.sun : PhosphorIconsRegular.moon,
                      color: QsTokens.onFill,
                    ),
                    tooltip: dark ? tr('الوضع الفاتح') : tr('الوضع الداكن'),
                  ),
                  if (canSettings)
                    IconButton(
                      key: const Key('qs_settings'),
                      onPressed: () => qsOpenScreen(ref, AppScreen.settings),
                      icon: const Icon(
                        PhosphorIconsRegular.gear,
                        color: QsTokens.onFill,
                      ),
                      tooltip: tr('الإعدادات'),
                    ),
                ],
              ),
            );
          },
        ),
        QsNavBar(
          onHeldOrders: onHeldOrders,
          onCloseShift: onCloseShift,
          onCustomers: onCustomers,
          onExpenses: onExpenses,
        ),
      ],
    );
  }
}

TextStyle _ink(double size, {double? height}) => TextStyle(
  color: QsTokens.onFill,
  fontSize: size,
  height: height,
  fontWeight: FontWeight.bold,
  // أرقامٌ ثابتةُ العرض: لا تهتزّ الساعةُ مع كلّ ثانية.
  fontFeatures: const [FontFeature.tabularFigures()],
);

/// جرسُ الإشعارات القائم بحبرٍ فاتح: حبرُه يتبع سطوعَ الثيم، والشريطُ كحليٌّ في
/// الوضعين. لوحةُ الإشعارات تُفتح في مسارٍ مستقلٍّ فتبقى على ثيم التطبيق.
class _BarBell extends StatelessWidget {
  const _BarBell();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(brightness: Brightness.dark),
      ),
      // أحمرُ الوثيقة (‎#AE293B): أحمرُ الغلاف العامّ مع رقمٍ أبيض 3.76:1.
      child: NotificationBell(badgeColor: QsTokens.of(context).red),
    );
  }
}

/// حالةُ وردية المستخدم الحاليّ من القاعدة؛ لا تُعرض قبل اكتمال القراءة.
class _ShiftStatus extends ConsumerWidget {
  final bool showLabel;

  const _ShiftStatus({required this.showLabel});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(cashierHasOpenShiftProvider).value;
    if (open == null) return const SizedBox.shrink();
    final label = open ? tr('وردية مفتوحة') : tr('لا وردية مفتوحة');
    return _BarInfo(
      icon: open ? PhosphorIconsBold.lockOpen : PhosphorIconsBold.lock,
      label: showLabel ? label : null,
      tooltip: label,
    );
  }
}

/// معلومةٌ للعرض في الشريط الكحليّ.
class _BarInfo extends StatelessWidget {
  final IconData icon;
  final String? label;
  final String tooltip;

  const _BarInfo({
    required this.icon,
    required this.label,
    required this.tooltip,
  });

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Padding(
      padding: const EdgeInsetsDirectional.only(end: 14),
      child: Row(
        children: [
          Icon(icon, size: IconScale.small, color: QsTokens.onFill),
          if (label != null) ...[
            const SizedBox(width: 6),
            Text(label!, style: _ink(FontScale.bodySmall)),
          ],
        ],
      ),
    ),
  );
}

/// Live clock. Ticks on its own timer rather than rebuilding the whole bar —
/// a POS screen sits open all day, so a per-second rebuild of the header (and
/// everything it watches) is not free.
class _ClockBlock extends StatefulWidget {
  const _ClockBlock();

  @override
  State<_ClockBlock> createState() => _ClockBlockState();
}

class _ClockBlockState extends State<_ClockBlock> {
  late DateTime _now = DateTime.now();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _two(int v) => v.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Icon(
        PhosphorIconsBold.clock,
        size: IconScale.small,
        color: QsTokens.onFill,
      ),
      const SizedBox(width: 6),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            formatClock(_now, seconds: true),
            style: _ink(FontScale.body, height: 1.3),
          ),
          Text(
            '${_now.year}/${_two(_now.month)}/${_two(_now.day)}',
            style: _ink(FontScale.micro, height: 1.3),
          ),
        ],
      ),
    ],
  );
}

/// اسمُ الكاشير — الضغطُ عليه يفتح «تحويل المستخدم».
Widget _switchUserChip({
  required String label,
  required VoidCallback onPressed,
}) {
  return Tooltip(
    message: tr('تحويل المستخدم'),
    child: InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: QsTokens.onFill.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            const Icon(
              PhosphorIconsBold.user,
              size: IconScale.small,
              color: QsTokens.onFill,
            ),
            const SizedBox(width: 6),
            Text(label, style: _ink(FontScale.bodySmall)),
            const SizedBox(width: 6),
            // إشارةُ أنّ الشريحة قابلةٌ للضغط بخلاف جاراتها.
            const Icon(
              PhosphorIconsBold.arrowsLeftRight,
              size: IconScale.micro,
              color: QsTokens.onFill,
            ),
          ],
        ),
      ),
    ),
  );
}
