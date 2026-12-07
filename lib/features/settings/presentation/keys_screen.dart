import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers.dart';
import '../../banking/data/enable_banking/enable_banking_connector.dart';
import '../../../core/security/key_vault.dart';
import '../../../core/theme/ploutos_theme.dart';
import '../../../core/widgets/common.dart';

/// Bring-your-own-key credentials. Values are written straight to the
/// system keychain; they are never stored in the database or exported.
class KeysScreen extends ConsumerStatefulWidget {
  const KeysScreen({super.key});

  @override
  ConsumerState<KeysScreen> createState() => _KeysScreenState();
}

class _KeysScreenState extends ConsumerState<KeysScreen> {
  final _controllers = {for (final s in Secret.values) s: TextEditingController()};
  final _saved = <Secret>{};
  var _loading = true;

  static const llmProviders = {
    'openai': 'OpenAI',
    'anthropic': 'Anthropic',
    'gemini': 'Google Gemini',
    'ollama': 'Ollama (local)',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final vault = ref.read(keyVaultProvider);
    for (final s in Secret.values) {
      final v = await vault.read(s);
      if (v != null) {
        _saved.add(s);
        // Secrets are not shown again; only non-secret settings are prefilled.
        if (!_isSecret(s)) _controllers[s]!.text = v;
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  static bool _isSecret(Secret s) =>
      s == Secret.enableBankingPrivateKey || s == Secret.plaidSecret || s == Secret.llmApiKey;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(List<Secret> secrets) async {
    final vault = ref.read(keyVaultProvider);
    for (final s in secrets) {
      final text = _controllers[s]!.text;
      // Leaving a saved secret blank keeps it; use Remove to delete.
      if (text.trim().isEmpty && _isSecret(s)) continue;
      await vault.write(s, text);
      if (text.trim().isEmpty) {
        _saved.remove(s);
      } else {
        _saved.add(s);
      }
      if (_isSecret(s)) _controllers[s]!.clear();
    }
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved to the keychain')));
  }

  Future<void> _remove(List<Secret> secrets) async {
    final vault = ref.read(keyVaultProvider);
    for (final s in secrets) {
      await vault.write(s, null);
      _controllers[s]!.clear();
      _saved.remove(s);
    }
    if (mounted) setState(() {});
  }

  Widget _field(Secret s, String label, {String? hint, int maxLines = 1}) {
    final secret = _isSecret(s);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: _controllers[s],
        obscureText: secret && maxLines == 1,
        maxLines: maxLines,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: label,
          hintText: secret && _saved.contains(s) ? 'Saved · enter a new value to replace' : hint,
          suffixIcon: _saved.contains(s) ? const Icon(Icons.check_circle, color: PloutosColors.inflow) : null,
        ),
      ),
    );
  }

  Widget _section({
    required String title,
    required String subtitle,
    required List<Secret> secrets,
    required List<Widget> fields,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeader(title),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(subtitle, style: const TextStyle(color: PloutosColors.mutedInk)),
              const SizedBox(height: 12),
              ...fields,
              Row(
                children: [
                  if (secrets.any(_saved.contains))
                    TextButton(onPressed: () => _remove(secrets), child: const Text('Remove')),
                  const Spacer(),
                  OutlinedButton(onPressed: () => _save(secrets), child: const Text('Save')),
                ],
              ),
            ],
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final provider = _controllers[Secret.llmProvider]!.text;

    return Scaffold(
      appBar: AppBar(title: const Text('Keys')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          _section(
            title: 'Enable Banking · Europe',
            subtitle:
                'Application ID and RSA private key (PEM) from your Enable Banking application. '
                'Register the redirect URL below in that application.',
            secrets: const [Secret.enableBankingAppId, Secret.enableBankingPrivateKey, Secret.enableBankingRedirectUrl],
            fields: [
              _field(Secret.enableBankingAppId, 'Application ID'),
              _field(
                Secret.enableBankingPrivateKey,
                'Private key (PEM)',
                hint: '-----BEGIN PRIVATE KEY-----',
                maxLines: 4,
              ),
              _field(Secret.enableBankingRedirectUrl, 'Redirect URL (optional)', hint: defaultEnableBankingRedirectUrl),
            ],
          ),
          _section(
            title: 'Plaid · US, Canada, UK',
            subtitle: 'Client ID and secret from your Plaid dashboard.',
            secrets: const [Secret.plaidClientId, Secret.plaidSecret, Secret.plaidEnvironment],
            fields: [
              _field(Secret.plaidClientId, 'Client ID'),
              _field(Secret.plaidSecret, 'Secret'),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DropdownButtonFormField<String>(
                  initialValue: _controllers[Secret.plaidEnvironment]!.text.isEmpty
                      ? 'sandbox'
                      : _controllers[Secret.plaidEnvironment]!.text,
                  decoration: const InputDecoration(labelText: 'Environment'),
                  items: const [
                    DropdownMenuItem(value: 'sandbox', child: Text('Sandbox')),
                    DropdownMenuItem(value: 'production', child: Text('Production')),
                  ],
                  onChanged: (v) => _controllers[Secret.plaidEnvironment]!.text = v!,
                ),
              ),
            ],
          ),
          _section(
            title: 'AI assistant',
            subtitle: 'Used for insights and categorisation suggestions. Account numbers are removed before anything is sent.',
            secrets: const [Secret.llmProvider, Secret.llmApiKey, Secret.llmBaseUrl, Secret.llmModel],
            fields: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DropdownButtonFormField<String>(
                  initialValue: llmProviders.containsKey(provider) ? provider : null,
                  decoration: const InputDecoration(labelText: 'Provider'),
                  items: [for (final e in llmProviders.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                  onChanged: (v) => setState(() => _controllers[Secret.llmProvider]!.text = v!),
                ),
              ),
              if (provider != 'ollama') _field(Secret.llmApiKey, 'API key'),
              _field(Secret.llmModel, 'Model (optional)'),
              _field(
                Secret.llmBaseUrl,
                provider == 'ollama' ? 'Server URL' : 'Custom endpoint (optional)',
                hint: provider == 'ollama' ? 'http://192.168.1.10:11434' : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
