import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

/// Screen header of the admin app: the gradient [PicPosHeroBar] on a phone
/// (below 600 dp), the page header with its title block on wider screens
/// (design system §2.7). Layout only; the caller supplies what to show.
class AdminHeader extends StatelessWidget {
  const AdminHeader({
    super.key,
    required this.title,
    this.subtitle,
    required this.icon,
    this.status,
    this.onRefresh,
    this.refreshLabel,
    this.showRefresh = false,
  });

  final String title;
  final String? subtitle;
  final IconData icon;

  /// A freshness/connection pill; shown on a light capsule on the phone bar.
  final Widget? status;

  /// With [showRefresh], a refresh action; a null [onRefresh] shows it disabled.
  final VoidCallback? onRefresh;
  final String? refreshLabel;
  final bool showRefresh;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth >= PicPosBreakpoints.medium) {
        return PicPosPageHeader(
          title: title,
          subtitle: subtitle,
          icon: icon,
          actions: [
            ?status,
            if (showRefresh)
              IconButton(
                onPressed: onRefresh,
                icon: const Icon(PicPosIcons.sync),
                tooltip: refreshLabel,
              ),
          ],
        );
      }
      return PicPosHeroBar(
        title: title,
        status: status == null ? null : _Capsule(child: status!),
        actions: [
          if (showRefresh)
            PicPosHeaderAction(
              icon: PicPosIcons.sync,
              label: refreshLabel ?? '',
              onPressed: onRefresh,
            ),
        ],
      );
    },
  );
}

/// The status pills are tinted for a light surface; on the dark gradient they
/// sit on a card-coloured capsule so their text keeps its contrast.
class _Capsule extends StatelessWidget {
  const _Capsule({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.picposCard,
      borderRadius: BorderRadius.circular(PicPosRadii.pill),
    ),
    child: Padding(padding: const EdgeInsets.all(2), child: child),
  );
}
