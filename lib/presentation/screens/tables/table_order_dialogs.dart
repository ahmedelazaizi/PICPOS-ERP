part of '../tables_screen.dart';

// ═══════════════════════════════════════════════════════════════════════════
// TABLE ORDER DIALOGS — Open, View Order, Close, Merge, Kitchen Print
// ═══════════════════════════════════════════════════════════════════════════

/// فحص صريح قبل طباعة أمر شغل/مطبخ لطاولة — نفس الكود اللي بيحمي
/// `_printKitchenOrdersForInvoice` في `pos_main_operations.dart`، مكرَّر هنا
/// لأنهم مكتبتين مختلفتين (`part of` جذور مختلفة، مفيش نقطة مشتركة موجودة).
@visibleForTesting
bool canPrintPosWorkOrder(List<String> permissions) {
  final isAdmin =
      permissions.contains('system_admin') || permissions.contains('*');
  return isAdmin || permissions.contains(PermissionCodes.posWorkOrder);
}

/// نسخة أعلى مستوى بتقرا الصلاحيات من `ref` وتعرض توست الرفض — سطر واحد في
/// نقطة الاستدعاء (زي `pos_main_operations.dart`).
@visibleForTesting
Future<bool> ensurePosWorkOrderPermission(
  WidgetRef ref,
  BuildContext context,
) async {
  final permissions =
      ref.read(currentUserPermissionsProvider).asData?.value ??
          const <String>[];
  if (canPrintPosWorkOrder(permissions)) return true;
  if (context.mounted) {
    AppToast.show(context, tr('ليس لديك صلاحية طباعة أوامر الشغل'),
        type: ToastType.error);
  }
  return false;
}

