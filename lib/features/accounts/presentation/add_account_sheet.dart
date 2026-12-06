import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/providers.dart';
import '../domain/account_models.dart';

Future<void> showAddAccountSheet(BuildContext context) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => const AddAccountSheet(),
    );

const supportedCurrencies = ['EUR', 'USD', 'GBP', 'CHF', 'CAD', 'BRL', 'JPY'];

class AddAccountSheet extends ConsumerStatefulWidget {
  const AddAccountSheet({super.key});

  @override
  ConsumerState<AddAccountSheet> createState() => _AddAccountSheetState();
}

class _AddAccountSheetState extends ConsumerState<AddAccountSheet> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _balance = TextEditingController();
  final _limit = TextEditingController();
  final _mask = TextEditingController();
  var _type = AccountType.checking;
  late var _currency = ref.read(baseCurrencyProvider);
  var _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _balance, _limit, _mask]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _money(String? v, {bool required = true}) {
    if (v == null || v.trim().isEmpty) return required ? 'Enter an amount' : null;
    return Money.tryParse(v, _currency) == null ? 'Not a valid amount' : null;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final balance = _balance.text.trim().isEmpty
        ? Money.zero(_currency)
        : Money.tryParse(_balance.text, _currency)!;
    await ref.read(accountsRepositoryProvider).createManualAccount(
          name: _name.text,
          type: _type,
          startingBalance: balance,
          creditLimit: _type == AccountType.creditCard && _limit.text.trim().isNotEmpty
              ? Money.tryParse(_limit.text, _currency)
              : null,
          mask: _mask.text,
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final liability = _type.isLiability;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('New account', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in AccountType.values)
                    ChoiceChip(
                      label: Text(t.label),
                      selected: _type == t,
                      onSelected: (_) => setState(() => _type = t),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Name'),
                validator: (v) => v == null || v.trim().isEmpty ? 'Give the account a name' : null,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _balance,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                      decoration: InputDecoration(labelText: liability ? 'Amount owed' : 'Current balance'),
                      validator: (v) => _money(v, required: false),
                    ),
                  ),
                  const SizedBox(width: 12),
                  DropdownButton<String>(
                    value: _currency,
                    items: [for (final c in supportedCurrencies) DropdownMenuItem(value: c, child: Text(c))],
                    onChanged: (c) => setState(() => _currency = c!),
                  ),
                ],
              ),
              if (_type == AccountType.creditCard) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _limit,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Credit limit (optional)'),
                  validator: (v) => _money(v, required: false),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _mask,
                keyboardType: TextInputType.number,
                maxLength: 4,
                decoration: const InputDecoration(labelText: 'Last 4 digits (optional)', counterText: ''),
              ),
              const SizedBox(height: 20),
              FilledButton(onPressed: _saving ? null : _save, child: const Text('Add account')),
            ],
          ),
        ),
      ),
    );
  }
}
