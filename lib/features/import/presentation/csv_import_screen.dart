import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/providers.dart';
import '../../../core/theme/ploutos_theme.dart';
import '../../../core/widgets/common.dart';
import '../../accounts/domain/account_models.dart';
import '../../accounts/presentation/add_account_sheet.dart';
import '../domain/csv_mapping.dart';
import '../domain/csv_parser.dart';

/// Reads a file's text; overridable so tests do not need the platform picker.
typedef CsvFileReader = Future<({String name, String text})?> Function();

Future<({String name, String text})?> pickCsvFile() async {
  final file = await FilePicker.pickFile();
  final path = file?.path;
  if (path == null) return null;
  return (name: file!.name, text: CsvParser.decode(await File(path).readAsBytes()));
}

final csvFileReaderProvider = Provider<CsvFileReader>((ref) => pickCsvFile);

/// Import transactions from a bank's CSV export into a manual account.
class CsvImportScreen extends ConsumerStatefulWidget {
  const CsvImportScreen({super.key});

  @override
  ConsumerState<CsvImportScreen> createState() => _CsvImportScreenState();
}

class _CsvImportScreenState extends ConsumerState<CsvImportScreen> {
  String? _fileName;
  List<List<String>> _rows = const [];
  CsvMapping? _mapping;
  String? _accountId;
  int? _existing;
  var _busy = false;

  Future<void> _pick() async {
    final file = await ref.read(csvFileReaderProvider)();
    if (file == null) return;
    final rows = CsvParser.parse(file.text);
    setState(() {
      _fileName = file.name;
      _rows = rows;
      _mapping = rows.isEmpty ? null : CsvMappingGuesser.guess(rows);
      _existing = null;
    });
    await _refreshExisting();
  }

  List<AccountView> get _manualAccounts => [
    for (final a in ref.read(accountsProvider).value ?? const <AccountView>[])
      if (a.account.institutionId == manualInstitutionId) a,
  ];

  AccountView? get _account => _manualAccounts.where((a) => a.account.id == _accountId).firstOrNull;

  CsvConversion? get _conversion {
    final m = _mapping, a = _account;
    if (m == null || a == null || !m.isValid) return null;
    return CsvConverter.convert(_rows, m, a.account.currency);
  }

  Future<void> _refreshExisting() async {
    final c = _conversion;
    if (c == null || _accountId == null) return;
    final n = await ref.read(csvImportServiceProvider).countExisting(_accountId!, c.transactions);
    if (mounted) setState(() => _existing = n);
  }

  void _update(CsvMapping m) {
    setState(() => _mapping = m);
    _refreshExisting();
  }

  Future<void> _import() async {
    final c = _conversion;
    if (c == null) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final added = await ref.read(csvImportServiceProvider).import(_accountId!, c.transactions);
      messenger.showSnackBar(SnackBar(content: Text('Imported $added transaction${added == 1 ? '' : 's'}')));
      navigator.pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider).value ?? const <AccountView>[];
    final manual = [
      for (final a in accounts)
        if (a.account.institutionId == manualInstitutionId) a,
    ];
    if (_accountId == null && manual.isNotEmpty) _accountId = manual.first.account.id;

