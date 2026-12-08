import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../widgets/fc_ui.dart';
import 'components.dart';
import 'tutorial.dart';

/// Marks pages that render inside an [AdaptiveShell]. Such pages leave out
/// their own Scaffold and app bar because the shell already provides them.
/// Routes pushed on top of the shell are outside this scope, so they keep
/// their own app bar and back button.
class AppShellScope extends InheritedWidget {
  const AppShellScope({super.key, required super.child});

  static bool embedded(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppShellScope>() != null;

  @override
  bool updateShouldNotify(AppShellScope oldWidget) => false;
}

/// One page reachable from the shell navigation.
class ShellDestination {
  final String label;
  final IconData icon;
  final IconData? selectedIcon;

  /// Sidebar group heading; consecutive destinations share a group.
  final String? section;
  final int badge;

  const ShellDestination({
    required this.label,
    required this.icon,
    this.selectedIcon,
    this.section,
    this.badge = 0,
  });
}

/// An entry of the account menu (workspace switching, invitations, ...).
class ShellMenuEntry {
  final String label;
  final IconData icon;
  final String? subtitle;
  final VoidCallback onTap;
  final int badge;
  final bool selected;

  /// Shown first and tinted, e.g. "Back to my workspace".
  final bool emphasis;

  /// Short label at the end of the row (e.g. the workspace name).
  final String? tag;

  const ShellMenuEntry({
    required this.label,
    required this.icon,
    required this.onTap,
    this.subtitle,
    this.badge = 0,
    this.selected = false,
    this.emphasis = false,
    this.tag,
  });
}

/// Who is signed in and where, for the sidebar and the account menu.
class ShellAccount {
  final String name;
  final String email;
  final String? workspaceName;
  final String? workspaceRole;
  final List<ShellMenuEntry> workspaces;
  final List<ShellMenuEntry> menu;
  final VoidCallback onSignOut;

  const ShellAccount({
    required this.name,
    required this.email,
    required this.onSignOut,
    this.workspaceName,
    this.workspaceRole,
    this.workspaces = const [],
    this.menu = const [],
  });
}

/// The application frame shared by every role.
///
/// * 1024 px and wider: a dark sidebar (collapsible to 72 px) and a top bar.
/// * 600 to 1023 px: the compact (icon) sidebar and the top bar.
/// * Phones: an app bar and a bottom bar with four pages plus "More".
class AdaptiveShell extends StatefulWidget {
  final List<ShellDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final Widget body;
  final ShellAccount account;

  /// Shown between the top bar and the page, e.g. a billing notice.
  final Widget? banner;

  /// Top-bar buttons such as notifications.
  final List<Widget> actions;

  /// Page title; defaults to the selected destination's label.
  final String? title;

  const AdaptiveShell({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
    required this.body,
    required this.account,
    this.banner,
    this.actions = const [],
    this.title,
  });

