import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../widgets/fc_card.dart';

/// Title block at the top of a page: optional breadcrumb, title, one-line
/// description and the page's actions.
class PageHeader extends StatelessWidget {
  final String title;
  final String? description;
  final List<Widget> actions;
  final List<String> breadcrumbs;

  const PageHeader({
    super.key,
    required this.title,
    this.description,
    this.actions = const [],
    this.breadcrumbs = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final narrow = MediaQuery.sizeOf(context).width < FcBreakpoints.tablet;
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (breadcrumbs.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: FcSpace.xs),
            child: Text(breadcrumbs.join('  /  '), style: theme.bodySmall),
          ),
        Text(title, style: theme.headlineMedium),
        if (description != null) ...[
          const SizedBox(height: FcSpace.xs),
          Text(description!, style: theme.bodyMedium),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: FcSpace.xl),
      child: actions.isEmpty
          ? heading
          : narrow
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    heading,
                    const SizedBox(height: FcSpace.md),
                    Wrap(spacing: FcSpace.sm, runSpacing: FcSpace.sm, children: actions),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: heading),
                    const SizedBox(width: FcSpace.lg),
                    Wrap(spacing: FcSpace.sm, runSpacing: FcSpace.sm, children: actions),
                  ],
                ),
    );
  }
}

/// Card with a heading row (title, description, action) above its content.
class SectionCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;

  const SectionCard({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(FcSpace.lg, FcSpace.md, FcSpace.lg, FcSpace.lg),
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return FcCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(FcSpace.lg, FcSpace.md, FcSpace.sm, 0),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.titleMedium),
                      if (subtitle != null) Text(subtitle!, style: theme.bodySmall),
                    ],
                  ),
                ),
                if (trailing != null) trailing!,
                if (onAction != null)
                  TextButton(onPressed: onAction, child: Text(actionLabel ?? 'View all')),
                if (onAction == null && trailing == null) const SizedBox(height: 32),
              ],
            ),
          ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// A key figure: label, value and an optional caption or change.
class StatCard extends StatelessWidget {
  final String label;
  final String value;
  final String? caption;
  final IconData? icon;

  /// Colour of the caption (e.g. success for growth, warning for alerts).
  final Color? captionColor;

  /// Status colour shown as a dot before the label (e.g. "Past due").
  final Color? tone;
  final VoidCallback? onTap;

  const StatCard({
    super.key,
    required this.label,
    required this.value,
    this.caption,
    this.icon,
    this.captionColor,
    this.tone,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return FcCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(FcSpace.lg, 10, FcSpace.lg, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (tone != null) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(label,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.labelMedium),
              ),
              if (icon != null) Icon(icon, size: 18, color: FitCoachColors.textMuted),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: theme.displaySmall),
          ),
          if (caption != null) ...[
            const SizedBox(height: 2),
            Text(caption!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.bodySmall?.copyWith(
                    color: captionColor ?? FitCoachColors.textMuted,
                    fontWeight: captionColor == null ? null : FontWeight.w500)),
          ],
        ],
      ),
    );
  }
}

/// Lays out stat cards: 4 across on wide screens, 2 across on phones,
/// never leaving a lone card on the last row when it can be avoided.
class StatGrid extends StatelessWidget {
  final List<Widget> children;
  final int maxColumns;

  const StatGrid({super.key, required this.children, this.maxColumns = 4});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final n = children.length;
        var columns = c.maxWidth >= 840 ? maxColumns : (c.maxWidth >= 520 ? 3 : 2);
        columns = columns.clamp(1, n == 0 ? 1 : n);
        if (n == 4 && columns == 3) columns = 2;
        if (n == 3 && columns == 2) columns = 3;
        if (n == 6 && columns == 4) columns = 3;
        if (n == 5 && columns == 4) columns = 3;
        const gap = FcSpace.md;
        final width = (c.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final child in children) SizedBox(width: width, child: child)],
        );
      });
}

/// Status label: text in the status colour on its tint.
class StatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const StatusBadge(this.label, {super.key, this.color = FitCoachColors.primary, this.icon});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: FitCoachColors.tintOf(color),
          borderRadius: BorderRadius.circular(FcRadius.sm),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: FitCoachColors.textOn(color)),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(color: FitCoachColors.textOn(color), fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );
}

/// Inline notice: icon, title, text and an optional action, tinted by tone.
class NoticeBanner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;

  const NoticeBanner({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    this.body,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final text = FitCoachColors.textOn(color);
    final theme = Theme.of(context).textTheme;
    final hasAction = onAction != null && actionLabel != null;
    const compact = Size(0, 34);
    // Danger banners get a filled red action; the rest a white outlined one.
    final action = !hasAction
        ? null
        : color == FitCoachColors.danger
            ? FilledButton(
                onPressed: onAction,
                style: FilledButton.styleFrom(
                  backgroundColor: FitCoachColors.danger,
                  foregroundColor: Colors.white,
                  minimumSize: compact,
                ),
                child: Text(actionLabel!),
              )
            : OutlinedButton(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  backgroundColor: FitCoachColors.surface,
                  foregroundColor: FitCoachColors.textPrimary,
                  minimumSize: compact,
                ),
                child: Text(actionLabel!),
              );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(FcSpace.lg),
      decoration: BoxDecoration(
        color: FitCoachColors.tintOf(color),
        borderRadius: BorderRadius.circular(FcRadius.lg),
        border: Border.all(color: color.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(icon, size: 18, color: text),
              ),
              const SizedBox(width: FcSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.titleSmall?.copyWith(color: text)),
                    if (body != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(body!,
                            style: theme.bodySmall
                                ?.copyWith(color: FitCoachColors.textSecondary, fontSize: 12.5)),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (action != null) ...[
            const SizedBox(height: FcSpace.md),
            action,
          ],
        ],
      ),
    );
  }
}

