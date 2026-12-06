import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/common.dart';

/// Ploutos AI. The agent (bring-your-own-key LLM with read-only ledger
/// tools) arrives in the AI milestone.
class AssistantScreen extends StatelessWidget {
  const AssistantScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Ploutos AI')),
        body: EmptyState(
          icon: Icons.auto_awesome_outlined,
          title: 'Your financial assistant',
          message: 'Ask about your spending, find subscriptions and get savings suggestions. '
              'Add an OpenAI, Anthropic, Gemini or Ollama key to enable it.',
          action: OutlinedButton(
            onPressed: () => context.push('/settings/keys'),
            child: const Text('Add an AI key'),
          ),
        ),
      );
}
