import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/design_system/spacing.dart';
import 'package:picpos_erp/core/design_system/type_scale.dart';

void main() {
  test('font roles and explicitly retained emphasis values are stable', () {
    expect(
      [
        FontScale.micro,
        FontScale.caption,
        FontScale.bodySmall,
        FontScale.body,
        FontScale.bodyLarge,
        FontScale.title,
        FontScale.section,
        FontScale.metric,
        FontScale.metricLarge,
        FontScale.display,
      ],
      [11, 12, 13, 14, 15, 16, 18, 20, 28, 32],
    );
    expect(
      [
        FontScale.emphasisSmall,
        FontScale.emphasisMedium,
        FontScale.emphasisLarge,
        FontScale.emphasisDisplay,
      ],
      [21, 25, 30, 38],
    );
  });

  test('every documented transitional font value remains available', () {
    expect(
      [
        FontScale.compat105,
        FontScale.compat115,
        FontScale.compat125,
        FontScale.compat135,
        FontScale.compat145,
        FontScale.compat95,
      ],
      [10.5, 11.5, 12.5, 13.5, 14.5, 9.5],
    );
  });

  test('icon roles reuse matching IconSizes without changing the scale', () {
    expect(
      [
        IconScale.micro,
        IconScale.compact,
        IconScale.small,
        IconScale.action,
        IconScale.medium,
        IconScale.large,
        IconScale.illustration,
        IconScale.illustrationLarge,
      ],
      [IconSizes.xs, 14, IconSizes.sm, 18, IconSizes.md, IconSizes.lg, 48, 64],
    );
  });
}
