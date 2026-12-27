// أفعالُ لوحة المختار (B1) مع حجز موضع زرّ المساعد العائم.
//
// اللوحةُ في نهاية السطر (يسارَ العربيّة) وأسفلُها يقع تحت الزرّ العائم في
// موضعه الافتراضيّ، فكان آخرُ فعلٍ («حذف») مغطّىً. السطرُ الأخيرُ وحدَه
// يُزاح عن النهاية؛ ما فوقه يبقى بعرض اللوحة.
import 'package:flutter/material.dart';

import '../picpos_shell/b/picpos_b.dart';

/// ما يُخلى في نهاية السطر الأخير: الزرُّ (٤٨) وهامشُه (١٢) مطروحاً منهما
/// حشوُ الصفحة واللوحة.
const double kBPanelFabInset = 36;

/// أزرارٌ زوجاً زوجاً كشبكة [PicPosDetailPanel]، و[PicPosWideAction] بسطرها.
/// تُمرَّر وحيدةً: `actions: [PicPosWideAction(BPanelActions(actions: …))]`.
class BPanelActions extends StatelessWidget {
  const BPanelActions({super.key, required this.actions});

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final rows = <List<Widget>>[];
    var open = false;
    for (final action in actions) {
      if (action is PicPosWideAction) {
        rows.add([action]);
        open = false;
      } else if (open) {
        rows.last.add(action);
        open = false;
      } else {
        rows.add([action]);
        open = true;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, row) in rows.indexed)
          Padding(
            padding: EdgeInsetsDirectional.only(
              top: i == 0 ? 0 : 8,
              end: i == rows.length - 1 ? kBPanelFabInset : 0,
            ),
            child: Row(
              children: [
                for (final (j, action) in row.indexed) ...[
                  if (j > 0) const SizedBox(width: 8),
                  Expanded(child: action),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
