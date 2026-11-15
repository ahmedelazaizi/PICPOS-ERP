import 'package:flutter/material.dart';
import '../../picpos_shell/picpos_surface.dart';

class ProductCardShimmer extends StatelessWidget {
  const ProductCardShimmer({super.key});

  // DEFECT-047: widths are proportional (Flexible) so narrow cards never
  // overflow the row.
  static Widget _bar(BuildContext context, double height) => Container(
        height: height,
        decoration: BoxDecoration(
          color: context.picposHairline.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(4),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Image placeholder
          Expanded(
            flex: 10,
            child: Container(
              decoration: BoxDecoration(
                color: context.picposHairline.withValues(alpha: 0.3),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(16),
                ),
              ),
            ),
          ),

          // Info placeholder
          Expanded(
            flex: 10,
            child: Padding(
              padding: const EdgeInsets.all(8.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  Container(
                    height: 12,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: context.picposHairline.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        flex: 5,
                        child: _bar(context, 14),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        flex: 3,
                        child: _bar(context, 18),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
