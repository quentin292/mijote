import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/widgets/common.dart';
import '../../import/media/transcriber.dart';
import '../../import/media/ytdlp.dart';
import 'settings_widgets.dart';

/// Réglages de la transcription audio locale (Whisper) et de yt-dlp.
class TranscriptionSection extends ConsumerStatefulWidget {
  const TranscriptionSection({super.key});
  @override
  ConsumerState<TranscriptionSection> createState() => _TranscriptionSectionState();
}

class _TranscriptionSectionState extends ConsumerState<TranscriptionSection> {
  TranscriptionSettings? _s;
  final Map<TranscriptionModel, bool> _ready = {};
  TranscriptionModel? _downloading;
  double _progress = 0;
  String? _ytVersion;
  bool _ytBusy = false;
  double? _ytProgress;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final services = ref.read(servicesProvider);
    final s = await services.loadTranscriptionSettings();
    final t = services.transcriber(s);
    for (final m in TranscriptionModel.values) {
      _ready[m] = await t.isModelReady(m);
    }
    final v = await services.ytdlp.installedVersion();
    if (!mounted) return;
    setState(() {
      _s = s;
      _ytVersion = v;
    });
  }

  Future<void> _save(TranscriptionSettings s) async {
    await ref.read(servicesProvider).saveTranscriptionSettings(s);
    setState(() => _s = s);
  }

  Future<void> _download(TranscriptionModel m) async {
    final services = ref.read(servicesProvider);
    setState(() {
      _downloading = m;
      _progress = 0;
    });
    try {
      await services
          .transcriber(_s!)
          .downloadModel(
            m,
            onProgress: (v) {
              if (mounted) setState(() => _progress = v);
            },
          );
      _ready[m] = true;
      await _save(TranscriptionSettings(enabled: true, model: m, language: _s!.language));
      if (mounted) showMessage(context, 'Modèle « ${m.label} » installé : la transcription audio est activée.');
    } catch (e) {
      if (mounted) showMessage(context, '$e');
    } finally {
      if (mounted) setState(() => _downloading = null);
    }
  }

  Future<void> _deleteModel(TranscriptionModel m) async {
    final ok = await confirm(
      context,
      title: 'Supprimer le modèle « ${m.label} » ?',
      message: 'Cela libère ${m.sizeLabel}. Vous pourrez le télécharger à nouveau.',
      confirmLabel: 'Supprimer',
    );
    if (!ok) return;
    await ref.read(servicesProvider).transcriber(_s!).deleteModel(m);
    _ready[m] = false;
    if (_s!.model == m) {
      await _save(TranscriptionSettings(enabled: false, model: m, language: _s!.language));
    } else {
      setState(() {});
    }
  }

  Future<void> _installYtDlp() async {
    setState(() {
      _ytBusy = true;
      _ytProgress = null;
    });
    try {
      final v = await ref
          .read(servicesProvider)
          .ytdlp
          .install(
            onProgress: (p) {
              if (mounted) setState(() => _ytProgress = p);
            },
          );
      await ref.read(servicesProvider).repo.setSetting('ytdlp.lastUpdate', DateTime.now().toIso8601String());
      if (mounted) setState(() => _ytVersion = v);
    } catch (e) {
      if (mounted) showMessage(context, 'Installation de yt-dlp impossible : $e');
    } finally {
      if (mounted) setState(() => _ytBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) {
      return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    }
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final anyReady = _ready.values.any((v) => v);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsCard(
          title: 'Transcription audio des vidéos',
          subtitle:
              'Quand la légende d\'une vidéo TikTok, Instagram, YouTube ou Facebook ne contient pas la recette, '
              'Clairemomix écoute la vidéo et transcrit ce qui est dit, entièrement sur cet appareil (Whisper).',
          trailing: Switch(
            value: s.enabled && (_ready[s.model] ?? false),
            onChanged: anyReady
                ? (v) => _save(
                    TranscriptionSettings(
                      enabled: v,
                      model: (_ready[s.model] ?? false) ? s.model : _ready.entries.firstWhere((e) => e.value).key,
                      language: s.language,
                    ),
                  )
                : null,
          ),
          children: [
            if (!Transcriber.supported)
              const HelpText('La transcription n\'est pas disponible sur ce système.')
            else ...[
              if (!anyReady)
                const HelpText(
                  'Téléchargez d\'abord un modèle de reconnaissance vocale (une seule fois).',
                  icon: Icons.download_rounded,
                ),
              RadioGroup<TranscriptionModel>(
                groupValue: s.model,
                onChanged: (m) {
                  if (m != null && (_ready[m] ?? false)) {
                    _save(TranscriptionSettings(enabled: s.enabled, model: m, language: s.language));
                  }
                },
                child: Column(
                  children: [
                    for (final m in TranscriptionModel.values)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Radio<TranscriptionModel>(value: m, enabled: _ready[m] ?? false),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${m.label} · ${m.sizeLabel}', style: t.titleSmall),
                                  Text(m.detail, style: t.bodySmall),
                                  if (_downloading == m) ...[
                                    const SizedBox(height: 6),
                                    LinearProgressIndicator(value: _progress),
                                    Text('${(_progress * 100).round()} %', style: t.bodySmall),
                                  ],
                                ],
                              ),
                            ),
                            if (_ready[m] ?? false)
                              TextButton(onPressed: () => _deleteModel(m), child: const Text('Supprimer'))
                            else
                              FilledButton.tonal(
                                onPressed: _downloading != null ? null : () => _download(m),
                                child: const Text('Télécharger'),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text('Langue des vidéos', style: t.bodyMedium),
                  const SizedBox(width: 12),
                  DropdownButton<String>(
                    value: s.language,
                    items: const [
                      DropdownMenuItem(value: 'fr', child: Text('Français')),
                      DropdownMenuItem(value: 'auto', child: Text('Détection automatique')),
                    ],
                    onChanged: (v) =>
                        _save(TranscriptionSettings(enabled: s.enabled, model: s.model, language: v ?? 'fr')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const HelpText(
                'Le modèle est téléchargé depuis Hugging Face (huggingface.co) et vérifié par empreinte SHA-256. '
                'Ensuite, l\'audio est récupéré depuis la plateforme comme le ferait un navigateur, transcrit sur cet appareil, '
                'puis supprimé. Rien n\'est envoyé à un service de transcription.',
                icon: Icons.lock_outline_rounded,
              ),
              const HelpText(
                'Les ingrédients et étapes tirés de l\'audio sont marqués « à vérifier » ; la transcription complète '
                'est ajoutée aux notes de la recette.',
              ),
            ],
          ],
        ),
        if (YtDlpManager.supported)
          SettingsCard(
            title: 'Récupération des vidéos (yt-dlp)',
            subtitle:
                'Outil libre qui permet de récupérer l\'audio des vidéos Instagram, Facebook et des TikTok difficiles. '
                'Recommandé sur ordinateur. Il est mis à jour automatiquement chaque semaine.',
            children: [
              InfoLine('État', _ytVersion == null ? 'Non installé' : 'Installé · version $_ytVersion'),
              if (_ytBusy && _ytProgress != null) LinearProgressIndicator(value: _ytProgress),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(
                  onPressed: _ytBusy ? null : _installYtDlp,
                  icon: _ytBusy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(_ytVersion == null ? Icons.download_rounded : Icons.update_rounded, size: 18),
                  label: Text(_ytVersion == null ? 'Installer yt-dlp' : 'Mettre à jour maintenant'),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Téléchargé depuis les versions officielles (github.com/yt-dlp/yt-dlp).',
                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
      ],
    );
  }
}
