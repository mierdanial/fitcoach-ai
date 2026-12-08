import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show getDatabasesPath;

import '../core/theme/app_theme.dart';
import '../widgets/fc_ui.dart';

// ================================================================= storage

/// Remembers which tutorials a user has seen on this device.
abstract class TutorialStore {
  Future<bool> seen(String key);
  Future<void> markSeen(String key);
}

/// Seen tutorials as a small JSON list in the app's data folder, beside (not
/// inside) the local database. If the file cannot be read, every tutorial
/// counts as seen, so a storage problem never traps anyone in a walkthrough.
class FileTutorialStore implements TutorialStore {
  Set<String>? _keys;

  Future<File> _file() async => File(p.join(await getDatabasesPath(), 'coachring_tutorials.json'));

  Future<Set<String>?> _load() async {
    if (_keys != null) return _keys;
    try {
      final file = await _file();
      if (!await file.exists()) return _keys = <String>{};
      final data = jsonDecode(await file.readAsString());
      return _keys = {for (final k in data as List) k.toString()};
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> seen(String key) async => (await _load())?.contains(key) ?? true;

  @override
  Future<void> markSeen(String key) async {
    final keys = await _load();
    if (keys == null || !keys.add(key)) return;
    try {
      final file = await _file();
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(keys.toList()));
    } catch (_) {
      // Not saved: the tutorial may show again next time, which is harmless.
    }
  }
}

/// In-memory store, for tests.
class MemoryTutorialStore implements TutorialStore {
  final Set<String> keys;
  final bool seenAll;

  MemoryTutorialStore({Set<String>? seen, this.seenAll = false}) : keys = seen ?? <String>{};

  @override
  Future<bool> seen(String key) async => seenAll || keys.contains(key);

  @override
  Future<void> markSeen(String key) async => keys.add(key);
}

final tutorialStoreProvider = Provider<TutorialStore>((ref) => FileTutorialStore());

// ================================================================= anchors

/// Marks a widget that a tutorial step can point at, by [id]. Navigation
/// tabs are `nav-<label>`, the More tab is `nav-more`, the avatar `account`.
class TutorialAnchor extends StatefulWidget {
  final String id;
  final Widget child;

  const TutorialAnchor({super.key, required this.id, required this.child});

  static final _anchors = <String, List<_TutorialAnchorState>>{};

  /// The most recently shown anchor with this id, if any is on screen.
  static BuildContext? contextOf(String id) {
    final list = _anchors[id];
    if (list == null) return null;
    for (final s in list.reversed) {
      if (s.mounted) return s.context;
    }
    return null;
  }

  /// Where the anchor is on screen, in global coordinates.
  static Rect? rectOf(String id) {
    final box = contextOf(id)?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  State<TutorialAnchor> createState() => _TutorialAnchorState();
}

class _TutorialAnchorState extends State<TutorialAnchor> {
  void _add(String id) => (TutorialAnchor._anchors[id] ??= []).add(this);

  void _remove(String id) {
    final list = TutorialAnchor._anchors[id];
    list?.remove(this);
    if (list != null && list.isEmpty) TutorialAnchor._anchors.remove(id);
  }

  @override
  void initState() {
    super.initState();
    _add(widget.id);
  }

  @override
  void didUpdateWidget(covariant TutorialAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      _remove(oldWidget.id);
      _add(widget.id);
    }
  }

  @override
  void dispose() {
    _remove(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// ================================================================= content

/// One card of the welcome carousel.
class TutorialCard {
  final IconData icon;
  final String title;
  final String body;
  const TutorialCard(this.icon, this.title, this.body);
}

/// One coach mark. [anchors] are tried in order; the step is left out when
/// none of them is on screen.
class TutorialStep {
  final List<String> anchors;
  final String title;
  final String body;
  const TutorialStep(this.anchors, this.title, this.body);
}

class TutorialSpec {
  /// Identifies the tutorial in the [TutorialStore].
  final String key;
  final List<TutorialCard> cards;
  final List<TutorialStep> steps;
  final String doneBody;

  const TutorialSpec({
    required this.key,
    required this.cards,
    required this.steps,
    required this.doneBody,
  });
}

// ================================================================= flow

/// Welcome carousel, then coach marks on the screen behind, then "You're all
/// set". Skip at any point ends it.
Future<void> runTutorial(BuildContext context, TutorialSpec spec) async {
  final start = await Navigator.of(context).push<bool>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => TutorialWelcome(cards: spec.cards),
  ));
  if (start != true || !context.mounted) return;
  final finished = await showCoachMarks(context, spec.steps);
  if (!finished || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => TutorialDone(body: spec.doneBody),
  );
}

/// Shows [spec] once per store key, after the screen it wraps is visible
/// (not while the startup cover is still on top).
class TutorialLauncher extends ConsumerStatefulWidget {
  final TutorialSpec spec;
  final Widget child;

