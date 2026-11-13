import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/providers/manufacturing_providers.dart';
import '../../data/providers/providers.dart';
import '../../domain/entities/product_entity.dart';
import '../picpos_shell/picpos_report_tabs.dart';
import '../picpos_shell/picpos_screen_scaffold.dart';
import '../widgets/permission_guard.dart';
import 'additional_costs_tab.dart';
import 'bom_dialog.dart';
import 'bom_tab.dart';
import 'butchery_tab.dart';
import 'manufacturing_orders_tab.dart';
import 'mfg_guide.dart';
import 'reports_tab.dart';

class ManufacturingPicposScreen extends ConsumerStatefulWidget {
  const ManufacturingPicposScreen({super.key});

  @override
  ConsumerState<ManufacturingPicposScreen> createState() => _ManufacturingPicposScreenState();
}

class _ManufacturingPicposScreenState extends ConsumerState<ManufacturingPicposScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 5, vsync: this);
  int? _selectedOrderId;

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final boms = ref.watch(allBomsProvider).value ?? const <BillOfMaterialData>[];
    final orders = ref.watch(manufacturingOrdersProvider).value ?? const <ManufacturingOrderData>[];
    final products = ref.watch(allProductsProvider).value ?? const <ProductEntity>[];
    final warehouses = ref.watch(warehouseListProvider).value ?? const <Warehouse>[];
    final canManage = ref.watch(hasPermissionProvider(PermissionCodes.manufacturingManage)).value ?? false;
    ManufacturingOrderData? guideOrder;
    for (final o in orders) {
      if (o.id == _selectedOrderId) guideOrder = o;
    }
    guideOrder ??= orders.isEmpty ? null : orders.first;
    return PicPosScreenScaffold(
      title: tr('التصنيع'),
      subtitle: tr('قوائم المكوّنات والإنتاج والتشفية والتكلفة والتقارير'),
      icon: PhosphorIconsBold.factory,
      headerActions: [
        PermissionGuard(
          permission: PermissionCodes.manufacturingManage,
          allowManagerOverride: true,
          actionName: tr('إنشاء قائمة مكونات'),
          onGranted: () => _openBomEditor(products),
          child: FilledButton.icon(
            onPressed: () => _openBomEditor(products),
            icon: const Icon(PhosphorIconsBold.plus),
            label:  Text(tr('قائمة مكوّنات جديدة')),
          ),
        ),
      ],
      subHeader: PicPosReportTabs(
        controller: _tabs,
        tabs: [
          (label: tr('قوائم المكوّنات'), icon: PhosphorIconsBold.listDashes, badge: '${boms.length}'),
          (label: tr('أوامر الإنتاج'), icon: PhosphorIconsBold.factory, badge: '${orders.length}'),
          (label: tr('التشفية'), icon: PhosphorIconsBold.scissors, badge: null),
          (label: tr('التكاليف الإضافية'), icon: PhosphorIconsBold.coins, badge: null),
          (label: tr('التقارير'), icon: PhosphorIconsBold.chartLine, badge: null),
        ],
      ),
      bodyPadding: const EdgeInsetsDirectional.fromSTEB(20, 16, 20, 24),
      body: Column(children: [
        ManufacturingGuideBar(
          step: mfgGuideStepFor(hasBom: boms.isNotEmpty, orderStatus: guideOrder?.status),
          orderNumber: guideOrder?.orderNumber,
          cancelled: guideOrder != null && guideOrder.status != 'draft' && guideOrder.status != 'in_progress' && guideOrder.status != 'completed',
          onGoToTab: (tab) {
            if (tab == MfgTab.boms && boms.isEmpty && canManage) {
              _openBomEditor(products);
            } else {
              _tabs.animateTo(tab);
            }
          },
        ),
        Expanded(child: TabBarView(
        controller: _tabs,
        children: [
          BomTab(boms: boms, products: products, onEdit: _openBomEditor, canEdit: canManage),
          ManufacturingOrdersTab(
            orders: orders,
            boms: boms,
            warehouses: warehouses,
            selectedOrderId: guideOrder?.id,
            onSelectOrder: (id) => setState(() => _selectedOrderId = id),
          ),
          ButcheryTab(products: products, warehouses: warehouses),
          AdditionalCostsTab(orders: orders),
          ManufacturingReportsTab(boms: boms, products: products),
        ],
      )),
      ]),
    );
  }

  Future<void> _openBomEditor(List<ProductEntity> products, [int? bomId]) async {
    await showDialog<void>(
      context: context,
      builder: (_) => BomEditorDialog(products: products, bomId: bomId),
    );
    ref.invalidate(allBomsProvider);
  }
}
