import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart' show manualInstitutionId;
import '../../../core/money/money.dart';
import '../../../core/providers.dart';
import '../../accounts/domain/account_models.dart';
import 'category_picker.dart';

Future<void> showAddTransactionSheet(BuildContext context) =>
    showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => const AddTransactionSheet());

class AddTransactionSheet extends ConsumerStatefulWidget {
  const AddTransactionSheet({super.key});

  @override
  ConsumerState<AddTransactionSheet> createState() => _AddTransactionSheetState();
}

class _AddTransactionSheetState extends ConsumerState<AddTransactionSheet> {
  final _form = GlobalKey<FormState>();
  final _payee = TextEditingController();
  final _amount = TextEditingController();
  final _description = TextEditingController();
  var _isExpense = true;
  String? _accountId;
  String? _categoryId;
  String? _categoryName;
  var _date = DateUtils.dateOnly(DateTime.now());
  var _saving = false;

  @override
  void dispose() {
    for (final c in [_payee, _amount, _description]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _currency {
    final accounts = ref.read(accountsProvider).value ?? const <AccountView>[];
    return accounts.firstWhere((a) => a.account.id == _accountId, orElse: () => accounts.first).account.currency;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final parsed = Money.tryParse(_amount.text, _currency)!.abs();
    await ref
        .read(transactionsRepositoryProvider)
        .addManual(
          accountId: _accountId!,
          bookedOn: _date,
          amount: _isExpense ? -parsed : parsed,
          payee: _payee.text,
          description: _description.text,
          categoryId: _categoryId,
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    // Synced accounts get their transactions from the bank.
    final accounts = [
      for (final a in ref.watch(accountsProvider).value ?? const <AccountView>[])
        if (a.account.institutionId == manualInstitutionId) a,
    ];
    _accountId ??= accounts.isEmpty ? null : accounts.first.account.id;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('New transaction', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 16),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Expense'), icon: Icon(Icons.arrow_upward)),
                  ButtonSegment(value: false, label: Text('Income'), icon: Icon(Icons.arrow_downward)),
                ],
                selected: {_isExpense},
                onSelectionChanged: (s) => setState(() => _isExpense = s.first),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Amount', suffixText: _accountId == null ? null : _currency),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return 'Enter an amount';
                  final m = Money.tryParse(v, _currency);
                  if (m == null) return 'Not a valid amount';
                  return m.isZero ? 'Amount cannot be zero' : null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _payee,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: _isExpense ? 'Payee' : 'From'),
                validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _accountId,
                decoration: const InputDecoration(labelText: 'Account'),
                items: [
                  for (final a in accounts)
                    DropdownMenuItem(value: a.account.id, child: Text('${a.account.name} (${a.account.currency})')),
                ],
                onChanged: (v) => setState(() => _accountId = v),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.label_outline),
                      label: Text(_categoryName ?? 'Category (auto)', overflow: TextOverflow.ellipsis),
                      onPressed: () async {
                        final pick = await showCategoryPicker(context, incoming: !_isExpense);
                        if (pick == null) return;
                        final groups = ref.read(categoriesProvider).value ?? const [];
                        final name = groups
                            .expand((g) => g.categories)
                            .where((c) => c.id == pick.categoryId)
                            .map((c) => c.name)
                            .firstOrNull;
                        setState(() {
                          _categoryId = pick.categoryId;
                          _categoryName = name;
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.event),
                    label: Text(DateFormat.MMMd().format(_date)),
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(2000),
                        lastDate: DateTime.now().add(const Duration(days: 365)),
                      );
                      if (d != null) setState(() => _date = d);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _description,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
              ),
              const SizedBox(height: 20),
              FilledButton(onPressed: _saving ? null : _save, child: const Text('Save')),
            ],
          ),
        ),
      ),
    );
  }
}
