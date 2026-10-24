import 'package:flutter/material.dart';

import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../state/fitcoach_controller.dart';
import '../widgets/fc_card.dart';

class CoachScreen
    extends ConsumerStatefulWidget {
  const CoachScreen({
    super.key,
  });

  @override
  ConsumerState<CoachScreen>
      createState() {
    return _CoachScreenState();
  }
}

class _CoachScreenState
    extends ConsumerState<CoachScreen> {
  final TextEditingController input =
      TextEditingController();

  bool sending = false;

  static const List<String>
      suggestions = [
    'How do I know when to increase my weights?',
    'I hit a plateau. What should I change?',
    'What should I eat before training?',
    'How many rest days do I need?',
    'Can you modify exercises for bad knees?',
  ];

  @override
  void dispose() {
    input.dispose();

    super.dispose();
  }

  @override
  Widget build(
    BuildContext context,
  ) {
    final asyncState =
        ref.watch(
      fitCoachProvider,
    );

    return asyncState.when(
      loading: () {
        return const Center(
          child:
              CircularProgressIndicator(),
        );
      },

      error: (error, stackTrace) {
        return Center(
          child: Padding(
            padding:
                const EdgeInsets.all(
              24,
            ),
            child: Text(
              'Unable to load AI Coach.\n\n$error',
              textAlign:
                  TextAlign.center,
            ),
          ),
        );
      },

      data: (state) {
        return Column(
          children: [
            // ------------------------------------------
            // CONTEXT STATUS
            // ------------------------------------------

            Padding(
              padding:
                  const EdgeInsets.fromLTRB(
                16,
                16,
                16,
                8,
              ),
              child: FcCard(
                child: Row(
                  children: [
                    _contextStatus(
                      '👤',
                      'Profile',
                      state.hasProfile,
                    ),

                    _contextStatus(
                      '⚡',
                      'Plan',
                      state.hasPlan,
                    ),

                    _contextStatus(
                      '📋',
                      '${state.workouts.length}',
                      state
                          .workouts
                          .isNotEmpty,
                    ),

                    _contextStatus(
                      '🤖',
                      'Online',
                      true,
                    ),
                  ],
                ),
              ),
            ),

            // ------------------------------------------
            // SUGGESTED QUESTIONS
            // ------------------------------------------

            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection:
                    Axis.horizontal,
                padding:
                    const EdgeInsets.symmetric(
                  horizontal: 16,
                ),
                children: suggestions
                    .map(
                      (question) =>
                          Padding(
                        padding:
                            const EdgeInsets
                                .only(
                          right: 6,
                        ),
                        child:
                            ActionChip(
                          label:
                              Text(
                            question,
                          ),
                          onPressed:
                              sending
                                  ? null
                                  : () {
                                      _send(
                                        question,
                                      );
                                    },
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),

            const SizedBox(
              height: 4,
            ),

            // ------------------------------------------
            // CHAT HISTORY
            // ------------------------------------------

            Expanded(
              child:
                  state.chatHistory.isEmpty
                      ? const _CoachWelcome()
                      : ListView.builder(
                          padding:
                              const EdgeInsets
                                  .all(
                            16,
                          ),
                          itemCount: state
                                  .chatHistory
                                  .length +
                              (sending
                                  ? 1
                                  : 0),
                          itemBuilder:
                              (
                            context,
                            index,
                          ) {
                            if (index ==
                                    state
                                        .chatHistory
                                        .length &&
                                sending) {
                              return const Align(
                                alignment:
                                    Alignment
                                        .centerLeft,
                                child:
                                    Padding(
                                  padding:
                                      EdgeInsets
                                          .all(
                                    12,
                                  ),
                                  child:
                                      Row(
                                    mainAxisSize:
                                        MainAxisSize
                                            .min,
                                    children: [
                                      SizedBox(
                                        width:
                                            20,
                                        height:
                                            20,
                                        child:
                                            CircularProgressIndicator(
                                          strokeWidth:
                                              2,
                                        ),
                                      ),
                                      SizedBox(
                                        width:
                                            10,
                                      ),
                                      Text(
                                        'FitCoach is thinking...',
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }

                            final message =
                                state
                                        .chatHistory[
                                    index];

                            final role =
                                message['role']
                                    ?.toString();

                            final content =
                                message['content']
                                        ?.toString() ??
                                    '';

                            final isUser =
                                role == 'user';

                            return Align(
                              alignment: isUser
                                  ? Alignment
                                      .centerRight
                                  : Alignment
                                      .centerLeft,
                              child:
                                  Container(
                                constraints:
                                    const BoxConstraints(
                                  maxWidth:
                                      600,
                                ),
                                margin:
                                    const EdgeInsets
                                        .only(
                                  bottom: 10,
                                ),
                                padding:
                                    const EdgeInsets
                                        .all(
                                  14,
                                ),
                                decoration:
                                    BoxDecoration(
                                  color: isUser
                                      ? FitCoachColors
                                          .input
                                      : FitCoachColors
                                          .surface,
                                  borderRadius:
                                      BorderRadius
                                          .circular(
                                    16,
                                  ),
                                  border:
                                      Border.all(
                                    color:
                                        FitCoachColors
                                            .border,
                                  ),
                                ),
                                child: isUser
                                    ? Text(
                                        content,
                                      )
                                    : MarkdownBody(
                                        data:
                                            content,
                                      ),
                              ),
                            );
                          },
                        ),
            ),

            // ------------------------------------------
            // RAG EVIDENCE
            // ------------------------------------------

            if (state
                .coachSources
                .isNotEmpty)
              Container(
                decoration:
                    const BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color:
                          FitCoachColors
                              .border,
                    ),
                  ),
                ),
                child:
                    ExpansionTile(
                  leading:
                      const Icon(
                    Icons
                        .menu_book_outlined,
                  ),
                  title:
                      const Text(
                    'Evidence used for latest answer',
                  ),
                  subtitle: Text(
                    '${state.coachSources.length} RAG sources retrieved',
                  ),
                  children: state
                      .coachSources
                      .map(
                        (source) {
                          return ListTile(
                            dense:
                                true,
                            title:
                                Text(
                              source
                                  .source,
                              style:
                                  const TextStyle(
                                fontWeight:
                                    FontWeight
                                        .w600,
                              ),
                            ),
                            subtitle:
                                Padding(
                              padding:
                                  const EdgeInsets
                                      .only(
                                top: 4,
                              ),
                              child:
                                  Text(
                                source
                                    .text,
                                maxLines:
                                    4,
                                overflow:
                                    TextOverflow
                                        .ellipsis,
                              ),
                            ),
                            trailing:
                                Text(
                              source
                                  .score
                                  .toStringAsFixed(
                                2,
                              ),
                              style:
                                  const TextStyle(
                                color:
                                    FitCoachColors
                                        .green,
                              ),
                            ),
                          );
                        },
                      )
                      .toList(),
                ),
              ),

            // ------------------------------------------
            // MESSAGE BOX
            // ------------------------------------------

            Container(
              padding:
                  const EdgeInsets.all(
                12,
              ),
              decoration:
                  const BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color:
                        FitCoachColors
                            .border,
                  ),
                ),
              ),
              child: Row(
                crossAxisAlignment:
                    CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child:
                        TextField(
                      controller:
                          input,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction:
                          TextInputAction
                              .send,
                      decoration:
                          const InputDecoration(
                        hintText:
                            'Ask your coach...',
                      ),
                      onSubmitted:
                          (_) {
                        if (!sending) {
                          _send(
                            input.text,
                          );
                        }
                      },
                    ),
                  ),

                  const SizedBox(
                    width: 8,
                  ),

                  IconButton.filled(
                    onPressed:
                        sending
                            ? null
                            : () {
                                _send(
                                  input
                                      .text,
                                );
                              },
                    icon:
                        const Icon(
                      Icons.send,
                    ),
                  ),

                  const SizedBox(
                    width: 4,
                  ),

                  IconButton(
                    tooltip:
                        'Clear chat',
                    onPressed: state
                            .chatHistory
                            .isEmpty
                        ? null
                        : _confirmClearChat,
                    icon:
                        const Icon(
                      Icons
                          .delete_outline,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _contextStatus(
    String icon,
    String value,
    bool ready,
  ) {
    return Expanded(
      child: Column(
        children: [
          Text(
            icon,
            style:
                const TextStyle(
              fontSize: 19,
            ),
          ),

          const SizedBox(
            height: 4,
          ),

          Text(
            value,
            textAlign:
                TextAlign.center,
            style: TextStyle(
              fontSize: 10,
              fontWeight:
                  FontWeight.w600,
              color: ready
                  ? FitCoachColors
                      .lime
                  : FitCoachColors
                      .danger,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _send(
    String message,
  ) async {
    final trimmed =
        message.trim();

    if (trimmed.isEmpty ||
        sending) {
      return;
    }

    input.clear();

    setState(() {
      sending = true;
    });

    try {
      await ref
          .read(
            fitCoachProvider
                .notifier,
          )
          .sendMessage(
            trimmed,
          );
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context)
          .showSnackBar(
        SnackBar(
          content: Text(
            error.toString(),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          sending = false;
        });
      }
    }
  }

  Future<void>
      _confirmClearChat() async {
    final confirmed =
        await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title:
              const Text(
            'Clear chat?',
          ),
          content:
              const Text(
            'All saved AI Coach messages will be removed.',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(
                  context,
                  false,
                );
              },
              child:
                  const Text(
                'Cancel',
              ),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(
                  context,
                  true,
                );
              },
              child:
                  const Text(
                'Clear',
              ),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await ref
          .read(
            fitCoachProvider
                .notifier,
          )
          .clearChat();
    }
  }
}

class _CoachWelcome
    extends StatelessWidget {
  const _CoachWelcome();

  @override
  Widget build(
    BuildContext context,
  ) {
    return Center(
      child: SingleChildScrollView(
        padding:
            const EdgeInsets.all(
          30,
        ),
        child: Column(
          mainAxisSize:
              MainAxisSize.min,
          children: [
            const Text(
              '🤖',
              style:
                  TextStyle(
                fontSize: 54,
              ),
            ),

            const SizedBox(
              height: 14,
            ),

            Text(
              'FitCoach AI',
              style:
                  Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(
                        fontWeight:
                            FontWeight
                                .w800,
                      ),
            ),

            const SizedBox(
              height: 10,
            ),

            const Text(
              'Ask about your training plan, progress, workout history, recovery or sport-science evidence.',
              textAlign:
                  TextAlign.center,
            ),

            const SizedBox(
              height: 14,
            ),

            Container(
              padding:
                  const EdgeInsets
                      .symmetric(
                horizontal: 12,
                vertical: 6,
              ),
              decoration:
                  BoxDecoration(
                color:
                    FitCoachColors
                        .green
                        .withValues(
                  alpha: 0.08,
                ),
                borderRadius:
                    BorderRadius
                        .circular(
                  30,
                ),
                border:
                    Border.all(
                  color:
                      FitCoachColors
                          .green
                          .withValues(
                    alpha: 0.25,
                  ),
                ),
              ),
              child:
                  const Text(
                '● RAG ACTIVE',
                style:
                    TextStyle(
                  color:
                      FitCoachColors
                          .green,
                  fontSize: 11,
                  fontWeight:
                      FontWeight
                          .w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}