import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import '../../../core/design_system/type_scale.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/number_utils.dart';
import '../../../data/providers/providers.dart';
import '../../pos/providers/cart_controller.dart';
import '../providers/picpos_last_invoice_provider.dart';
import 'picpos_pos_text.dart';
import 'picpos_points_segment.dart';
import 'picpos_one_time_customer.dart';

/// Invoice header: current status · last invoice no. · date · active warehouse ·
/// customer · customer balance.
class PicPosInvoiceHeader extends ConsumerWidget {
  final VoidCallback onPickCustomer;

  /// يفتح ديالوج «الفاتورة السابقة» — الترويسة مدخل تالت له، جنب الزر و F3.
  final VoidCallback onShowLastInvoice;

  /// بعد تعديل «اسم العميل» (لإعادة التركيز على قارئ الباركود).
  final VoidCallback? onOneTimeNameEdited;

  const PicPosInvoiceHeader({
    super.key,
    required this.onPickCustomer,
    required this.onShowLastInvoice,
    this.onOneTimeNameEdited,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartControllerProvider);
    // الحقلان الضاغطان هما مدخلا «الفاتورة السابقة» و«اختيار العميل» الثانيان:
    // إخفاءُ الزرّ في اللوحة لا يُبقيهما بابًا خلفيًّا (يبقيان للعرض فقط).
    final canOpenLastInvoice =
        ref.watch(showLastInvoiceButtonProvider).value ?? true;
    final canPickCustomer =
        ref.watch(showAddCustomerInPOSProvider).value ?? true;
    // على «عميل نقدي» لا رصيد يُعرض: مكان الرصيد لخانة «اسم العميل» الظاهرة.
    final takesName = canPickCustomer &&
        (ref.watch(showAdhocCustomerInPOSProvider).value ?? true) &&
        picPosTakesOneTimeName(
            cart, ref.watch(posCashCustomerIdProvider).value);
    final now = DateTime.now();
    final dateText =
        '${now.year}/${now.month.toString().padLeft(2, '0')}/${now.day.toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: context.picposCard,
        border: Border.all(color: context.picposHairline),
      ),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            // تُحذَف حين يضيق العمود: الحقولُ الأخرى أولى بالعرض.
            if (box.maxWidth >= 520) ...[
              Expanded(
                flex: 2,
                child: _Field(
                  key: const Key('qs_invoice_status'),
                  icon: PhosphorIconsBold.fileDashed,
                  label: tr('الفاتورة الحالية'),
                  value: cart.items.isEmpty
                      ? tr('جديدة')
                      : tr('مسودة غير معتمدة'),
                ),
              ),
              const _Divider(),
            ],
            _LastInvoiceField(
                onTap: canOpenLastInvoice ? onShowLastInvoice : null),
            const _Divider(),
            _Field(
              icon: PhosphorIconsBold.calendarBlank,
              label: tr('التاريخ'),
              value: dateText,
            ),
            const _Divider(),
            // Not const: a canonical instance is skipped on rebuild, so the
            // label/value stayed Arabic after switching the UI to English.
            // ignore: prefer_const_constructors
            Expanded(flex: 2, child: _WarehouseField()),
            const _Divider(),
            Expanded(
              flex: 2,
              child: _CustomerField(
                name: cart.selectedCustomerName,
                onTap: canPickCustomer ? onPickCustomer : null,
              ),
            ),
            const _Divider(),
            Expanded(
              flex: 2,
              child: takesName
                  ? PicPosOneTimeCustomerField(onEdited: onOneTimeNameEdited)
                  : _BalanceField(customerId: cart.selectedCustomerId),
            ),
            // ignore: prefer_const_constructors
            PicPosPointsSegment(),
          ],
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => Container(
        width: 1,
        height: 34,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        color: context.picposHairline,
      );
}

class _Field extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;
  final bool muted;

  const _Field({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
    this.muted = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // DEFECT-050: the label shrinks/ellipsizes inside its column instead
        // of overflowing ("Customer Balance" in English at 1366px).
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: IconScale.micro, color: PicPosText.labelOf(context)),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PicPosText.l(context, 10),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          value,
          overflow: TextOverflow.ellipsis,
          // `muted` بقى فرق **لون** بس (رمادي غامق مقروء) مش فرق وزن: كل نص في
          // البيع السريع بولد (طلب ١٠). الميل الحرفي بيفضل عشان يفرّق النص
          // النائب («—»، «...») عن قيمة حقيقية.
          style: muted
              ? PicPosText.l(context, 11, fontStyle: FontStyle.italic)
              : PicPosText.v(context, 13, color: valueColor),
        ),
      ],
    );
  }
}

