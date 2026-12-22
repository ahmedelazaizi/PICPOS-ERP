part of 'app_shell.dart';

// ═══════════════════════════════════════════════════════════════════════════
// ENHANCED NAVIGATION ITEM — Sidebar item with glow effects
// ═══════════════════════════════════════════════════════════════════════════

/// Enhanced Sidebar Navigation Item with glow effects
class _EnhancedNavItem extends StatefulWidget {
  final NavItemDef item;
  final bool isExpanded;
  final bool isSelected;
  final VoidCallback onTap;

  const _EnhancedNavItem({
    required this.item,
    required this.isExpanded,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_EnhancedNavItem> createState() => _EnhancedNavItemState();
}

class _EnhancedNavItemState extends State<_EnhancedNavItem> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: widget.isExpanded ? 8 : 6,
        vertical: 2,
      ),
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: EdgeInsets.symmetric(
              horizontal: widget.isExpanded ? 12 : 0,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              gradient: widget.isSelected
                  ? LinearGradient(
                      colors: [
                        AppColors.primary.withValues(alpha: 0.25),
                        AppColors.primary.withValues(alpha: 0.1),
                      ],
                    )
                  : _isHovered
                  ? LinearGradient(
                      colors: [
                        Colors.white.withValues(alpha: 0.08),
                        Colors.white.withValues(alpha: 0.03),
                      ],
                    )
                  : null,
              borderRadius: BorderRadius.circular(10),
              border: widget.isSelected
                  ? Border.all(
                      color: AppColors.primary.withValues(alpha: 0.5),
                      width: 1.5,
                    )
                  : null,
              boxShadow: widget.isSelected
                  ? [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.3),
                        blurRadius: 8,
                        spreadRadius: 1,
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisAlignment: widget.isExpanded
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.center,
              children: [
                // Icon with glow effect when selected
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.all(2),
                  decoration: widget.isSelected
                      ? BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.primary.withValues(alpha: 0.5),
                              blurRadius: 8,
                              spreadRadius: 2,
                            ),
                          ],
                        )
                      : null,
                  child: Icon(
                    widget.item.icon,
                    color: widget.isSelected
                        ? AppColors.primary
                        : _isHovered
                        ? Colors.white
                        : context.picposMuted,
                    size: widget.isSelected ? 20 : 18,
                  ),
                ),
                if (widget.isExpanded) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      style: TextStyle(
                        color: widget.isSelected
                            ? AppColors.primary
                            : _isHovered
                            ? Colors.white
                            : Colors.white70,
                        fontSize: widget.isSelected ? 13 : 12,
                        fontWeight: widget.isSelected
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                      child: ValueListenableBuilder<Locale>(
                         valueListenable: I18nCatalog.localeNotifier,
                         builder: (context, locale, child) => Text(tr(widget.item.label)),
                       ),
                    ),
                  ),
                  // Active indicator
                  if (widget.isSelected)
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.primary.withValues(alpha: 0.6),
                            blurRadius: 6,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// COLLAPSIBLE NAVIGATION GROUPS — Professional accordion sidebar
// ═══════════════════════════════════════════════════════════════════════════

/// Group metadata for sidebar sections
typedef _GroupMeta = NavGroupDef;

/// ⚠️ **مشتقَّةٌ من [kNavGroupDefs] لا مكتوبةٌ هنا.** كانت خريطةً يدويّةً
/// موازيةً لمفاتيح `group` في `kAllNavItemDefs`، ومصدران يفترقان: مدخلٌ
/// يُنقَل إلى مجموعةٍ غيرِ مذكورةٍ هنا يسقط على البديل الصامت أسفله فيظهر
/// تحت رأسٍ بالمفتاح الإنجليزيّ الخام — بلا خطأٍ ولا تحذير.
final _groupMeta = <String, _GroupMeta>{
  for (final g in kNavGroupDefs) g.key: g,
};

class _CollapsibleNavGroups extends StatefulWidget {
  final List<String> groupOrder;
  final Map<String, List<NavItemDef>> groups;
  final String? activeGroup;
  final int currentIndex;
  final void Function(NavItemDef) onItemTap;

  /// محتوىً إضافيٌّ يُلحَق **بمدخلٍ** بعينه، تحته مباشرةً.
  ///
  /// ⚠️ وليس مدخلَ تنقّلٍ: فئاتُ التقارير ليست شاشاتٍ ولا `ScreenId` لها،
  /// فإقحامُها في `kAllNavItemDefs` كان يقتضي فهارسَ وهميّةً وصلاحيّاتٍ
  /// وخرائطَ لا وجهةَ لها.
  ///
  /// ⚠️ **وكان مرتبطاً بالمجموعة لا بالمدخل** — فوقعت الفئاتُ في ذيل
  /// «التقارير» بعد «اعداد وتصميم التقارير»، لا تحت «التقارير» نفسها.
  /// وهي أربعةُ مداخلَ فوقها، فبدت الفئاتُ قائمةً سابحةً لا تبعيّةَ لشيء —
  /// وهو نصُّ بلاغ المالك: «ليس تحتها».
  final Widget? Function(NavItemDef item)? itemExtraBuilder;

