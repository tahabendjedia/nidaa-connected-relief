import 'package:flutter/material.dart';

import 'theme.dart';

enum NButtonKind { primary, danger, outline }

/// Full-width button, 52 px tall: easy to hit with one thumb.
class NButton extends StatelessWidget {
  const NButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.kind = NButtonKind.primary,
    this.icon,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final NButtonKind kind;
  final IconData? icon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, side) = switch (kind) {
      NButtonKind.primary => (NColors.primary, Colors.white, BorderSide.none),
      NButtonKind.danger => (NColors.sos, Colors.white, BorderSide.none),
      NButtonKind.outline => (NColors.card, NColors.foreground, const BorderSide(color: NColors.border)),
    };
    final child = busy
        ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: fg))
        : Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
            Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
          ]);
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton(
        onPressed: busy ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          disabledBackgroundColor: kind == NButtonKind.outline ? NColors.card : bg.withValues(alpha: 0.4),
          disabledForegroundColor: kind == NButtonKind.outline ? NColors.mutedForeground : Colors.white,
          side: side,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(NRadius.md)),
          textStyle: const TextStyle(fontFamily: kBody, fontSize: 16, fontWeight: FontWeight.w600),
          elevation: 0,
        ),
        child: child,
      ),
    );
  }
}

/// White card with a light border and no shadow (shadcn style).
class NCard extends StatelessWidget {
  const NCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.selected = false, this.onTap, this.color});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool selected;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(NRadius.lg);
    return Material(
      color: color ?? NColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: selected ? NColors.primary : NColors.border, width: selected ? 2 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
    );
  }
}

/// Icon on a soft square, as in the Figma tiles.
class IconBox extends StatelessWidget {
  const IconBox(this.icon, {super.key, this.size = 48, this.color = NColors.foreground, this.background = NColors.muted});

  final IconData icon;
  final double size;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(NRadius.md)),
        child: Icon(icon, size: size * 0.5, color: color),
      );
}

/// "متصل" / "دون شبكة" pill shown at the top of the home screen.
class ConnectionBadge extends StatelessWidget {
  const ConnectionBadge({super.key, required this.online});

  final bool online;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: NColors.card,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: NColors.border),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(online ? 'متصل' : 'دون شبكة', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(width: 6),
          Icon(online ? Icons.wifi : Icons.wifi_off, size: 15, color: online ? NColors.success : NColors.mutedForeground),
        ]),
      );
}

/// "نداء" wordmark with the teal accent from the logo.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, children: [
        Text('نداء', style: TextStyle(fontFamily: kHeading, fontSize: size, fontWeight: FontWeight.w500, height: 1.1, color: NColors.foreground)),
        PositionedDirectional(
          end: size * 0.18,
          top: -size * 0.12,
          child: Icon(Icons.keyboard_arrow_down_rounded, size: size * 0.55, color: NColors.brand),
        ),
      ]);
}

/// Top of every step screen: back button at the start, title and subtitle.
class StepHeader extends StatelessWidget {
  const StepHeader({super.key, required this.title, this.subtitle, this.showBack = true});

  final String title;
  final String? subtitle;
  final bool showBack;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          if (showBack) ...[
            SizedBox(
              width: 48,
              height: 48,
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).maybePop(),
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.zero,
                  backgroundColor: NColors.card,
                  side: const BorderSide(color: NColors.border),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(NRadius.md)),
                ),
                // chevron_left is mirrored in RTL, so it points back (to the right).
                child: const Icon(Icons.chevron_left, color: NColors.foreground),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: NText.title),
              if (subtitle != null) Text(subtitle!, style: NText.muted),
            ]),
          ),
        ]),
      );
}

/// Segmented progress bar: [done] of [total] segments filled.
class StepProgress extends StatelessWidget {
  const StepProgress({super.key, required this.done, required this.total, this.color = NColors.sos, this.padding = const EdgeInsets.symmetric(horizontal: 20)});

  final int done;
  final int total;
  final Color color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Row(children: [
          for (var i = 0; i < total; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: Container(
                height: 6,
                decoration: BoxDecoration(color: i < done ? color : NColors.border, borderRadius: BorderRadius.circular(3)),
              ),
            ),
          ],
        ]),
      );
}

/// The big red SOS button with two soft rings around it.
class SosButton extends StatelessWidget {
  const SosButton({super.key, required this.onPressed, this.size = 280, this.label = 'نداء'});

  final VoidCallback onPressed;
  final double size;
  final String label;

  @override
  Widget build(BuildContext context) {
    final core = size * 0.64;
    return Semantics(
      button: true,
      label: 'إرسال نداء استغاثة',
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(alignment: Alignment.center, children: [
          Container(decoration: BoxDecoration(shape: BoxShape.circle, color: NColors.sos.withValues(alpha: 0.08))),
          Container(
            width: size * 0.82,
            height: size * 0.82,
            decoration: BoxDecoration(shape: BoxShape.circle, color: NColors.sos.withValues(alpha: 0.16)),
          ),
          Material(
            color: NColors.sos,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: SizedBox(
                width: core,
                height: core,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.campaign_outlined, color: Colors.white, size: core * 0.22),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontFamily: kHeading, color: Colors.white, fontSize: core * (label.length > 5 ? 0.13 : 0.2), fontWeight: FontWeight.w500, height: 1.2),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Square shortcut tile at the bottom of the home screen.
class HomeTile extends StatelessWidget {
  const HomeTile({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => NCard(
        onTap: onTap,
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          IconBox(icon, size: 44),
          const SizedBox(height: 12),
          Text(label, style: NText.label.copyWith(fontSize: 15), maxLines: 2),
        ]),
      );
}

/// Small pill label, e.g. "الأسرع".
class NBadge extends StatelessWidget {
  const NBadge(this.text, {super.key, this.color = NColors.accentForeground, this.background = NColors.accent});

  final String text;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
      );
}

/// Tinted info box with an icon at the start.
class InfoBox extends StatelessWidget {
  const InfoBox(this.text, {super.key, this.icon = Icons.info_outline});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: NColors.infoBg, borderRadius: BorderRadius.circular(NRadius.md)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: NColors.info),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: NText.muted.copyWith(color: NColors.foreground))),
        ]),
      );
}