/// رقم **آخر فاتورة للمستخدم الحالي** (طلب ٨).
///
/// ── ليه «آخر فاتورة» مش «رقم الفاتورة» ───────────────────────────────────
/// الخانة دي كانت بتقول «يُحدَّد عند الحفظ» دايماً، وده صحيح تقنياً: الرقم
/// بيتخصَّص وقت الحفظ مش محجوز مقدماً، وعرض رقم قبل الترحيل كان بيوعد برقم
/// ممكن تِل تاني على نفس الفرع يخده. لكن الكاشير كان محتاج **معلومة** من
/// الخانة، لا تبرير. فالخانة اتحوّلت لـ «آخر فاتورة»: رقم حقيقي موجود، بيتحدَّث
/// مع كل حفظ، وقابل للضغط عشان يعرض/يعيد طباعة الفاتورة دي.
///
/// الفاتورة الحالية لسه مالهاش رقم قبل الحفظ — والتسمية بقت صادقة عن ده.
///
/// ملاحظة على وضع العميل (client): الرقم المعروض هنا محلي، والسيرفر بيعيد
/// ترقيم فواتير العميل بإضافة كود الفرع (`api_sales_handler`)، فممكن يختلف عن
/// المخزَّن مركزياً. سلوك قائم مسبقاً وخارج نطاق الطلب.
class _LastInvoiceField extends ConsumerWidget {
  final VoidCallback? onTap;

  const _LastInvoiceField({required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(picposLastInvoiceProvider);

    return async.when(
      loading: () =>  _Field(
        icon: PhosphorIconsBold.hash,
        label: tr('آخر فاتورة'),
        value: '...',
        muted: true,
      ),
      error: (error, stack) =>  _Field(
        icon: PhosphorIconsBold.hash,
        label: tr('آخر فاتورة'),
        value: tr('غير متاح'),
        muted: true,
      ),
      data: (invoice) {
        if (invoice == null) {
          return  _Field(
            icon: PhosphorIconsBold.hash,
            label: tr('آخر فاتورة'),
            value: '—',
            muted: true,
          );
        }
        return InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
            child: _Field(
              icon: PhosphorIconsBold.hash,
              label: tr('آخر فاتورة'),
              value: invoice.invoiceNumber,
              valueColor: AppColors.primary,
            ),
          ),
        );
      },
    );
  }
}

class _CustomerField extends StatelessWidget {
  final String? name;
  final VoidCallback? onTap;

  const _CustomerField({required this.name, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: _Field(
          icon: PhosphorIconsBold.user,
          label: tr('العميل'),
          value: name ?? tr('عميل نقدي'),
          valueColor: name == null ? context.picposMuted : AppColors.primary,
        ),
      ),
    );
  }
}

/// Customer balance. Read off the same `parties.balance` column the parties
/// screen and the account statement use — a POS-local recomputation would be
/// a second source of truth for a figure the cashier quotes out loud.
class _BalanceField extends ConsumerWidget {
  final int? customerId;

  const _BalanceField({required this.customerId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (customerId == null) {
      return  _Field(
        icon: PhosphorIconsBold.wallet,
        label: tr('رصيد العميل'),
        value: '—',
        muted: true,
      );
    }
    final customers = ref.watch(allCustomersProvider);
    return customers.when(
      loading: () =>  _Field(
        icon: PhosphorIconsBold.wallet,
        label: tr('رصيد العميل'),
        value: '...',
        muted: true,
      ),
      error: (error, stack) =>  _Field(
        icon: PhosphorIconsBold.wallet,
        label: tr('رصيد العميل'),
        value: tr('غير متاح'),
        muted: true,
      ),
      data: (list) {
        final match = list.where((p) => p.id == customerId).firstOrNull;
        if (match == null) {
          return  _Field(
            icon: PhosphorIconsBold.wallet,
            label: tr('رصيد العميل'),
            value: '—',
            muted: true,
          );
        }
        final value = match.balance;
        return _Field(
          icon: PhosphorIconsBold.wallet,
          label: tr('رصيد العميل'),
          value: NumberUtils.formatCurrency(value),
          // Debit (owed to us) red, credit green — same convention as the
          // parties screen so the sign never means two different things.
          valueColor: value > 0
              ? AppColors.error
              : (value < 0 ? AppColors.success : null),
        );
      },
    );
  }
}

class _WarehouseField extends ConsumerWidget {
  const _WarehouseField();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final warehouses = ref.watch(allWarehousesProvider);
    return warehouses.when(
      loading: () =>  _Field(
        icon: PhosphorIconsBold.warehouse,
        label: tr('المستودع'),
        value: '...',
        muted: true,
      ),
      error: (error, stack) =>  _Field(
        icon: PhosphorIconsBold.warehouse,
        label: tr('المستودع'),
        value: tr('غير متاح'),
        muted: true,
      ),
      data: (list) {
        // المستودعُ الذي يخصم منه البيع، لا أوّلُ القائمة.
        final activeId = list.isEmpty
            ? null
            : ref.watch(activeWarehouseIdProvider).asData?.value;
        final active = list.where((w) => w.id == activeId).firstOrNull;
        return _Field(
          icon: PhosphorIconsBold.warehouse,
          label: tr('المستودع'),
          value: active == null ? '—' : trData(active.name),
        );
      },
    );
  }
}
