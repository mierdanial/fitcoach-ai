import 'package:flutter/material.dart';

import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../state/fitcoach_controller.dart';
import '../widgets/fc_card.dart';
import '../widgets/fc_ui.dart';

class CoachScreen extends ConsumerStatefulWidget {
  const CoachScreen({super.key});

  @override
  ConsumerState<CoachScreen> createState() {
    return _CoachScreenState();
  }
}

class _CoachScreenState extends ConsumerState<CoachScreen> {
  final TextEditingController input = TextEditingController();

  bool sending = false;
  final _scroll = ScrollController();

  static const List<String> suggestions = [
    'How do I know when to increase my weights?',
    'I hit a plateau. What should I change?',
    'What should I eat before training?',
    'How many rest days do I need?',
    'Can you modify exercises for bad knees?',
  ];

  @override
  void dispose() {
    input.dispose();
    _scroll.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(fitCoachProvider);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return asyncState.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Unable to load AI Coach.\n$error'),
        ),
      ),
      data: (state) => Column(
        children: [
          if (!keyboardOpen) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: FcCard(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const FcIconTile(Icons.auto_awesome, size: 42),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'A coach that knows you.',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${state.hasProfile ? 'Profile ready' : 'No profile'} · ${state.hasPlan ? 'Plan ready' : 'No plan'} · ${state.workouts.length} entries',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final question in suggestions)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ActionChip(
                        label: Text(question),
                        onPressed: sending ? null : () => _send(question),
                      ),
                    ),
                ],
              ),
            ),
          ],
          Expanded(
            child: state.chatHistory.isEmpty && !sending
                ? const _CoachWelcome()
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(16),
                    itemCount: state.chatHistory.length + (sending ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == state.chatHistory.length) {
                        return const Padding(
                          padding: EdgeInsets.all(16),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              SizedBox(width: 12),
                              Flexible(child: Text('Your coach is thinking…')),
                            ],
                          ),
                        );
                      }
                      final message = state.chatHistory[index];
                      final isUser = message['role'] == 'user';
                      final content = message['content']?.toString() ?? '';
                      return Align(
                        alignment: isUser
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.sizeOf(context).width > 700
                                ? 600
                                : MediaQuery.sizeOf(context).width * 0.84,
                          ),
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            gradient: isUser
                                ? const LinearGradient(
                                    colors: [
                                      Color(0xFF354EA4),
                                      Color(0xFF5D3C9B),
                                    ],
                                  )
                                : FitCoachColors.cardGradient,
                            border: Border.all(color: FitCoachColors.border),
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(20),
                              topRight: const Radius.circular(20),
                              bottomLeft: Radius.circular(isUser ? 20 : 5),
                              bottomRight: Radius.circular(isUser ? 5 : 20),
                            ),
                          ),
                          child: isUser
                              ? Text(
                                  content,
                                  style: const TextStyle(color: Colors.white),
                                )
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'FITCOACH AI',
                                      style: TextStyle(
                                        color: FitCoachColors.purple,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.2,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    MarkdownBody(
                                      data: content,
                                      selectable: true,
                                    ),
                                  ],
                                ),
                        ),
                      );
                    },
                  ),
          ),
          if (state.coachSources.isNotEmpty)
            TextButton.icon(
              icon: const Icon(Icons.menu_book_outlined, size: 18),
              label: Text(
                '${state.coachSources.length} sources · latest answer',
              ),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (context) => SafeArea(
                  child: SizedBox(
                    height: MediaQuery.sizeOf(context).height * 0.65,
                    child: ListView(
                      padding: const EdgeInsets.all(20),
                      children: [
                        const FcHeading('Evidence behind your answer'),
                        for (final source in state.coachSources)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: FcCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    source.source,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  SelectableText(source.text),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Relevance: ${source.score.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      color: FitCoachColors.cyan,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 12, 16),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: FitCoachColors.border)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: input,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    decoration: const InputDecoration(
                      hintText: 'Ask your coach…',
                    ),
                    onSubmitted: (_) {
                      if (!sending) _send(input.text);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Send message',
                  onPressed: sending ? null : () => _send(input.text),
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
                IconButton(
                  tooltip: 'Clear chat',
                  onPressed: sending || state.chatHistory.isEmpty
                      ? null
                      : _confirmClearChat,
                  icon: const Icon(Icons.delete_outline, size: 20),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send(String message) async {
    final trimmed = message.trim();

    if (trimmed.isEmpty || sending) {
      return;
    }

    input.clear();

    setState(() {
      sending = true;
    });
    _scrollToLatest();

    try {
      await ref.read(fitCoachProvider.notifier).sendMessage(trimmed);
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() {
          sending = false;
        });
        _scrollToLatest();
      }
    }
  }

  Future<void> _confirmClearChat() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Clear chat?'),
          content: const Text('All saved AI Coach messages will be removed.'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context, false);
              },
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(context, true);
              },
              child: const Text('Clear'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await ref.read(fitCoachProvider.notifier).clearChat();
    }
  }
}

class _CoachWelcome extends StatelessWidget {
  const _CoachWelcome();
  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            children: [
              const FcBrandMark(size: 74),
              const SizedBox(height: 24),
              Text(
                'Let’s find your next step.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              const Text(
                'Ask about your training plan, progress, recovery or sport-science evidence.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              const Chip(
                avatar: Icon(Icons.menu_book_outlined, size: 16),
                label: Text('Grounded in sport science'),
              ),
            ],
          ),
        ),
      );
}
