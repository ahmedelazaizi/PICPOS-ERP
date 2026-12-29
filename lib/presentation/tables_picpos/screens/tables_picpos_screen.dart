import 'package:picpos_erp/core/i18n/tr.dart';
// شاشةُ إدارة الطاولات كما في تصميم الشركة (`tables_floor.jpg`): المناطقُ
// والفلاترُ والبطاقاتُ يميناً، وتفاصيلُ الطاولة المختارة وأفعالُها يساراً.
//
// ── لا نسخَ منطق ───────────────────────────────────────────────────────────
// كلُّ فعلٍ هنا يمرّ بـ`TableActionsRunner` (‏`screens/tables/table_operations
// .dart`). محرّكا أفعالٍ يتباعدان هما علّةُ هذا المستودع المعروفة، فلا ثانيَ هنا.
//
// ── لا استيرادَ `data/database` ───────────────────────────────────────────
// البياناتُ عبر `IRestaurantRepository` و`liveTableSessionsProvider`.
//
// ── ولا مجرًى يُنشَأ في `build` ─────────────────────────────────────────────
// مجاري drift في مزوّداتٍ يخبّئها Riverpod: إنشاؤها في `build` يفسخ الاشتراكَ
// ويعيده مع كلِّ نقرة (عطبُ شاشة المطبخ في 3970bde9).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/design_system/spacing.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/navigation/screen_id.dart';
import '../../../data/providers/providers.dart';
import '../../../data/providers/screen_navigation_provider.dart';
import '../../../data/providers/table_desk_providers.dart';
import '../../../data/providers/table_session_view_providers.dart';
import '../../../domain/models/table_actions.dart';
import '../../screens/tables/floor_plan_designer.dart';
import '../../screens/tables/providers/tables_state_provider.dart';
import '../../screens/tables_screen.dart' show TableActionsHost, TableActionsRunner;
import '../../widgets/permission_guard.dart';
import '../../widgets/table_host_status.dart';
import '../widgets/guest_requests_banner.dart';
import '../widgets/restaurant_frame.dart';
import '../widgets/restaurant_style.dart';
import '../widgets/table_floor_card.dart';
import '../widgets/table_session_panel.dart';
import '../widgets/table_status_filters.dart';
import '../widgets/tables_status_rail.dart' show countByStatus;
import 'package:picpos_erp/presentation/picpos_shell/picpos_surface.dart';
/// أقسامُ الطاولات — مجرًى واحدٌ للتطبيق كلِّه.
final _sectionsProvider = StreamProvider.autoDispose<List<TableSection>>((ref) {
  return ref.watch(restaurantRepositoryProvider).watchAllSections();
});

/// طاولاتُ قسمٍ واحد — مجرًى لكلِّ قسمٍ يُخبّئه Riverpod بمفتاحه.
final _tablesInSectionProvider = StreamProvider.autoDispose
    .family<List<RestaurantTable>, int>((ref, sectionId) {
  return ref
      .watch(restaurantRepositoryProvider)
      .watchTablesInSection(sectionId);
});

// ────────────────────────────────────────
// زرُّ «مصمّم القاعة»
//
// يفتح شاشةً مستقلّة: خريطةُ النادل للقراءة فقط (القرارُ ٦)، فلا تنزلق طاولةٌ
// تحتَ إصبعٍ يريد أن ينقرَها.
//
// والحراسةُ زرٌّ يُعطَّل فعلاً (`allowManagerOverride` مع `onGranted` صريح)
// لا `PopupMenuItem` ملفوفٌ بحارسٍ يبقى قابلاً للاختيار مهما لُفَّ نصُّه.
@visibleForTesting
Widget buildTablesOpenDesignerButton({required VoidCallback onOpen}) =>
    _manageButton(
      key: const Key('tables_open_designer'),
      label: tr('مصمم القاعة'),
      onPressed: onOpen,
    );

