import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/readable_colors.dart';
import '../../../core/utils/number_utils.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/models/offer_rules.dart';
import '../../pos/providers/cart_controller.dart';
import '../../pos/providers/cart_offer_messages.dart';
import '../../pos/providers/pos_notification_provider.dart';
import '../../../core/constants/app_constants.dart';
import '../../picpos_shell/picpos_surface.dart';

typedef _OfferContent = ({String name, double quantity, double price});

/// أصنافُ العرض بأسمائها وأسعارها العاديّة.
final _offerContentProvider = FutureProvider.autoDispose
    .family<List<_OfferContent>, int>((ref, offerId) async {
  final productRepo = ref.watch(productRepositoryProvider);
  final items =
      await ref.watch(offersRepositoryProvider).getOfferItems(offerId);
  return [
    for (final i in items)
      if (await productRepo.getProductById(i.productId) case final p?)
        (name: p.name, quantity: i.quantity, price: p.salePrice),
  ];
});

/// Dialog for viewing and adding active offers to the cart
class PicPosOffersDialog extends ConsumerStatefulWidget {
  const PicPosOffersDialog({super.key});

  /// Static helper to show the dialog
  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (context) => const PicPosOffersDialog(),
    );
  }

  @override
  ConsumerState<PicPosOffersDialog> createState() => _PicPosOffersDialogState();
}

class _PicPosOffersDialogState extends ConsumerState<PicPosOffersDialog> {
  late final Stream<List<Offer>> _offers =
      ref.read(offersRepositoryProvider).watchActiveOffers();
  bool _busy = false;

  /// الساري الآن فقط: التاريخُ والساعاتُ وحدُّ الاستخدام.
  static bool _isLive(Offer offer) {
    final now = DateTime.now();
    return offerStatus(offer,
            now: now, withinTimeWindow: isOfferWithinHours(offer, now)) ==
        OfferStatus.live;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              PhosphorIconsBold.tag,
              color: AppColors.warning,
              size: IconScale.large,
            ),
          ),
          const SizedBox(width: 12),
          Text(tr('العروض')),
        ],
      ),
      content: SizedBox(
        width: 640,
        height: 420,
        child: StreamBuilder<List<Offer>>(
          stream: _offers,
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final offers = snapshot.data!.where(_isLive).toList()
              ..sort((a, b) => a.id.compareTo(b.id));
            if (offers.isEmpty) return const _NoOffers();
            return GridView.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 330,
                mainAxisExtent: 158,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
              ),
              itemCount: offers.length,
              itemBuilder: (context, index) => _OfferCard(
                offer: offers[index],
                onTap: _busy ? null : () => _addOfferToCart(offers[index]),
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('إغلاق')),
        ),
      ],
    );
  }

  /// كلُّ ضغطةٍ طقمٌ واحد؛ الحوارُ يبقى مفتوحاً ليضيف الكاشيرُ أكثر من عرض.
  Future<void> _addOfferToCart(Offer offer) async {
    setState(() => _busy = true);
    try {
      final outcome =
          await ref.read(cartControllerProvider.notifier).applyOffer(offer);
      if (!mounted) return;
      final refusal = offerRefusalMessage(offer, outcome);
      showPosToast(
        context,
        ref,
        refusal ?? offerAddedMessage(offer, ref.read(cartControllerProvider)),
        type: refusal == null
            ? PosNotificationType.success
            : PosNotificationType.warning,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _NoOffers extends StatelessWidget {
  const _NoOffers();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            PhosphorIconsBold.tag,
            size: IconScale.illustrationLarge,
            color: context.picposMuted.withValues(alpha: 0.3),
          ),
          const SizedBox(height: 16),
          Text(
            tr('لا توجد عروض نشطة حالياً'),
            style: TextStyle(color: context.picposMuted),
          ),
        ],
      ),
    );
  }
}

class _OfferCard extends ConsumerWidget {
  const _OfferCard({required this.offer, required this.onTap});

  final Offer offer;
  final VoidCallback? onTap;

  static String _money(double value) =>
      '${value.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}';

  /// ما يأخذه الزبون: سعرُ الباقة، أو قاعدةُ الخصم لبقيّة الأنواع.
  String get _value => switch (offer.offerType) {
        'percentage' => tr('خصم {p0}%',
            {'p0': NumberUtils.formatQuantity(offer.discountValue ?? 0)}),
        'fixed_discount' =>
          tr('خصم {p0}', {'p0': _money(offer.discountValue ?? 0)}),
        'buy_x_get_y' => tr('اشترِ {p0} واحصل على {p1}', {
            'p0': offer.buyQuantity ?? 0,
            'p1': offer.getQuantity ?? 0,
          }),
        _ => _money(offer.offerPrice),
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final content = ref.watch(_offerContentProvider(offer.id)).value ?? const [];
    final isBundle = offer.offerType == 'bundle';
    final normal =
        content.fold<double>(0, (s, i) => s + i.quantity * i.price);
    final inCart = isBundle
        ? ref.watch(cartControllerProvider
            .select((c) => offerInCart(c.items, offer).sets))
        : 0;
    final names = content
        .map((i) => '${i.name} × ${NumberUtils.formatQuantity(i.quantity)}')
        .join(' + ');

    return InkWell(
      key: ValueKey('pos_offer_card_${offer.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.warning.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
        ),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    offer.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: FontScale.body,
                    ),
                  ),
                ),
                if (inCart > 0)
                  Text(
                    tr('في السلة × {p0}', {'p0': inCart}),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: FontScale.caption,
                      color: readableOn(context, AppColors.success),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Expanded(
              child: Text(
                names,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: FontScale.caption,
                  color: readableLabel(context),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(
                        text: _value,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: FontScale.title,
                        ),
                      ),
                      if (isBundle && normal > offer.offerPrice)
                        TextSpan(
                          text: '  ${_money(normal)}',
                          style: TextStyle(
                            fontSize: FontScale.caption,
                            color: readableLabel(context),
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(
                  PhosphorIconsBold.plus,
                  color: readableOn(context, AppColors.success),
                  size: IconScale.medium,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
