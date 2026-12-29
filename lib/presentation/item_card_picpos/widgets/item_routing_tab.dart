import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../data/providers/combo_providers.dart';
import '../../../data/providers/price_list_providers.dart'
    show priceListBranchesProvider;
import '../../../domain/models/product_availability.dart';
import '../../../domain/pricing/line_price_resolver.dart' show PriceChannel;
import '../../picpos_shell/picpos_surface.dart';
import '../../price_lists_picpos/price_list_dialogs.dart'
    show priceChannelLabel;
import '../providers/item_card_actions.dart';
import 'item_combo_tab.dart' show productSetupPending, runProductSetup;

/// «الإتاحة والمحطات»: أين يُباع الصنف، وعلى أيّ محطّةٍ تخرج تذكرتُه.
class ItemRoutingTab extends ConsumerStatefulWidget {
  const ItemRoutingTab({super.key, required this.productId});

  final int productId;

  @override
  ConsumerState<ItemRoutingTab> createState() => _ItemRoutingTabState();
}

class _ItemRoutingTabState extends ConsumerState<ItemRoutingTab> {
  /// صفر: كلُّ الفروع.
  int _branch = 0;

  Future<void> _run(Future<void> Function() write) async {
    await runProductSetup(context, write);
    ref
      ..invalidate(productRoutingProvider(widget.productId))
      ..invalidate(unavailableProductsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(productRoutingProvider(widget.productId));
    final routing = loaded.value;
    if (routing == null) return productSetupPending(loaded);
    final editable = ref.watch(itemCardPermsProvider).value?.edit ?? false;
    final branches = ref.watch(priceListBranchesProvider).value ?? const {};
    final repo = ref.read(productRoutingRepositoryProvider);
    final title = Theme.of(context).textTheme.titleSmall;
    final muted = TextStyle(
        color: context.picposMuted, fontSize: FontScale.bodySmall);

    bool sold(String channel, int branch) => isProductAvailable(routing.rules,
        branchId: branch == 0 ? null : branch, channel: channel);

    Future<void> toggle(String channel, bool on) {
      // ما يساوي القاعدةَ الأعمَّ لا يُكتب: يبقى الصنفُ يتبعها.
      final inherited = isProductAvailable(
        [
          for (final r in routing.rules)
            if (!(r.branchId == _branch && r.channel == channel)) r,
        ],
        branchId: _branch == 0 ? null : _branch,
        channel: channel,
      );
      return _run(() => repo.setAvailability(widget.productId,
          branchId: _branch,
          channel: channel,
          available: on == inherited ? null : on));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('أين يُباع'), style: title),
        const SizedBox(height: 4),
        Text(
            tr('الصنف متاح في كل القنوات ما لم تُطفئ إحداها. المُطفأ لا يظهر ولا يُضاف.'),
            style: muted),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<int>(
                key: const Key('routing_branch'),
                initialValue: _branch,
                isExpanded: true,
                decoration:
                    InputDecoration(labelText: tr('الفرع'), isDense: true),
                items: [
                  DropdownMenuItem(value: 0, child: Text(tr('كل الفروع'))),
                  for (final b in branches.entries)
                    DropdownMenuItem(value: b.key, child: Text(trData(b.value))),
                ],
                onChanged: (v) => setState(() => _branch = v ?? 0),
              ),
            ),
            for (final channel in PriceChannel.all)
              FilterChip(
                key: ValueKey('routing-channel-$channel'),
                label: Text(priceChannelLabel(channel)),
                selected: sold(channel, _branch),
                onSelected:
                    editable ? (on) => toggle(channel, on) : null,
              ),
          ],
        ),
        const SizedBox(height: 20),
        Text(tr('محطة التحضير'), style: title),
        const SizedBox(height: 4),
        Text(tr('تذكرة المطبخ تخرج إلى هذه المحطة بدل محطة التصنيف.'),
            style: muted),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SizedBox(
            width: 280,
            child: DropdownButtonFormField<int?>(
              key: const Key('routing_station'),
              initialValue: routing.stationId,
              isExpanded: true,
              decoration:
                  InputDecoration(labelText: tr('المحطة'), isDense: true),
              items: [
                DropdownMenuItem(
                    value: null, child: Text(tr('محطة التصنيف'))),
                for (final s in routing.stations)
                  DropdownMenuItem(value: s.id, child: Text(trData(s.name))),
              ],
              onChanged: !editable
                  ? null
                  : (id) => _run(() => repo.setStation(widget.productId, id)),
            ),
          ),
        ),
      ],
    );
  }
}
