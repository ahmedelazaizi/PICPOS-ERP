import 'package:flutter/material.dart';
import '../tokens.dart';

class PicPosSegmentedTabs extends StatelessWidget {
  const PicPosSegmentedTabs({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
  });
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(PicPosSpacing.xs),
    decoration: BoxDecoration(
      color: PicPosTokens.hairline,
      borderRadius: BorderRadius.circular(PicPosRadii.tile),
    ),
    child: Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: SizedBox(
              height: PicPosTargets.min,
              child: TextButton(
                onPressed: () => onSelected(i),
                style: TextButton.styleFrom(
                  backgroundColor: i == selectedIndex
                      ? Colors.white
                      : Colors.transparent,
                  foregroundColor: i == selectedIndex
                      ? PicPosTokens.brandBlue
                      : PicPosTokens.inkMuted,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(PicPosRadii.chip),
                  ),
                ),
                child: Text(
                  labels[i],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