/// زرُّ إدارةٍ في صفّ التنقّل، محروسٌ بـ`tables_manage`.
Widget _manageButton({
  required Key key,
  required String label,
  required VoidCallback onPressed,
  bool primary = false,
}) =>
    PermissionGuard(
      permission: PermissionCodes.tablesManage,
      allowManagerOverride: true,
      actionName: label,
      onGranted: onPressed,
      child: Builder(
        builder: (context) => primary
            ? FilledButton(
                key: key,
                onPressed: onPressed,
                style: RestaurantButtons.filled(context, RestaurantColors.blue,
                    height: 34),
                child: Text(label),
              )
            : OutlinedButton(
                key: key,
                onPressed: onPressed,
                style: RestaurantButtons.outlined(context, height: 34),
                child: Text(label),
              ),
      ),
    );

/// شاشةُ الطاولات بهوية PicPos — تُختار في `app_main_screen_catalog.dart`.
class TablesPicposScreen extends StatelessWidget {
  const TablesPicposScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // المضيفُ فوق الجسم لا داخله: أزرارُ الرأس تحتاج المنفِّذَ نفسَه الذي
    // تحتاجه لوحةُ التفاصيل.
    return TableActionsHost(
      builder: (context, actions) => _TablesPicposBody(actions: actions),
    );
  }
}

class _TablesPicposBody extends ConsumerStatefulWidget {
  const _TablesPicposBody({required this.actions});

  final TableActionsRunner actions;

  @override
  ConsumerState<_TablesPicposBody> createState() => _TablesPicposBodyState();
}

class _TablesPicposBodyState extends ConsumerState<_TablesPicposBody> {
  /// الشبكةُ هي الأصلُ في التصميم؛ ومن اختار الخريطةَ يجدها في المرّة التالية.
  static const _mapPrefKey = 'tables_floor_map_view';

