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
          color: isSelected ? context.picposCard : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: IconScale.small,
              color: isSelected ? context.picposBrandInk : context.picposMuted,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: FontScale.caption,
                color:
                    isSelected ? context.picposBrandInk : context.picposMuted,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// تصنيفاتُ السجلّ بترتيب عرضها: (التسمية، المفتاح، الأيقونة).
  List<(String, String, IconData)> get _categories => [
    (tr('الأصناف'), 'items', PhosphorIconsBold.package),
    (tr('المبيعات'), 'sales', PhosphorIconsBold.shoppingCart),
    (tr('المشتريات'), 'purchases', PhosphorIconsBold.receipt),
    (tr('الخزينة'), 'treasury', PhosphorIconsBold.money),
    (tr('العملاء'), 'customers', PhosphorIconsBold.users),
    (tr('الموردين'), 'suppliers', PhosphorIconsBold.truck),
    (tr('البيع السريع'), 'pos', PhosphorIconsBold.storefront),
    (tr('نقطة بيع الطاولات'), 'table_pos', PhosphorIconsBold.table),
    (tr('العروض'), 'offers', PhosphorIconsBold.tag),
    (tr('المخزون'), 'inventory', PhosphorIconsBold.warehouse),
    (tr('الإعدادات'), 'settings', PhosphorIconsBold.gear),
    (tr('الجلسات'), 'auth', PhosphorIconsBold.userCircle),
    (tr('المستخدمين'), 'users', PhosphorIconsBold.usersThree),
    (tr('الطاولات'), 'tables', PhosphorIconsBold.table),
    (tr('التوصيل'), 'delivery', PhosphorIconsBold.moped),
    (tr('الطابعات'), 'printers', PhosphorIconsBold.printer),
    (tr('الموارد البشرية'), 'hr', PhosphorIconsBold.userPlus),
    (tr('الأدوار'), 'roles', PhosphorIconsBold.shieldCheck),
    (tr('تصميم الفواتير'), 'invoice_design', PhosphorIconsBold.fileText),
    (tr('الفروع'), 'branches', PhosphorIconsBold.buildings),
  ];

  void _selectCategory(String? category) {
    setState(() {
      selectedCategory = category;
      selectedAction = null;
      selectedSubAction = null;
    });
    loadLogs();
  }

  void _clearFilters() {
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
  }

  // Date Range (auto-reload on pick)
  List<Widget> _dateButtons() => [
    _buildDateButton(tr('من'), fromDate, (date) {
      setState(() => fromDate = date);
      loadLogs();
    }),
    _buildDateButton(tr('إلى'), toDate, (date) {
      setState(() => toDate = date);
      loadLogs();
    }),
  ];

  List<Widget> _subActionChips() => [
    if (selectedCategory != null &&
        subActionLabelsMap.containsKey(selectedCategory))
      for (final e in subActionLabelsMap[selectedCategory]!.entries)
        _buildSubActionChip(e.value, e.key),
  ];

  Widget _searchButton() => FilledButton.icon(
    onPressed: loadLogs,
    icon: const Icon(PhosphorIconsBold.magnifyingGlass, size: IconScale.small),
    label: Text(tr('بحث')),
  );

  Widget _clearButton() =>
      TextButton(onPressed: _clearFilters, child: Text(tr('مسح الفلاتر')));

  Widget _logCount() => Text(
    tr('عدد العمليات: {p0}', {'p0': logs.length}),
    style: TextStyle(
      fontSize: FontScale.bodySmall,
      fontWeight: FontWeight.w800,
      color: context.picposText,
    ),
  );

  /// عمودُ فلاتر B3: المدى والمستخدم والفرع ثابتةٌ مع التصنيفات في تمريرٍ
  /// واحد، والبحثُ والعددُ ثابتان أسفلَه.
  Widget buildFiltersSidebar() {
    return PicPosBox(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              // مجرى شريط التمرير فلا يركب على حواف الحقول.
              padding: const EdgeInsetsDirectional.only(end: 10),
              children: [
                for (final date in _dateButtons()) ...[
                  date,
                  const SizedBox(height: 8),
                ],
                buildUserFilter(expanded: true),
                const SizedBox(height: 8),
                buildBranchFilter(expanded: true),
                const SizedBox(height: 8),
                for (final (label, key, icon) in _categories) ...[
                  _categoryRow(label, key, icon),
                  if (selectedCategory == key)
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        14, 4, 0, 6),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: _subActionChips(),
                      ),
                    ),
                ],
              ],
            ),
          ),
          const Divider(height: 12),
          _logCount(),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: _searchButton()),
              const SizedBox(width: 6),
              _clearButton(),
            ],
          ),
        ],
      ),
    );
  }

  Widget _categoryRow(String label, String category, IconData icon) {
    final isSelected = selectedCategory == category;
    final ink = isSelected ? context.picposBrandInk : context.picposText;
    return Semantics(
      button: true,
      selected: isSelected,
      child: Material(
        color: isSelected ? context.picposSel2 : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _selectCategory(isSelected ? null : category),
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Icon(icon, size: IconScale.compact, color: ink),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: FontScale.compat125,
                      fontWeight:
                          isSelected ? FontWeight.w800 : FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// دون ٧٦٠ (نافذةٌ ضيّقة) يبقى شريطُ الرقاقات فوقَ السجلّ.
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
          ..._dateButtons(),
          buildUserFilter(),
          buildBranchFilter(),
          for (final (label, key, icon) in _categories)
            _buildCategoryChip(label, key, icon),
          ..._subActionChips(),
          _searchButton(),
          _clearButton(),
          _logCount(),
        ],
      ),
    );
  }

  Widget _buildCategoryChip(String label, String category, IconData icon) {
    return FilterChip(
      selected: selectedCategory == category,
      avatar: Icon(icon, size: IconScale.compact),
      label: Text(label),
      onSelected: (selected) => _selectCategory(selected ? category : null),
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
            Flexible(
              child: Text(
                tr('{label}: {p0}', {'label': label, 'p0': date != null ? '${date.day}/${date.month}/${date.year}' : tr('اختر')}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildUserFilter({bool expanded = false}) {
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
              isExpanded: expanded,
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

  Widget buildBranchFilter({bool expanded = false}) {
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
              isExpanded: expanded,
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
