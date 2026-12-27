import 'package:expensetracker/models/models.dart';
import 'package:expensetracker/models/summary.dart';
import 'package:expensetracker/state.dart';
import 'package:expensetracker/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({super.key});

  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends ConsumerState<ActivityScreen> {
  final _search = TextEditingController();
  TxType? _type;
  int? _categoryId;
  DateTimeRange? _range;

  bool get _filtering =>
      _search.text.trim().isNotEmpty ||
      _type != null ||
      _categoryId != null ||
      _range != null;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clear() => setState(() {
        _search.clear();
        _type = null;
        _categoryId = null;
        _range = null;
      });

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: _range,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked != null) setState(() => _range = picked);
  }

  Future<void> _pickCategory() async {
    final categories = ref.read(categoriesProvider);
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          for (final c in categories)
            ListTile(
              leading: CategoryAvatar(c, size: 36),
              title: Text(c.name),
              onTap: () => Navigator.pop(ctx, c.id),
            ),
        ],
      ),
    );
    if (picked != null) setState(() => _categoryId = picked);
  }

  String _dayLabel(DateTime day) {
    final now = DateTime.now();
    if (day == DateTime(now.year, now.month, now.day)) return 'Today';
    if (day == DateTime(now.year, now.month, now.day - 1)) return 'Yesterday';
    return (day.year == now.year ? DateFormat.MMMEd() : DateFormat.yMMMEd())
        .format(day);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currency = ref.watch(settingsProvider).currency;
    final categories = ref.watch(categoryMapProvider);
    final all = ref.watch(transactionsProvider);
    // A category deleted elsewhere must not leave an invisible filter on.
    final categoryId = categories.containsKey(_categoryId) ? _categoryId : null;
    final filter = TxFilter(
      query: _search.text,
      type: _type,
      categoryId: categoryId,
      from: _range?.start,
      to: _range?.end,
    );
    final shown = all
        .where((t) => filter.matches(t, categories[t.categoryId]?.name ?? ''))
        .toList();
    final rows = <Object>[
      for (final MapEntry(:key, :value) in groupByDay(shown).entries) ...[
        (day: key, total: value.fold(0, (sum, t) => sum + t.signedMinor)),
        ...value,
      ],
    ];
    final range = _range;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search transactions',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => setState(_search.clear),
                    ),
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            spacing: 8,
            children: [
              FilterChip(
                label: const Text('Expenses'),
                selected: _type == TxType.expense,
                onSelected: (on) =>
                    setState(() => _type = on ? TxType.expense : null),
              ),
              FilterChip(
                label: const Text('Income'),
                selected: _type == TxType.income,
                onSelected: (on) =>
                    setState(() => _type = on ? TxType.income : null),
              ),
              InputChip(
                avatar: const Icon(Icons.category_outlined, size: 18),
                label: Text(categories[categoryId]?.name ?? 'Category'),
                selected: categoryId != null,
                showCheckmark: false,
                onPressed: _pickCategory,
                onDeleted: categoryId == null
                    ? null
                    : () => setState(() => _categoryId = null),
              ),
              InputChip(
                avatar: const Icon(Icons.date_range_rounded, size: 18),
                label: Text(range == null
                    ? 'Dates'
                    : '${DateFormat.MMMd().format(range.start)} – ${DateFormat.MMMd().format(range.end)}'),
                selected: range != null,
                showCheckmark: false,
                onPressed: _pickRange,
                onDeleted:
                    range == null ? null : () => setState(() => _range = null),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: rows.isEmpty
              ? SingleChildScrollView(
                  child: Column(
                    children: [
                      EmptyState(
                        icon: _filtering
                            ? Icons.search_off_rounded
                            : Icons.receipt_long_rounded,
                        title:
                            _filtering ? 'No matches' : 'No transactions yet',
                        message: _filtering
                            ? 'Try a different search or fewer filters.'
                            : 'Everything you add will be listed here.',
                      ),
                      if (_filtering)
                        TextButton(
                            onPressed: _clear,
                            child: const Text('Clear filters')),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: rows.length,
                  itemBuilder: (context, i) => switch (rows[i]) {
                    final Tx tx => TxTile(tx),
                    (day: final DateTime day, total: final int total) => Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 24, 4),
                        child: Row(
                          children: [
                            Expanded(
                                child: Text(_dayLabel(day),
                                    style: theme.textTheme.titleSmall)),
                            Text(currency.format(total),
                                style: TextStyle(
                                    color: theme.colorScheme.onSurfaceVariant)),
                          ],
                        ),
                      ),
                    _ => const SizedBox.shrink(),
                  },
                ),
        ),
      ],
    );
  }
}
