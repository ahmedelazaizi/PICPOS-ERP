// جزء من شاشة الجرد — تبويب «بانتظار الاعتماد»: عمليات الجرد المُرسلة من تطبيق المخازن.
part of 'cycle_count_picpos_screen.dart';

extension _CycleCountPendingTab on _CycleCountPicposScreenState {
  bool get _canApproveCounts =>
      ref.watch(hasPermissionProvider(WarehousePermissionCodes.stockAdjustApprove)).value ?? false;

  Future<void> _loadPending() async {
    final uid = ref.read(authProvider).user?.id;
    if (uid == null) return;
    final allowed = await ref.read(hasPermissionProvider(WarehousePermissionCodes.stockAdjustApprove).future);
    if (!allowed) {
      if (mounted) setState(() { _pending = const []; _pendingLoaded = true; });
      return;
    }
    try {
      final rows = await ref.read(cycleCountRepositoryProvider).getPendingPhoneCounts(uid);
      if (mounted) setState(() { _pending = rows; _pendingLoaded = true; _pendingError = null; });
    } catch (e) {
      if (mounted) setState(() { _pendingError = '$e'; _pendingLoaded = true; });
    }
  }

  Widget _buildPendingTab(ICycleCountRepository repo, CycleCountController notifier) {
    if (!_canApproveCounts) {
      return Center(child: Text(tr('اعتماد الجرد يتطلب صلاحية اعتماد تسويات المخزون'), key: const Key('cc.pending.noPermission')));
    }
    if (_pendingError != null) return Center(child: Text(_pendingError!, key: const Key('cc.pending.error')));
    if (!_pendingLoaded) return const Center(child: CircularProgressIndicator());
    return PhoneCountPendingList(
      items: _pending,
      onRefresh: _loadPending,
      onReview: (s) async {
        final uid = ref.read(authProvider).user?.id;
        if (uid == null) return;
        final r = await showDialog<String>(
          context: context,
          builder: (_) => PhoneCountReviewDialog(repo: repo, userId: uid, taskId: s.taskId, canApprove: _canApproveCounts),
        );
        if (r != null && mounted) {
          AppToast.show(context, r == 'approved' ? tr('تم اعتماد الجرد وتعديل المخزون') : tr('أُرسل الجرد للعدّ من جديد'));
          notifier.refresh();
        }
        await _loadPending();
      },
    );
  }

  /// Tab label with the number of counts waiting for approval.
  Widget _pendingTabLabel() => Tab(
        icon: Badge(
          isLabelVisible: _pending.isNotEmpty,
          label: Text('${_pending.length}', key: const Key('cc.pending.badge')),
          child: const Icon(PhosphorIconsBold.checkSquare),
        ),
        text: tr('بانتظار الاعتماد'),
      );
}
