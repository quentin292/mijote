import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/widgets/common.dart';
import '../../domain/models.dart';
import '../../import/ai/recipe_completion.dart' show SimilarPage;
import '../../import/import_service.dart';
import '../../import/media/transcriber.dart';
import '../../import/media/ytdlp.dart';

/// L'import n'a trouvé ni ingrédient ni étape : les autres moyens d'obtenir la
/// recette, du plus fidèle au plus manuel.
class MissingRecipe extends ConsumerStatefulWidget {
  const MissingRecipe({
    super.key,
    required this.draft,
    required this.onImages,
    required this.onText,
    required this.onDish,
    required this.onPage,
    required this.onManual,
    this.onRetry,
    this.onComputer,
  });
  final ImportDraft draft;
  final VoidCallback onImages;
  final VoidCallback onText;
  final ValueChanged<String> onDish;
  final ValueChanged<SimilarPage> onPage;
  final VoidCallback onManual;

  /// Relance l'import du lien.
  final VoidCallback? onRetry;

  /// Confie le lien à l'ordinateur relié (page web seulement).
  final VoidCallback? onComputer;

  @override
  ConsumerState<MissingRecipe> createState() => _MissingRecipeState();
}

class _MissingRecipeState extends ConsumerState<MissingRecipe> {
  late final _dish = TextEditingController(text: widget.draft.recipe.title);
  double? _installing;

  @override
  void dispose() {
    _dish.dispose();
    super.dispose();
  }

  Future<void> _installYtDlp() async {
    setState(() => _installing = 0);
    try {
      await ref.read(servicesProvider).ytdlp.install(onProgress: (p) {
        if (mounted) setState(() => _installing = p);
      });
      if (mounted) widget.onRetry!();
    } catch (e) {
      if (!mounted) return;
      setState(() => _installing = null);
      showMessage(context, 'Installation de yt-dlp impossible : $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final pad = Breakpoints.pagePadding(context);
    final draft = widget.draft;
    final platform = draft.recipe.sourcePlatform;
    final claudeOn = ref.watch(claudeEnabledProvider);
    final hidden = platform == SourcePlatform.instagram || platform == SourcePlatform.facebook;
    final needsYtDlp = YtDlpManager.supported && hidden && widget.onRetry != null && !ref.read(servicesProvider).ytdlp.isInstalled;
    final canListen = Transcriber.supported && platform != SourcePlatform.website && platform != SourcePlatform.manual && draft.transcript == null;
    final searched = draft.warnings.where((w) => w.startsWith('Aucune recette') || w.startsWith('Des recettes proches'));

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, 8, pad, 40),
      child: PageWidth(
        max: 760,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Il manque la recette', style: t.headlineMedium),
          const SizedBox(height: 6),
          Text(
            [
              if (kIsWeb && (hidden || platform == SourcePlatform.tiktok))
                '${platform.label} ne laisse pas une page web lire ses publications.'
              else
                draft.errorMessage ?? 'La publication ne donne ni les ingrédients ni les étapes.',
              ...searched,
              'Choisissez comment continuer.',
            ].join(' '),
            style: t.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 18),
          for (final page in draft.candidates)
            _Choice(
              icon: Icons.restaurant_menu_rounded,
              title: page.title,
              text: 'Recette proche sur ${Uri.parse(page.url).host.replaceFirst('www.', '')}. Touchez pour la reprendre.',
              onTap: () => widget.onPage(page),
            ),
          if (needsYtDlp)
            _Choice(
              icon: Icons.download_rounded,
              title: 'Installer l\'outil de lecture (yt-dlp)',
              text: _installing == null
                  ? 'Il lit la légende et le son des publications publiques. Une seule fois, depuis sa page officielle.'
                  : 'Installation… ${(_installing! * 100).round()} %',
              onTap: _installing == null ? _installYtDlp : null,
            ),
          if (claudeOn) ...[
            _Choice(
              icon: Icons.add_photo_alternate_outlined,
              title: 'Ajouter des captures d\'écran',
              text: 'Claude y lit la recette. Ouvrez la légende en entier avant la capture.',
              onTap: widget.onImages,
            ),
          ] else
            const Padding(padding: EdgeInsets.only(bottom: 12), child: ClaudeNeeded(what: 'lire une capture d\'écran ou chercher la recette sur d\'autres sites')),
          _Choice(
            icon: Icons.notes_rounded,
            title: 'Coller le texte',
            text: 'La légende copiée, ou le texte d\'une recette.',
            onTap: widget.onText,
          ),
          if (canListen)
            _Choice(
              icon: Icons.hearing_rounded,
              title: 'Écouter la vidéo',
              text: 'Activez la transcription audio dans les paramètres, puis relancez l\'import.',
              onTap: () => context.push('/parametres?section=import'),
            ),
          if (widget.onComputer != null)
            _Choice(
              icon: Icons.computer_rounded,
              title: 'Laisser mon ordinateur essayer',
              text: 'Il complétera la recette quand Clairemomix y sera ouvert.',
              onTap: widget.onComputer,
            ),
          if (claudeOn) ...[
            const SizedBox(height: 10),
            Text(draft.dishUnknown ? 'Quel est ce plat ?' : 'Chercher une recette similaire', style: t.titleMedium),
            const SizedBox(height: 4),
            Text('Claude cherche la recette sur d\'autres sites et ne la reprend que si elle est vraiment similaire.',
                style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 10),
            TextField(
              controller: _dish,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _search(),
              decoration: const InputDecoration(labelText: 'Nom du plat', hintText: 'Gaufres protéinées sans sucre'),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _dish.text.trim().isEmpty ? null : _search,
              icon: const Icon(Icons.travel_explore_rounded),
              label: const Text('Chercher la recette'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            ),
          ],
          const SizedBox(height: 16),
          Center(
            child: TextButton.icon(
              onPressed: widget.onManual,
              icon: const Icon(Icons.edit_note_rounded),
              label: const Text('Compléter à la main'),
            ),
          ),
        ]),
      ),
    );
  }

  void _search() {
    final dish = _dish.text.trim();
    if (dish.isNotEmpty) widget.onDish(dish);
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.icon, required this.title, required this.text, required this.onTap});
  final IconData icon;
  final String title;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
          title: Text(title),
          subtitle: Text(text),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: onTap,
        ),
      );
}

/// Invite à activer Claude là où il est indispensable.
class ClaudeNeeded extends StatelessWidget {
  const ClaudeNeeded({super.key, required this.what});
  final String what;

  @override
  Widget build(BuildContext context) => InfoBanner(
        icon: Icons.key_rounded,
        title: 'Activez Claude sur cet appareil',
        message: 'Il est nécessaire pour $what.',
        trailing: TextButton(onPressed: () => context.push('/parametres?section=import'), child: const Text('Activer')),
      );
}
