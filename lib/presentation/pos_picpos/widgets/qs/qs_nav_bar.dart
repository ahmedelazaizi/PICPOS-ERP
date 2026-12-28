import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/design_system/type_scale.dart';
import '../../../../core/enums/app_screen.dart';
import '../../../../core/i18n/tr.dart';
import '../../../../core/permissions/permission_codes.dart';
import '../../../../data/providers/providers.dart';
import '../../../../data/providers/screen_navigation_provider.dart';
import '../../../widgets/permission_guard.dart';
import '../picpos_payment_panel.dart' show QsKeyChip;
import '../picpos_pos_shortcuts.dart';
import '../picpos_pos_text.dart';
import 'qs_tokens.dart';

/// هل يفتح المستخدمُ الحاليُّ هذه الشاشة؟ أثناء التحميل: لا (لا وعدَ كاذباً).
bool qsCanOpenScreen(WidgetRef ref, AppScreen screen) =>
    ref
        .watch(userAllowedScreensProvider)
        .asData
        ?.value
        .contains(screen.value) ??
    false;

/// يفتح شاشةً عبر مُوجِّه التابات؛ السلّةُ تبقى، وحارسُ المغادرة يعمل هناك.
void qsOpenScreen(WidgetRef ref, AppScreen screen) =>
    ref.read(screenNavigationProvider.notifier).open(screen.value);

/// الصفُّ الثاني: مسارُ التنقل، بطاقةُ الصنف، «الحوارات»، المعلقة، إغلاقُ الوردية.
class QsNavBar extends ConsumerWidget {
  /// `null` يعطّل الزرَّ (وضعُ المرتجع أو الاستبدال).
  final VoidCallback? onHeldOrders;
  final VoidCallback onCloseShift;

  /// `null` ⇒ البندُ لا يظهر في قائمة «الحوارات».
  final VoidCallback? onCustomers;
  final VoidCallback? onExpenses;

