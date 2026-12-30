// Trial UI (owner decision 2026-11-15): persistent remaining-counts strip and
// the limit dialog; both disappear/skip once the system is activated.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/core/trial/trial_limits.dart';
import 'package:picpos_erp/core/trial/trial_policy.dart';
import 'package:picpos_erp/core/trial/trial_state.dart';
import 'package:picpos_erp/presentation/widgets/dialogs/trial_limit_dialog.dart';
import 'package:picpos_erp/presentation/widgets/trial_usage_banner.dart';

void main() {
  // العناصرُ المحاسبيّة هنا من «الكاملة»؛ والافتراضيُّ في الاختبارات «لايت».
  EffectiveEdition.debugOverride = 'full';
  setUp(() => EffectiveEdition.debugOverride = 'full');
  tearDown(() => EffectiveEdition.debugOverride = null);
  setUp(() {
    TrialState.enforcementEnabled = true;
    TrialState.isActivatedCached = false;
    TrialState.activePolicy = TrialPolicy.defaultTrial;
  });
  tearDown(() {
    TrialState.enforcementEnabled = false;
    TrialState.isActivatedCached = false;
    TrialState.activePolicy = TrialPolicy.defaultTrial;
  });

  Widget host(Widget child, {TrialUsage? usage}) => ProviderScope(
        overrides: [
          trialUsageProvider.overrideWith(
            (ref) => Stream.value(usage ??
                const TrialUsage(journalEntries: 7, invoices: 20, products: 50)),
          ),
        ],
        child: MaterialApp(home: Scaffold(body: child)),
      );

  testWidgets('banner shows remaining entries · invoices · items', (t) async {
    await t.pumpWidget(host(const TrialUsageBanner()));
    await t.pump();
    expect(find.byKey(const ValueKey('trial_usage_banner')), findsOneWidget);
    expect(find.textContaining('قيود 43'), findsOneWidget);
    expect(find.textContaining('فواتير 30'), findsOneWidget);
    expect(find.textContaining('أصناف 0'), findsOneWidget);
  });

  testWidgets('لايت: الباقي فواتيرُ وأصنافٌ بلا قيود', (t) async {
    EffectiveEdition.debugOverride = 'lite';
    await t.pumpWidget(host(const TrialUsageBanner()));
    await t.pump();
    expect(find.textContaining('فواتير 30'), findsOneWidget);
    expect(find.textContaining('أصناف 0'), findsOneWidget);
    expect(find.textContaining('قيود'), findsNothing);
    const usage = TrialUsage(journalEntries: 7, invoices: 50, products: 3);
    final message =
        TrialLimitException(TrialLimitKind.invoices, 50, usage).message;
    expect(message, contains('بلغتَ حدّ 50 فاتورة'));
    expect(message, contains('المتبقي: فواتير 0 · أصناف 47'));
    expect(message, isNot(contains('قيود')));
  });

  testWidgets('banner is hidden once activated', (t) async {
    TrialState.isActivatedCached = true;
    TrialState.activePolicy = TrialPolicy.fullVersion;
    await t.pumpWidget(host(const TrialUsageBanner()));
    await t.pump();
    expect(find.byKey(const ValueKey('trial_usage_banner')), findsNothing);
  });

  testWidgets('limit dialog shows the Arabic message; other errors pass through',
      (t) async {
    late BuildContext ctx;
    await t.pumpWidget(host(Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    final usage = const TrialUsage(journalEntries: 50, invoices: 10, products: 3);
    final future = showTrialLimitDialogIfNeeded(
        ctx, TrialLimitException(TrialLimitKind.journalEntries, 50, usage));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('trial_limit_dialog')), findsOneWidget);
    expect(find.textContaining('نسخة تجريبية: بلغتَ حدّ 50 قيد'), findsOneWidget);
    expect(find.textContaining('فعّل النظام'), findsWidgets);
    await t.tap(find.text('إغلاق'));
    await t.pumpAndSettle();
    expect(await future, isTrue);
    expect(await showTrialLimitDialogIfNeeded(ctx, StateError('x')), isFalse);
  });
}
