import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../data/providers/providers.dart';
import '../../../data/providers/user_cash_drawer_providers.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../../widgets/permission_guard.dart';

/// SAFE-1 — زرُّ «صناديق المستخدمين» في شاشة إدارة الصناديق.
class UserDrawersButton extends StatelessWidget {
  const UserDrawersButton({super.key});

  @override
  Widget build(BuildContext context) => PermissionGuard(
        permission: PermissionCodes.treasuryManage,
        child: TextButton.icon(
          key: const Key('user_drawers_open'),
          icon: const Icon(PhosphorIconsBold.users),
          label: Text(tr('صناديق المستخدمين')),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => const UserDrawersDialog(),
          ),
        ),
      );
}

/// لكل مستخدم صندوقه: إنشاءٌ تحت الصندوق الرئيسي، أو اختيارُ قائم، أو فصل.
class UserDrawersDialog extends ConsumerStatefulWidget {
  const UserDrawersDialog({super.key});

  @override
  ConsumerState<UserDrawersDialog> createState() => _UserDrawersDialogState();
}

class _UserDrawersDialogState extends ConsumerState<UserDrawersDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<void> Function(UserCashDrawerActions) action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await action(ref.read(userCashDrawerActionsProvider));
    } catch (e) {
      error = '$e';
    }
    ref.invalidate(userDrawersProvider);
    ref.invalidate(assignableDrawersProvider);
    ref.invalidate(usersMissingDrawerProvider);
    ref.invalidate(allSafesProvider);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  /// ينشئ لكلٍّ صندوقه، ومن تعذّر (وردية مفتوحة مثلاً) يُذكر ولا يوقف غيره.
  Future<void> _createAll(List<({int userId, String userName})> users) =>
      _run((actions) async {
        final failed = <String>[];
        for (final u in users) {
          try {
            await actions.create(u.userId);
          } catch (e) {
            failed.add('${u.userName}: $e');
          }
        }
        if (failed.isNotEmpty) throw CashDrawerException(failed.join('\n'));
      });

  @override
  Widget build(BuildContext context) {
    final missing = ref.watch(usersMissingDrawerProvider).value ?? const [];
    final rows = ref.watch(userDrawersProvider);
    final free = ref.watch(assignableDrawersProvider).value ?? const [];
    return PicPosDialog(
      icon: PhosphorIconsBold.users,
      title: tr('صناديق المستخدمين'),
      subtitle: tr('صندوق المستخدم الجديد يُنشأ في الدليل تحت الصندوق الرئيسي.'),
      width: 660,
      cancelLabel: tr('إغلاق'),
      onCancel: () => Navigator.of(context).pop(),
      body: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _error!,
              key: const Key('user_drawers_error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (missing.length > 1)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('user_drawers_create_all'),
              icon: const Icon(PhosphorIconsBold.plus),
              label: Text(tr('إنشاء صندوق لكل كاشير بلا صندوق ({p0})',
                  {'p0': missing.length})),
              onPressed: _busy ? null : () => _createAll(missing),
            ),
          ),
        ...rows.when(
          data: (list) => [for (final row in list) _tile(row, free)],
          loading: () => const [Center(child: CircularProgressIndicator())],
          error: (e, _) => [Text('$e')],
        ),
      ],
    );
  }

  Widget _tile(UserDrawerRow row, List<SafeData> free) => ListTile(
        key: Key('user_drawer_${row.userId}'),
        title: Text(row.userName),
        subtitle: Text(row.safeName ?? tr('بلا صندوق مخصّص')),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (row.safeId != null) ...[
              Text(row.balance.toStringAsFixed(3)),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run((a) => a.assign(row.userId, null)),
                child: Text(tr('فصل')),
              ),
            ] else ...[
              TextButton(
                key: Key('user_drawer_create_${row.userId}'),
                onPressed: _busy ? null : () => _run((a) => a.create(row.userId)),
                child: Text(tr('إنشاء صندوق')),
              ),
              if (free.isNotEmpty)
                PopupMenuButton<int>(
                  enabled: !_busy,
                  tooltip: tr('اختيار صندوق قائم'),
                  icon: const Icon(PhosphorIconsBold.caretDown),
                  onSelected: (id) => _run((a) => a.assign(row.userId, id)),
                  itemBuilder: (_) => [
                    for (final s in free)
                      PopupMenuItem(value: s.id, child: Text(s.name)),
                  ],
                ),
            ],
          ],
        ),
      );
}
