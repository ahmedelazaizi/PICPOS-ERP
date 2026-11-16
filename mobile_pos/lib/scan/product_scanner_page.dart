import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import 'product_scan_feed.dart';
import 'scanner_resume_retry.dart';

enum ScanOutcomeKind { added, notFound }

class ScanOutcome {
  const ScanOutcome.added(String this.name) : kind = ScanOutcomeKind.added, code = null;
  const ScanOutcome.notFound(String this.code) : kind = ScanOutcomeKind.notFound, name = null;
  final ScanOutcomeKind kind;
  final String? name;
  final String? code;
}

/// Resolves a raw code against the live catalog index and adds the product to
/// the cart (the sale page's own barcode path). Must not throw.
typedef ScanResolver = ScanOutcome Function(String raw);

/// Continuous-scan logic with no widgets: duplicate window, outcome, counters.
class ProductScanSession extends ChangeNotifier {
  ProductScanSession({
    required this.resolve,
    this.duplicateWindow = const Duration(milliseconds: 1200),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final ScanResolver resolve;
  final Duration duplicateWindow;
  final DateTime Function() _now;
  String? _lastCode;
  DateTime? _lastSeen;
  ScanOutcome? last;
  int added = 0;
  int notFound = 0;

  /// One detection. A code seen again within [duplicateWindow] of its previous
  /// detection is ignored (the camera sees the same label many times per
  /// second); [manual] entries are deliberate and never ignored.
  ScanOutcome? offer(String raw, {bool manual = false}) {
    final code = raw.trim();
    if (code.isEmpty) return null;
    final at = _now();
    final repeat =
        !manual &&
        code == _lastCode &&
        _lastSeen != null &&
        at.difference(_lastSeen!) < duplicateWindow;
    _lastCode = code;
    _lastSeen = at;
    if (repeat) return null;
    final outcome = resolve(code);
    last = outcome;
    if (outcome.kind == ScanOutcomeKind.added) {
      added++;
    } else {
      notFound++;
    }
    notifyListeners();
    return outcome;
  }
}

/// Full-screen product scanner. Stays open: every hit adds the product (the
/// caller's [resolve]), vibrates and flashes the name; unknown codes vibrate
/// harder and say so, and scanning continues.
class ProductScannerPage extends StatefulWidget {
  const ProductScannerPage({
    super.key,
    required this.feed,
    required this.resolve,
    required this.cartCount,
    this.duplicateWindow = const Duration(milliseconds: 1200),
    this.openSettings = openAppSettings,
    this.now,
  });

  final ProductScanFeed feed;
  final ScanResolver resolve;
  final ValueListenable<int> cartCount;
  final Duration duplicateWindow;
  final Future<bool> Function() openSettings;
  final DateTime Function()? now;

  @override
  State<ProductScannerPage> createState() => _ProductScannerPageState();
}

class _ProductScannerPageState extends State<ProductScannerPage> {
  late final ProductScanSession _session = ProductScanSession(
    resolve: widget.resolve,
    duplicateWindow: widget.duplicateWindow,
    now: widget.now,
  );
  final _manual = TextEditingController();
  StreamSubscription<String>? _codes;
  ScannerResumeRetry? _retry;
  Timer? _clear;
  ScanOutcome? _banner;

  @override
  void initState() {
    super.initState();
    _codes = widget.feed.codes.listen((code) => _handle(code));
    if (widget.feed case final RetryableScanFeed retryable) {
      _retry = ScannerResumeRetry(hasError: () => widget.feed.problem.value != null, restart: retryable.retry)..attach();
    }
  }

  @override
  void dispose() {
    _retry?.detach();
    _clear?.cancel();
    unawaited(_codes?.cancel());
    _manual.dispose();
    _session.dispose();
    super.dispose();
  }

  void _handle(String code, {bool manual = false}) {
    final outcome = _session.offer(code, manual: manual);
    if (outcome == null || !mounted) return;
    unawaited(
      outcome.kind == ScanOutcomeKind.added
          ? HapticFeedback.mediumImpact()
          : HapticFeedback.heavyImpact(),
    );
    setState(() => _banner = outcome);
    _clear?.cancel();
    _clear = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _banner = null);
    });
  }

  void _submitManual() {
    final text = _manual.text;
    _manual.clear();
    _handle(text, manual: true);
  }

  Widget _bannerView(Tr t) {
    final banner = _banner;
    if (banner == null) return const SizedBox.shrink();
    final ok = banner.kind == ScanOutcomeKind.added;
    final scheme = Theme.of(context).colorScheme;
    final onColor = ok ? scheme.onPrimary : scheme.onError;
    return Container(
      key: Key(ok ? 'scan.added' : 'scan.notFound'),
      padding: const EdgeInsets.all(PicPosSpacing.md),
      decoration: BoxDecoration(
        color: ok ? scheme.primary : scheme.error,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(ok ? Icons.check_circle : Icons.error_outline, color: onColor),
          const SizedBox(width: PicPosSpacing.sm),
          Expanded(
            child: Text(
              ok
                  ? t('scanAdded', {'name': banner.name!})
                  : t('scanNotFound', {'code': banner.code!}),
              style: TextStyle(color: onColor, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _problemView(Tr t, ScanProblem problem) {
    final denied = problem == ScanProblem.permissionDenied;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('scan.problem'),
      color: scheme.scrim.withValues(alpha: 0.87),
      padding: const EdgeInsets.all(PicPosSpacing.lg),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.no_photography_outlined, color: scheme.onInverseSurface, size: 48),
          const SizedBox(height: PicPosSpacing.md),
          Text(
            t(denied ? 'scanPermissionDenied' : 'scanCameraUnavailable'),
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onInverseSurface),
          ),
          if (_retry case final retry?) ...[
            const SizedBox(height: PicPosSpacing.md),
            FilledButton(
              key: const Key('scan.retry'),
              onPressed: () => unawaited(retry.retry()),
              child: Text(t('scanRetry')),
            ),
          ],
          if (denied) ...[
            const SizedBox(height: PicPosSpacing.md),
            FilledButton.tonal(
              key: const Key('scan.openSettings'),
              onPressed: () => unawaited(widget.openSettings()),
              child: Text(t('scanOpenSettings')),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.scrim,
      body: Stack(
        fit: StackFit.expand,
        children: [
          widget.feed.buildPreview(context),
          Center(
            child: IgnorePointer(
              child: Container(
                width: 260,
                height: 160,
                decoration: BoxDecoration(
                  border: Border.all(color: scheme.onInverseSurface, width: 2),
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          ValueListenableBuilder<ScanProblem?>(
            valueListenable: widget.feed.problem,
            builder: (context, problem, _) =>
                problem == null ? const SizedBox.shrink() : _problemView(t, problem),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(PicPosSpacing.sm),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton.filled(
                        key: const Key('scan.close'),
                        tooltip: t('scanClose'),
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                      const Spacer(),
                      ValueListenableBuilder<int>(
                        valueListenable: widget.cartCount,
                        builder: (context, count, _) => Chip(
                          key: const Key('scan.cartCount'),
                          avatar: const Icon(Icons.shopping_cart_outlined, size: 18),
                          label: Text(t('scanCartCount', {'count': '$count'})),
                        ),
                      ),
                      const Spacer(),
                      ValueListenableBuilder<bool>(
                        valueListenable: widget.feed.torchOn,
                        builder: (context, on, _) => IconButton.filled(
                          key: const Key('scan.torch'),
                          tooltip: t('scanTorch'),
                          onPressed: () => unawaited(widget.feed.toggleTorch()),
                          icon: Icon(on ? Icons.flash_on : Icons.flash_off),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: PicPosSpacing.sm),
                  _bannerView(t),
                  const Spacer(),
                  Container(
                    color: scheme.scrim.withValues(alpha: 0.54),
                    padding: const EdgeInsets.all(PicPosSpacing.sm),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('scan.manual'),
                            controller: _manual,
                            style: TextStyle(color: scheme.onInverseSurface),
                            textDirection: TextDirection.ltr,
                            onSubmitted: (_) => _submitManual(),
                            decoration: InputDecoration(
                              hintText: t('scanManualHint'),
                              hintStyle: TextStyle(color: scheme.onInverseSurface.withValues(alpha: 0.6)),
                            ),
                          ),
                        ),
                        const SizedBox(width: PicPosSpacing.sm),
                        FilledButton(
                          key: const Key('scan.manualAdd'),
                          onPressed: _submitManual,
                          child: Text(t('scanManualAdd')),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
