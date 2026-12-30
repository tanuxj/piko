import 'package:material_ui/material_ui.dart';

import '../ai/edit_plan.dart';
import '../ai/edit_planner.dart';
import '../domain/project.dart';
import 'theme.dart';

/// "Edit with AI": describe a change, review the plan, apply it as one undo step.
class AiEditSheet extends StatefulWidget {
  const AiEditSheet({
    super.key,
    required this.project,
    this.planner = const RuleBasedPlanner(),
    this.remoteFactory,
  });
  final PikoProject project;
  final EditPlanner planner;

  /// Builds a planner from the endpoint and key typed in by the person.
  final EditPlanner Function(Uri endpoint, String key)? remoteFactory;
  @override
  State<AiEditSheet> createState() => _AiEditSheetState();
}

class _AiEditSheetState extends State<AiEditSheet> {
  final _prompt = TextEditingController();
  final _endpoint = TextEditingController();
  final _key = TextEditingController();
  bool _remote = false, _busy = false;
  String? _error;
  EditPlan? _plan;

  @override
  void dispose() {
    _prompt.dispose();
    _endpoint.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _planIt() async {
    setState(() {
      _busy = true;
      _error = null;
      _plan = null;
    });
    try {
      EditPlanner planner = widget.planner;
      if (_remote) {
        final uri = Uri.tryParse(_endpoint.text.trim());
        if (uri == null || !uri.hasAuthority) {
          throw const FormatException('Enter the AI endpoint address.');
        }
        planner =
            (widget.remoteFactory ??
            (u, k) =>
                RemoteEditPlanner(endpoint: u, apiKey: k))(uri, _key.text);
      }
      final plan = await planner.plan(
        _prompt.text,
        ProjectDigest.of(widget.project),
      );
      if (mounted) setState(() => _plan = plan);
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = 'The AI service could not be reached or gave an unusable answer. Nothing was changed.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          0,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Edit with AI.',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            const Text(
              'Describe the change. You will see the plan before anything happens, and it is one undo step.',
              style: TextStyle(color: pikoMuted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _prompt,
              maxLength: 300,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'What should change?',
                hintText: 'Make this more cinematic',
              ),
              onChanged: (_) => setState(() => _plan = null),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final example in RuleBasedPlanner.examples)
                  ActionChip(
                    label: Text(example, style: const TextStyle(fontSize: 12)),
                    onPressed: () => setState(() {
                      _prompt.text = example;
                      _plan = null;
                    }),
                  ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Use my own AI service'),
              subtitle: const Text(
                'Optional. Only the request and a summary of the edit (no files or names) is sent. Your key stays in memory and is never saved.',
                style: TextStyle(fontSize: 11),
              ),
              value: _remote,
              onChanged: (v) => setState(() {
                _remote = v;
                _plan = null;
              }),
            ),
            if (_remote) ...[
              TextField(
                controller: _endpoint,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Endpoint (https)',
                ),
              ),
              TextField(
                controller: _key,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'API key'),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonal(
                onPressed: _busy || _prompt.text.trim().isEmpty
                    ? null
                    : _planIt,
                child: Text(_busy ? 'Planning…' : 'Plan the edit'),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.amber),
                ),
              ),
            if (plan != null) ...[
              const SizedBox(height: 14),
              Text(
                plan.summary,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              for (final op in plan.ops)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: pikoLime,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          op.describe,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              if (!plan.isEmpty) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, plan),
                    child: const Text('Apply these edits'),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
