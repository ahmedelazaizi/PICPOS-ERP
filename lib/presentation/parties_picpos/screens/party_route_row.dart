// المرحلة و — خليّةُ «المسار» في صفّ العميل: المسارُ فوقَ «المنطقة · المندوب».
//
// المندوبُ **مشتقٌّ** من مسار العميل الحاليّ ولا يُخزَّن على الطرف؛ والإسنادُ
// يمرّ بقاعدة «مسارٌ واحدٌ للعميل» في المحرّك.

import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../domain/models/picpos_party_view.dart';
import '../../picpos_shell/b/picpos_b.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_surface.dart';

class PartyRouteRow extends StatelessWidget {
  const PartyRouteRow({super.key, required this.party, this.onAssign});

  final PicPosPartyCard party;

  /// `null` = بلا صلاحيّة إدارة التوزيع — يُعرَض ولا يُسنَد.
  final void Function(PicPosPartyCard)? onAssign;

  @override
  Widget build(BuildContext context) {
    // J3 — العميلُ النقديُّ متاحٌ على كلّ المسارات (استثناءُ قاعدة المسار
    // الواحد) فلا يُسنَد إلى مسارٍ بعينه.
    final everyRoute = party.isCashCustomer;
    final onRoute = !everyRoute && party.routeName != null;
    final title = everyRoute
        ? tr('متاح على كل المسارات والمناطق')
        : party.routeName ?? tr('ليس على مسار');
    final muted = TextStyle(
      fontSize: FontScale.micro,
      fontWeight: FontWeight.w600,
      color: context.picposMuted,
    );
    Widget detail(String? value) => Flexible(
      child: Text(
        value ?? '—',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: muted,
      ),
    );

    return Row(
      key: Key('party-route-${party.id}'),
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: everyRoute ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: onRoute
                    ? TextStyle(
                        fontSize: FontScale.caption,
                        fontWeight: FontWeight.w800,
                        color: context.picposText,
                      )
                    : muted,
              ),
              if (onRoute)
                Tooltip(
                  message:
                      '${tr('المنطقة')}: ${party.areaName ?? '—'} · '
                      '${tr('المندوب')}: ${party.repName ?? '—'}',
                  child: Row(
                    children: [
                      detail(party.areaName),
                      Text(' · ', style: muted),
                      detail(party.repName),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (onAssign != null && !everyRoute)
          PicPosIconButton(
            key: Key('party-assign-route-${party.id}'),
            dense: true,
            icon: PhosphorIconsBold.path,
            tooltip: tr('إسناد إلى مسار'),
            onPressed: () => onAssign!(party),
          ),
      ],
    );
  }
}