    return Scaffold(
      appBar: AppBar(title: const Text('Import CSV')),
      body: _fileName == null
          ? EmptyState(
              icon: Icons.upload_file_outlined,
              title: 'Import from a file',
              message:
                  'Export transactions from your bank as CSV, then choose the file. '
                  'Rows already imported are skipped, so you can import overlapping files.',
              action: FilledButton.icon(
                onPressed: _pick,
                icon: const Icon(Icons.folder_open),
                label: const Text('Choose file'),
              ),
            )
          : _mapping == null
          ? EmptyState(
              icon: Icons.error_outline,
              title: 'Nothing to import',
              message: '$_fileName has no rows.',
              action: OutlinedButton(onPressed: _pick, child: const Text('Choose another file')),
            )
          : _buildMapping(context, manual),
    );
  }

  Widget _buildMapping(BuildContext context, List<AccountView> manual) {
    final m = _mapping!;
    final width = _rows.map((r) => r.length).fold(0, (a, b) => a > b ? a : b);
    final headers = [
      for (var i = 0; i < width; i++)
        m.hasHeader && i < _rows.first.length && _rows.first[i].isNotEmpty ? _rows.first[i] : 'Column ${i + 1}',
    ];
    final conversion = _conversion;
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: PloutosColors.mutedInk);
    final splitAmount = m.amountColumn == null;

    Widget column(String label, int? value, ValueChanged<int?> onChanged, {bool optional = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<int?>(
        key: ValueKey('col:$label'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: [
          if (optional) const DropdownMenuItem<int?>(value: null, child: Text('—')),
          for (var i = 0; i < width; i++)
            DropdownMenuItem(
              value: i,
              child: Text(headers[i], overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: onChanged,
      ),
    );

    final newCount = conversion == null ? 0 : conversion.transactions.length - (_existing ?? 0);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        Text('$_fileName · ${_rows.length - (m.hasHeader ? 1 : 0)} rows', style: muted),
        const SectionHeader('Into account'),
        if (manual.isEmpty)
          OutlinedButton.icon(
            onPressed: () => showAddAccountSheet(context),
            icon: const Icon(Icons.add),
            label: const Text('Create a manual account first'),
          )
        else
          DropdownButtonFormField<String>(
            initialValue: _accountId,
            isExpanded: true,
            decoration: const InputDecoration(isDense: true),
            items: [
              for (final a in manual)
                DropdownMenuItem(value: a.account.id, child: Text('${a.account.name} (${a.account.currency})')),
            ],
            onChanged: (v) {
              setState(() => _accountId = v);
              _refreshExisting();
            },
          ),
        const SectionHeader('Columns'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('First row is a header'),
          value: m.hasHeader,
          onChanged: (v) => _update(m.copyWith(hasHeader: v)),
        ),
        column('Date', m.dateColumn, (v) => _update(m.copyWith(dateColumn: v))),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<CsvDateFormat>(
            initialValue: m.dateFormat,
            decoration: const InputDecoration(labelText: 'Date format', isDense: true),
            items: [for (final f in CsvDateFormat.values) DropdownMenuItem(value: f, child: Text(f.label))],
            onChanged: (f) => _update(m.copyWith(dateFormat: f)),
          ),
        ),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('One amount column')),
            ButtonSegment(value: true, label: Text('Debit + credit')),
          ],
          selected: {splitAmount},
          onSelectionChanged: (s) => _update(
            s.first
                ? m.copyWith(amountColumn: () => null, debitColumn: () => m.amountColumn ?? 0, creditColumn: () => null)
                : m.copyWith(
                    amountColumn: () => m.debitColumn ?? m.creditColumn ?? 0,
                    debitColumn: () => null,
                    creditColumn: () => null,
                  ),
          ),
        ),
        const SizedBox(height: 12),
        if (!splitAmount) ...[
          column('Amount', m.amountColumn, (v) => _update(m.copyWith(amountColumn: () => v))),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Spending is positive in this file'),
            subtitle: const Text('Common in credit card exports'),
            value: m.invertSign,
            onChanged: (v) => _update(m.copyWith(invertSign: v)),
          ),
        ] else ...[
          column('Debit (money out)', m.debitColumn, (v) => _update(m.copyWith(debitColumn: () => v)), optional: true),
          column(
            'Credit (money in)',
            m.creditColumn,
            (v) => _update(m.copyWith(creditColumn: () => v)),
            optional: true,
          ),
        ],
        column('Payee', m.payeeColumn, (v) => _update(m.copyWith(payeeColumn: v))),
        column(
          'Description',
          m.descriptionColumn,
          (v) => _update(m.copyWith(descriptionColumn: () => v)),
          optional: true,
        ),
        if (conversion != null) ...[
          SectionHeader('Preview', trailing: Text('$newCount new · ${_existing ?? 0} already imported', style: muted)),
          for (final t in conversion.transactions.take(5))
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(t.payee, overflow: TextOverflow.ellipsis),
              subtitle: Text(DateFormat.yMMMd().format(t.bookedOn)),
              trailing: AmountText(t.amount),
            ),
          if (conversion.errors.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${conversion.errors.length} row${conversion.errors.length == 1 ? '' : 's'} skipped – '
                'line ${conversion.errors.first.line}: ${conversion.errors.first.message}',
                style: muted?.copyWith(color: PloutosColors.outflow),
              ),
            ),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy || conversion == null || newCount <= 0 ? null : _import,
          child: Text(
            newCount > 0 ? 'Import $newCount transaction${newCount == 1 ? '' : 's'}' : 'Nothing new to import',
          ),
        ),
        TextButton(onPressed: _pick, child: const Text('Choose another file')),
      ],
    );
  }
}
