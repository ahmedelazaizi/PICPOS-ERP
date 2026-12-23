part of 'floor_plan_canvas_picpos.dart';

/// اسمُ نوعِ المعلَم بالعربيّة.
String floorPlanKindLabel(String kind) => switch (kind) {
      'wall' => tr('جدار'),
      'door' => tr('باب'),
      'bar' => tr('بار'),
      'kitchen' => tr('مطبخ'),
      'pillar' => tr('عمود'),
      'text' => tr('نصّ'),
      _ => kind,
    };
