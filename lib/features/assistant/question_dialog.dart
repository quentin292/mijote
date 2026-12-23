import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/widgets/common.dart';
import '../../domain/models.dart';
import '../../import/ai/ai_provider.dart';
import '../../import/ai/claude.dart';

/// Pose une question à Claude sur [recipe], ou sur la bibliothèque si elle
/// est nulle (trois recettes au plus, choisies sur l'appareil).
Future<void> askClaudeDialog(BuildContext context, {Recipe? recipe}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _QuestionDialog(recipe: recipe),
    );

class _QuestionDialog extends ConsumerStatefulWidget {
  const _QuestionDialog({this.recipe});
  final Recipe? recipe;
  @override
  ConsumerState<_QuestionDialog> createState() => _QuestionDialogState();
}

class _QuestionDialogState extends ConsumerState<_QuestionDialog> {
  final _question = TextEditingController();
  bool _busy = false;
  String? _error;
  ClaudeAnswer? _answer;
  double? _cost;

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  List<Recipe> get _recipes => widget.recipe != null
      ? [widget.recipe!]
      : pickRecipesForQuestion(
          _question.text,
          ref.read(recipesProvider).value ?? const [],
        );

  Future<void> _ask() async {
    final recipes = _recipes;
    if (_busy || _question.text.trim().isEmpty || recipes.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
      _answer = null;
      _cost = null;
    });
    ClaudeAnswer? answer;
    String? error;
    double? cost;
    try {
      final claude = await ref.read(servicesProvider).claude();
      if (claude == null) {
        throw AiException('Claude est désactivé dans les paramètres.');
      }
      answer = await claude.answer(_question.text, recipes);
      cost = claude.lastCost;
    } on AiException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _answer = answer;
      _error = error;
      _cost = cost;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    if (widget.recipe == null) ref.watch(recipesProvider);
    final recipes = _recipes;
    final typed = _question.text.trim().isNotEmpty;
    final a = _answer;
    return AlertDialog(
      title: const Text('Demander à Claude'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _question,
              autofocus: true,
              enabled: !_busy,
              minLines: 1,
              maxLines: 4,
              maxLength: ClaudeClient.maxQuestionLength,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _ask(),
              onChanged: (_) => setState(() => _answer = null),
              decoration: InputDecoration(
                labelText: 'Votre question',
                hintText: widget.recipe == null
                    ? 'Quelle soupe contient du curry ?'
                    : 'Combien de temps au four ?',
              ),
            ),
            Text(
              recipes.isEmpty
                  ? typed
                        ? 'Aucune de vos recettes ne correspond : rien ne '
                              'sera envoyé.'
                        : 'Trois recettes au plus seront envoyées à Anthropic, '
                              'choisies d’après votre question.'
                  : 'Envoyé à Anthropic avec la question : '
                        '${recipes.map((r) => '« ${r.title} »').join(', ')}. '
                        'Sans photo ni note.',
              style: t.bodySmall,
            ),
            if (_busy) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              Text('La réponse peut prendre une minute.', style: t.bodySmall),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(_error!, style: TextStyle(color: scheme.error)),
              ),
            if (a != null) ...[
              const SizedBox(height: 16),
              SelectableText(
                a.text ??
                    'Information non disponible dans '
                        '${recipes.length > 1 ? 'ces recettes' : 'cette recette'}.',
                style: t.bodyLarge,
              ),
              if (a.unverified)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: InfoBanner(
                    icon: Icons.warning_amber_rounded,
                    tone: BannerTone.warning,
                    title: 'Nombre absent de la recette',
                    message:
                        'La réponse contient un nombre qui n’y est pas écrit '
                        '(calcul ou erreur). Vérifiez-le.',
                  ),
                ),
              if (_cost != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Coût estimé : ${formatEuros(_cost!)}',
                    style: t.bodySmall,
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
        FilledButton(
          onPressed: _busy || !typed || recipes.isEmpty ? null : _ask,
          child: const Text('Envoyer'),
        ),
      ],
    );
  }
}