  @override
  State<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends State<AdaptiveShell> {
  static const _phoneSlots = 5;
  bool _collapsed = false;

  String get _title =>
      widget.title ??
      (widget.destinations.isEmpty ? 'CoachRing' : widget.destinations[widget.selectedIndex].label);

  Widget get _content => Column(
        children: [
          if (widget.banner != null) widget.banner!,
          Expanded(child: AppShellScope(child: widget.body)),
        ],
      );

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width < FcBreakpoints.tablet) return _phone(context);
        final desktop = width >= FcBreakpoints.desktop;
        return Scaffold(
          backgroundColor: FitCoachColors.background,
          body: Row(
            children: [
              _SideNav(
                destinations: widget.destinations,
                selectedIndex: widget.selectedIndex,
                onSelect: widget.onSelect,
                account: widget.account,
                collapsed: !desktop || _collapsed,
                onToggle: desktop ? () => setState(() => _collapsed = !_collapsed) : null,
              ),
              Expanded(
                child: SafeArea(
                  left: false,
                  bottom: false,
                  child: Column(
                    children: [
                      _TopBar(
                        title: _title,
                        breadcrumb: widget.account.workspaceName,
                        actions: widget.actions,
                        account: widget.account,
                      ),
                      Expanded(child: _content),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      });

  Widget _phone(BuildContext context) {
    final all = widget.destinations;
    final overflow = all.length > _phoneSlots;
    final shown = overflow ? all.take(_phoneSlots - 1).toList() : all;
    final selected = widget.selectedIndex;
    return Scaffold(
      backgroundColor: FitCoachColors.background,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: 16,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const FcBrandMark(size: 26),
            const SizedBox(width: 10),
            Flexible(child: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [
          ...widget.actions,
          AccountMenuButton(account: widget.account),
          const SizedBox(width: FcSpace.sm),
        ],
      ),
      body: SafeArea(bottom: false, child: _content),
      bottomNavigationBar: all.length < 2
          ? null
          : NavigationBar(
              selectedIndex: selected < shown.length ? selected : shown.length,
              onDestinationSelected: (i) {
                if (i < shown.length) {
                  widget.onSelect(i);
                } else {
                  _showMore(context, shown.length);
                }
              },
              destinations: [
                for (final d in shown)
                  TutorialAnchor(
                    id: 'nav-${d.label}',
                    child: NavigationDestination(
                      key: ValueKey('nav-${d.label}'),
                      icon: _badged(Icon(d.icon), d.badge),
                      selectedIcon: _badged(Icon(d.selectedIcon ?? d.icon), d.badge),
                      label: d.label,
                    ),
                  ),
                if (overflow)
                  TutorialAnchor(
                    id: 'nav-more',
                    child: NavigationDestination(
                      key: const ValueKey('nav-more'),
                      icon: _badged(
                        const Icon(Icons.menu),
                        all.skip(shown.length).fold<int>(0, (sum, d) => sum + d.badge),
                      ),
                      label: 'More',
                    ),
                  ),
              ],
            ),
    );
  }

  Future<void> _showMore(BuildContext context, int from) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: FcSpace.sm),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 8, FcSpace.sm),
                child: Row(
                  children: [
                    Expanded(child: Text('More', style: Theme.of(sheet).textTheme.titleLarge)),
                    IconButton(
                      key: const ValueKey('more-close'),
                      tooltip: 'Close',
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(sheet),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: FitCoachColors.border),
              for (var i = from; i < widget.destinations.length; i++) ...[
                if (i > from) const Divider(height: 1, indent: 56, color: FitCoachColors.border),
                ListTile(
                  key: ValueKey('nav-${widget.destinations[i].label}'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  leading: Icon(widget.destinations[i].icon),
                  title: Text(widget.destinations[i].label),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.destinations[i].badge > 0) ...[
                        _CountPill(widget.destinations[i].badge),
                        const SizedBox(width: FcSpace.sm),
                      ],
                      const Icon(Icons.chevron_right, color: FitCoachColors.textMuted),
                    ],
                  ),
                  selected: i == widget.selectedIndex,
                  onTap: () {
                    Navigator.pop(sheet);
                    widget.onSelect(i);
                  },
                ),
              ],
            ],
          ),
        ),
      );
}

Widget _badged(Widget icon, int count) =>
    count <= 0 ? icon : Badge(label: Text('$count'), child: icon);

class _CountPill extends StatelessWidget {
  final int count;
  final bool dark;
  const _CountPill(this.count, {this.dark = false});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
        decoration: BoxDecoration(
          color: dark ? FitCoachColors.primary : FitCoachColors.primaryTint,
          borderRadius: BorderRadius.circular(FcRadius.pill),
        ),
        child: Text(
          '$count',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: dark ? Colors.white : FitCoachColors.primary,
          ),
        ),
      );
}

class _TopBar extends StatelessWidget {
  final String title;
  final String? breadcrumb;
  final List<Widget> actions;
  final ShellAccount account;

