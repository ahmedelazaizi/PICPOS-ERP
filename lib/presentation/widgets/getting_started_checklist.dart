import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'dart:ui' as ui;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../core/design_system/type_scale.dart';
import '../../core/theme/app_colors.dart';
import 'package:picpos_erp/presentation/picpos_shell/b/picpos_b.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_surface.dart';
import 'package:picpos_erp/core/theme/readable_colors.dart';
import '../../data/providers/providers.dart';
import '../../data/providers/repository_providers.dart';
import '../../domain/repositories/sales_repository.dart';

/// A5 — Getting Started Checklist widget for the Dashboard.
/// Shows onboarding progress with live-checked tasks.
/// Automatically hides when all tasks are done or manually dismissed.
class GettingStartedChecklist extends ConsumerStatefulWidget {
  final void Function(int)? onNavigate;

  const GettingStartedChecklist({super.key, this.onNavigate});

  @override
  ConsumerState<GettingStartedChecklist> createState() =>
      _GettingStartedChecklistState();
}

class _GettingStartedChecklistState
    extends ConsumerState<GettingStartedChecklist> {
  bool _isLoading = true;
  bool _isDismissed = false;
  List<_ChecklistItem> _items = [];

  @override
  void initState() {
    super.initState();
    _loadChecklist();
  }

  Future<void> _loadChecklist() async {
    try {
      final settingsRepo = ref.read(settingsRepositoryProvider);
      final productsRepo = ref.read(productRepositoryProvider);
      final partiesRepo = ref.read(partiesRepositoryProvider);
      final salesRepo = ref.read(salesRepositoryProvider);
      final branchRepo = ref.read(branchRepositoryProvider);

      // Check dismissed state
      final dismissed = await settingsRepo.getSetting('getting_started_dismissed');
      if (dismissed == 'true') {
        if (mounted) setState(() => _isDismissed = true);
        return;
      }

      // Check each task in parallel
      final results = await Future.wait<bool>([
        productsRepo.getAllProducts().then((list) => list.isNotEmpty), // 0: products
        partiesRepo.getPartiesWithBalance().then((list) => list.isNotEmpty), // 1: parties
        _hasAnyInvoice(salesRepo), // 2: invoices
        branchRepo.getBranches().then((list) => list.isNotEmpty), // 3: branches
        settingsRepo.getSetting('printer_name').then((v) => v != null && v.isNotEmpty), // 4: printer
        settingsRepo.getSetting('last_backup_date').then((v) => v != null && v.isNotEmpty), // 5: backup
      ]);

      if (mounted) {
        setState(() {
          _items = [
            _ChecklistItem(
              title: tr('أضف أول صنف'),
              subtitle: tr('ابدأ بإضافة المنتجات والأصناف'),
              icon: PhosphorIconsBold.package,
              isDone: results[0],
              screenIndex: 4, // Products
            ),
            _ChecklistItem(
              title: tr('أضف عميل أو مورد'),
              subtitle: tr('سجّل بيانات العملاء والموردين'),
              icon: PhosphorIconsBold.usersThree,
              isDone: results[1],
              screenIndex: 6, // Parties
            ),
            _ChecklistItem(
              title: tr('أنشئ أول فاتورة'),
              subtitle: tr('جرّب إنشاء فاتورة بيع'),
              icon: PhosphorIconsBold.receipt,
              isDone: results[2],
              screenIndex: 1, // POS
            ),
            _ChecklistItem(
              title: tr('أعدّ الفروع والمخازن'),
              subtitle: tr('نظّم هيكل فروعك ومخازنك'),
              icon: PhosphorIconsBold.buildings,
              isDone: results[3],
              screenIndex: 13, // Branches
            ),
            _ChecklistItem(
              title: tr('اضبط الطابعة'),
              subtitle: tr('وصّل الطابعة لطباعة الفواتير'),
              icon: PhosphorIconsBold.printer,
              isDone: results[4],
              screenIndex: 12, // Settings
            ),
            _ChecklistItem(
              title: tr('أنشئ نسخة احتياطية'),
              subtitle: tr('احمِ بياناتك بنسخة احتياطية'),
              icon: PhosphorIconsBold.cloudArrowUp,
              isDone: results[5],
              screenIndex: 12, // Settings
            ),
          ];
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<bool> _hasAnyInvoice(SalesRepository salesRepo) async {
    final invoices = await salesRepo.getInvoicesPaged(limit: 1);
    return invoices.isNotEmpty;
  }

  Future<void> _dismiss() async {
    final settingsRepo = ref.read(settingsRepositoryProvider);
    await settingsRepo.saveSetting('getting_started_dismissed', 'true');
    if (mounted) setState(() => _isDismissed = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_isDismissed || _isLoading) return const SizedBox.shrink();

    final doneCount = _items.where((i) => i.isDone).length;
    final totalCount = _items.length;

    // Auto-hide when all done
    if (totalCount > 0 && doneCount == totalCount) return const SizedBox.shrink();

    return Directionality(
      textDirection: ui.TextDirection.rtl,
      child: PicPosBox(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(tr('ابدأ مع النظام'),
                    style: const TextStyle(
                        fontSize: FontScale.bodyLarge,
                        fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                      tr('{doneCount} من {totalCount} مهام مكتملة',
                          {'doneCount': doneCount, 'totalCount': totalCount}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: context.picposMuted,
                          fontWeight: FontWeight.w600,
                          fontSize: FontScale.caption)),
                ),
                TextButton(
                  onPressed: _dismiss,
                  child: Text(tr('إخفاء'),
                      style: const TextStyle(fontSize: FontScale.caption)),
                ),
              ],
            ),
            LayoutBuilder(builder: (context, c) {
              final cols = c.maxWidth >= 400 ? 2 : 1;
              const gap = 16.0;
              final w =
                  ((c.maxWidth - gap * (cols - 1)) / cols).floorToDouble();
              return Wrap(
                spacing: gap,
                children: [
                  for (final item in _items)
                    SizedBox(width: w, child: _buildItem(item)),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildItem(_ChecklistItem item) {
    final card = context.picposCard;
    final mutedInk = readableOn(context, context.picposMuted, on: card);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: item.isDone
            ? null
            : () {
                if (widget.onNavigate != null) {
                  widget.onNavigate!(item.screenIndex);
                }
              },
        child: Container(
          constraints: const BoxConstraints(minHeight: 42),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: context.picposHairline)),
          ),
          child: Row(
            children: [
              Icon(
                item.isDone ? PhosphorIconsBold.checkCircle : item.icon,
                size: IconScale.action,
                color: item.isDone
                    ? readableOn(context, AppColors.success, on: card)
                    : mutedInk,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: FontScale.bodySmall,
                        height: 1.4,
                        fontWeight: FontWeight.w700,
                        decoration:
                            item.isDone ? TextDecoration.lineThrough : null,
                        color: item.isDone ? mutedInk : null,
                      ),
                    ),
                    Text(
                      item.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: FontScale.micro,
                        height: 1.4,
                        color: mutedInk,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
class _ChecklistItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool isDone;
  final int screenIndex;

  const _ChecklistItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.isDone,
    required this.screenIndex,
  });
}
