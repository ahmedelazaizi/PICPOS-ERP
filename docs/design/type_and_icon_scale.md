# Type and icon scale

`FontScale` and `IconScale` in `lib/core/design_system/type_scale.dart` are the
central roles for font and icon drawing sizes. Use the role that describes the
content (micro/caption/body/title/section/metric/display) rather than adding a
new literal. `IconScale` is for drawing only; use `TouchTargets` in
`spacing.dart` for interactive hit areas.

The font scale includes explicit emphasis sizes (21, 25, 30, 38) for existing
design needs. `compat*` values preserve fractional sizes temporarily and must
be removed by assigning each usage to its intended role during a later,
visually reviewed migration.

Do not introduce a new numeric literal for `fontSize`, `Icon.size`, or
`iconSize` outside these constants. The structural ratchet records current
literal uses; it intentionally does not migrate existing screens. For each
later migration, replace literals with the matching role, verify the visual
result, and update the baseline downward with the structural test's explicit
`UPDATE_FONT_ICON_BASELINE=1` mode.
