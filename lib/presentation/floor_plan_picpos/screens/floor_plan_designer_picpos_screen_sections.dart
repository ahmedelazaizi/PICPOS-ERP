part of 'floor_plan_designer_picpos_screen.dart';

extension _FloorPlanDesignerPicposScreenSectionsX on _FloorPlanDesignerPicposScreenState {
  Widget _divider() => Container(
        width: 1,
        height: 24,
        margin: const EdgeInsets.symmetric(horizontal: 6),
        color: context.picposHairline.withValues(alpha: 0.4),
      );
}
