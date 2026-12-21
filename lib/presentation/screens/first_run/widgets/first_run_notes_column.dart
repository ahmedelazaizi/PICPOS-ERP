// عمودُ «ملاحظات هذه الخطوة»: بطاقاتٌ من `firstRunStepNotes`. بجانب النموذج
// عند العرض ≥ 1440، ويُطوى تحته دون ذلك (`FirstRunNotesColumn` نفسُه في الحالين).
import 'package:flutter/material.dart';

import '../../../../core/i18n/tr.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../first_run_step_notes.dart';
import 'first_run_callout.dart';

/// العرضُ الأدنى لوضع العمود بجانب النموذج.
const double kFirstRunNotesSideMinWidth = 1440;

/// عرضُ العمود حين يكون بجانب النموذج.
const double kFirstRunNotesWidth = 300;

class FirstRunNotesColumn extends StatelessWidget {
  const FirstRunNotesColumn({super.key, required this.notes});

  final List<FirstRunNote> notes;

  @override
  Widget build(BuildContext context) {
    if (notes.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const Key('first_run_notes'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            tr('ملاحظات هذه الخطوة'),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: context.picposMuted,
            ),
          ),
        ),
        for (final n in notes)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FirstRunCallout(
              title: n.title,
              body: n.body,
              tone: n.tone,
              icon: n.icon,
            ),
          ),
      ],
    );
  }
}
