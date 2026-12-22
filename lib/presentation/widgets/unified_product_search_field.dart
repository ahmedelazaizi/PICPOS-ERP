import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart'
    show ProductSearchIndex;
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/constants/app_constants.dart';
import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import 'unified_search_barcode_hook.dart';

/// Option wrapper: `item == null` is the «no results» row.
class _Opt<T> {
  const _Opt(this.item);
  final T? item;
}

/// ONE inline product search field for invoice-like screens: type a name
/// fragment (Arabic-normalised, multi-word AND) or scan/enter a barcode.
///
/// * predictive dropdown (max [maxSuggestions]) showing name, price, stock
///   and barcode; keyboard Up/Down/Enter and mouse click select;
/// * Enter on an exact barcode calls [onSelected] immediately (scanner burst
///   + Enter never needs the dropdown);
/// * Enter with a highlighted suggestion selects it;
/// * Enter with no match calls [onNoMatch] (e.g. open the advanced picker);
/// * [onAdvancedSearch], when given, renders a small «بحث متقدم» icon button.
///
/// The caller owns scoping/permissions: it passes only the [items] the user
/// may see (same list the old picker used).
class UnifiedProductSearchField<T extends Object> extends StatefulWidget {
  const UnifiedProductSearchField({
    super.key,
    required this.items,
    required this.nameOf,
    required this.onSelected,
    this.codeOf,
    this.barcodesOf,
    this.priceOf,
    this.stockOf,
    this.onNoMatch,
    this.onAdvancedSearch,
    this.controller,
    this.focusNode,
    this.textFieldKey,
    this.hintText,
    this.style,
    this.decoration,
    this.maxSuggestions = 8,
  });

  final List<T> items;
  final String Function(T) nameOf;
  final String Function(T)? codeOf;
  final Iterable<String> Function(T)? barcodesOf;
  final double Function(T)? priceOf;
  final double? Function(T)? stockOf;
  final void Function(T item) onSelected;
  final void Function(String query)? onNoMatch;
  final VoidCallback? onAdvancedSearch;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final Key? textFieldKey;
  final String? hintText;
  final TextStyle? style;
  final InputDecoration? decoration;
  final int maxSuggestions;

  @override
  State<UnifiedProductSearchField<T>> createState() =>
      _UnifiedProductSearchFieldState<T>();
}

