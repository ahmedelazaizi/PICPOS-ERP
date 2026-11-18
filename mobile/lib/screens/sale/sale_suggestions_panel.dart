import 'package:flutter/material.dart';

import '../../l10n/strings.dart';
import '../common.dart';

class SaleSuggestionsPanel extends StatelessWidget {
  const SaleSuggestionsPanel({
    super.key,
    required this.suggestions,
    required this.highlight,
    required this.noResults,
    required this.strings,
    required this.onSelected,
  });

  final List<Map<String, Object?>> suggestions;
  final int highlight;
  final bool noResults;
  final S strings;
  final ValueChanged<Map<String, Object?>> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const Key('search.suggestions'),
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      color: scheme.surface,
      child: SingleChildScrollView(
        child: Column(
          children: [
            if (noResults)
              Padding(
                key: const Key('search.noResults'),
                padding: const EdgeInsets.all(16),
                child: Text(strings.t('searchNoResults')),
              ),
            for (var i = 0; i < suggestions.length; i++)
              InkWell(
                key: ValueKey('suggestion-${suggestions[i]['globalId']}'),
                onTap: () => onSelected(suggestions[i]),
                child: Container(
                  color: i == highlight ? scheme.primaryContainer : null,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${suggestions[i]['name']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if ('${suggestions[i]['barcode'] ?? ''}'.isNotEmpty)
                              Text(
                                '${suggestions[i]['barcode']}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        ),
                      ),
                      Text(money((suggestions[i]['salePrice'] as num?) ?? 0)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
