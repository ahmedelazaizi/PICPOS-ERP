import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';

/// First load in flight: never the «no items» empty state.
class SaleLoadingView extends StatelessWidget {
  const SaleLoadingView({super.key});

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return Center(
      key: const Key('sale.loading'),
      child: Padding(
        padding: const EdgeInsets.all(PicPosSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: PicPosSpacing.md),
            Text(t('connectingDesktop'), textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

/// The load failed: why (plain words), that it retries by itself, and a
/// button to retry now.
class SaleErrorView extends StatelessWidget {
  const SaleErrorView({
    super.key,
    required this.reason,
    required this.retrying,
    required this.onRetry,
  });
  final String reason;
  final bool retrying;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return Center(
      key: const Key('sale.error'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(PicPosSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 48),
            const SizedBox(height: PicPosSpacing.md),
            Text(reason, textAlign: TextAlign.center),
            const SizedBox(height: PicPosSpacing.sm),
            Text(t('connectRetrying'), textAlign: TextAlign.center),
            const SizedBox(height: PicPosSpacing.md),
            FilledButton.icon(
              key: const Key('sale.retry'),
              onPressed: retrying ? null : onRetry,
              // Static icon while retrying: a hung request must never keep an
              // animation (and the frame loop) running forever.
              icon: Icon(retrying ? Icons.hourglass_top : Icons.refresh),
              label: Text(t('connectFailedRetry')),
            ),
          ],
        ),
      ),
    );
  }
}

/// «آخر اتصال ناجح 14:03 — تعذّر الوصول إلى جهاز المكتب (انتهت المهلة)».
class ConnectionStatusLine extends StatelessWidget {
  const ConnectionStatusLine({
    super.key,
    required this.lastSuccess,
    required this.failureReasonKey,
  });
  final DateTime? lastSuccess;

  /// `connectionFailureKey` of the last failure, or null while reachable.
  final String? failureReasonKey;

  static String clock(DateTime time) {
    final local = time.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final reasonKey = failureReasonKey;
    final reason = reasonKey == null ? null : t('conn_$reasonKey');
    final text = lastSuccess == null
        ? (reason == null ? null : t('neverContacted', {'reason': reason}))
        : reason == null
        ? t('lastContactOk', {'time': clock(lastSuccess!)})
        : t('lastContactFailed', {'time': clock(lastSuccess!), 'reason': reason});
    if (text == null) return const SizedBox.shrink();
    return Padding(
      key: const Key('sale.statusLine'),
      padding: const EdgeInsets.symmetric(horizontal: PicPosSpacing.md),
      child: Text(text, style: Theme.of(context).textTheme.bodySmall),
    );
  }
}
