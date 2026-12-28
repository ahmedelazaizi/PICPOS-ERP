// Small pieces of the purchase-orders screen (kept apart: the screen is over
// the file-size ratchet). T1 (owner: "PO created, not visible in the
// warehouse app"): a DRAFT order is invisible to the phones until it is sent,
// and only the phones of the order's warehouse branch see it.
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../data/providers/providers.dart' show Party, Warehouse;
import '../../domain/repositories/branch_repository.dart';
import '../../domain/repositories/parties_repository.dart';
import '../picpos_shell/picpos_surface.dart';

/// Supplier name under an order card; falls back to `#id` on a repo failure.
class PoSupplierRow extends StatelessWidget {
  const PoSupplierRow({super.key, required this.partiesRepo, required this.supplierId});
  final IPartiesRepository partiesRepo;
  final int supplierId;

  @override
  Widget build(BuildContext context) => FutureBuilder<Party?>(
        future: partiesRepo.getPartyById(supplierId),
        builder: (context, snap) {
          final name = snap.hasError ? '#$supplierId' : (snap.data?.name ?? '#$supplierId');
          return Row(children: [
            const Icon(PhosphorIconsBold.storefront, size: IconScale.compact, color: AppColors.info),
            const SizedBox(width: 6),
            Flexible(
              child: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.cairo(fontSize: FontScale.caption, color: context.picposSecondary)),
            ),
          ]);
        },
      );
}

/// Shown on a draft order: the warehouse app does not list it until it is sent.
class PoDraftHint extends StatelessWidget {
  const PoDraftHint({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          const Icon(PhosphorIconsBold.warningCircle, size: IconScale.compact, color: Color(0xFFB45309)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(tr('لن يظهر هذا الأمر في تطبيق المستودع حتى يُرسل'),
                key: const Key('po.draftHint'), style: GoogleFonts.cairo(fontSize: FontScale.micro, color: const Color(0xFFB45309), fontWeight: FontWeight.w600)),
          ),
        ]),
      );
}

/// The prominent «إرسال» button of a draft order.
class PoSendButton extends StatelessWidget {
  const PoSendButton({super.key, required this.busy, required this.onPressed});
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
        key: const Key('po.send'),
        onPressed: busy ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF2563EB),
          visualDensity: VisualDensity.compact,
        ),
        icon: const Icon(PhosphorIconsBold.paperPlaneTilt, size: IconScale.small),
        label: Text(tr('إرسال'), style: GoogleFonts.cairo(fontSize: FontScale.caption, fontWeight: FontWeight.w700)),
      );
}

/// Under the warehouse picker: which branch's phones will see the order.
class PoWarehouseBranchHint extends StatelessWidget {
  const PoWarehouseBranchHint({super.key, required this.branchRepo, required this.warehouse});
  final IBranchRepository branchRepo;
  final Warehouse? warehouse;

  @override
  Widget build(BuildContext context) {
    final w = warehouse;
    if (w == null) return const SizedBox.shrink();
    final branchId = w.branchId;
    if (branchId == null) {
      return _line(tr('هذا المستودع غير مرتبط بفرع؛ لن تراه هواتف المستودعات'), warn: true);
    }
    return FutureBuilder(
      future: branchRepo.getBranchById(branchId),
      builder: (context, snap) {
        final name = snap.data?.name;
        if (name == null) return const SizedBox.shrink();
        return _line(tr('فرع المستودع: {p0} — تظهر الأوامر المُرسلة على هواتف هذا الفرع فقط', {'p0': name}));
      },
    );
  }

  Widget _line(String text, {bool warn = false}) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(text,
            key: const Key('po.warehouseBranch'),
            style: GoogleFonts.cairo(fontSize: FontScale.micro, color: warn ? const Color(0xFFB45309) : AppColors.info, fontWeight: FontWeight.w600)),
      );
}
