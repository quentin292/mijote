import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

/// Carte blanche regroupant des réglages.
class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, this.title, this.subtitle, required this.children, this.trailing, this.padding});
  final String? title;
  final String? subtitle;
  final List<Widget> children;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        boxShadow: softShadow(context),
      ),
      padding: padding ?? const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (title != null) ...[
          Row(children: [
            Expanded(child: Text(title!, style: t.titleMedium)),
            ?trailing,
          ]),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle!, style: t.bodySmall),
          ],
          const SizedBox(height: 12),
        ],
        ...children,
      ]),
    );
  }
}

/// Ligne « libellé : valeur » sélectionnable.
class InfoLine extends StatelessWidget {
  const InfoLine(this.label, this.value, {super.key});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 170, child: Text(label, style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant))),
        Expanded(child: SelectableText(value, style: t.bodyMedium)),
      ]),
    );
  }
}

/// Paragraphe explicatif discret.
class HelpText extends StatelessWidget {
  const HelpText(this.text, {super.key, this.icon});
  final String text;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon ?? Icons.info_outline_rounded, size: 18, color: cs.onSurfaceVariant),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: t.bodySmall?.copyWith(height: 1.45))),
      ]),
    );
  }
}