  const _CollapsibleNavGroups({
    super.key,
    required this.groupOrder,
    required this.groups,
    required this.activeGroup,
    required this.currentIndex,
    required this.onItemTap,
    this.itemExtraBuilder,
  });

  @override
  State<_CollapsibleNavGroups> createState() => _CollapsibleNavGroupsState();
}

class _CollapsibleNavGroupsState extends State<_CollapsibleNavGroups> {
  String? _expandedGroup;

  @override
  void initState() {
    super.initState();
    _expandedGroup = widget.activeGroup;
  }

  @override
  void didUpdateWidget(covariant _CollapsibleNavGroups oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Auto-expand the group containing the active screen
    if (widget.activeGroup != oldWidget.activeGroup && widget.activeGroup != null) {
      setState(() => _expandedGroup = widget.activeGroup);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 4),
      children: widget.groupOrder.map((groupKey) {
        final items = widget.groups[groupKey]!;
        // البديلُ الصامت: رأسٌ بالمفتاح الإنجليزيّ الخام. لا يُبلَغ ما دام
        // `sidebar_owner_layout_test` يشترط تعريفاً لكلّ مفتاحٍ مستعمَل.
        final meta = _groupMeta[groupKey] ??
            _GroupMeta(groupKey, groupKey, PhosphorIconsBold.folder);
        final isExpanded = _expandedGroup == groupKey;
        final hasActiveItem = items.any((i) => i.index == widget.currentIndex);

        // Single item groups (like "home") — render directly
        if (items.length == 1 && groupKey == 'home') {
          final item = items.first;
          final isSelected = widget.currentIndex == item.index;
          return _buildDirectItem(item, isSelected);
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Group Header
            InkWell(
              onTap: () {
                setState(() {
                  _expandedGroup = isExpanded ? null : groupKey;
                });
              },
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: hasActiveItem
                      ? Colors.white.withValues(alpha: 0.1)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      meta.icon,
                      color: hasActiveItem
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.5),
                      size: IconScale.small,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr(meta.label),
                        style: TextStyle(
                          color: hasActiveItem
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.55),
                          fontSize: FontScale.micro,
                          fontWeight: hasActiveItem ? FontWeight.w700 : FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                    AnimatedRotation(
                      turns: isExpanded ? 0.25 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(
                        PhosphorIconsBold.caretLeft,
                        color: Colors.white.withValues(alpha: 0.35),
                        size: IconScale.micro,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Group Items (animated)
            AnimatedCrossFade(
              firstChild: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // إضافةٌ خاصّةٌ بمدخلٍ — فئاتُ التقارير تحت «التقارير».
                  for (final item in items) ...[
                    _buildGroupItem(item, widget.currentIndex == item.index),
                    ?widget.itemExtraBuilder?.call(item),
                  ],
                ],
              ),
              secondChild: const SizedBox.shrink(),
              crossFadeState: isExpanded
                  ? CrossFadeState.showFirst
                  : CrossFadeState.showSecond,
              duration: const Duration(milliseconds: 200),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildDirectItem(NavItemDef item, bool isSelected) {
    return InkWell(
      onTap: () => widget.onItemTap(item),
      child: Container(
        height: 40,
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primary.withValues(alpha: 0.3)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(item.icon, color: isSelected ? Colors.white : Colors.white.withValues(alpha: 0.6), size: IconScale.action),
            const SizedBox(width: 10),
            ValueListenableBuilder<Locale>(
              valueListenable: I18nCatalog.localeNotifier,
              builder: (context, locale, child) => Text(
                tr(item.label),
                style: TextStyle(
                  color: isSelected ? Colors.white : Colors.white.withValues(alpha: 0.7),
                  fontSize: FontScale.bodySmall,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGroupItem(NavItemDef item, bool isSelected) {
    return InkWell(
      onTap: () => widget.onItemTap(item),
      child: Container(
        height: 34,
        margin: const EdgeInsetsDirectional.only(start: 22, end: 6, top: 1, bottom: 1),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primary.withValues(alpha: 0.3)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: isSelected
              ? Border.all(color: AppColors.primary.withValues(alpha: 0.4), width: 0.5)
              : null,
        ),
        child: Row(
          children: [
            Icon(
              item.icon,
              color: isSelected ? Colors.white : Colors.white.withValues(alpha: 0.55),
              size: 15,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ValueListenableBuilder<Locale>(
                valueListenable: I18nCatalog.localeNotifier,
                builder: (context, locale, child) => Text(
                  tr(item.label),
                  style: TextStyle(
                    color: isSelected ? Colors.white : Colors.white.withValues(alpha: 0.65),
                    fontSize: FontScale.caption,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (isSelected)
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.6),
                      blurRadius: 4,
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