/// ⚠️ القيدُ معمَّمٌ على `T` لا مثبَّتٌ على `TablesScreen`: مضيفُ الأفعال
/// [TableActionsHost] يركّب هذه المخاليطَ نفسَها كي تُنادى من شاشةٍ ثانيةٍ
/// بلا نسخِ منطق. ولا سطرَ هنا يمسّ `widget` أصلاً (مقيسٌ: صفرُ مطابقاتٍ
/// لـ`widget.` في الملفّات الثلاثة)، فالتعميمُ لا يغيّر سلوكاً — يفتح الباب
/// فقط. و`T` يُستنتَج من صنف الحالة عند التركيب فلا تُكتب في أيِّ مستدعٍ.
///
/// ولا يصلح `on ConsumerState<ConsumerStatefulWidget>` مكانَه: صنفٌ لا يقدر
/// أن يحقّق `ConsumerState<TablesScreen>` و`ConsumerState<ConsumerStatefulWidget>`
/// معاً (`conflicting_generic_interfaces`) — جُرّب فسقط.
mixin _TableOrderDialogsMixin<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  bool _openingTable = false;
  bool _closingTable = false;
  bool _mergingTables = false;

  // Abstract — provided by main State class
  Future<TableOrder?> _getOpenOrder(
    IRestaurantRepository restaurantRepo,
    int tableId,
  );
  Future<void> Function(BuildContext) _printBillOf(RestaurantTable table);

  // ignore: unused_element
  void _confirmOpenTable(
    IRestaurantRepository restaurantRepo,
    RestaurantTable table,
  ) async {
    final hrRepo = ref.read(hrRepositoryProvider);
    // محصورٌ بفروع المستخدم — وإلا ظهر موظفو الشركة كلُّها في منسدلة «مَن
    // يفتح الطاولة»، فيُسنَد الطلبُ لموظفِ فرعٍ آخر.
    //
    // ⚠️ و`// ignore: unused_element` فوق هذه الدالة **مضلّل**: التصريحُ في
    // `table_operations.dart` إعلانٌ مجرَّدٌ في mixin، والتنفيذُ هنا يُنادى
    // فعلاً من `table_operations.dart:226` عند التركيب.
    final scope = await ref.read(branchScopeProvider.future);
    final employeesList = await hrRepo.getAllEmployees(
      allowedBranchIds: scope.hasFullAccess ? null : scope.allowedBranchIds,
    );
    int? selectedEmployeeId =
        employeesList.isNotEmpty ? employeesList.first.id : null;
    // عددُ الأشخاص عمودٌ على الطلب منذ v154، وهو مقامُ «التقسيم بالتساوي».
    // كان لا يُسأل عنه فيبقى ١ دائماً، فتفتح شاشةُ التقسيم على خطأ «التقسيم
    // يحتاج دافعَين على الأقل». المبدئيُّ سعةُ الطاولة كما في نافذة الحجز.
    int guestCount = table.capacity > 0 ? table.capacity : 1;
    if (!mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: Row(
                children: [
                  const Icon(
                    PhosphorIconsBold.circlesThree,
                    color: AppColors.info,
                  ),
                  const SizedBox(width: 8),
                  Text(tr('فتح {p0}', {'p0': table.name})),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(table.status == TableStatus.paid
                      ? tr('حسابُ هذه الطاولة سُدِّد. سيُغلَق طلبُها المدفوع ويُفتح طلبٌ جديدٌ بفاتورةٍ ثانية.')
                      : tr('هل تريد فتح طلب جديد لهذه الطاولة؟')),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                       Text(tr('عدد الأشخاص: ')),
                      IconButton(
                        onPressed: guestCount > 1
                            ? () => setState(() => guestCount--)
                            : null,
                        icon: const Icon(PhosphorIconsBold.minus),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: context.picposField,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '$guestCount',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: FontScale.section,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => setState(() => guestCount++),
                        icon: const Icon(PhosphorIconsBold.plus),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (employeesList.isNotEmpty)
                    Autocomplete<Employee>(
                      optionsBuilder: (textValue) {
                        if (textValue.text.isEmpty) return employeesList;
                        return employeesList.where(
                          (e) =>
                              e.name.toLowerCase().contains(
                                textValue.text.toLowerCase(),
                              ) ||
                              (e.phone?.contains(textValue.text) ?? false),
                        );
                      },
                      displayStringForOption: (e) =>
                          tr('{p0}{p1}', {'p0': e.name, 'p1': e.role == 'waiter' ? tr(' (نادل)') : ''}),
                      initialValue: selectedEmployeeId != null
                          ? TextEditingValue(
                              text:
                                  employeesList
                                      .where((e) => e.id == selectedEmployeeId)
                                      .firstOrNull
                                      ?.name ??
                                  '',
                            )
                          : null,
                      fieldViewBuilder:
                          (context, controller, focusNode, onFieldSubmitted) {
                            return TextField(
                              controller: controller,
                              focusNode: focusNode,
                              decoration: InputDecoration(
                                labelText: tr('النادل (الويتر)'),
                                prefixIcon: const Icon(PhosphorIconsBold.user),
                                border: const OutlineInputBorder(),
                                hintText: tr('ابحث عن موظف...'),
                                suffixIcon: selectedEmployeeId != null
                                    ? IconButton(
                                        icon: const Icon(
                                          PhosphorIconsBold.x,
                                          size: IconScale.small,
                                        ),
                                        onPressed: () {
                                          controller.clear();
                                          setState(
                                            () => selectedEmployeeId = null,
                                          );
                                        },
                                      )
                                    : null,
                              ),
                            );
                          },
                      onSelected: (employee) {
                        setState(() => selectedEmployeeId = employee.id);
                      },
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.warning.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child:  Row(
                        children: [
                          const Icon(
                            PhosphorIconsBold.warning,
                            color: AppColors.warning,
                            size: IconScale.medium,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tr('لا يوجد موظفين. أضف موظفين من شاشة الموارد البشرية.'),
                              style: const TextStyle(fontSize: FontScale.bodySmall),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child:  Text(tr('إلغاء')),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.success,
                  ),
                  child:  Text(tr('فتح')),
                ),
              ],
            );
          },
        ),
      ),
    );

    if (confirmed == true) {
      if (_openingTable) return;
      setState(() => _openingTable = true);
      try {
        // الفتحُ يمرّ بـ`TableSessionService` لا بالمستودع مباشرةً: هي التي
        // ترفض حالةً لا تُفتح، وتثبّت عددَ الأشخاص، وتكتب سطرَ السجل بنفسها
        // (فلا `logActivity` يدويٌّ بعدها). وعلى الطاولة 🟠 تُغلق الطلبَ
        // المسدَّدَ أوّلاً في المعاملة نفسِها — وإلا صار على الطاولة طلبان
        // حيّان و`getActiveOrderForTable` ترمي على كلّ قراءةٍ بعدها.
        final user = ref.read(authProvider).user;
        final session = ref.read(tableSessionServiceProvider);
        final userName = user?.displayName ?? tr('مجهول');
        // `table_orders.user_id` يشير إلى المستخدمين. ومعرّفُ موظفٍ فيه يرفضه
        // الرئيسي، أو يقع على مستخدمٍ آخرَ يحمل الرقمَ نفسَه؛ فالطلبُ للفاعل.
        final waiterUserId =
            hrRepo is UserBackedEmployees ? selectedEmployeeId : null;
        // نسبةُ الضريبة تُلقَط **هنا** لحظةَ الفتح وتُثبَّت على الطلب. الخدمةُ
        // لا تملك `ref` فتقرأ الإعداد بنفسها، والقارئُ هو من يمرّره. وتغييرُ
        // الإعداد بعد الفتح لا يمسّ هذا الطلب — الوجبةُ تمتدّ ساعةً وقد
        // عُرض الحسابُ على الضيف.
        final taxRate =
            ref.read(posDefaultTaxRateProvider).value ?? 0.16;
        if (table.status == TableStatus.paid) {
          await session.openNewOrderOnPaidTable(
            tableId: table.id,
            guestCount: guestCount,
            userId: user?.id,
            userName: userName,
            waiterId: waiterUserId,
            taxRate: taxRate,
          );
        } else {
          await session.openTable(
            tableId: table.id,
            guestCount: guestCount,
            userId: user?.id,
            userName: userName,
            waiterId: waiterUserId,
            taxRate: taxRate,
          );
        }

        if (mounted) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => QuickSaleClassicScope(
                child: TablePosScreen(
                  tableId: table.id,
                  tableName: table.name,
                  onPrintBill: _printBillOf(table),
                ),
              ),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          AppToast.show(
            context,
            tr('تعذّر فتحُ {p0}: {e}', {'p0': table.name, 'e': e}),
            type: ToastType.error,
          );
        }
      } finally {
        if (mounted) setState(() => _openingTable = false);
      }
    }
  }

  void _showTableOrderDialog(
    BuildContext context,
    IRestaurantRepository restaurantRepo,
    RestaurantTable table,
  ) async {
    final order = await _getOpenOrder(restaurantRepo, table.id);
    if (order == null) return;

    final items = await restaurantRepo.getTableOrderItems(order.id);
    final productRepo = ref.read(productRepositoryProvider);
    if (!context.mounted) return;

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Row(
            children: [
              const Icon(PhosphorIconsBold.circlesThree, color: AppColors.info),
              const SizedBox(width: 8),
              Text(table.name),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.warning,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${order.total.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 400,
            height: 300,
            child: items.isEmpty
                ?  Center(
                    child: Text(
                      tr('لا توجد أصناف في الطلب'),
                      style: TextStyle(color: context.picposMuted),
                    ),
                  )
                : ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (ctx, idx) {
                      final item = items[idx];
                      return FutureBuilder<ProductEntity?>(
                        future: productRepo.getProductById(item.productId),
                        builder: (ctx, snap) {
                          final product = snap.data;
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(PhosphorIconsBold.package),
                            title: Text(lineTitle(
                                product?.name ??
                                    tr('صنف #{p0}', {'p0': item.productId}),
                                item.unitName,
                                item.quantityInBase)),
                            subtitle: Text(
                              '${item.unitPrice.toStringAsFixed(AppConstants.decimalPlaces)} × ${item.quantity.toStringAsFixed(0)}',
                            ),
                            trailing: Text(
                              '${item.total.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
          actions: [
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _onMergeTable(restaurantRepo, table, order);
              },
              icon: const Icon(PhosphorIconsBold.intersect),
              label:  Text(tr('دمج مع طاولة أخرى')),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.warning,
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child:  Text(tr('إغلاق')),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                // إعادةُ طباعةٍ كاملةٌ يدويّةٌ صريحة — الفحصُ نفسُه داخل الدالة.
                await _printKitchenOrder(restaurantRepo, table, order);
              },
              icon: const Icon(PhosphorIconsBold.printer),
              label: Text(tr('إعادة طباعة الطلب كاملاً')),
            ),
            ElevatedButton.icon(
              onPressed: () async {
                if (!await _ensureTableAction(
                    PermissionCodes.tablesAddItems, tr('إضافة أصناف'))) {
                  return;
                }
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                // لا طباعةَ هنا: كانت تطبع الطلبَ كلَّه قبل أن يُضاف صنف.
                // المطبخ يستلم الجديدَ وحدَه عند «إرسال للمطبخ» في الشاشة
                // التالية، وإعادةُ الطباعة الكاملة زرٌّ يدويٌّ مستقلّ.
                if (context.mounted) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => QuickSaleClassicScope(
                        child: TablePosScreen(
                          tableId: table.id,
                          tableName: table.name,
                          onPrintBill: _printBillOf(table),
                        ),
                      ),
                    ),
                  );
                }
              },
              icon: const Icon(PhosphorIconsBold.plus),
              label:  Text(tr('إضافة أصناف')),
            ),
            ElevatedButton.icon(
              onPressed: () async {
                if (!await _ensureTableAction(
                    PermissionCodes.tablesCheckout, tr('تحصيل الحساب'))) {
                  return;
                }
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                // Navigate to TablePosScreen for checkout/payment
                if (context.mounted) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => QuickSaleClassicScope(
                        child: TablePosScreen(
                          tableId: table.id,
                          tableName: table.name,
                          onPrintBill: _printBillOf(table),
                        ),
                      ),
                    ),
                  );
                }
              },
              icon: const Icon(PhosphorIconsBold.currencyCircleDollar),
              label:  Text(tr('تحصيل الحساب')),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.success,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 3.1: Print kitchen order for table
  Future<void> _printKitchenOrder(
    IRestaurantRepository restaurantRepo,
    RestaurantTable table,
    TableOrder order,
  ) async {
    if (!await ensurePosWorkOrderPermission(ref, context)) return;
    try {
      final items = await restaurantRepo.getTableOrderItems(order.id);
      if (items.isEmpty) return;

      final productRepo = ref.read(productRepositoryProvider);
      final List<InvoiceItem> invoiceItems = [];
      for (final item in items) {
        final product = await productRepo.getProductById(item.productId);
        invoiceItems.add(
          InvoiceItem(
            name: lineTitle(
                product?.name ?? tr('صنف #{p0}', {'p0': item.productId}),
                item.unitName,
                item.quantityInBase),
            quantity: item.quantity,
            price: item.unitPrice,
            total: item.total,
            note: item.notes,
          ),
        );
      }

      final now = DateTime.now();
      final orderNumber =
          'T${table.id}-${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
      final headerInfo = tr('طاولة: {p0}', {'p0': table.name});

      await InvoiceGenerator.printWorkOrderReceipt(
        orderNumber: orderNumber,
        date: now,
        categoryName: headerInfo,
        items: invoiceItems,
        db: ref.read(databaseProvider),
      );
    } catch (e) {
      debugPrint('Failed to print kitchen order: $e');
      // فشلُ الطباعة لا يُترك للّوج وحده: المطبخ لن يستلم التذكرة.
      if (mounted) {
        AppToast.show(
          context,
          tr('تعذّرت طباعة طلب المطبخ — أعد المحاولة أو سلّم الطلب يدوياً'),
          type: ToastType.error,
        );
      }
    }
  }

  // ignore: unused_element
  Future<void> _closeTable(
    IRestaurantRepository restaurantRepo,
    RestaurantTable table,
    TableOrder order,
  ) async {
    if (_closingTable) return;
    setState(() => _closingTable = true);
    try {
      // `TableSessionService.closeTable` تكتب سطرَ السجلِّ بنفسها، وتشترط
      // اكتمالَ الدفعِ قبل الإغلاق — كانت هذه الدالّةُ تُغلق مباشرةً بلا
      // شرط.
      final user = ref.read(authProvider).user;
      await ref.read(tableSessionServiceProvider).closeTable(
            tableId: table.id,
            userId: user?.id,
            userName: user?.displayName ?? tr('مجهول'),
          );

      if (mounted) {
        AppToast.show(
          context,
          tr('تم إغلاق {p0} - الإجمالي: {p1}', {'p0': table.name, 'p1': order.total.toStringAsFixed(AppConstants.decimalPlaces)}),
          type: ToastType.success,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(
          context,
          tr('فشل إغلاق {p0}: {e}', {'p0': table.name, 'e': e}),
          type: ToastType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _closingTable = false);
    }
  }

  /// فحصٌ متزامنٌ لكود فعل الطاولة مع توست الرفض — نفسُ منطق
  /// `_ensureTablePermission` (في `_TableOperationsMixin`) دون الاعتماد عليه.
  Future<bool> _ensureTableAction(String code, String actionName) =>
      ensureTableAction(ref, context, code, actionName);

  /// هل للمستخدم الحالي صلاحيةُ خصم الطاولات؟ (للسجلّ فقط — الخصمُ المنقول لا يُحجب).
  bool _canDiscount() {
    final perms = ref.read(currentUserPermissionsProvider).asData?.value ??
        const <String>[];
    return perms.contains('system_admin') ||
        perms.contains('*') ||
        // سجلّيٌّ فقط — ليس نقطةَ إنفاذ، فلا يُكتب كثابتَ PermissionCodes (كي لا
        // يُحسب «منفَّذاً» في سجلّ الإنفاذ الذي تملكه مهمّةٌ أخرى).
        perms.contains('tables_' 'discount');
  }

  Future<void> _onMergeTable(
    IRestaurantRepository restaurantRepo,
    RestaurantTable sourceTable,
    TableOrder sourceOrder,
  ) async {
    unawaited(DiagnosticLogger.log('TABLE-MERGE',
        '7/ دخولُ _onMergeTable source=${sourceTable.id} order=${sourceOrder.id} busy=$_mergingTables'));
    if (_mergingTables) return;
    // الدمجُ بزرّ حوار الطلب يتخطّى `TableActionsRunner.run` — فالفحصُ هنا في
    // القمع نفسه (المسارُ الآخرُ يفحص قبله أيضاً، والفحصُ المزدوج بلا أثر).
    if (!await _ensureTableAction(
        PermissionCodes.tablesMerge, tr('دمج الطاولات'))) {
      return;
    }
    final allTables = await restaurantRepo.getAllTables();
    unawaited(DiagnosticLogger.log(
        'TABLE-MERGE', '8/ getAllTables أعادت ${allTables.length}'));
    final allOccupied = allTables
        .where((t) =>
            (t.status == 'occupied' || t.status == 'billing') &&
            t.id != sourceTable.id &&
            t.isActive)
        .toList();
    unawaited(DiagnosticLogger.log(
        'TABLE-MERGE', '9/ المشغولةُ غيرُ المصدر=${allOccupied.length}'));

    if (!mounted) return;

    if (allOccupied.isEmpty) {
      unawaited(DiagnosticLogger.log('TABLE-MERGE', '10/ لا طاولاتٍ — توقّف'));
      AppToast.show(
        context,
        tr('لا توجد طاولات مشغولة أخرى للدمج معها'),
        type: ToastType.warning,
      );
      return;
    }

    unawaited(
        DiagnosticLogger.log('TABLE-MERGE', '10/ قبل فتح حوار الاختيار'));
    final targetTable = await showDialog<RestaurantTable>(
      context: context,
      builder: (ctx) => MergeTableDialog(
        sourceTable: sourceTable,
        otherOccupiedTables: allOccupied.cast<RestaurantTable>(),
        onMerge: (table) => Navigator.pop(ctx, table),
        previewDiscount: (table) => ref
            .read(tableSessionServiceProvider)
            .previewMergeDiscount(sourceTable.id, table.id),
        amountsOf: (table) => _mergeAmounts(restaurantRepo, table),
      ),
    );
    unawaited(DiagnosticLogger.log(
        'TABLE-MERGE', '11/ الحوارُ أُغلق target=${targetTable?.id}'));

    if (targetTable != null && mounted) {
      setState(() => _mergingTables = true);
      try {
        // `mergeOrders` تنقل الدفعاتِ وتكتب سطرَ السجلِّ بنفسها.
        final user = ref.read(authProvider).user;
        unawaited(DiagnosticLogger.log('TABLE-MERGE',
            '12/ نداءُ mergeOrders ${sourceTable.id}→${targetTable.id}'));
        final outcome = await ref.read(tableSessionServiceProvider).mergeOrders(
              sourceTableId: sourceTable.id,
              targetTableId: targetTable.id,
              userId: user?.id,
              userName: user?.displayName ?? tr('مجهول'),
              canDiscount: _canDiscount(),
            );
        unawaited(DiagnosticLogger.log('TABLE-MERGE',
            '13/ mergeOrders تمّت carriedDiscount=${outcome.carriedDiscount}'));

        if (mounted) {
          // خصمُ المصدر يُنقل بقاعدة الدمج (أكّده الكاشيرُ في نافذة التأكيد).
          final discountNote = outcome.carriedDiscount
              ? tr(' — الخصم النهائي: {p0}', {'p0': outcome.plan.label})
              : '';
          AppToast.show(
            context,
            tr('تم دمج {p0} بنجاح مع {p1}{discountNote}', {'p0': sourceTable.name, 'p1': targetTable.name, 'discountNote': discountNote}),
            type: ToastType.success,
          );
        }
      } catch (e, st) {
        unawaited(DiagnosticLogger.log('TABLE-MERGE',
            'E/ فشلٌ في mergeOrders: $e\n${st.toString().split('\n').take(12).join('\n')}'));
        if (mounted) {
          AppToast.show(
            context,
            tr('فشل دمج الطاولات: {e}', {'e': e}),
            type: ToastType.error,
          );
        }
      } finally {
        if (mounted) setState(() => _mergingTables = false);
      }
    }
  }
}
