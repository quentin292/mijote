import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Largeurs de rupture du design responsive.
class Breakpoints {
  static const compact = 640.0;
  static const expanded = 1080.0;
  static bool isCompact(BuildContext c) => MediaQuery.sizeOf(c).width < compact;
  static bool isExpanded(BuildContext c) => MediaQuery.sizeOf(c).width >= expanded;
  static double pagePadding(BuildContext c) {
    final w = MediaQuery.sizeOf(c).width;
    if (w < compact) return 18;
    if (w < expanded) return 28;
    return 40;
  }
}

/// Contenu centré à largeur maximale confortable.
class PageWidth extends StatelessWidget {
  const PageWidth({super.key, required this.child, this.max = 1320});
  final Widget child;
  final double max;
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: max), child: SizedBox(width: double.infinity, child: child)),
      );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.subtitle, this.action, this.onAction});
  final String title;
  final String? subtitle;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: t.headlineSmall),
            if (subtitle != null) ...[
              const SizedBox(height: 2),
              Text(subtitle!, style: t.bodySmall),
            ],
          ]),
        ),
        if (action != null)
          TextButton(
            onPressed: onAction,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(action!),
              const SizedBox(width: 4),
              const Icon(Icons.arrow_forward_rounded, size: 18),
            ]),
          ),
      ]),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.actions = const [], this.compact = false});
  final IconData icon;
  final String title;
  final String message;
  final List<Widget> actions;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 24, vertical: compact ? 24 : 56),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: compact ? 64 : 84,
              height: compact ? 64 : 84,
              decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
              child: Icon(icon, size: compact ? 30 : 38, color: scheme.onPrimaryContainer),
            ),
            SizedBox(height: compact ? 14 : 22),
            Text(title, style: compact ? t.titleLarge : t.headlineSmall, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(message, style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant), textAlign: TextAlign.center),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 22),
              Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: actions),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Étoiles de notation (0 à 5), interactives si [onChanged] est fourni.
class RatingStars extends StatelessWidget {
  const RatingStars({super.key, required this.rating, this.onChanged, this.size = 20});
  final int? rating;
  final ValueChanged<int?>? onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    final r = rating ?? 0;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 1; i <= 5; i++)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onChanged == null ? null : () => onChanged!(r == i ? null : i),
          child: MouseRegion(
            cursor: onChanged == null ? MouseCursor.defer : SystemMouseCursors.click,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: onChanged == null ? 0.5 : 3),
              child: Icon(
                i <= r ? Icons.star_rounded : Icons.star_outline_rounded,
                size: size,
                color: i <= r ? MijoteColors.honey : Theme.of(context).colorScheme.outline,
                semanticLabel: i == 1 ? 'Note $r sur 5' : null,
              ),
            ),
          ),
        ),
    ]);
  }
}

/// Petite pastille d'information (temps, portions…).
class MetaPill extends StatelessWidget {
  const MetaPill({super.key, required this.icon, required this.label, this.tooltip});
  final IconData icon;
  final String label;
  final String? tooltip;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final w = Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 16, color: scheme.onSurfaceVariant),
      const SizedBox(width: 5),
      Text(label, style: Theme.of(context).textTheme.labelMedium),
    ]);
    return tooltip == null ? w : Tooltip(message: tooltip!, child: w);
  }
}

/// Bandeau d'information coloré (avertissement, succès…).
class InfoBanner extends StatelessWidget {
  const InfoBanner({super.key, required this.icon, required this.title, this.message, this.tone = BannerTone.info, this.trailing});
  final IconData icon;
  final String title;
  final String? message;
  final BannerTone tone;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg) = switch (tone) {
      BannerTone.success => (scheme.primaryContainer, scheme.onPrimaryContainer),
      BannerTone.warning => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      BannerTone.error => (MijoteColors.danger.withValues(alpha: 0.12), MijoteColors.danger),
      BannerTone.info => (scheme.surfaceContainer, scheme.onSurface),
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(Radii.md)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: fg, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: fg)),
            if (message != null) ...[
              const SizedBox(height: 3),
              Text(message!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: fg.withValues(alpha: 0.85))),
            ],
          ]),
        ),
        ?trailing,
      ]),
    );
  }
}

enum BannerTone { info, success, warning, error }

/// Affiche un AsyncValue avec chargement et erreur lisibles.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.builder});
  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  @override
  Widget build(BuildContext context) => value.when(
        data: builder,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator(strokeWidth: 2.5))),
        error: (e, _) => EmptyState(icon: Icons.error_outline_rounded, title: 'Une erreur est survenue', message: '$e'),
      );
}

void showMessage(BuildContext context, String message, {String? action, VoidCallback? onAction}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Text(message),
    duration: const Duration(seconds: 4),
    action: action == null ? null : SnackBarAction(label: action, onPressed: onAction ?? () {}),
  ));
}

Future<bool> confirm(BuildContext context, {required String title, required String message, String confirmLabel = 'Confirmer', bool destructive = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
        FilledButton(
          style: destructive ? FilledButton.styleFrom(backgroundColor: MijoteColors.danger) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return r ?? false;
}

Future<String?> promptText(BuildContext context, {required String title, String? initial, String label = 'Nom', String confirmLabel = 'Enregistrer', String? hint}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 380,
        child: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(labelText: label, hintText: hint),
          onSubmitted: (v) => Navigator.pop(c, v.trim().isEmpty ? null : v.trim()),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim().isEmpty ? null : ctrl.text.trim()), child: Text(confirmLabel)),
      ],
    ),
  );
}

/// Effet de survol discret pour les cartes (bureau).
class HoverLift extends StatefulWidget {
  const HoverLift({super.key, required this.child});
  final Widget child;
  @override
  State<HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<HoverLift> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: AnimatedSlide(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          offset: _hover ? const Offset(0, -0.012) : Offset.zero,
          child: AnimatedScale(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            scale: _hover ? 1.012 : 1,
            child: widget.child,
          ),
        ),
      );
}

/// Sliver centré à largeur maximale, avec marges latérales.
class CenteredSliver extends StatelessWidget {
  const CenteredSliver({super.key, required this.sliver, this.max = 1320, this.bottom = 40, this.top = 0});
  final Widget sliver;
  final double max;
  final double bottom;
  final double top;
  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(builder: (c, constraints) {
        final pad = Breakpoints.pagePadding(context);
        final w = constraints.crossAxisExtent;
        final side = w > max + pad * 2 ? (w - max) / 2 : pad;
        return SliverPadding(padding: EdgeInsets.fromLTRB(side, top, side, bottom), sliver: sliver);
      });
}
