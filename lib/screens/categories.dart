import 'package:expensetracker/models/models.dart';
import 'package:expensetracker/state.dart';
import 'package:expensetracker/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});

  Future<void> _remove(BuildContext context, WidgetRef ref, Category c) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${c.name}?'),
        content: const Text(
            'You can no longer pick it. Transactions already using it are kept.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove')),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await guard(context, () => ref.read(categoriesProvider.notifier).remove(c));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(categoriesProvider).where((c) => !c.archived);
    return Scaffold(
      appBar: AppBar(title: const Text('Categories')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showCategoryEditor(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New category'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 96),
        children: [
          for (final type in TxType.values) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(type == TxType.expense ? 'Expenses' : 'Income',
                  style: Theme.of(context).textTheme.titleSmall),
            ),
            for (final c in active.where((c) => c.type == type))
              ListTile(
                leading: CategoryAvatar(c),
                title: Text(c.name),
                onTap: () => showCategoryEditor(context, existing: c),
                trailing: IconButton(
                  tooltip: 'Remove ${c.name}',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => _remove(context, ref, c),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

Future<void> showCategoryEditor(BuildContext context,
        {Category? existing, TxType type = TxType.expense}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _CategoryEditor(existing: existing, type: type),
    );

class _CategoryEditor extends ConsumerStatefulWidget {
  const _CategoryEditor({this.existing, required this.type});
  final Category? existing;
  final TxType type;

  @override
  ConsumerState<_CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends ConsumerState<_CategoryEditor> {
  late final _name = TextEditingController(text: widget.existing?.name);
  late TxType _type = widget.existing?.type ?? widget.type;
  late String _icon = widget.existing?.iconKey ?? 'other';
  late int _color = widget.existing?.colorValue ?? categoryColors.first;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final taken = ref.read(categoriesProvider).any((c) =>
        !c.archived &&
        c.id != widget.existing?.id &&
        c.type == _type &&
        c.name.toLowerCase() == name.toLowerCase());
    setState(() => _error = name.isEmpty
        ? 'Give it a name'
        : taken
            ? 'You already have a category with this name'
            : null);
    if (_error != null) return;
    final saved = await guard(
      context,
      () => ref.read(categoriesProvider.notifier).save(Category(
            id: widget.existing?.id,
            name: name,
            iconKey: _icon,
            colorValue: _color,
            type: _type,
            budgetMinor: widget.existing?.budgetMinor,
          )),
    );
    if (saved && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            maxLength: 24,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
                labelText: 'Category name', errorText: _error, counterText: ''),
          ),
          // Changing the type later would contradict existing transactions.
          if (widget.existing == null) ...[
            const SizedBox(height: 16),
            SegmentedButton<TxType>(
              segments: const [
                ButtonSegment(value: TxType.expense, label: Text('Expense')),
                ButtonSegment(value: TxType.income, label: Text('Income')),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
          ],
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final (i, value) in categoryColors.indexed)
                IconButton(
                  tooltip: 'Color ${i + 1}',
                  isSelected: value == _color,
                  onPressed: () => setState(() => _color = value),
                  icon: Icon(Icons.circle, color: Color(value), size: 32),
                  selectedIcon:
                      Icon(Icons.check_circle, color: Color(value), size: 32),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final entry in categoryIcons.entries)
                IconButton(
                  tooltip: entry.key,
                  isSelected: entry.key == _icon,
                  onPressed: () => setState(() => _icon = entry.key),
                  icon: Icon(entry.value, color: scheme.onSurfaceVariant),
                  selectedIcon: Icon(entry.value, color: Color(_color)),
                  style: IconButton.styleFrom(
                      backgroundColor: entry.key == _icon
                          ? Color(_color).withValues(alpha: 0.2)
                          : null),
                ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _save, child: const Text('Save category')),
        ],
      ),
    );
  }
}
