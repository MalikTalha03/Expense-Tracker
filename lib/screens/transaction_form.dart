import 'package:expensetracker/models/models.dart';
import 'package:expensetracker/screens/categories.dart';
import 'package:expensetracker/state.dart';
import 'package:expensetracker/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

Future<void> showTransactionForm(BuildContext context, {Tx? existing}) =>
    Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => TransactionForm(existing: existing),
    ));

class TransactionForm extends ConsumerStatefulWidget {
  const TransactionForm({super.key, this.existing});
  final Tx? existing;

  @override
  ConsumerState<TransactionForm> createState() => _TransactionFormState();
}

class _TransactionFormState extends ConsumerState<TransactionForm> {
  final _amount = TextEditingController();
  final _title = TextEditingController();
  final _note = TextEditingController();
  late TxType _type = widget.existing?.type ?? TxType.expense;
  late DateTime _date = widget.existing?.date ?? DateTime.now();
  late int? _categoryId = widget.existing?.categoryId;
  String? _amountError;
  bool _categoryError = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final tx = widget.existing;
    if (tx == null) return;
    _amount.text = ref.read(settingsProvider).currency.toInput(tx.amountMinor);
    _note.text = tx.note;
    // An untitled entry is saved under its category's name; keep it untitled.
    final category = ref.read(categoryMapProvider)[tx.categoryId];
    if (tx.title != category?.name) _title.text = tx.title;
  }

  @override
  void dispose() {
    _amount.dispose();
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(now) ? now : _date,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (picked == null) return;
    setState(() => _date = DateTime(
        picked.year, picked.month, picked.day, _date.hour, _date.minute));
  }

  Future<void> _save() async {
    final amount = ref.read(settingsProvider).currency.parse(_amount.text);
    final category = ref.read(categoryMapProvider)[_categoryId];
    setState(() {
      _amountError = amount == null ? 'Enter an amount, like 250 or 99.50' : null;
      _categoryError = category == null;
    });
    if (amount == null || category == null) return;

    setState(() => _saving = true);
    final title = _title.text.trim();
    final tx = Tx(
      id: widget.existing?.id ?? const Uuid().v4(),
      title: title.isEmpty ? category.name : title,
      amountMinor: amount,
      date: _date,
      categoryId: category.id!,
      type: _type,
      note: _note.text.trim(),
    );
    final saved = await guard(
        context, () => ref.read(transactionsProvider.notifier).save(tx));
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currency = ref.watch(settingsProvider).currency;
    final categories = ref.watch(categoriesProvider).where(
        (c) => c.type == _type && (!c.archived || c.id == _categoryId));
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.existing == null ? 'Add transaction' : 'Edit')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                children: [
                  SegmentedButton<TxType>(
                    segments: const [
                      ButtonSegment(
                          value: TxType.expense,
                          label: Text('Expense'),
                          icon: Icon(Icons.north_east_rounded)),
                      ButtonSegment(
                          value: TxType.income,
                          label: Text('Income'),
                          icon: Icon(Icons.south_west_rounded)),
                    ],
                    selected: {_type},
                    onSelectionChanged: (s) => setState(() {
                      _type = s.first;
                      _categoryId = null;
                    }),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _amount,
                    autofocus: widget.existing == null,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: theme.textTheme.headlineMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                    onChanged: (_) {
                      if (_amountError != null) {
                        setState(() => _amountError = null);
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'Amount',
                      prefixText: '${currency.symbol} ',
                      errorText: _amountError,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text('Category', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final c in categories)
                        ChoiceChip(
                          avatar: Icon(c.icon, color: c.color, size: 18),
                          label: Text(c.name),
                          showCheckmark: false,
                          selected: c.id == _categoryId,
                          onSelected: (_) => setState(() {
                            _categoryId = c.id;
                            _categoryError = false;
                          }),
                        ),
                      ActionChip(
                        avatar: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('New'),
                        onPressed: () => showCategoryEditor(context, type: _type),
                      ),
                    ],
                  ),
                  if (_categoryError)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('Pick a category',
                          style: TextStyle(color: theme.colorScheme.error)),
                    ),
                  const SizedBox(height: 16),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.calendar_today_rounded),
                    title: Text(DateFormat.yMMMEd().format(_date)),
                    trailing: const Text('Change'),
                    onTap: _pickDate,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _title,
                    maxLength: 50,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                        labelText: 'Title (optional)', counterText: ''),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _note,
                    maxLength: 200,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                        labelText: 'Note (optional)', counterText: ''),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: const Text('Save'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
