import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

/// One tree for every IME height: resizing never reparents the search field.
class SaleQuickLayout extends StatelessWidget {
  const SaleQuickLayout({
    super.key,
    required this.header,
    required this.messages,
    required this.search,
    required this.tabs,
    required this.catalog,
    required this.invoice,
    required this.showInvoice,
    required this.actions,
    required this.checkout,
    this.suggestions,
  });

  final Widget header,
      messages,
      search,
      tabs,
      catalog,
      invoice,
      actions,
      checkout;
  final Widget? suggestions;
  final bool showInvoice;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboardOpen = media.viewInsets.bottom > 0;
    final compact = keyboardOpen;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= PicPosBreakpoints.expanded;
              final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
              // Keep the catalog in the space actually left by the IME. A minimum
              // height here would push its first row behind the keyboard/checkout.
              final height = box.maxHeight;
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: height),
                  child: IntrinsicHeight(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!keyboardOpen) header,
                        if (!keyboardOpen) messages,
                        search,
                        Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            12,
                            0,
                            12,
                            8,
                          ),
                          child: tabs,
                        ),
                        Expanded(
                          child: Stack(
                            children: [
                              PositionedDirectional(
                                top: 0,
                                bottom: 0,
                                start: 0,
                                end: wide ? 396 : 0,
                                child: Offstage(
                                  offstage:
                                      (!wide && showInvoice) || keyboardOpen,
                                  child: catalog,
                                ),
                              ),
                              PositionedDirectional(
                                top: 0,
                                bottom: 0,
                                end: 0,
                                start: wide ? null : 0,
                                width: wide ? 380 : null,
                                child: Offstage(
                                  offstage: !wide && !showInvoice,
                                  child: SingleChildScrollView(child: invoice),
                                ),
                              ),
                              if (suggestions != null)
                                PositionedDirectional(
                                  top: 0,
                                  start: 0,
                                  end: wide ? 396 : 0,
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxHeight: height * .45,
                                    ),
                                    child: Offstage(
                                      offstage: !wide && showInvoice,
                                      child: suggestions,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (!compact) actions,
        checkout,
      ],
    );
  }
}
