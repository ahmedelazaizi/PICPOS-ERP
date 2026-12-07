import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import '../sync/wh_ops.dart';
import '../widgets/doc_tiles.dart';
import '../widgets/wh_hero.dart';
import 'approvals_page.dart';
import 'count_pages.dart';
import 'labels_page.dart';
import 'printer_settings_page.dart';
import 'purchase_invoice_page.dart';
import 'receive_pages.dart';
import 'transfer_pages.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

/// Hub of the document screens. A tile appears only when the signed-in user's
/// permissions (as returned by the office) allow it; nothing is shown that
/// the server would refuse.
class DocumentsPage extends StatelessWidget {
  const DocumentsPage({super.key, required this.ops});
  final WhOps ops;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    Widget tile(String id, IconData icon, String title, String sub, Widget Function() page) => DocTile(
          key: Key('doc.$id'),
          icon: icon,
          title: title,
          hint: sub,
          onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page())),
        );
    final tiles = <Widget>[
      if (ops.can(Perm.goodsReceiptMobile)) tile('receive', PicPosIcons.receive, t('receiveTitle'), t('receiveSub'), () => PoListPage(ops: ops)),
      // T3: only for users who may create purchase invoices; the receipt flow above is unchanged.
      if (ops.can(Perm.purchasesCreate)) tile('purchase', PicPosIcons.invoices, t('piTitle'), t('piSub'), () => PurchaseInvoicePage(ops: ops)),
      if (ops.can(Perm.stockCountSubmit)) tile('count', PicPosIcons.count, t('countTitle'), t('countSub'), () => CountTasksPage(ops: ops)),
      if (ops.can(Perm.inventoryTransfer) || ops.can(Perm.stockAdjustApprove))
        tile('transfers', PicPosIcons.transfer, t('transfersTitle'), t('transfersSub'), () => TransfersPage(ops: ops)),
      if (ops.can(Perm.inventoryEdit)) tile('voucher', PicPosIcons.receipt, t('voucherTitle'), t('voucherSub'), () => VoucherPage(ops: ops)),
      if (ops.can(Perm.stockAdjustApprove)) tile('approvals', PicPosIcons.approvals, t('approvalsTitle'), t('approvalsSub'), () => ApprovalsPage(ops: ops)),
      if (ops.can(Perm.inventoryView))
        tile('labels', PicPosIcons.print, t('labelsTitle'), t('labelsSub'),
            () => LabelsPage(ops: ops, openSettings: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PrinterSettingsPage(ops: ops))))),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      WhHeroBar(title: t('navDocuments'), sync: ops.sync),
      Expanded(
        child: tiles.isEmpty
            ? EmptyState(icon: Icons.lock_outline, title: t('navDocuments'), message: t('documentsNoAccess'))
            : LayoutBuilder(
                builder: (context, c) => ListView(
                  padding: const EdgeInsets.all(PicPosSpacing.lg),
                  children: [DocTileGrid(tiles: tiles, columns: c.maxWidth < PicPosBreakpoints.medium ? 2 : c.maxWidth < PicPosBreakpoints.expanded ? 3 : 4)],
                ),
              ),
      ),
    ]);
  }
}
