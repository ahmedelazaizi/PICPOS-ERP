part of 'activity_log_picpos_screen.dart';

// ═══════════════════════════════════════════════════════════════════════════
// ACTIVITY LOG (PicPos fork) — Filters, Chips, User Filter, Date Buttons
//
// Copied verbatim from `lib/presentation/screens/activity_log/activity_log_filters.dart`
// (`_ActivityLogFiltersMixin`). Only the `part of` target, the mixin name,
// and the `ConsumerState<...>` type parameter changed — see the copy-trap
// note in `activity_log_picpos_screen.dart`. Any LOGICAL bug fix belongs in
// the UralCash source FIRST, then gets patched here — never the other way
// around. Never copy from D:\URAL-ERP.
// ═══════════════════════════════════════════════════════════════════════════

mixin _ActivityLogFiltersPicposMixin on ConsumerState<ActivityLogPicposScreen> {
  // Abstract — provided by the shell
  DateTime? get fromDate;
  DateTime? get toDate;
  int? get selectedUserId;
  String? get selectedCategory;
  String? get selectedSubAction;
  String? get selectedAction;
  int? get selectedBranchId;
  Map<int, Set<int>> get branchUserMapping;
  set fromDate(DateTime? val);
  set toDate(DateTime? val);
  set selectedUserId(int? val);
  set selectedCategory(String? val);
  set selectedSubAction(String? val);
  set selectedAction(String? val);
  set selectedBranchId(int? val);
  void loadLogs();
  List<ActivityLog> get logs;
  Map<String, String> get actionLabels;
  Map<String, String> get entityLabels;
  Map<String, Map<String, String>> get subActionLabelsMap;
  Map<String, List<String>> get categoryActionsMap;

  Widget buildViewToggleButton({
    required IconData icon,
    required bool isSelected,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: IconScale.small,
              color: isSelected
                  ? AppColors.primary
                  : Colors.white.withValues(alpha: 0.7),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: FontScale.caption,
                color: isSelected
                    ? AppColors.primary
                    : Colors.white.withValues(alpha: 0.7),
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildFiltersBar() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          // Date Range (auto-reload on pick)
          _buildDateButton(tr('من'), fromDate, (date) {
            setState(() => fromDate = date);
            loadLogs();
          }),
          _buildDateButton(tr('إلى'), toDate, (date) {
            setState(() => toDate = date);
            loadLogs();
          }),

          // User filter dropdown
          buildUserFilter(),

          // Branch filter dropdown
          buildBranchFilter(),

          // Quick Category Chips
          const SizedBox(width: 8),
          _buildCategoryChip(tr('الأصناف'), 'items', PhosphorIconsBold.package),
          _buildCategoryChip(
            tr('المبيعات'),
            'sales',
            PhosphorIconsBold.shoppingCart,
          ),
          _buildCategoryChip(
            tr('المشتريات'),
            'purchases',
            PhosphorIconsBold.receipt,
          ),
          _buildCategoryChip(tr('الخزينة'), 'treasury', PhosphorIconsBold.money),
          _buildCategoryChip(tr('العملاء'), 'customers', PhosphorIconsBold.users),
          _buildCategoryChip(tr('الموردين'), 'suppliers', PhosphorIconsBold.truck),
          _buildCategoryChip(tr('البيع السريع'), 'pos', PhosphorIconsBold.storefront),
          _buildCategoryChip(tr('نقطة بيع الطاولات'), 'table_pos', PhosphorIconsBold.table),
          _buildCategoryChip(tr('العروض'), 'offers', PhosphorIconsBold.tag),
          _buildCategoryChip(
            tr('المخزون'),
            'inventory',
            PhosphorIconsBold.warehouse,
          ),
          _buildCategoryChip(tr('الإعدادات'), 'settings', PhosphorIconsBold.gear),
          _buildCategoryChip(tr('الجلسات'), 'auth', PhosphorIconsBold.userCircle),
          _buildCategoryChip(
            tr('المستخدمين'),
            'users',
            PhosphorIconsBold.usersThree,
          ),
          _buildCategoryChip(tr('الطاولات'), 'tables', PhosphorIconsBold.table),
          _buildCategoryChip(tr('التوصيل'), 'delivery', PhosphorIconsBold.moped),
          _buildCategoryChip(tr('الطابعات'), 'printers', PhosphorIconsBold.printer),
          _buildCategoryChip(
            tr('الموارد البشرية'),
            'hr',
            PhosphorIconsBold.userPlus,
          ),
          _buildCategoryChip(tr('الأدوار'), 'roles', PhosphorIconsBold.shieldCheck),
          _buildCategoryChip(
            tr('تصميم الفواتير'),
            'invoice_design',
            PhosphorIconsBold.fileText,
          ),
          _buildCategoryChip(tr('الفروع'), 'branches', PhosphorIconsBold.buildings),

          // Sub-filter chips (appear when category is selected)
          if (selectedCategory != null &&
              subActionLabelsMap.containsKey(selectedCategory)) ...[
            const SizedBox(width: 4),
            Container(
              width: 1,
              height: 24,
              color: Theme.of(context).dividerColor,
            ),
            const SizedBox(width: 4),
            ...subActionLabelsMap[selectedCategory]!.entries.map(
              (e) => _buildSubActionChip(e.value, e.key),
            ),
          ],

          // Search Button
          ElevatedButton.icon(
            onPressed: loadLogs,
            icon: const Icon(PhosphorIconsBold.magnifyingGlass, size: IconScale.small),
            label:  Text(tr('بحث')),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
          ),

          // Clear Filters
          TextButton(
            onPressed: () {
              setState(() {
                fromDate = DateTime.now().subtract(const Duration(days: 7));
                toDate = DateTime.now();
                selectedUserId = null;
                selectedAction = null;
                selectedCategory = null;
                selectedSubAction = null;
                selectedBranchId = null;
              });
              loadLogs();
            },
            child:  Text(tr('مسح الفلاتر')),
          ),

          // Log Count
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.info.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              tr('عدد العمليات: {p0}', {'p0': logs.length}),
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.info,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryChip(String label, String category, IconData icon) {
    final isSelected = selectedCategory == category;
    return FilterChip(
      selected: isSelected,
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: IconScale.compact,
            color: isSelected ? Colors.white : AppColors.primary,
          ),
          const SizedBox(width: 4),
          Text(label),
        ],
      ),
      selectedColor: AppColors.primary,
      checkmarkColor: Colors.white,
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : AppColors.primary,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
      ),
      onSelected: (selected) {
        setState(() {
          selectedCategory = selected ? category : null;
          selectedAction = null;
          selectedSubAction = null;
        });
        loadLogs();
      },
    );
  }

  Widget _buildSubActionChip(String label, String actionKey) {
    final isSelected = selectedSubAction == actionKey;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 4),
      child: ChoiceChip(
        selected: isSelected,
        label: Text(label, style: const TextStyle(fontSize: FontScale.caption)),
        selectedColor: AppColors.info,
        checkmarkColor: Colors.white,
        labelStyle: TextStyle(
          color: isSelected ? Colors.white : AppColors.info,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
        onSelected: (selected) {
          setState(() {
            selectedSubAction = selected ? actionKey : null;
          });
          loadLogs();
        },
      ),
    );
  }

  Widget _buildDateButton(
    String label,
    DateTime? date,
    Function(DateTime) onSelect,
  ) {
    return InkWell(
      onTap: () async {
        final selected = await showDatePicker(
          context: context,
          initialDate: date ?? DateTime.now(),
          firstDate: DateTime(2020),
          // تاريخُ المساعد قد يزيد على غدٍ («لشهر مارس» وهو في منتصفه).
          lastDate: (date != null && date.isAfter(DateTime.now().add(const Duration(days: 1))))
              ? date
              : DateTime.now().add(const Duration(days: 1)),
        );
        if (selected != null) onSelect(selected);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          border: Border.all(color: context.picposMuted),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              PhosphorIconsBold.calendar,
              size: IconScale.small,
              color: context.picposMuted,
            ),
            const SizedBox(width: 8),
            Text(
              tr('{label}: {p0}', {'label': label, 'p0': date != null ? '${date.day}/${date.month}/${date.year}' : tr('اختر')}),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildUserFilter() {
    final usersAsync = ref.watch(allUsersProvider);
    return usersAsync.when(
      data: (users) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border.all(color: context.picposMuted),
            borderRadius: BorderRadius.circular(8),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int?>(
              value: selectedUserId,
              hint:  Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    PhosphorIconsBold.user,
                    size: IconScale.small,
                    color: context.picposMuted,
                  ),
                  const SizedBox(width: 8),
                  Text(tr('كل المستخدمين')),
                ],
              ),
              items: [
                 DropdownMenuItem<int?>(
                  value: null,
                  child: Text(tr('كل المستخدمين')),
                ),
                ...users.map(
                  (u) => DropdownMenuItem<int?>(
                    value: u.user.id,
                    child: Text(u.user.displayName),
                  ),
                ),
              ],
              onChanged: (value) {
                setState(() => selectedUserId = value);
                loadLogs();
              },
            ),
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
    );
  }

  Widget buildBranchFilter() {
    final branchesAsync = ref.watch(allBranchesProvider);
    return branchesAsync.when(
      data: (branches) {
        if (branches.isEmpty) return const SizedBox.shrink();
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border.all(color: context.picposMuted),
            borderRadius: BorderRadius.circular(8),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int?>(
              value: selectedBranchId,
              hint:  Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    PhosphorIconsBold.buildings,
                    size: IconScale.small,
                    color: context.picposMuted,
                  ),
                  const SizedBox(width: 8),
                  Text(tr('كل الفروع')),
                ],
              ),
              items: [
                 DropdownMenuItem<int?>(
                  value: null,
                  child: Text(tr('كل الفروع')),
                ),
                ...branches.map(
                  (b) => DropdownMenuItem<int?>(
                    value: b.id,
                    child: Text(b.name),
                  ),
                ),
              ],
              onChanged: (value) {
                setState(() => selectedBranchId = value);
                loadLogs();
              },
            ),
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
    );
  }
}
