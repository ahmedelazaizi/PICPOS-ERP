import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_error_handler.dart';
import '../../../data/providers/cashier_open_shift_provider.dart';
import '../../../data/providers/providers.dart';
import '../../../services/shift_open_sync.dart';
import '../../shared_widgets/shift_drawer_gate.dart';
import '../../shift_close_picpos/widgets/picpos_opening_balance_dialog.dart';

class QuickSaleShiftNotice extends ConsumerStatefulWidget {
  const QuickSaleShiftNotice({super.key});

  @override
  ConsumerState<QuickSaleShiftNotice> createState() => _QuickSaleShiftNoticeState();
}

class _QuickSaleShiftNoticeState extends ConsumerState<QuickSaleShiftNotice> {
  bool _opening = false;

  Future<void> _openShift() async {
    final user = ref.read(authProvider).user;
    if (user == null) return;
    setState(() => _opening = true);
    try {
      if (!await ensureShiftDrawer(context, ref, user.id) || !mounted) return;
      final opening = await showDialog<double>(context: context,
        barrierDismissible: false,
        builder: (_) => PicposOpeningBalanceDialog(userName: user.displayName));
      if (opening == null || !mounted) return;
      final scope = await ref.read(branchScopeProvider.future);
      await openShiftAndSync(ref.read(treasuryRepositoryProvider), user.id, opening,
          branchId: scope.primaryBranchId);
      ref.invalidate(cashierHasOpenShiftProvider);
      ref.invalidate(currentShiftStartProvider);
    } catch (error, stack) {
      if (mounted) AppErrorHandler.handle(context, error, stack);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    if (auth.user == null || auth.isOriginallyAdmin) return const SizedBox.shrink();
    if (ref.watch(cashierHasOpenShiftProvider).value != false) return const SizedBox.shrink();
    return Material(color: AppColors.warning.withValues(alpha: 0.15), child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(children: [
        Expanded(child: Text(tr('افتح الوردية أولاً قبل البيع'))),
        TextButton(onPressed: _opening ? null : _openShift, child: Text(tr('فتح الوردية'))),
      ]),
    ));
  }
}
