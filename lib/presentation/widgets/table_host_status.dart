// حالُ الرئيسي كما تراه شاشاتُ الطاولات على الجهاز الفرعي. على الرئيسي والمستقلّ
// لا يظهر شيءٌ ولا يعمل مؤقّت.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../core/logging/app_logger.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/time_display.dart';
import '../../core/widgets/app_toast.dart';
import '../../data/providers/providers.dart';
import '../../services/tables_net/branch_table_gateway.dart';
import '../../services/tables_net/host_tables_feature.dart';
import '../../services/tables_net/table_replica_sync.dart';
import '../../services/tables_net/table_wire.dart';
import '../../services/websocket_sync_client.dart';

/// رسالةٌ لا تختفي وحدَها: للدفع وللطباعة، حيث يفوت التوستُ الكاشيرَ.
Future<void> showTableHostMessage(BuildContext context, String message) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Icon(Icons.warning_amber_rounded,
              color: AppColors.warning),
          content: Text(message),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('حسناً')),
            ),
          ],
        ),
      ),
    );

/// تذاكرُ وصلت شاشةَ المطبخ ولم تُطبع على الرئيسي: تحذيرٌ وزرُّ إعادة.
Future<void> showUnprintedTickets(
  BuildContext context, {
  required List<KitchenTicketResult> failed,
  required Future<KitchenTicketResult> Function(String workOrderGid) reprint,
}) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: _UnprintedTickets(failed: failed, reprint: reprint),
      ),
    );

class _UnprintedTickets extends StatefulWidget {
  const _UnprintedTickets({required this.failed, required this.reprint});

  final List<KitchenTicketResult> failed;
  final Future<KitchenTicketResult> Function(String workOrderGid) reprint;

  @override
  State<_UnprintedTickets> createState() => _UnprintedTicketsState();
}

class _UnprintedTicketsState extends State<_UnprintedTickets> {
  late List<KitchenTicketResult> _failed = widget.failed;
  String? _error;
  bool _busy = false;

  Future<void> _reprint() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final left = <KitchenTicketResult>[];
    String? error;
    for (final ticket in _failed) {
      try {
        final result = await widget.reprint(ticket.workOrderGid);
        if (!result.printed) left.add(result);
      } on TableApiException catch (e) {
        left.add(ticket);
        error = e.message;
      }
    }
    if (!mounted) return;
    if (left.isEmpty) {
      AppToast.show(context, tr('تمت إعادة الطباعة'));
      Navigator.pop(context);
      return;
    }
    setState(() {
      _failed = left;
      _error = error;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('لم تُطبع تذاكر المطبخ')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr(
                'وصل الطلب إلى شاشة المطبخ ولم تُطبع هذه التذاكر: {p0}. أعد الطباعة أو سلّم الطلب يدوياً.',
                {'p0': _failed.map((t) => t.orderNumber).join('، ')})),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: AppColors.error)),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: Text(tr('إغلاق')),
          ),
          ElevatedButton(
            onPressed: _busy ? null : _reprint,
            child: Text(tr('أعد الطباعة')),
          ),
        ],
      );
}

/// نتيجةُ آخر فحصٍ للرئيسي من هذا الجهاز؛ و`null` قبل أوّل فحص. لا يُكتب هنا
/// إلا ما أجاب به الرئيسي فعلاً.
class TableHostLink {
  const TableHostLink({this.problem, this.lastSeen});

  /// `null` ⇒ أجاب الرئيسي.
  final String? problem;
  final DateTime? lastSeen;
}

class TableHostLinkNotifier extends Notifier<TableHostLink?> {
  @override
  TableHostLink? build() => null;

  void report(TableHostLink link) => state = link;
}

final tableHostLinkProvider =
    NotifierProvider<TableHostLinkNotifier, TableHostLink?>(
        TableHostLinkNotifier.new);

/// يلفّ جسمَ شاشةِ طاولات. على الفرعي: كلَّ ٥ ثوانٍ والشاشةُ ظاهرة يسأل الرئيسي،
/// ويسحب إن كانت القناةُ الحيّة مقطوعة أو عاد الاتصالُ لتوّه، ويُظهر شريطاً بما
/// يمنع العمل. لا يغيّر شيئاً في الشاشة ما دام الرئيسي يجيب.
class TableHostWatch extends ConsumerStatefulWidget {
  const TableHostWatch({super.key, required this.child});

  final Widget child;

  static const defaultInterval = Duration(seconds: 5);

  /// يُغيَّر في الاختبارات وحدَها.
  @visibleForTesting
  static Duration interval = defaultInterval;

  static const bannerKey = Key('table_host_banner');

  @override
  ConsumerState<TableHostWatch> createState() => _TableHostWatchState();
}

class _TableHostWatchState extends ConsumerState<TableHostWatch> {
  final bool _onBranch = BranchTableGateway.isBranch;
  Timer? _timer;
  String? _problem;
  DateTime? _lastSeen;
  bool _busy = false;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    if (_onBranch) unawaited(_check());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.of(context);
    _timer?.cancel();
    _timer = _onBranch && _visible
        ? Timer.periodic(TableHostWatch.interval, (_) => _check())
        : null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (_busy || !_visible || !BranchTableGateway.isBranch) return;
    _busy = true;
    String? problem;
    try {
      await requireTablesHost();
      if (mounted &&
          (_problem != null || !WebSocketSyncClient.instance.connected.value)) {
        await TableReplicaSync(ref.read(databaseProvider)).refresh();
      }
      _lastSeen = DateTime.now();
    } on TableApiException catch (e) {
      problem = e.message;
    } catch (e) {
      AppLogger.instance.warning('Table host check failed: $e');
      problem = _problem;
    } finally {
      _busy = false;
    }
    if (!mounted) return;
    ref
        .read(tableHostLinkProvider.notifier)
        .report(TableHostLink(problem: problem, lastSeen: _lastSeen));
    if (problem != _problem) setState(() => _problem = problem);
  }

  @override
  Widget build(BuildContext context) {
    if (!_onBranch) return widget.child;
    final seen = _lastSeen;
    return Column(
      children: [
        if (_problem == null)
          const SizedBox.shrink()
        else
          Material(
            key: TableHostWatch.bannerKey,
            color: AppColors.error,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: SizedBox(
                width: double.infinity,
                child: Text(
                  [
                    _problem!,
                    if (seen != null)
                      tr('آخر تحديث {p0}', {'p0': formatClock(seen)}),
                  ].join(' — '),
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.rtl,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),
        Expanded(child: widget.child),
      ],
    );
  }
}
