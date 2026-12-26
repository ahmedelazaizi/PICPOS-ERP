import 'package:picpos_erp/core/i18n/tr.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:picpos_erp/core/theme/mono_text_style.dart';
import 'package:intl/intl.dart';
import '../../core/constants/app_constants.dart';
import '../../core/design_system/type_scale.dart';
import '../../core/theme/app_colors.dart';
import '../../core/permissions/permission_codes.dart';
import '../../data/providers/providers.dart';
import '../../domain/repositories/fixed_assets_repository.dart';
import '../../domain/repositories/accounting_repository.dart';
import '../../core/widgets/app_toast.dart';
import '../../services/printing/report_pdf_generator.dart';
import '../widgets/permission_guard.dart';

part 'fixed_assets_dialogs.dart';
part 'fixed_assets_dialogs_widgets.dart';

// ── دوال بناء مستخرجة (Task 6a) ─────────────────────────────────────────
// الحارس هنا (`PermissionGuard`) declarative بحت — مفيش قرار منطقي (bool)
// يتستخرج، الفعل نفسه هو اللي محتاج يتأكد إنه مربوط صح. استخرجناهم كدوال
// top-level مستقلة عن `AppDatabase`/الشاشة كلها عشان يتبنوا في اختبار
// widget خفيف (بدون قاعدة بيانات حقيقية) — تجربة تركيب الشاشة الكاملة
// بقاعدة حقيقية علّقت الاختبارات (كل واحد بياخد ~١٠ دقايق) بسبب دورة
// `runBeforeOpen` الثقيلة، مش بسبب أي غلط في الحارس نفسه.

