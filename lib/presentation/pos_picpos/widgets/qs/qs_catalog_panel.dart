import 'package:flutter/material.dart';

import '../../../../core/config/pos_layout_policy.dart';
import '../../../../domain/entities/product_entity.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../../../pos/widgets/pos_product_selection_panel.dart';
import '../picpos_offers_button.dart';

/// Browsing half — barcode field, category filter and the product grid.
///
/// This is `PosProductSelectionPanel`, the exact component the UralCash till
/// and the table-service screen use. Reusing it rather than rebuilding a
/// grid means the category rules (locked / excluded / `showInPos`), the
/// branch-scoped product query, the scale input and the permission guards
/// are the same code in every till we ship — one place to fix, one
/// behaviour to learn.
class QsCatalogPanel extends StatelessWidget {
  final TextEditingController barcodeController;
  final FocusNode barcodeFocus;
  final Function(String) onSearchBarcode;
  final Function(ProductEntity) onProductTap;

  /// يُنادى بعد إغلاق حوار العروض (إعادةُ التركيز للماسح).
  final VoidCallback onOffersClosed;

  const QsCatalogPanel({
    super.key,
    required this.barcodeController,
    required this.barcodeFocus,
    required this.onSearchBarcode,
    required this.onProductTap,
    required this.onOffersClosed,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.picposCard,
        border: Border.all(color: context.picposHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PicPosOffersButton(onClosed: onOffersClosed),
          Expanded(
            child: PosProductSelectionPanel(
              barcodeController: barcodeController,
              barcodeFocus: barcodeFocus,
              onSearchBarcode: onSearchBarcode,
              onProductTap: onProductTap,
              // العمودُ 26% من الشاشة لا يتّسع للباركود والبحث في صفٍّ واحد:
              // الباركودُ بعرضه كاملاً، والبحثُ في صفّ أزرار الشبكة.
              layout: PosLayoutPolicy.stacked,
            ),
          ),
        ],
      ),
    );
  }
}
