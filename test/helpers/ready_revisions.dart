/// The catalog revision each ready design is published at.
///
/// Revision 5 re-issued every design (empty blocks collapse). Revision 6
/// re-issued only the A4/A5 designs whose layout changed: the payment card and
/// the tax summary under it became an independent collapsing stack, and the
/// statements' party card and extras frame became collapsible. The 80 mm and
/// 58 mm rolls and the A4 purchase return (its payment card is a signature
/// block) did not change and stay at revision 5.
library;

const kEmptyBlocksRevision = 5;
const kCollapseRowsRevision = 6;

/// Revision 7: the four `sales_tax` designs got one collapsing tax-summary
/// slot per tax rate (the second rate used to be clipped).
const kTaxSummaryRevision = 7;

/// Spelled out on purpose, not read from the generator: the test must notice a
/// design that changed without a revision bump (or the other way round).
int expectedReadyRevision(String id) {
  if (id.endsWith('_sales_tax')) return kTaxSummaryRevision;
  final unchanged =
      id.startsWith('ready_80mm_') ||
      id.startsWith('ready_58mm_') ||
      id == 'ready_a4_purchase_return_classic';
  return unchanged ? kEmptyBlocksRevision : kCollapseRowsRevision;
}