/// الفتحة العائمة لإنشاء أصل ثابت/فئة جديدة — `assets_manage`.
@visibleForTesting
Widget buildAssetsManageFab({
  required VoidCallback onPressed,
  required String label,
}) {
  return PermissionGuard(
    permission: PermissionCodes.assetsManage,
    allowManagerOverride: true,
    actionName: tr('إدارة الأصول الثابتة'),
    onGranted: onPressed,
    child: FloatingActionButton.extended(
      onPressed: onPressed,
      backgroundColor: AppColors.primary,
      icon: const Icon(PhosphorIconsBold.plus, color: Colors.white),
      label: Text(
        label,
        style: GoogleFonts.cairo(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// زرار «تنفيذ الإهلاك الشهري» — `assets_depreciation`.
@visibleForTesting
Widget buildAssetsDepreciationButton({required VoidCallback onPressed}) {
  return PermissionGuard(
    permission: PermissionCodes.assetsDepreciation,
    allowManagerOverride: true,
    actionName: tr('تنفيذ الإهلاك الشهري'),
    onGranted: onPressed,
    child: ElevatedButton.icon(
      onPressed: onPressed,
      icon: const Icon(PhosphorIconsBold.play, size: IconScale.action),
      label: Text(tr('تنفيذ الإهلاك الشهري'),
          style: GoogleFonts.cairo(fontWeight: FontWeight.w600)),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
  );
}

/// Fixed Assets Screen — الأصول الثابتة والإهلاك
/// Manage asset categories, fixed assets, and run depreciation
class FixedAssetsScreen extends ConsumerStatefulWidget {
  const FixedAssetsScreen({super.key});

  @override
  ConsumerState<FixedAssetsScreen> createState() => _FixedAssetsScreenState();
}

class _FixedAssetsScreenState extends ConsumerState<FixedAssetsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  final _dateFormat = DateFormat('yyyy/MM/dd');
  final _currencyFormat = NumberFormat('#,##0.000');
  final _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fixedAssetsRepo = ref.watch(fixedAssetsRepositoryProvider);
    final accountingRepo = ref.watch(accountingRepositoryProvider);

    return Directionality(
      textDirection: ui.TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          title: Text(
            tr('الأصول الثابتة'),
            style: GoogleFonts.cairo(fontWeight: FontWeight.w700),
          ),
          bottom: TabBar(
            controller: _tabCtrl,
            indicatorColor: Colors.white,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs:  [
              Tab(icon: const Icon(PhosphorIconsBold.buildings, size: IconScale.action), text: tr('الأصول')),
              Tab(icon: const Icon(PhosphorIconsBold.folders, size: IconScale.action), text: tr('الفئات')),
              Tab(icon: const Icon(PhosphorIconsBold.trendDown, size: IconScale.action), text: tr('الإهلاك')),
            ],
          ),
          actions: [
            IconButton(
              icon: const Icon(PhosphorIconsBold.chartPie),
              tooltip: tr('ملخص'),
              onPressed: () => showSummary(fixedAssetsRepo),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: tr('بحث عن أصل (اسم، رمز)...'),
                  prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass, size: IconScale.action),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(icon: const Icon(Icons.clear, size: IconScale.action), onPressed: () { _searchController.clear(); setState(() => _searchQuery = ''); })
                      : null,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabCtrl,
                children: [
                  _buildAssetsTab(fixedAssetsRepo, accountingRepo),
                  _buildCategoriesTab(fixedAssetsRepo, accountingRepo),
                  _buildDepreciationTab(fixedAssetsRepo),
                ],
              ),
            ),
          ],
        ),
        floatingActionButton: _buildFab(fixedAssetsRepo, accountingRepo),
      ),
    );
  }

  Widget? _buildFab(IFixedAssetsRepository repo, IAccountingRepository accountingRepo) {
    // الفتحين (أصل جديد / فئة جديدة) بيتعاملوا مع نفس الفعل عشان الحارس
    // يقدر يمرّره صراحة لـ onGranted من غير ما يحاول يخمّن onPressed.
    void handlePress() {
      if (_tabCtrl.index == 0) {
        showCreateAssetDialog(repo, accountingRepo);
      } else if (_tabCtrl.index == 1) {
        showCreateCategoryDialog(repo, accountingRepo);
      }
    }

    return buildAssetsManageFab(
      onPressed: handlePress,
      label: _tabCtrl.index == 1 ? tr('فئة جديدة') : tr('أصل جديد'),
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // ASSETS TAB
  // ═══════════════════════════════════════════════════════════════════

  Widget _buildAssetsTab(IFixedAssetsRepository repo, IAccountingRepository accountingRepo) {
    return StreamBuilder<List<FixedAssetData>>(
      stream: repo.watchFixedAssets(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        var assets = (snapshot.data ?? []).toList();
        if (_searchQuery.isNotEmpty) {
          assets = assets.where((a) =>
            a.name.toLowerCase().contains(_searchQuery) ||
            a.code.toLowerCase().contains(_searchQuery)
          ).toList();
        }
        if (assets.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(PhosphorIconsBold.buildings,
                    size: IconScale.illustrationLarge, color: Colors.grey.withValues(alpha: 0.4)),
                const SizedBox(height: 16),
                Text(tr('لا توجد أصول ثابتة'),
                    style: GoogleFonts.cairo(
                        fontSize: FontScale.title,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey)),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: assets.length,
          itemBuilder: (context, i) => _buildAssetCard(repo, accountingRepo, assets[i]),
        );
      },
    );
  }

  Widget _buildAssetCard(IFixedAssetsRepository repo, IAccountingRepository accountingRepo, FixedAssetData asset) {
    final bookValue = asset.purchasePrice - asset.accumulatedDepreciation;
    final depreciationPercent = asset.purchasePrice > 0
        ? (asset.accumulatedDepreciation / asset.purchasePrice * 100)
        : 0.0;
    final statusInfo = getAssetStatusInfo(asset.status);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => showAssetDetails(asset),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      asset.code,
                      style: monoTextStyle(
                        fontSize: FontScale.micro,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      asset.name,
                      style: GoogleFonts.cairo(
                        fontSize: FontScale.body,
                        fontWeight: FontWeight.w700,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: statusInfo.color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      statusInfo.label,
                      style: GoogleFonts.cairo(
                        fontSize: FontScale.micro,
                        fontWeight: FontWeight.w700,
                        color: statusInfo.color,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _valueChip(
                    tr('تكلفة الشراء'),
                    _currencyFormat.format(asset.purchasePrice),
                    Colors.blue,
                  ),
                  const SizedBox(width: 8),
                  _valueChip(
                    tr('القيمة الدفترية'),
                    _currencyFormat.format(bookValue),
                    bookValue > 0 ? AppColors.success : Colors.grey,
                  ),
                  const SizedBox(width: 8),
                  _valueChip(
                    tr('الإهلاك'),
                    '${depreciationPercent.toStringAsFixed(0)}%',
                    Colors.orange,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: depreciationPercent / 100,
                  backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    depreciationPercent >= 100
                        ? AppColors.error
                        : depreciationPercent >= 75
                            ? Colors.orange
                            : AppColors.primary,
                  ),
                  minHeight: 5,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(PhosphorIconsBold.calendarBlank,
                      size: IconScale.micro, color: Colors.grey.shade600),
                  const SizedBox(width: 4),
                  Text(
                    tr('شراء: {p0}', {'p0': _dateFormat.format(asset.purchaseDate)}),
                    style: GoogleFonts.cairo(
                        fontSize: FontScale.micro, color: Colors.grey.shade600),
                  ),
                  const SizedBox(width: 12),
                  Icon(PhosphorIconsBold.clock,
                      size: IconScale.micro, color: Colors.grey.shade600),
                  const SizedBox(width: 4),
                  Text(
                    tr('{p0} سنة', {'p0': asset.usefulLifeYears}),
                    style: GoogleFonts.cairo(
                        fontSize: FontScale.micro, color: Colors.grey.shade600),
                  ),
                  if (asset.location != null) ...[
                    const SizedBox(width: 12),
                    Icon(PhosphorIconsBold.mapPin,
                        size: IconScale.micro, color: Colors.grey.shade600),
                    const SizedBox(width: 4),
                    Text(
                      asset.location!,
                      style: GoogleFonts.cairo(
                          fontSize: FontScale.micro, color: Colors.grey.shade600),
                    ),
                  ],
                ],
              ),
              if (asset.status == 'active') ...[
                const Divider(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    PermissionGuard(
                      permission: PermissionCodes.assetsManage,
                      allowManagerOverride: true,
                      actionName: tr('تعديل أصل ثابت'),
                      onGranted: () =>
                          showEditAssetDialog(repo, accountingRepo, asset),
                      child: ActionChip(
                        avatar: const Icon(PhosphorIconsBold.pencilSimple,
                            size: IconScale.compact, color: Colors.indigo),
                        label: Text(tr('تعديل'),
                            style: GoogleFonts.cairo(
                                fontSize: FontScale.micro, color: Colors.indigo)),
                        backgroundColor: Colors.indigo.withValues(alpha: 0.08),
                        side: BorderSide(
                            color: Colors.indigo.withValues(alpha: 0.2)),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                        onPressed: () =>
                            showEditAssetDialog(repo, accountingRepo, asset),
                      ),
                    ),
                    const SizedBox(width: 6),
                    // إعادة التقييم بتغيّر القيمة العادلة للأصل — نفس فئة
                    // «تعديل» (تغيير بيانات مالية للأصل)، فمحمية بنفس الكود.
                    // التريّاج ما ذكرهاش صراحة (وقّف عند إنشاء/تعديل)، لكنها
                    // نفس الثغرة بالظبط.
                    PermissionGuard(
                      permission: PermissionCodes.assetsManage,
                      allowManagerOverride: true,
                      actionName: tr('إعادة تقييم أصل ثابت'),
                      onGranted: () => showRevalueDialog(repo, asset),
                      child: ActionChip(
                        avatar: const Icon(PhosphorIconsBold.trendUp,
                            size: IconScale.compact, color: Colors.teal),
                        label: Text(tr('إعادة تقييم'),
                            style: GoogleFonts.cairo(
                                fontSize: FontScale.micro, color: Colors.teal)),
                        backgroundColor: Colors.teal.withValues(alpha: 0.08),
                        side: BorderSide(
                            color: Colors.teal.withValues(alpha: 0.2)),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => showRevalueDialog(repo, asset),
                      ),
                    ),
                    const SizedBox(width: 6),
                    ActionChip(
                      avatar: const Icon(PhosphorIconsBold.clockCounterClockwise,
                          size: IconScale.compact, color: Colors.blue),
                      label: Text(tr('سجل الإهلاك'),
                          style: GoogleFonts.cairo(
                              fontSize: FontScale.micro, color: Colors.blue)),
                      backgroundColor: Colors.blue.withValues(alpha: 0.08),
                      side: BorderSide(
                          color: Colors.blue.withValues(alpha: 0.2)),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => showDepreciationHistory(repo, asset),
                    ),
                    const SizedBox(width: 6),
                    // الاستبعاد بيقفل الأصل نهائياً (تصرّف/إتلاف) — نفس فئة
                    // التعديل/إعادة التقييم، فمحمي بنفس الكود لنفس السبب.
                    PermissionGuard(
                      permission: PermissionCodes.assetsManage,
                      allowManagerOverride: true,
                      actionName: tr('استبعاد أصل ثابت'),
                      onGranted: () => showDisposeDialog(repo, asset),
                      child: ActionChip(
                        avatar: const Icon(PhosphorIconsBold.trash,
                            size: IconScale.compact, color: AppColors.error),
                        label: Text(tr('استبعاد'),
                            style: GoogleFonts.cairo(
                                fontSize: FontScale.micro, color: AppColors.error)),
                        backgroundColor: AppColors.error.withValues(alpha: 0.08),
                        side: BorderSide(
                            color: AppColors.error.withValues(alpha: 0.2)),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => showDisposeDialog(repo, asset),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _valueChip(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          children: [
            Text(label,
                style: GoogleFonts.cairo(
                    fontSize: FontScale.micro, color: Colors.grey.shade600)),
            Text(value,
                style: monoTextStyle(
                    fontSize: FontScale.caption,
                    fontWeight: FontWeight.w700,
                    color: color)),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // CATEGORIES TAB
  // ═══════════════════════════════════════════════════════════════════

  Widget _buildCategoriesTab(IFixedAssetsRepository repo, IAccountingRepository accountingRepo) {
    return StreamBuilder<List<AssetCategory>>(
      stream: repo.watchAssetCategories(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final categories = snapshot.data ?? [];
        if (categories.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(PhosphorIconsBold.folders,
                    size: IconScale.illustrationLarge, color: Colors.grey.withValues(alpha: 0.4)),
                const SizedBox(height: 16),
                Text(tr('لا توجد فئات'),
                    style: GoogleFonts.cairo(
                        fontSize: FontScale.title,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey)),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: categories.length,
          itemBuilder: (context, i) {
            final cat = categories[i];
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: AppColors.primary.withValues(alpha: 0.12),
                  child: const Icon(PhosphorIconsBold.folder,
                      color: AppColors.primary, size: IconScale.action),
                ),
                title: Text(cat.name,
                    style: GoogleFonts.cairo(fontWeight: FontWeight.w600)),
                subtitle: Text(
                  tr('العمر الافتراضي: {p0} | {p1}', {'p0': cat.defaultUsefulLife > 0 ? tr('{p0} سنة', {'p0': cat.defaultUsefulLife}) : tr('غير محدد'), 'p1': getDepreciationMethodLabel(cat.defaultDepreciationMethod)}),
                  style: GoogleFonts.cairo(fontSize: FontScale.micro, color: Colors.grey),
                ),
                trailing: PermissionGuard(
                  permission: PermissionCodes.assetsManage,
                  allowManagerOverride: true,
                  actionName: tr('تعديل فئة أصول'),
                  onGranted: () =>
                      showEditCategoryDialog(repo, accountingRepo, cat),
                  child: IconButton(
                    icon: const Icon(PhosphorIconsBold.pencilSimple, size: IconScale.small),
                    onPressed: () =>
                        showEditCategoryDialog(repo, accountingRepo, cat),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // DEPRECIATION TAB
  // ═══════════════════════════════════════════════════════════════════

  Widget _buildDepreciationTab(IFixedAssetsRepository repo) {
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          child: buildAssetsDepreciationButton(
            onPressed: () => runDepreciation(repo),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: StreamBuilder<List<FixedAssetData>>(
            stream: repo.watchFixedAssets(),
            builder: (context, assetSnapshot) {
              final assetNameMap = <int, String>{};
              if (assetSnapshot.hasData) {
                for (var a in assetSnapshot.data!) {
                  assetNameMap[a.id] = a.name;
                }
              }

              return StreamBuilder<List<AssetDepreciationData>>(
                stream: repo.watchAllDepreciations(),
                builder: (context, snapshot) {
                  final entries = snapshot.data ?? [];
                  if (entries.isEmpty) {
                    return Center(
                      child: Text(tr('لا يوجد سجل إهلاك'),
                          style: GoogleFonts.cairo(color: Colors.grey)),
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final entry = entries[i];
                      final assetName = assetNameMap[entry.assetId] ?? tr('أصل #{p0}', {'p0': entry.assetId});
                      return ListTile(
                        dense: true,
                        leading: CircleAvatar(
                          backgroundColor: Colors.orange.withValues(alpha: 0.12),
                          radius: 16,
                          child: const Icon(PhosphorIconsBold.trendDown,
                              size: IconScale.compact, color: Colors.orange),
                        ),
                        title: Text(assetName,
                            style: GoogleFonts.cairo(
                                fontSize: FontScale.caption, fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          tr('{p0} | ق.د: {p1}', {'p0': _dateFormat.format(entry.periodDate), 'p1': _currencyFormat.format(entry.bookValue)}),
                          style: GoogleFonts.cairo(
                              fontSize: FontScale.micro, color: Colors.grey),
                        ),
                        trailing: Text(
                          '-${_currencyFormat.format(entry.depreciationAmount)}',
                          style: monoTextStyle(
                            fontSize: FontScale.caption,
                            fontWeight: FontWeight.w700,
                            color: AppColors.error,
                          ),
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _AssetStatusInfo {
  final String label;
  final Color color;
  _AssetStatusInfo(this.label, this.color);
}
