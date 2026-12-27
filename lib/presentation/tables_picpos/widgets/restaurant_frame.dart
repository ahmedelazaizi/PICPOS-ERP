// إطارُ شاشتَي المطعم (وثيقة الشركة، القسمان 01 و12): الشريطُ العلوي، وصفُّ
// التنقّل، وشريطُ الحالة أسفلَ الصفحة. تتشاركه إدارةُ الطاولات وطلبُ الطاولة.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/config/brand.dart';
import '../../../core/design_system/spacing.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/navigation/screen_id.dart';
import '../../../core/utils/time_display.dart';
import '../../../data/providers/cashier_open_shift_provider.dart';
import '../../../data/providers/providers.dart';
import '../../../data/providers/screen_navigation_provider.dart';
import '../../assistant_picpos/assistant_state.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../widgets/notifications/notification_bell.dart';
import 'restaurant_status_bar.dart';
import 'restaurant_style.dart';

/// ما يُترَك في نهاية آخر صفٍّ من الأزرار كي لا يقع تحت زرّ المساعد العائم في
/// موضعه الافتراضيّ (نهايةُ الصفحة السفلى).
double assistantGapOf(WidgetRef ref) =>
    ref.watch(assistantAvailableProvider) ? 44 : 0;

enum RestaurantTab { floor, order }

class RestaurantFrame extends StatelessWidget {
  const RestaurantFrame({
    super.key,
    required this.tab,
    required this.onTab,
    required this.child,
    this.actions = const [],
    this.orderTabEnabled = true,
  });

  final RestaurantTab tab;

  /// التبويبُ الآخر؛ المختارُ لا يُنادى.
  final ValueChanged<RestaurantTab> onTab;
  final bool orderTabEnabled;
  final List<Widget> actions;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: context.restaurantPage,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const RestaurantTopBar(),
            _NavRow(
              tab: tab,
              onTab: onTab,
              orderTabEnabled: orderTabEnabled,
              actions: actions,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    Spacing.md, Spacing.sm, Spacing.md, Spacing.sm),
                child: child,
              ),
            ),
            const RestaurantStatusBar(),
          ],
        ),
      );
}

/// 01 — الشعارُ والفرعُ والورديّة، ثم المستخدمُ والساعةُ والمظهرُ والإشعارات.
class RestaurantTopBar extends ConsumerWidget {
  const RestaurantTopBar({super.key});

  static const double height = 48;
  static final _darkTheme = ThemeData(brightness: Brightness.dark);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).effectiveUser;
    final shiftOpen = ref.watch(cashierHasOpenShiftProvider).value;
    final branchId = ref.watch(activeBranchIdProvider).value;
    final branch = (ref.watch(allBranchesProvider).value ?? const [])
        .where((b) => b.id == branchId)
        .firstOrNull
        ?.name;
    final isDark = context.picposIsDark;

    return Container(
      height: height,
      color: RestaurantColors.navy,
      padding: const EdgeInsets.symmetric(horizontal: Spacing.md),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: RestaurantColors.onFill,
              borderRadius: BorderRadius.circular(Radii.md),
            ),
            child: Image.asset(
              Brand.logoAsset,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
          const SizedBox(width: Spacing.md),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('إدارة المطاعم'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: RestaurantColors.onFill,
                    fontSize: FontScale.body,
                    fontWeight: FontWeight.w800,
                    height: 1.3,
                  ),
                ),
                Text(
                  [
                    ?branch,
                    if (shiftOpen != null)
                      shiftOpen ? tr('وردية مفتوحة') : tr('لا وردية مفتوحة'),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: RestaurantColors.onNavyMuted,
                    fontSize: FontScale.micro,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          if (user != null)
            Flexible(
              child: Text(
                trData(user.displayName),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: RestaurantColors.onFill,
                  fontSize: FontScale.caption,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          const SizedBox(width: Spacing.md),
          const _Clock(),
          const SizedBox(width: Spacing.sm),
          IconButton(
            key: const Key('restaurant_theme_toggle'),
            tooltip: isDark ? tr('الوضع الفاتح') : tr('الوضع الداكن'),
            color: RestaurantColors.onFill,
            icon: Icon(
              isDark ? PhosphorIconsBold.sun : PhosphorIconsBold.moon,
              size: IconScale.action,
            ),
            onPressed: () => ref
                .read(themeModeProvider.notifier)
                .toggle(MediaQuery.platformBrightnessOf(context)),
          ),
          // الجرسُ يأخذ لونَ نصّ الثيم، والشريطُ كحليٌّ في الوضعين.
          Theme(
            data: _darkTheme,
            child: const NotificationBell(),
          ),
        ],
      ),
    );
  }
}

class _Clock extends StatefulWidget {
  const _Clock();

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  Timer? _timer;

  /// التابُ المستورُ وما تحت شاشةٍ مدفوعةٍ يبقيان مبنيَّين: لا مؤقّتَ لساعةٍ لا تُرى.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _timer?.cancel();
    _timer = TickerMode.of(context)
        ? Timer.periodic(const Duration(seconds: 10), (_) => setState(() {}))
        : null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
        formatClock(DateTime.now()),
        style: const TextStyle(
          color: RestaurantColors.onFill,
          fontSize: FontScale.body,
          fontWeight: FontWeight.w800,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      );
}

class _NavRow extends ConsumerWidget {
  const _NavRow({
    required this.tab,
    required this.onTab,
    required this.orderTabEnabled,
    required this.actions,
  });

  final RestaurantTab tab;
  final ValueChanged<RestaurantTab> onTab;
  final bool orderTabEnabled;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: Spacing.md),
        decoration: BoxDecoration(
          color: context.picposCard,
          border: Border(bottom: BorderSide(color: context.picposHairline)),
        ),
        child: Row(
          children: [
            _tab(context, RestaurantTab.floor, tr('إدارة الطاولات'), true),
            const SizedBox(width: Spacing.sm),
            _tab(context, RestaurantTab.order, tr('طلب الطاولة'),
                orderTabEnabled),
            const SizedBox(width: Spacing.sm),
            // تتمرّر ولا تُقصّ حين تضيق النافذة أو تُفتح لوحةُ المساعد.
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      // من طلبٍ مفتوحٍ يُرجَع إلى الطاولات أوّلاً، وهناك يُسأل
                      // عمّا لم يُحفظ.
                      if (tab == RestaurantTab.floor)
                        IconButton(
                          key: const Key('restaurant_home'),
                          tooltip: tr('الرئيسية'),
                          color: context.picposText,
                          icon: const Icon(PhosphorIconsBold.house,
                              size: IconScale.action),
                          onPressed: () => ref
                              .read(screenNavigationProvider.notifier)
                              .open(ScreenId.dashboard.navigationIndex),
                        ),
                      for (final action in actions) ...[
                        const SizedBox(width: Spacing.sm),
                        action,
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );

  Widget _tab(
      BuildContext context, RestaurantTab value, String label, bool enabled) {
    final selected = value == tab;
    return OutlinedButton(
      key: Key('restaurant_tab_${value.name}'),
      onPressed: selected ? () {} : (enabled ? () => onTab(value) : null),
      style: RestaurantButtons.outlined(
        context,
        height: 34,
        ink: selected ? context.restaurantBlueInk : null,
        fill: selected ? context.restaurantBlueFill : null,
      ),
      child: Text(label),
    );
  }
}