  const _TopBar({required this.title, required this.breadcrumb, required this.actions, required this.account});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: FcSpace.xl),
      decoration: const BoxDecoration(
        color: FitCoachColors.surface,
        border: Border(bottom: BorderSide(color: FitCoachColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (breadcrumb != null)
                  Text(
                    '$breadcrumb  /  $title',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(color: FitCoachColors.textMuted),
                  ),
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleLarge),
              ],
            ),
          ),
          ...actions,
          const SizedBox(width: FcSpace.sm),
          AccountMenuButton(account: account),
        ],
      ),
    );
  }
}

/// Avatar button opening the account menu: workspaces, account pages and sign out.
class AccountMenuButton extends StatelessWidget {
  final ShellAccount account;
  const AccountMenuButton({super.key, required this.account});

  @override
  Widget build(BuildContext context) {
    final badge = account.menu.fold<int>(0, (sum, e) => sum + e.badge);
    final text = Theme.of(context).textTheme;
    final entries = <ShellMenuEntry>[...account.workspaces, ...account.menu];
    return PopupMenuButton<int>(
      tooltip: 'Account menu',
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(minWidth: 260, maxWidth: 320),
      onSelected: (i) => i < 0 ? account.onSignOut() : entries[i].onTap(),
      itemBuilder: (context) => [
        PopupMenuItem<int>(
          enabled: false,
          child: Row(
            children: [
              InitialsAvatar(account.name, size: 36),
              const SizedBox(width: FcSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(account.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleSmall),
                    Text(account.email, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (account.workspaces.isNotEmpty) ...[
          const PopupMenuDivider(),
          PopupMenuItem<int>(
            enabled: false,
            height: 28,
            child: Text('WORKSPACES', style: text.labelSmall?.copyWith(color: FitCoachColors.textMuted)),
          ),
        ],
        for (var i = 0; i < entries.length; i++) ...[
          if (i == account.workspaces.length && account.menu.isNotEmpty) const PopupMenuDivider(),
          PopupMenuItem<int>(
            value: i,
            child: entries[i].emphasis
                ? Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: FitCoachColors.primaryTint,
                      borderRadius: BorderRadius.circular(FcRadius.md),
                    ),
                    child: _MenuRow(entries[i]),
                  )
                : _MenuRow(entries[i]),
          ),
        ],
        const PopupMenuDivider(),
        const PopupMenuItem<int>(
          value: -1,
          child: Row(children: [
            Icon(Icons.logout, size: 18, color: FitCoachColors.dangerText),
            SizedBox(width: FcSpace.md),
            Text('Sign out', style: TextStyle(color: FitCoachColors.dangerText, fontWeight: FontWeight.w500)),
          ]),
        ),
      ],
      child: TutorialAnchor(
        id: 'account',
        child: Padding(
          padding: const EdgeInsets.all(FcSpace.xs),
          child: _badged(InitialsAvatar(account.name, size: 28), badge),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  final ShellMenuEntry entry;
  const _MenuRow(this.entry);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final color = entry.emphasis
        ? FitCoachColors.primaryText
        : (entry.selected ? FitCoachColors.primary : FitCoachColors.textSecondary);
    return Row(
      children: [
        Icon(entry.icon, size: 18, color: color),
        const SizedBox(width: FcSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                entry.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodyMedium?.copyWith(
                  color: entry.emphasis
                      ? FitCoachColors.primaryText
                      : (entry.selected ? FitCoachColors.primary : FitCoachColors.textPrimary),
                  fontWeight: entry.selected || entry.emphasis ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              if (entry.subtitle != null)
                Text(entry.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall),
            ],
          ),
        ),
        if (entry.tag != null) ...[
          const SizedBox(width: FcSpace.sm),
          Text(entry.tag!, style: text.labelSmall?.copyWith(color: FitCoachColors.primaryText)),
        ],
        if (entry.badge > 0) _CountPill(entry.badge),
        if (entry.selected) const Icon(Icons.check, size: 18, color: FitCoachColors.primary),
      ],
    );
  }
}

class _SideNav extends StatelessWidget {
  final List<ShellDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final ShellAccount account;
  final bool collapsed;
  final VoidCallback? onToggle;

  const _SideNav({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
    required this.account,
    required this.collapsed,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final items = <Widget>[];
    String? section;
    for (var i = 0; i < destinations.length; i++) {
      final d = destinations[i];
      if (d.section != section) {
        section = d.section;
        if (i > 0 || section != null) {
          items.add(collapsed
              ? const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: FcSpace.sm),
                  child: Divider(height: 1, color: FitCoachColors.sidebarBorder),
                )
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, FcSpace.lg, 12, FcSpace.xs),
                  child: Text(
                    (section ?? '').toUpperCase(),
                    style: text.labelSmall?.copyWith(color: FitCoachColors.sidebarMuted, letterSpacing: 0.6),
                  ),
                ));
        }
      }
      items.add(TutorialAnchor(
        id: 'nav-${d.label}',
        child: _NavItem(
          destination: d,
          selected: i == selectedIndex,
          collapsed: collapsed,
          onTap: () => onSelect(i),
        ),
      ));
    }

    return Container(
      width: collapsed ? 60 : 208,
      color: FitCoachColors.sidebar,
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 50,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 20),
                child: Row(
                  mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
                  children: [
                    const FcBrandMark(size: 26),
                    if (!collapsed) ...[
                      const SizedBox(width: 10),
                      Text('CoachRing',
                          style: text.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                    ],
                  ],
                ),
              ),
            ),
            if (account.workspaceName != null)
              Padding(
                padding: EdgeInsets.fromLTRB(12, 0, 12, FcSpace.sm),
                child: _WorkspaceSwitcher(account: account, collapsed: collapsed),
              ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.symmetric(horizontal: collapsed ? 12 : 12, vertical: FcSpace.xs),
                children: items,
              ),
            ),
            const Divider(height: 1, color: FitCoachColors.sidebarBorder),
            _UserCard(account: account, collapsed: collapsed),
            if (onToggle != null)
              Padding(
                padding: const EdgeInsets.only(bottom: FcSpace.sm),
                child: Align(
                  alignment: collapsed ? Alignment.center : Alignment.centerRight,
                  child: IconButton(
                    tooltip: collapsed ? 'Expand sidebar' : 'Collapse sidebar',
                    onPressed: onToggle,
                    color: FitCoachColors.sidebarMuted,
                    icon: Icon(collapsed ? Icons.keyboard_double_arrow_right : Icons.keyboard_double_arrow_left,
                        size: 20),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final ShellDestination destination;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;

  const _NavItem({required this.destination, required this.selected, required this.collapsed, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : FitCoachColors.sidebarText.withValues(alpha: 0.82);
    final icon = Icon(selected ? destination.selectedIcon ?? destination.icon : destination.icon,
        size: 18, color: selected ? Colors.white : FitCoachColors.sidebarMuted);
    final child = collapsed
        ? SizedBox(height: 40, child: Center(child: _badged(icon, destination.badge)))
        : SizedBox(
            height: 34,
            child: Row(
              children: [
                const SizedBox(width: 12),
                icon,
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    destination.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: color,
                    ),
                  ),
                ),
                if (destination.badge > 0) _CountPill(destination.badge, dark: true),
                const SizedBox(width: 10),
              ],
            ),
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Semantics(
        selected: selected,
        button: true,
        child: Tooltip(
          message: collapsed ? destination.label : '',
          child: Material(
            key: ValueKey('nav-${destination.label}'),
            color: selected ? FitCoachColors.sidebarRaised : Colors.transparent,
            borderRadius: BorderRadius.circular(FcRadius.md),
            child: InkWell(
              borderRadius: BorderRadius.circular(FcRadius.md),
              onTap: onTap,
              child: Stack(
                children: [
                  child,
                  if (selected && !collapsed)
                    Positioned(
                      left: 0,
                      top: 10,
                      bottom: 10,
                      child: Container(
                        width: 3,
                        decoration: BoxDecoration(
                          color: FitCoachColors.primary,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkspaceSwitcher extends StatelessWidget {
  final ShellAccount account;
  final bool collapsed;
  const _WorkspaceSwitcher({required this.account, required this.collapsed});

  @override
  Widget build(BuildContext context) {
    final name = account.workspaceName!;
    final canSwitch = account.workspaces.length > 1;
    final initial = Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: FitCoachColors.primary,
        borderRadius: BorderRadius.circular(FcRadius.md),
      ),
      child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
    );
    final body = Container(
      padding: EdgeInsets.all(collapsed ? 6 : 8),
      decoration: BoxDecoration(
        color: FitCoachColors.sidebarRaised,
        borderRadius: BorderRadius.circular(FcRadius.md),
        border: Border.all(color: FitCoachColors.sidebarBorder),
      ),
      child: collapsed
          ? Center(child: initial)
          : Row(
              children: [
                initial,
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                      if (account.workspaceRole != null)
                        Text(account.workspaceRole!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: FitCoachColors.sidebarMuted, fontSize: 12)),
                    ],
                  ),
                ),
                if (canSwitch) const Icon(Icons.unfold_more, size: 18, color: FitCoachColors.sidebarMuted),
              ],
            ),
    );
    if (!canSwitch) return Tooltip(message: collapsed ? name : '', child: body);
    return PopupMenuButton<int>(
      tooltip: 'Switch workspace',
      position: PopupMenuPosition.under,
      onSelected: (i) => account.workspaces[i].onTap(),
      itemBuilder: (_) => [
        for (var i = 0; i < account.workspaces.length; i++)
          PopupMenuItem<int>(value: i, child: _MenuRow(account.workspaces[i])),
      ],
      child: body,
    );
  }
}

class _UserCard extends StatelessWidget {
  final ShellAccount account;
  final bool collapsed;
  const _UserCard({required this.account, required this.collapsed});

  @override
  Widget build(BuildContext context) {
    final signOut = IconButton(
      tooltip: 'Sign out',
      onPressed: account.onSignOut,
      color: FitCoachColors.sidebarMuted,
      icon: const Icon(Icons.logout, size: 20),
    );
    if (collapsed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: FcSpace.sm),
        child: Column(children: [
          Tooltip(message: account.name, child: InitialsAvatar(account.name, size: 28)),
          const SizedBox(height: FcSpace.xs),
          signOut,
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          InitialsAvatar(account.name, size: 28),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(account.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                Text(account.email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: FitCoachColors.sidebarMuted, fontSize: 12)),
              ],
            ),
          ),
          signOut,
        ],
      ),
    );
  }
}

/// A page with tabs. Pushed on its own the tabs sit under an app bar;
/// inside an [AdaptiveShell] they sit on a white strip under the top bar.
/// Must be placed under a [DefaultTabController].
class TabbedPage extends StatelessWidget {
  final String title;
  final List<Widget> tabs;
  final List<Widget> views;
  final bool scrollable;
  final double maxWidth;

  const TabbedPage({
    super.key,
    required this.title,
    required this.tabs,
    required this.views,
    this.scrollable = false,
    this.maxWidth = 960,
  });

  TabBar get _bar => TabBar(
        isScrollable: scrollable,
        tabAlignment: scrollable ? TabAlignment.start : null,
        labelPadding: scrollable ? null : const EdgeInsets.symmetric(horizontal: 2),
        tabs: tabs,
      );

  Widget get _views => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: TabBarView(children: views),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (AppShellScope.embedded(context)) {
      return Column(
        children: [
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              color: FitCoachColors.surface,
              border: Border(bottom: BorderSide(color: FitCoachColors.border)),
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: _bar),
            ),
          ),
          Expanded(child: _views),
        ],
      );
    }
    return Scaffold(
      backgroundColor: FitCoachColors.background,
      appBar: AppBar(title: Text(title), bottom: _bar),
      body: SafeArea(child: _views),
    );
  }
}