  const QsNavBar({
    super.key,
    required this.onHeldOrders,
    required this.onCloseShift,
    this.onCustomers,
    this.onExpenses,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = QsTokens.of(context);
    final heldCount = ref.watch(heldOrdersProvider).value?.length ?? 0;
    // «فواتير معلقة» جزءٌ من «أزرار التعليق»: تختفي معها.
    final showHold = ref.watch(showHoldButtonInPOSProvider).value ?? true;
    final canItemCard = qsCanOpenScreen(ref, AppScreen.itemCard);

    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: t.card,
        border: Border(bottom: BorderSide(color: t.hairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Row(
                children: [
                  _Crumb(
                    label: tr('الرئيسية'),
                    icon: PhosphorIconsBold.house,
                    onTap: qsCanOpenScreen(ref, AppScreen.dashboard)
                        ? () => qsOpenScreen(ref, AppScreen.dashboard)
                        : null,
                  ),
                  const _CrumbArrow(),
                  _Crumb(
                    label: tr('المبيعات'),
                    onTap: qsCanOpenScreen(ref, AppScreen.salesInvoices)
                        ? () => qsOpenScreen(ref, AppScreen.salesInvoices)
                        : null,
                  ),
                  const _CrumbArrow(),
                  _Crumb(label: tr('البيع السريع'), current: true),
                  if (canItemCard) ...[
                    const SizedBox(width: 12),
                    Tooltip(
                      message: tr('فتح بطاقة الصنف مع بقاء الفاتورة'),
                      child: InkWell(
                        key: const Key('qs_item_card'),
                        onTap: () => qsOpenScreen(ref, AppScreen.itemCard),
                        borderRadius: BorderRadius.circular(8),
                        child: _pill(
                          context,
                          icon: PhosphorIconsBold.package,
                          label: tr('بطاقة الصنف'),
                          color: t.ink,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  _dialogsMenu(context, ref, showHold: showHold),
                ],
              ),
            ),
          ),
          if (showHold) ...[
            const SizedBox(width: 8),
            Tooltip(
              message: '${tr('استعادة فاتورة معلقة')} · F7',
              child: InkWell(
                key: const Key('qs_nav_held'),
                onTap: onHeldOrders,
                borderRadius: BorderRadius.circular(8),
                child: _pill(
                  context,
                  icon: PhosphorIconsBold.clock,
                  label: tr('فواتير معلقة ({count})', {'count': heldCount}),
                  color: onHeldOrders == null ? t.ink : t.amber,
                  tinted: onHeldOrders != null,
                ),
              ),
            ),
          ],
          const SizedBox(width: 8),
          // ⚠️ `PermissionGuard` مع `allowManagerOverride` يبحث داخل ابنه
          // المباشر عن `onTap` في ودجتٍ قياسيّة (`InkWell`) ليعترضه بعد موافقة
          // المدير. لفُّه في صنفٍ خاصٍّ (أو `Tooltip`) كان يجعل الموافقةَ
          // الناجحةَ لا تنفّذ شيئاً.
          PermissionGuard(
            permission: PermissionCodes.posShiftClose,
            allowManagerOverride: true,
            actionName: tr('إغلاق الوردية'),
            child: InkWell(
              onTap: onCloseShift,
              borderRadius: BorderRadius.circular(8),
              child: _pill(
                context,
                icon: PhosphorIconsBold.lockKey,
                label: tr('إغلاق الوردية'),
                color: t.red,
                tinted: true,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// «الحوارات»: نوافذُ الشاشة مجمَّعة (ق١٠). كلُّ بندٍ يتبع إعدادَ إخفاء زرِّه.
  Widget _dialogsMenu(
    BuildContext context,
    WidgetRef ref, {
    required bool showHold,
  }) {
    final showCustomer = ref.watch(showAddCustomerInPOSProvider).value ?? true;
    final showExpense = ref.watch(showExpenseButtonInPOSProvider).value ?? true;
    final items = <(String, String?, VoidCallback)>[
      if (onCustomers != null && showCustomer)
        (tr('العملاء'), 'F5', onCustomers!),
      if (onHeldOrders != null && showHold)
        (tr('الفواتير المعلقة'), 'F7', onHeldOrders!),
      if (onExpenses != null && showExpense)
        (tr('المصاريف'), null, onExpenses!),
      (
        tr('اختصارات لوحة المفاتيح'),
        null,
        () => showPicposShortcutsDialog(context),
      ),
    ];
    return PopupMenuButton<VoidCallback>(
      key: const Key('qs_dialogs_menu'),
      tooltip: tr('نوافذ البيع السريع'),
      onSelected: (open) => open(),
      itemBuilder: (_) => [
        for (final (label, shortcut, open) in items)
          PopupMenuItem<VoidCallback>(
            value: open,
            child: Row(
              children: [
                Expanded(child: Text(label)),
                if (shortcut != null)
                  QsKeyChip(shortcut, ink: PicPosText.labelOf(context)),
              ],
            ),
          ),
      ],
      child: _pill(
        context,
        icon: PhosphorIconsBold.dotsThree,
        label: tr('الحوارات'),
        color: QsTokens.of(context).ink,
      ),
    );
  }
}

/// شريحةٌ بحدٍّ وتسمية؛ [tinted] تلوّن أرضيّتَها بلونها.
Widget _pill(
  BuildContext context, {
  required IconData icon,
  required String label,
  required Color color,
  bool tinted = false,
}) {
  final t = QsTokens.of(context);
  final bg = tinted
      ? Color.alphaBlend(color.withValues(alpha: 0.10), t.card)
      : t.card;
  final ink = PicPosText.readableOn(context, color, on: bg);
  return Container(
    height: 32,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(
        color: tinted ? ink.withValues(alpha: 0.45) : t.hairline,
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: IconScale.small, color: ink),
        const SizedBox(width: 6),
        Text(label, style: PicPosText.v(context, FontScale.caption, color: ink)),
      ],
    ),
  );
}

class _Crumb extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool current;

  const _Crumb({
    required this.label,
    this.icon,
    this.onTap,
    this.current = false,
  });

  @override
  Widget build(BuildContext context) {
    final ink = current
        ? QsTokens.of(context).ink
        : PicPosText.labelOf(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: IconScale.small, color: ink),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: current
                  ? PicPosText.v(context, FontScale.caption, color: ink)
                  : PicPosText.l(context, FontScale.caption, color: ink),
            ),
          ],
        ),
      ),
    );
  }
}

class _CrumbArrow extends StatelessWidget {
  const _CrumbArrow();

  @override
  Widget build(BuildContext context) => Icon(
    Directionality.of(context) == TextDirection.rtl
        ? PhosphorIconsBold.caretLeft
        : PhosphorIconsBold.caretRight,
    size: IconScale.micro,
    color: PicPosText.labelOf(context),
  );
}
