import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import '../../../core/i18n/tr.dart';
import 'first_run_controller.dart';
import 'first_run_providers.dart';
import 'first_run_restart.dart';

class FirstRunWindowClose extends ConsumerStatefulWidget {
  const FirstRunWindowClose({super.key, required this.child});
  final Widget child;

  /// «إعادة التشغيل الآن»: مسارُ الإغلاق نفسُه (حفظٌ · غطاءٌ · أخطاء) منتهياً
  /// بنسخةٍ جديدةٍ من البرنامج.
  static void restart(BuildContext context) => unawaited(context
      .findAncestorStateOfType<_FirstRunWindowCloseState>()
      ?._requestClose(restart: true));

  @override
  ConsumerState<FirstRunWindowClose> createState() =>
      _FirstRunWindowCloseState();
}

class _FirstRunWindowCloseState extends ConsumerState<FirstRunWindowClose>
    with WindowListener {
  bool _requested = false;
  bool _saving = false;
  bool _shutdownStarted = false;
  bool _relaunchFailed = false;
  String? _shutdownError;
  bool get _desktop =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  @override
  void initState() {
    super.initState();
    if (_desktop) windowManager.addListener(this);
  }

  @override
  void dispose() {
    if (_desktop) windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowClose() => unawaited(_requestClose());

  Future<bool> _confirm() async {
    if (ref.read(firstRunControllerProvider).committed) return true;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(tr('تأكيد')),
            content: Text(tr('هل تريد إغلاق البرنامج؟')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('إلغاء')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('إغلاق')),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _waitForSetup() async {
    final settled = Completer<void>();
    final subscription = ref.listenManual(firstRunControllerProvider, (
      _,
      state,
    ) {
      if (!state.busy && !state.loading && !settled.isCompleted) {
        settled.complete();
      }
    }, fireImmediately: true);
    try {
      await settled.future;
    } finally {
      subscription.close();
    }
  }

  Future<void> _requestClose({bool restart = false}) async {
    // القاعدةُ أُغلقت نظيفةً ولم تُقلع النسخةُ الجديدة: الإغلاقُ آمن.
    if (_relaunchFailed) return ref.read(firstRunQuitProvider)();
    if (_requested || _shutdownStarted) return;
    _requested = true;
    try {
      if (!await _confirm() || !mounted) return;
      setState(() => _saving = true);
      // Setup spans multiple transactions: drain the whole operation first.
      await _waitForSetup();
      await ref.read(firstRunDraftStoreProvider).flushForExit();
      final exit = ref.read(
          restart ? firstRunRestartProvider : firstRunExitProvider);
      _shutdownStarted = true;
      await exit();
    } catch (error, stack) {
      debugPrint('[FirstRunClose] $error\n$stack');
      if (_shutdownStarted) {
        // The database may already be closed: never resume editable setup.
        _relaunchFailed = error is FirstRunRelaunchFailed;
        _shutdownError = _relaunchFailed
            ? tr(
                'اكتمل الإعداد وحُفظ، لكن تعذّر تشغيل البرنامج من جديد. أغلقه ثم افتحه.',
              )
            : tr(
                'تعذّر الإغلاق النظيف. اترك البرنامج مفتوحاً وتواصل مع الدعم.',
              );
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('تعذّر حفظ الإعداد. لم يُغلق البرنامج؛ أعد المحاولة.'),
            ),
          ),
        );
      }
    } finally {
      _requested = false;
      if (mounted) setState(() => _saving = _shutdownError != null);
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      ExcludeFocus(
        excluding: _saving,
        child: AbsorbPointer(absorbing: _saving, child: widget.child),
      ),
      if (_saving)
        Positioned.fill(
          child: ColoredBox(
            color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.9),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_shutdownError == null)
                    const CircularProgressIndicator()
                  else
                    const Icon(Icons.error_outline),
                  const SizedBox(height: 16),
                  Text(
                    _shutdownError ??
                        tr('جارٍ حفظ البيانات… لا تُغلق البرنامج حتى ينتهي.'),
                  ),
                  if (_relaunchFailed) ...[
                    const SizedBox(height: 16),
                    FilledButton(
                      key: const Key('first_run_quit'),
                      onPressed: () => unawaited(_requestClose()),
                      child: Text(tr('إغلاق البرنامج')),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
    ],
  );
}
