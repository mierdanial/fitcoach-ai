import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../widgets/fc_card.dart';

/// A column of an [AppDataTable].
class AppColumn<T> {
  final String label;
  final Widget Function(T item) cell;

  /// Value to sort by; null means the column is not sortable.
  final Comparable<Object?> Function(T item)? sortBy;
  final int flex;
  final bool numeric;

  const AppColumn({
    required this.label,
    required this.cell,
    this.sortBy,
    this.flex = 2,
    this.numeric = false,
  });
}

/// A quick filter shown as a chip above the table.
class AppFilter<T> {
  final String label;
  final bool Function(T item) test;

  const AppFilter(this.label, this.test);
}

/// Searchable, filterable, sortable and paginated list of records.
///
/// Wide screens get a real table with sortable headers; phones get compact
/// rows built by [phoneRow], so nothing scrolls sideways.
class AppDataTable<T> extends StatefulWidget {
  final List<T> items;
  final List<AppColumn<T>> columns;
  final String Function(T item)? searchText;
  final String searchHint;
  final List<AppFilter<T>> filters;
  final void Function(T item)? onTap;
  final Widget Function(T item)? trailing;
  final Widget Function(T item) phoneRow;
  final int pageSize;
  final String emptyMessage;

  /// Extra widgets shown next to the search box (e.g. an Invite button).
  final List<Widget> toolbar;

  const AppDataTable({
    super.key,
    required this.items,
    required this.columns,
    required this.phoneRow,
    this.searchText,
    this.searchHint = 'Search',
    this.filters = const [],
    this.onTap,
    this.trailing,
    this.pageSize = 20,
    this.emptyMessage = 'Nothing matches your search.',
    this.toolbar = const [],
  });

  @override
  State<AppDataTable<T>> createState() => _AppDataTableState<T>();
}

class _AppDataTableState<T> extends State<AppDataTable<T>> {
  final _search = TextEditingController();
  int? _filter;
  int? _sortColumn;
  bool _ascending = true;
  int _page = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<T> get _visible {
    final query = _search.text.trim().toLowerCase();
    var rows = widget.items.where((item) {
      if (_filter != null && !widget.filters[_filter!].test(item)) return false;
      if (query.isEmpty || widget.searchText == null) return true;
      return widget.searchText!(item).toLowerCase().contains(query);
    }).toList();
    final sort = _sortColumn == null ? null : widget.columns[_sortColumn!].sortBy;
    if (sort != null) {
      rows.sort((a, b) {
        final result = sort(a).compareTo(sort(b));
        return _ascending ? result : -result;
      });
    }
    return rows;
  }