  const TutorialLauncher({super.key, required this.spec, required this.child});

  @override
  ConsumerState<TutorialLauncher> createState() => _TutorialLauncherState();
}

class _TutorialLauncherState extends ConsumerState<TutorialLauncher> {
  String? _checked;

  void _check() {
    final key = widget.spec.key;
    if (_checked == key || !TickerMode.valuesOf(context).enabled) return;
    _checked = key;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final store = ref.read(tutorialStoreProvider);
      if (await store.seen(key) || !mounted) return;
      await store.markSeen(key);
      if (mounted) await runTutorial(context, widget.spec);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _check();
  }

  @override
  void didUpdateWidget(covariant TutorialLauncher oldWidget) {
    super.didUpdateWidget(oldWidget);
    _check();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// ================================================================= welcome

class TutorialWelcome extends StatefulWidget {
  final List<TutorialCard> cards;
  const TutorialWelcome({super.key, required this.cards});

  @override
  State<TutorialWelcome> createState() => _TutorialWelcomeState();
}

class _TutorialWelcomeState extends State<TutorialWelcome> {
  final _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _next() {
    if (_page == widget.cards.length - 1) {
      Navigator.pop(context, true);
    } else {
      _pages.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final last = _page == widget.cards.length - 1;
    return Scaffold(
      backgroundColor: FitCoachColors.surface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, FcSpace.sm, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                const FcBrandMark(size: 28),
                const SizedBox(width: FcSpace.sm),
                Text('CoachRing', style: text.titleMedium),
                const Spacer(),
                TextButton(
                  key: const ValueKey('tutorial-skip'),
                  onPressed: () => Navigator.pop(context, false),
                  style: TextButton.styleFrom(foregroundColor: FitCoachColors.textSecondary),
                  child: const Text('Skip'),
                ),
              ]),
              Expanded(
                child: PageView(
                  controller: _pages,
                  onPageChanged: (i) => setState(() => _page = i),
                  children: [
                    for (final card in widget.cards)
                      Center(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 96,
                                height: 96,
                                decoration: const BoxDecoration(
                                  color: FitCoachColors.primaryTint,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(card.icon, size: 40, color: FitCoachColors.primary),
                              ),
                              const SizedBox(height: 28),
                              Text(card.title,
                                  textAlign: TextAlign.center,
                                  style: text.headlineSmall?.copyWith(fontSize: 22, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 10),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: FcSpace.lg),
                                child: Text(card.body,
                                    textAlign: TextAlign.center,
                                    style: text.bodyLarge?.copyWith(color: FitCoachColors.textSecondary)),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < widget.cards.length; i++)
                    Container(
                      width: i == _page ? 20 : 6,
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: i == _page ? FitCoachColors.primary : FitCoachColors.borderStrong,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              SizedBox(
                height: 46,
                child: FcPrimaryButton(
                  key: const ValueKey('tutorial-next'),
                  label: last ? 'Get started' : 'Next',
                  onPressed: _next,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ================================================================= coach marks

/// Points at each step's anchor in turn. True when the last step is done,
/// false when skipped. Steps whose anchors are not on screen are left out.
Future<bool> showCoachMarks(BuildContext context, List<TutorialStep> steps) async {
  final shown = [
    for (final s in steps)
      if (s.anchors.any((a) => TutorialAnchor.contextOf(a) != null)) s,
  ];
  if (shown.isEmpty) return true;
  final done = await Navigator.of(context).push<bool>(PageRouteBuilder<bool>(
    opaque: false,
    transitionDuration: const Duration(milliseconds: 150),
    reverseTransitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (_, __, ___) => _CoachMarks(steps: shown),
    transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: child),
  ));
  return done ?? false;
}

class _CoachMarks extends StatefulWidget {
  final List<TutorialStep> steps;
  const _CoachMarks({required this.steps});

  @override
  State<_CoachMarks> createState() => _CoachMarksState();
}

class _CoachMarksState extends State<_CoachMarks> {
  int _index = 0;
  bool _ready = false;

  TutorialStep get _step => widget.steps[_index];

  String? get _anchor {
    for (final a in _step.anchors) {
      if (TutorialAnchor.contextOf(a) != null) return a;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  /// Scrolls the step's anchor into view, then shows the step.
  Future<void> _reveal() async {
    final id = _anchor;
    final target = id == null ? null : TutorialAnchor.contextOf(id);
    if (target != null && Scrollable.maybeOf(target) != null) {
      await Scrollable.ensureVisible(target,
          alignment: 0.2, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    }
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) setState(() => _ready = true);
  }

  void _next() {
    if (_index == widget.steps.length - 1) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _index++;
      _ready = false;
    });
    _reveal();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final id = _anchor;
    final raw = _ready && id != null ? TutorialAnchor.rectOf(id) : null;
    final screen = Offset.zero & size;
    final hole = raw != null && raw.overlaps(screen) ? raw.inflate(4).intersect(screen.deflate(2)) : null;
    final below = hole != null && hole.center.dy < size.height / 2;
    final arrowX = hole == null ? 0.0 : (hole.center.dx - 16 - 12).clamp(8.0, size.width - 32 - 32);
    final arrow = Padding(
      padding: EdgeInsets.only(left: arrowX),
      child: Icon(below ? Icons.arrow_upward : Icons.arrow_downward, color: Colors.white, size: 24),
    );
    final card = _TipCard(
      key: ValueKey('tutorial-step-$_index'),
      position: '${_index + 1} of ${widget.steps.length}',
      step: _step,
      last: _index == widget.steps.length - 1,
      onNext: _next,
      onSkip: () => Navigator.pop(context, false),
    );
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {},
              child: CustomPaint(painter: _SpotlightPainter(hole)),
            ),
          ),
          if (_ready)
            Positioned(
              left: 16,
              right: 16,
              top: below ? hole.bottom + 4 : null,
              bottom: hole == null
                  ? 24 + MediaQuery.paddingOf(context).bottom
                  : (below ? null : size.height - hole.top + 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hole != null && below) Align(alignment: Alignment.centerLeft, child: arrow),
                  card,
                  if (hole != null && !below) Align(alignment: Alignment.centerLeft, child: arrow),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _TipCard extends StatelessWidget {
  final String position;
  final TutorialStep step;
  final bool last;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  const _TipCard({
    super.key,
    required this.position,
    required this.step,
    required this.last,
    required this.onNext,
    required this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(FcSpace.xl, FcSpace.xl, FcSpace.lg, FcSpace.lg),
      decoration: BoxDecoration(
        color: FitCoachColors.surface,
        borderRadius: BorderRadius.circular(FcRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(position,
              style: text.labelMedium?.copyWith(color: FitCoachColors.primaryText, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(step.title, style: text.titleMedium),
          const SizedBox(height: FcSpace.xs),
          Padding(
            padding: const EdgeInsets.only(right: FcSpace.sm),
            child: Text(step.body, style: text.bodyMedium),
          ),
          const SizedBox(height: FcSpace.md),
          Row(children: [
            TextButton(
              key: const ValueKey('tutorial-skip-tour'),
              onPressed: onSkip,
              style: TextButton.styleFrom(
                foregroundColor: FitCoachColors.textSecondary,
                padding: const EdgeInsets.symmetric(horizontal: 0),
              ),
              child: const Text('Skip tour'),
            ),
            const Spacer(),
            FilledButton(
              key: const ValueKey('tutorial-next-step'),
              onPressed: onNext,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 34)),
              child: Text(last ? 'Done' : 'Next'),
            ),
          ]),
        ],
      ),
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  final Rect? hole;
  const _SpotlightPainter(this.hole);

  @override
  void paint(Canvas canvas, Size size) {
    final dim = Paint()..color = FitCoachColors.textPrimary.withValues(alpha: 0.7);
    final screen = Path()..addRect(Offset.zero & size);
    if (hole == null) {
      canvas.drawPath(screen, dim);
      return;
    }
    final spot = RRect.fromRectAndRadius(hole!, const Radius.circular(FcRadius.lg));
    canvas.drawPath(Path.combine(PathOperation.difference, screen, Path()..addRRect(spot)), dim);
    canvas.drawRRect(
      spot,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = FitCoachColors.primary,
    );
  }

  @override
  bool shouldRepaint(covariant _SpotlightPainter old) => old.hole != hole;
}

// ================================================================= finish

class TutorialDone extends StatelessWidget {
  final String body;
  const TutorialDone({super.key, required this.body});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Dialog(
      child: Padding(
        padding: const EdgeInsets.all(FcSpace.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: FitCoachColors.successTint,
                borderRadius: BorderRadius.circular(FcRadius.lg),
              ),
              child: const Icon(Icons.check_circle_outline, size: 28, color: FitCoachColors.success),
            ),
            const SizedBox(height: FcSpace.xl),
            Text("You're all set", style: text.titleLarge),
            const SizedBox(height: 6),
            Text(body,
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(color: FitCoachColors.textSecondary)),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: FcPrimaryButton(
                key: const ValueKey('tutorial-start'),
                label: 'Start',
                onPressed: () => Navigator.pop(context),
              ),
            ),
            const SizedBox(height: FcSpace.lg),
            Text('Replay tutorial anytime from your account menu',
                textAlign: TextAlign.center,
                style: text.bodySmall?.copyWith(color: FitCoachColors.primaryText)),
          ],
        ),
      ),
    );
  }
}