/// Avatar with initials, used in lists and tables.
class InitialsAvatar extends StatelessWidget {
  final String name;
  final double size;

  const InitialsAvatar(this.name, {super.key, this.size = 30});

  @override
  Widget build(BuildContext context) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final initials = parts.isEmpty
        ? '?'
        : (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(color: FitCoachColors.primaryTint, shape: BoxShape.circle),
      child: Text(initials,
          style: TextStyle(
              fontSize: size * 0.36, fontWeight: FontWeight.w600, color: FitCoachColors.highlight)),
    );
  }
}

/// Ask before a destructive or irreversible action. Returns true to proceed.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
  String cancelLabel = 'Cancel',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(cancelLabel)),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(backgroundColor: FitCoachColors.danger)
                : null,
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    ) ==
    true;

// ------------------------------------------------------------- skeletons

/// Static placeholder block shown while content loads (no animation, so
/// it never keeps the screen busy).
class SkeletonBox extends StatelessWidget {
  final double? width;
  final double height;
  final double radius;

  const SkeletonBox({super.key, this.width, this.height = 14, this.radius = FcRadius.sm});

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: FitCoachColors.surfaceMuted,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
}

/// Loading layout for a page: optional stat row and list rows.
class PageSkeleton extends StatelessWidget {
  final int stats;
  final int rows;

  const PageSkeleton({super.key, this.stats = 0, this.rows = 5});

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Loading',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (stats > 0) ...[
              StatGrid(children: [
                for (var i = 0; i < stats; i++)
                  const FcCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SkeletonBox(width: 80, height: 12),
                        SizedBox(height: 12),
                        SkeletonBox(width: 56, height: 24),
                      ],
                    ),
                  ),
              ]),
              const SizedBox(height: FcSpace.lg),
            ],
            FcCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (var i = 0; i < rows; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: FcSpace.lg, vertical: 14),
                    decoration: BoxDecoration(
                      border: i == rows - 1
                          ? null
                          : const Border(bottom: BorderSide(color: FitCoachColors.border)),
                    ),
                    child: const Row(children: [
                      SkeletonBox(width: 36, height: 36, radius: FcRadius.pill),
                      SizedBox(width: FcSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SkeletonBox(width: 160, height: 12),
                            SizedBox(height: 8),
                            SkeletonBox(width: 100, height: 10),
                          ],
                        ),
                      ),
                    ]),
                  ),
              ]),
            ),
          ],
        ),
      );
}

/// Two columns on wide screens (main content and a narrower side column),
/// one column on phones and narrow tablets.
class SplitLayout extends StatelessWidget {
  final List<Widget> main;
  final List<Widget> side;
  final double breakpoint;

  const SplitLayout({super.key, required this.main, required this.side, this.breakpoint = 880});

  static List<Widget> _spaced(List<Widget> items) => [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: FcSpace.lg),
          items[i],
        ],
      ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        if (c.maxWidth < breakpoint) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _spaced([...main, ...side]),
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _spaced(main)),
            ),
            const SizedBox(width: FcSpace.lg),
            Expanded(
              flex: 2,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _spaced(side)),
            ),
          ],
        );
      });
}

/// Small centred message inside a card or section, for empty lists.
class InlineEmpty extends StatelessWidget {
  final IconData icon;
  final String message;

  const InlineEmpty({super.key, required this.icon, required this.message});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: FcSpace.lg),
        child: Column(
          children: [
            Icon(icon, size: 28, color: FitCoachColors.textDisabled),
            const SizedBox(height: FcSpace.sm),
            Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      );
}

/// "Good morning" / "Good afternoon" / "Good evening".
String greeting([DateTime? now]) {
  final hour = (now ?? DateTime.now()).hour;
  return hour < 12 ? 'Good morning' : (hour < 18 ? 'Good afternoon' : 'Good evening');
}

/// Top of a page whose title is already in the app bar: what the page is
/// for, and its main actions.
class PageIntro extends StatelessWidget {
  final String description;
  final List<Widget> actions;

  const PageIntro({super.key, required this.description, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    final text = Text(description, style: Theme.of(context).textTheme.bodyMedium);
    return Padding(
      padding: const EdgeInsets.only(bottom: FcSpace.lg),
      child: LayoutBuilder(builder: (context, c) {
        if (actions.isEmpty) return text;
        if (c.maxWidth < 520) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              text,
              const SizedBox(height: FcSpace.md),
              Wrap(spacing: FcSpace.sm, runSpacing: FcSpace.sm, children: actions),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: text),
            const SizedBox(width: FcSpace.lg),
            Wrap(spacing: FcSpace.sm, runSpacing: FcSpace.sm, children: actions),
          ],
        );
      }),
    );
  }
}