  void _setSort(int index) => setState(() {
        if (_sortColumn == index) {
          _ascending = !_ascending;
        } else {
          _sortColumn = index;
          _ascending = true;
        }
        _page = 0;
      });

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        final rows = _visible;
        final pages = (rows.length / widget.pageSize).ceil().clamp(1, 1 << 20);
        final page = _page.clamp(0, pages - 1);
        final shown = rows.skip(page * widget.pageSize).take(widget.pageSize).toList();
        final theme = Theme.of(context).textTheme;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.searchText != null || widget.toolbar.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: FcSpace.md),
                child: Row(
                  children: [
                    if (widget.searchText != null)
                      Expanded(
                        child: SizedBox(
                          height: 38,
                          child: TextField(
                            controller: _search,
                            onChanged: (_) => setState(() => _page = 0),
                            decoration: InputDecoration(
                              hintText: widget.searchHint,
                              prefixIcon: const Icon(Icons.search, size: 20),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                              suffixIcon: _search.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Clear search',
                                      icon: const Icon(Icons.close, size: 18),
                                      onPressed: () => setState(() {
                                        _search.clear();
                                        _page = 0;
                                      }),
                                    ),
                            ),
                          ),
                        ),
                      )
                    else
                      const Spacer(),
                    for (final tool in widget.toolbar) ...[const SizedBox(width: FcSpace.sm), tool],
                  ],
                ),
              ),
            if (widget.filters.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: FcSpace.md),
                child: Wrap(
                  spacing: FcSpace.sm,
                  runSpacing: FcSpace.sm,
                  children: [
                    ChoiceChip(
                      label: Text('All (${widget.items.length})'),
                      selected: _filter == null,
                      onSelected: (_) => setState(() {
                        _filter = null;
                        _page = 0;
                      }),
                    ),
                    for (var i = 0; i < widget.filters.length; i++)
                      ChoiceChip(
                        label: Text(
                            '${widget.filters[i].label} (${widget.items.where(widget.filters[i].test).length})'),
                        selected: _filter == i,
                        onSelected: (_) => setState(() {
                          _filter = _filter == i ? null : i;
                          _page = 0;
                        }),
                      ),
                  ],
                ),
              ),
            FcCard(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (wide) _header(theme),
                  if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(FcSpace.xl),
                      child: Text(widget.emptyMessage, textAlign: TextAlign.center, style: theme.bodyMedium),
                    ),
                  for (var i = 0; i < shown.length; i++)
                    _row(shown[i], wide, last: i == shown.length - 1),
                  if (rows.length > widget.pageSize) _pager(theme, page, pages, rows.length),
                ],
              ),
            ),
          ],
        );
      });

  Widget _header(TextTheme theme) => Container(
        color: FitCoachColors.surfaceMuted,
        padding: EdgeInsets.only(left: FcSpace.lg, right: widget.trailing == null ? FcSpace.lg : FcSpace.xs),
        height: 36,
        child: Row(
          children: [
            for (var i = 0; i < widget.columns.length; i++)
              Expanded(
                flex: widget.columns[i].flex,
                child: Align(
                  alignment: widget.columns[i].numeric ? Alignment.centerRight : Alignment.centerLeft,
                  child: widget.columns[i].sortBy == null
                      ? Text(widget.columns[i].label, style: theme.labelSmall?.copyWith(color: FitCoachColors.textMuted))
                      : InkWell(
                          borderRadius: BorderRadius.circular(FcRadius.sm),
                          onTap: () => _setSort(i),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(widget.columns[i].label,
                                  style: theme.labelSmall?.copyWith(
                                      color: _sortColumn == i ? FitCoachColors.textPrimary : FitCoachColors.textMuted)),
                              const SizedBox(width: 2),
                              Icon(
                                _sortColumn != i
                                    ? Icons.unfold_more
                                    : (_ascending ? Icons.arrow_upward : Icons.arrow_downward),
                                size: 14,
                                color: _sortColumn == i ? FitCoachColors.textPrimary : FitCoachColors.textDisabled,
                              ),
                            ]),
                          ),
                        ),
                ),
              ),
            if (widget.trailing != null) const SizedBox(width: 48),
          ],
        ),
      );

  Widget _row(T item, bool wide, {required bool last}) => InkWell(
        onTap: widget.onTap == null ? null : () => widget.onTap!(item),
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          padding: EdgeInsets.fromLTRB(FcSpace.lg, FcSpace.sm, widget.trailing == null ? FcSpace.lg : FcSpace.xs, FcSpace.sm),
          decoration: BoxDecoration(
            border: last ? null : const Border(bottom: BorderSide(color: FitCoachColors.border)),
          ),
          child: Row(
            children: [
              if (wide)
                for (final column in widget.columns)
                  Expanded(
                    flex: column.flex,
                    child: Align(
                      alignment: column.numeric ? Alignment.centerRight : Alignment.centerLeft,
                      child: column.cell(item),
                    ),
                  )
              else
                Expanded(child: widget.phoneRow(item)),
              if (widget.trailing != null) SizedBox(width: 48, child: widget.trailing!(item)),
            ],
          ),
        ),
      );

  Widget _pager(TextTheme theme, int page, int pages, int total) {
    final from = page * widget.pageSize + 1;
    final to = ((page + 1) * widget.pageSize).clamp(0, total);
    return Container(
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: FitCoachColors.border))),
      padding: const EdgeInsets.symmetric(horizontal: FcSpace.lg, vertical: FcSpace.xs),
      child: Row(
        children: [
          Expanded(child: Text('$from–$to of $total', style: theme.bodySmall)),
          IconButton(
            tooltip: 'Previous page',
            onPressed: page == 0 ? null : () => setState(() => _page = page - 1),
            icon: const Icon(Icons.chevron_left),
          ),
          Text('${page + 1} / $pages', style: theme.bodySmall),
          IconButton(
            tooltip: 'Next page',
            onPressed: page >= pages - 1 ? null : () => setState(() => _page = page + 1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }
}