  /// القسمُ المعروض — `null` تعني «كل المناطق».
  int? _sectionId;
  bool _map = false;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreView());
  }

  /// المدّةُ على البطاقات تتقدّم ولو لم يتغيّر طلب، والشاشةُ ظاهرة.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _clock?.cancel();
    _clock = TickerMode.of(context)
        ? Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}))
        : null;
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _restoreView() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted && (prefs.getBool(_mapPrefKey) ?? false)) {
      setState(() => _map = true);
    }
  }

  Future<void> _toggleMap() async {
    setState(() => _map = !_map);
    await (await SharedPreferences.getInstance()).setBool(_mapPrefKey, _map);
  }

  @override
  Widget build(BuildContext context) {
    final uiState = ref.watch(tablesUIProvider);
    final sections =
        ref.watch(_sectionsProvider).asData?.value ?? const <TableSection>[];
    final sessions = ref.watch(liveTableSessionsProvider).value ?? const {};

    // قسمٌ حُذف يعود إلى «كل المناطق» بدل شاشةٍ فارغةٍ لا تفسّر فراغَها.
    final chosen =
        sections.any((s) => s.id == _sectionId) ? _sectionId : null;

    // الخريطةُ لوحةُ **قسمٍ واحد** بتصميمها (`FloorPlanDesigner.sectionId`)،
    // فـ«كل المناطق» خيارٌ لا تستطيع تنفيذَه: يُخفى من المنسدلة في وضع
    // الخريطة، ويقع النطاقُ على أوّل قسم — لا يُعرَض ثم يُتجاهَل صامتاً.
    final int? scopeId = _map
        ? (chosen ?? (sections.isEmpty ? null : sections.first.id))
        : chosen;

    // الحجزُ يبدأ وينتهي بالساعة لا بكتابة: تعيد [_clock] الحسابَ كلَّ نصف دقيقة.
    final bookings = watchTableBookings(ref);
    final now = ref.watch(tableBookingClockProvider)();
    List<RestaurantTable> shownAs(List<RestaurantTable> saved) =>
        withBookedStatus(saved, bookings, now);
    final tables = shownAs([
      if (scopeId != null)
        ...?ref.watch(_tablesInSectionProvider(scopeId)).asData?.value
      else
        for (final section in sections)
          ...?ref.watch(_tablesInSectionProvider(section.id)).asData?.value,
    ]);

    final selected = tables
        .where((t) => t.id == uiState.selectedTableId)
        .firstOrNull;
    final names = {for (final s in sections) s.id: s.name};

    return Directionality(
      textDirection: uiLocaleCode == 'en' ? TextDirection.ltr : TextDirection.rtl,
      child: RestaurantFrame(
        tab: RestaurantTab.floor,
        orderTabEnabled: selected != null && _orderActionOf(selected) != null,
        onTab: (_) =>
            widget.actions.run(selected!, _orderActionOf(selected)!),
        actions: [
          _manageButton(
            key: const Key('tables_manage_sections'),
            label: tr('إدارة الأقسام'),
            onPressed: widget.actions.manageSections,
          ),
          buildTablesOpenDesignerButton(
            onOpen: () => ref
                .read(screenNavigationProvider.notifier)
                .open(ScreenId.floorPlanDesigner.navigationIndex),
          ),
          _manageButton(
            key: const Key('tables_add_table'),
            label: tr('+ إضافة طاولة'),
            primary: true,
            onPressed: () => widget.actions.addTable(sectionId: scopeId),
          ),
        ],
        // شريطُ طلبات الضيوف فوق الأقسام لا داخلَها: الطلبُ قد يصل من طاولةٍ في
        // قسمٍ غيرِ المعروض الآن.
        child: TableHostWatch(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const GuestRequestsBanner(),
              Expanded(
                child: sections.isEmpty
                    ? _buildNoSections()
                    : LayoutBuilder(
                        builder: (context, box) {
                          final compact = box.maxHeight < 600;
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _floor(uiState.statusFilter, tables,
                                    sections, scopeId, sessions, names,
                                    selectedId: selected?.id,
                                    shownAs: shownAs,
                                    compact: compact),
                              ),
                              const SizedBox(width: Spacing.md),
                              SizedBox(
                                width: box.maxWidth >= 1300
                                    ? 372
                                    : box.maxWidth >= 1000
                                        ? 344
                                        : 316,
                                child: TableSessionPanel(
                                  table: selected,
                                  session: selected == null
                                      ? null
                                      : shownSessionOf(selected, sessions),
                                  sectionName: names[selected?.sectionId],
                                  bookings: bookings[selected?.id] ?? const [],
                                  actions: widget.actions,
                                  compact: compact,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// ما يفتح شاشةَ الطلب لهذه الطاولة: طلبُها القائم، أو بدءُ جلسة.
  static TableAction? _orderActionOf(RestaurantTable table) {
    final allowed = actionsForStatus(table.status);
    for (final action in const [TableAction.addItems, TableAction.open]) {
      if (allowed.contains(action)) return action;
    }
    return null;
  }

  Widget _floor(
    String filter,
    List<RestaurantTable> tables,
    List<TableSection> sections,
    int? scopeId,
    Map<int, TableSessionSnapshot> sessions,
    Map<int, String> names, {
    required int? selectedId,
    required List<RestaurantTable> Function(List<RestaurantTable>) shownAs,
    required bool compact,
  }) {
    final status = filter == 'all' ? null : filter;
    final shown = [
      for (final t in tables)
        if (status == null || t.status == status) t,
    ];
    return RestaurantCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _floorHeader(sections, scopeId, compact: compact),
          Divider(height: 1, color: context.picposHairline),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TableStatusFilters(
              counts: countByStatus([for (final t in tables) t.status]),
              selected: status,
              compact: compact,
              onSelect: (s) => ref
                  .read(tablesUIProvider.notifier)
                  .setStatusFilter(s ?? 'all'),
            ),
          ),
          Expanded(
            child: _map && scopeId != null
                ? Padding(
                    padding: const EdgeInsets.all(Spacing.sm),
                    child: FloorPlanDesigner(
                      // مفتاحٌ بالقسم: تبديلُ القسم يبني حالةً جديدةً بمجراها.
                      key: ValueKey(scopeId),
                      sectionId: scopeId,
                      // 🔴 **القرارُ ٦: خريطةُ النادل للقراءة فقط.**
                      isEditMode: false,
                      statusFilter: status,
                      shownAs: shownAs,
                      onTap: _tapTable,
                    ),
                  )
                : shown.isEmpty
                    ? Center(
                        child: Text(
                          tr('لا توجد طاولاتٌ في هذا النطاق'),
                          style: TextStyle(color: context.picposMuted),
                        ),
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 270,
                          mainAxisExtent: TableFloorCard.height,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                        ),
                        itemCount: shown.length,
                        itemBuilder: (_, i) => TableFloorCard(
                          key: ValueKey('table_floor_card_${shown[i].id}'),
                          table: shown[i],
                          session: shownSessionOf(shown[i], sessions),
                          sectionName: names[shown[i].sectionId],
                          selected: shown[i].id == selectedId,
                          onTap: () => _tapTable(shown[i]),
                        ),
                      ),
          ),
          if (!compact) ...[
            Divider(height: 1, color: context.picposHairline),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                tr('{p0} طاولة معروضة · الإطار الأزرق يحدد الطاولة المختارة. انقرها ثانية لفتحها.',
                    {'p0': shown.length}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: FontScale.micro, color: context.picposMuted),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _floorHeader(List<TableSection> sections, int? scopeId,
          {required bool compact}) =>
      Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: compact ? 4 : 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('إدارة الطاولات'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: FontScale.title,
                      fontWeight: FontWeight.w800,
                      color: context.picposText,
                      height: 1.3,
                    ),
                  ),
                  if (!compact)
                    Text(
                      tr('متابعة إشغال الصالات والطلبات المفتوحة'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: FontScale.caption,
                          color: context.picposMuted),
                    ),
                ],
              ),
            ),
            OutlinedButton.icon(
              key: const Key('tables_toggle_map'),
              onPressed: _toggleMap,
              style: RestaurantButtons.outlined(context, height: 34),
              icon: Icon(
                _map ? PhosphorIconsBold.gridFour : PhosphorIconsBold.mapTrifold,
                size: IconScale.small,
              ),
              label: Text(_map ? tr('عرض الشبكة') : tr('عرض الخريطة')),
            ),
            const SizedBox(width: Spacing.sm),
            PopupMenuButton<int>(
              key: const Key('tables_section_menu'),
              tooltip: tr('المنطقة'),
              initialValue: scopeId ?? -1,
              onSelected: (id) =>
                  setState(() => _sectionId = id == -1 ? null : id),
              itemBuilder: (_) => [
                if (!_map)
                  PopupMenuItem(value: -1, child: Text(tr('كل المناطق'))),
                for (final s in sections)
                  PopupMenuItem(value: s.id, child: Text(s.name)),
              ],
              child: Container(
                height: 34,
                constraints: const BoxConstraints(maxWidth: 180),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.picposHairline),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        sections
                                .where((s) => s.id == scopeId)
                                .firstOrNull
                                ?.name ??
                            tr('كل المناطق'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: FontScale.bodySmall,
                          fontWeight: FontWeight.w700,
                          color: context.picposText,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(PhosphorIconsBold.caretDown,
                        size: IconScale.micro, color: context.picposText),
                  ],
                ),
              ),
            ),
          ],
        ),
      );

  /// النقرةُ تختار الطاولةَ وتعرض تفاصيلَها؛ ونقرُ المختارة يفتحها: طلبُها، أو
  /// بدءُ جلسةٍ عليها.
  void _tapTable(RestaurantTable table) {
    if (ref.read(tablesUIProvider).selectedTableId == table.id) {
      unawaited(widget.actions.openOrder(table));
      return;
    }
    ref.read(tablesUIProvider.notifier).selectTable(table.id);
  }

  Widget _buildNoSections() {
    return RestaurantCard(
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              PhosphorIconsBold.mapPin,
              size: IconSizes.xxl,
              color: context.picposMuted,
            ),
            const SizedBox(height: Spacing.md),
            Text(
              tr('لا توجد أقسام — أضف قسماً قبل الطاولات'),
              style: TextStyle(color: context.picposMuted),
            ),
            const SizedBox(height: Spacing.md),
            PermissionGuard(
              permission: PermissionCodes.tablesManage,
              allowManagerOverride: true,
              actionName: tr('إدارة أقسام الطاولات'),
              onGranted: widget.actions.manageSections,
              child: ElevatedButton.icon(
                onPressed: widget.actions.manageSections,
                icon: const Icon(PhosphorIconsBold.plus, size: IconScale.action),
                label: Text(tr('إدارة الأقسام')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