class _UnifiedProductSearchFieldState<T extends Object>
    extends State<UnifiedProductSearchField<T>> {
  late TextEditingController _controller;
  late FocusNode _focus;
  bool _ownsController = false;
  bool _ownsFocus = false;
  late ProductSearchIndex<T> _index;
  late Map<String, T> _byBarcode;
  List<T>? _indexedFor;
  double _fieldWidth = 420;

  @override
  void initState() {
    super.initState();
    _bindControllers();
    _reindex();
  }

  void _bindControllers() {
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? TextEditingController();
    _ownsFocus = widget.focusNode == null;
    _focus = widget.focusNode ?? FocusNode();
  }

  void _reindex() {
    final items = widget.items;
    _indexedFor = items;
    _index = ProductSearchIndex<T>(
      items,
      name: widget.nameOf,
      code: widget.codeOf,
      barcodes: widget.barcodesOf,
    );
    _byBarcode = {};
    final of = widget.barcodesOf;
    if (of != null) {
      for (final p in items) {
        for (final b in of(p)) {
          final k = normalizeUnifiedSearchBarcode(b);
          if (k.isNotEmpty) _byBarcode.putIfAbsent(k, () => p);
        }
      }
    }
  }

  @override
  void didUpdateWidget(covariant UnifiedProductSearchField<T> old) {
    super.didUpdateWidget(old);
    if (!identical(_indexedFor, widget.items)) _reindex();
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    if (_ownsFocus) _focus.dispose();
    super.dispose();
  }

  Iterable<_Opt<T>> _options(TextEditingValue v) {
    final q = v.text.trim();
    if (q.isEmpty) return const [];
    final hits = _index.search(q, limit: widget.maxSuggestions);
    if (hits.isEmpty) {
      return q.runes.length >= _index.minQueryLength
          ? [const _Opt(null)]
          : const [];
    }
    return [for (final h in hits) _Opt<T>(h)];
  }

  void _commit(T item) {
    widget.onSelected(item);
    // Owned controllers are cleared here; caller-owned ones are the caller's
    // to clear (the quick-add row clears after adding the line).
    if (_ownsController) _controller.clear();
  }

  void _submit(VoidCallback selectHighlighted) {
    final q = _controller.text.trim();
    if (q.isEmpty) {
      widget.onNoMatch?.call('');
      return;
    }
    final exact = _byBarcode[normalizeUnifiedSearchBarcode(q)];
    if (exact != null) {
      _commit(exact);
      return;
    }
    if (_options(_controller.value).any((o) => o.item != null)) {
      selectHighlighted();
      return;
    }
    widget.onNoMatch?.call(q);
  }

  @override
  Widget build(BuildContext context) {
    final field = LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth.isFinite && c.maxWidth > 0) {
          _fieldWidth = c.maxWidth < 320 ? 320 : c.maxWidth;
        }
        return RawAutocomplete<_Opt<T>>(
          textEditingController: _controller,
          focusNode: _focus,
          optionsBuilder: _options,
          displayStringForOption: (o) => '',
          onSelected: (o) {
            final item = o.item;
            if (item != null) _commit(item);
          },
          fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) =>
              TextField(
            key: widget.textFieldKey,
            controller: controller,
            focusNode: focusNode,
            style: widget.style,
            decoration: widget.decoration ??
                InputDecoration(
                  isDense: true,
                  hintText: widget.hintText ?? tr('امسح الباركود أو اكتب اسم الصنف…'),
                  prefixIcon:
                      const Icon(PhosphorIconsBold.magnifyingGlass, size: IconScale.action),
                ),
            onSubmitted: (_) => _submit(onFieldSubmitted),
          ),
          optionsViewBuilder: (context, onSelected, options) => Align(
            alignment: AlignmentDirectional.topStart,
            child: Material(
              elevation: 6,
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: _fieldWidth,
                  minWidth: _fieldWidth,
                  maxHeight: 54.0 * widget.maxSuggestions,
                ),
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  itemCount: options.length,
                  itemBuilder: (context, i) {
                    final o = options.elementAt(i);
                    return _OptionRow<T>(
                      option: o,
                      highlighted:
                          AutocompleteHighlightedOption.of(context) == i,
                      owner: widget,
                      onTap: () => onSelected(o),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
    if (widget.onAdvancedSearch == null) return field;
    return Row(
      children: [
        Expanded(child: field),
        IconButton(
          tooltip: tr('بحث متقدم'),
          onPressed: widget.onAdvancedSearch,
          icon: const Icon(PhosphorIconsBold.funnel, size: IconScale.action),
        ),
      ],
    );
  }
}

class _OptionRow<T extends Object> extends StatelessWidget {
  const _OptionRow({
    required this.option,
    required this.highlighted,
    required this.owner,
    required this.onTap,
  });

  final _Opt<T> option;
  final bool highlighted;
  final UnifiedProductSearchField<T> owner;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = option.item;
    if (item == null) {
      return Padding(
        padding: const EdgeInsets.all(14),
        child: Text(tr('لا توجد نتائج'),
            style: TextStyle(color: theme.hintColor, fontSize: FontScale.compat125)),
      );
    }
    if (highlighted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Scrollable.ensureVisible(context);
      });
    }
    final barcodes = owner.barcodesOf?.call(item).where((b) => b.isNotEmpty);
    final price = owner.priceOf?.call(item);
    final stock = owner.stockOf?.call(item);
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 54,
        color: highlighted ? theme.colorScheme.primary.withValues(alpha: .12) : null,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(owner.nameOf(item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: FontScale.bodySmall, fontWeight: FontWeight.w700)),
                  if (barcodes != null && barcodes.isNotEmpty)
                    Text(barcodes.first,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(fontSize: FontScale.micro, color: theme.hintColor)),
                ],
              ),
            ),
            if (price != null)
              Text(price.toStringAsFixed(AppConstants.decimalPlaces),
                  style: const TextStyle(
                      fontSize: FontScale.compat125, fontWeight: FontWeight.w700)),
            if (stock != null) ...[
              const SizedBox(width: 12),
              Text('${tr('المخزون')}: ${stock.toStringAsFixed(stock == stock.roundToDouble() ? 0 : 2)}',
                  style: TextStyle(fontSize: FontScale.micro, color: theme.hintColor)),
            ],
          ],
        ),
      ),
    );
  }
}
