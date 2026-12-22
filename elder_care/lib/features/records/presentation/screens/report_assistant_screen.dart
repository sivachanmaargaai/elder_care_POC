import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/dashboard_colors.dart';
import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../data/repositories/lab_report_api_repository.dart';
import '../../domain/entities/lab_report.dart';
import '../../domain/entities/report_chat.dart';
import '../widgets/record_page_style.dart';

/// Dedicated full-screen page for strictly report-scoped AI Q&A.
class ReportAssistantScreen extends StatefulWidget {
  final LabReportApiRepository repository;
  final PatientChoice initialPatient;
  final List<PatientChoice> patients;
  final bool initialPocMode;
  final List<String> starterQuestions;

  const ReportAssistantScreen({
    super.key,
    required this.repository,
    required this.initialPatient,
    this.patients = const [],
    this.initialPocMode = false,
    this.starterQuestions = const [],
  });

  @override
  State<ReportAssistantScreen> createState() => _ReportAssistantScreenState();
}

class _ChatBubbleEntry {
  final ReportChatRole role;
  final String text;
  final bool isOutOfScope;

  const _ChatBubbleEntry({
    required this.role,
    required this.text,
    this.isOutOfScope = false,
  });

  bool get isUser => role == ReportChatRole.user;

  ChatHistoryTurn toTurn() => ChatHistoryTurn(role: role, content: text);
}

class _ReportAssistantScreenState extends State<ReportAssistantScreen> {
  static const List<String> _defaultStarters = [
    'How did my cholesterol levels change across all my uploaded reports?',
    'Which readings are outside the recommended range?',
    'What did my very first uploaded report show?',
    'What questions should I ask my doctor based on these results?',
  ];

  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  final List<_ChatBubbleEntry> _messages = [];

  late PatientChoice _patient;
  late bool _pocMode;
  late List<String> _suggestedQuestions;
  bool _sending = false;
  String? _inlineError;
  bool _offerPocRetry = false;
  String? _pendingRetryMessage;

  @override
  void initState() {
    super.initState();
    _patient = widget.initialPatient;
    _pocMode = widget.initialPocMode;
    _suggestedQuestions = _buildInitialStarters(widget.starterQuestions);
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  List<String> _buildInitialStarters(List<String> custom) {
    final merged = <String>[
      for (final q in custom)
        if (q.trim().isNotEmpty) q.trim(),
      ..._defaultStarters,
    ];
    final seen = <String>{};
    final result = <String>[];
    for (final q in merged) {
      if (seen.add(q)) {
        result.add(q);
        if (result.length == 4) break;
      }
    }
    return result;
  }

  void _selectPatient(PatientChoice next) {
    if (next.id == _patient.id) return;
    setState(() {
      _patient = next;
      _messages.clear();
      _inlineError = null;
      _offerPocRetry = false;
      _pendingRetryMessage = null;
      _suggestedQuestions = _buildInitialStarters(const []);
    });
  }

  void _clearConversation() {
    if (_sending) return;
    setState(() {
      _messages.clear();
      _inlineError = null;
      _offerPocRetry = false;
      _pendingRetryMessage = null;
      _suggestedQuestions = _buildInitialStarters(
        _patient.id == widget.initialPatient.id
            ? widget.starterQuestions
            : const [],
      );
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _sendMessage(
    String rawText, {
    bool isRetry = false,
    bool? pocOverride,
  }) async {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty || _sending) return;

    final usePoc = pocOverride ?? _pocMode;
    final previousTurns = <ChatHistoryTurn>[
      for (final entry in _messages) entry.toTurn(),
    ];
    final historyForRequest = isRetry &&
            previousTurns.isNotEmpty &&
            previousTurns.last.role == ReportChatRole.user &&
            previousTurns.last.content == trimmed
        ? previousTurns.sublist(0, previousTurns.length - 1)
        : previousTurns;

    setState(() {
      if (!isRetry) {
        _messages.add(
          _ChatBubbleEntry(role: ReportChatRole.user, text: trimmed),
        );
        _controller.clear();
      }
      _pocMode = usePoc;
      _sending = true;
      _inlineError = null;
      _offerPocRetry = false;
      _pendingRetryMessage = trimmed;
    });
    _scrollToBottom();

    try {
      final reply = await widget.repository.askReportAssistant(
        patientProfileId: _patient.id,
        message: trimmed,
        history: historyForRequest,
        poc: usePoc,
      );
      if (!mounted) return;
      setState(() {
        _messages.add(
          _ChatBubbleEntry(
            role: ReportChatRole.assistant,
            text: reply.reply,
            isOutOfScope: reply.isOutOfScope,
          ),
        );
        if (reply.suggestedQuestions.isNotEmpty) {
          _suggestedQuestions = reply.suggestedQuestions;
        }
        _pendingRetryMessage = null;
      });
      _scrollToBottom();
    } catch (error) {
      if (!mounted) return;
      final canOfferPoc =
          error is ReportChatException && error.isNotVerified && !usePoc;
      setState(() {
        _inlineError = labErrorMessage(error);
        _offerPocRetry = canOfferPoc;
      });
      _scrollToBottom();
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  void _copyReply(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Answer copied to clipboard.')),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final availablePatients = widget.patients
        .where((p) => p.id.isNotEmpty)
        .toList();
    final canSwitchPatient = availablePatients.length > 1 && !_sending;

    return RecordPageStyle(
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF5D2EA8), Color(0xFF2B2E83)],
                  ),
                  border: Border.all(color: const Color(0xFF3EF3D2), width: 1.5),
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: Colors.white,
                  size: 17,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Report Assistant',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (canSwitchPatient)
                      PopupMenuButton<PatientChoice>(
                        onSelected: _selectPatient,
                        itemBuilder: (_) => [
                          for (final p in availablePatients)
                            PopupMenuItem<PatientChoice>(
                              value: p,
                              child: Text(p.label),
                            ),
                        ],
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                '${_patient.name} · Uploaded reports',
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.arrow_drop_down,
                              size: 18,
                              color: colors.primary,
                            ),
                          ],
                        ),
                      )
                    else
                      Text(
                        '${_patient.name} · Uploaded reports',
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.xs),
              child: FilterChip(
                label: const Text('POC'),
                selected: _pocMode,
                visualDensity: VisualDensity.compact,
                onSelected: _sending
                    ? null
                    : (_) => setState(() => _pocMode = !_pocMode),
              ),
            ),
            if (_messages.isNotEmpty)
              IconButton(
                tooltip: 'New conversation',
                onPressed: _sending ? null : _clearConversation,
                icon: const Icon(Icons.refresh_rounded),
              ),
          ],
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ScopeBanner(patientName: _patient.name),
                  Expanded(
                    child: ListView(
                      controller: _scrollController,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg,
                        vertical: AppSpacing.md,
                      ),
                      children: [
                        if (_messages.isEmpty)
                          _WelcomeCard(patientName: _patient.name),
                        for (final entry in _messages)
                          _MessageBubble(
                            entry: entry,
                            onCopy: entry.isUser
                                ? null
                                : () => _copyReply(entry.text),
                          ),
                        if (_sending) const _TypingBubble(),
                        if (_inlineError != null)
                          _ErrorBanner(
                            message: _inlineError!,
                            offerPocRetry: _offerPocRetry,
                            onRetry: _pendingRetryMessage == null || _sending
                                ? null
                                : () => _sendMessage(
                                    _pendingRetryMessage!,
                                    isRetry: true,
                                  ),
                            onRetryPoc: _pendingRetryMessage == null || _sending
                                ? null
                                : () => _sendMessage(
                                    _pendingRetryMessage!,
                                    isRetry: true,
                                    pocOverride: true,
                                  ),
                          ),
                      ],
                    ),
                  ),
                  if (_suggestedQuestions.isNotEmpty)
                    _SuggestedChipsStrip(
                      questions: _suggestedQuestions,
                      disabled: _sending,
                      onSelected: (question) => _sendMessage(question),
                    ),
                  _ComposerBar(
                    controller: _controller,
                    sending: _sending,
                    onSend: () => _sendMessage(_controller.text),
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

class _ScopeBanner extends StatelessWidget {
  final String patientName;

  const _ScopeBanner({required this.patientName});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.65),
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.verified_user_outlined,
            size: 16,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Answers strictly from $patientName’s analyzed lab reports · No diagnoses or prescriptions',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WelcomeCard extends StatelessWidget {
  final String patientName;

  const _WelcomeCard({required this.patientName});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppDimensions.radiusLarge),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Ask about $patientName’s lab reports',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Ask about specific readings, your very first report, 3-month trends, reference limits, or questions to ask the doctor. Tap a suggestion below to begin.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final _ChatBubbleEntry entry;
  final VoidCallback? onCopy;

  const _MessageBubble({required this.entry, this.onCopy});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isUser = entry.isUser;

    final outBg = isDark
        ? DashboardColors.darkUpcomingBackground
        : DashboardColors.lightUpcomingBackground;
    final outFg = isDark
        ? DashboardColors.darkUpcomingText
        : DashboardColors.lightUpcomingText;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.md),
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: isUser
                ? colors.primary
                : entry.isOutOfScope
                ? outBg
                : colors.surface,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(isUser ? 18 : 4),
              bottomRight: Radius.circular(isUser ? 4 : 18),
            ),
            border: isUser
                ? null
                : Border.all(
                    color: entry.isOutOfScope
                        ? outFg.withValues(alpha: 0.35)
                        : colors.outlineVariant,
                  ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isUser && entry.isOutOfScope)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.shield_outlined, size: 14, color: outFg),
                      const SizedBox(width: 4),
                      Text(
                        'Report-only boundary',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: outFg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              SelectableText(
                entry.text,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: isUser
                      ? colors.onPrimary
                      : entry.isOutOfScope
                      ? outFg
                      : colors.onSurface,
                  height: 1.45,
                ),
              ),
              if (!isUser && onCopy != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Align(
                  alignment: Alignment.centerRight,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: onCopy,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.copy_outlined,
                            size: 14,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Copy',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TypingBubble extends StatelessWidget {
  const _TypingBubble();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.md),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: colors.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              'Reviewing your uploaded reports...',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  final bool offerPocRetry;
  final VoidCallback? onRetry;
  final VoidCallback? onRetryPoc;

  const _ErrorBanner({
    required this.message,
    required this.offerPocRetry,
    this.onRetry,
    this.onRetryPoc,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.errorContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(AppDimensions.radiusMedium),
        border: Border.all(color: colors.error.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface,
              height: 1.4,
            ),
          ),
          if (onRetry != null || (offerPocRetry && onRetryPoc != null)) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                if (onRetry != null)
                  OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
                if (offerPocRetry && onRetryPoc != null)
                  FilledButton(
                    onPressed: onRetryPoc,
                    child: const Text('Retry in POC Mode'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SuggestedChipsStrip extends StatelessWidget {
  final List<String> questions;
  final bool disabled;
  final ValueChanged<String> onSelected;

  const _SuggestedChipsStrip({
    required this.questions,
    required this.disabled,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: SizedBox(
        height: 40,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: questions.length,
          separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
          itemBuilder: (context, index) {
            final question = questions[index];
            return ActionChip(
              avatar: const Icon(Icons.auto_awesome_outlined, size: 16),
              label: Text(
                question,
                style: theme.textTheme.labelMedium,
              ),
              onPressed: disabled ? null : () => onSelected(question),
            );
          },
        ),
      ),
    );
  }
}

class _ComposerBar extends StatelessWidget {
  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;

  const _ComposerBar({
    required this.controller,
    required this.sending,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                final len = value.text.length;
                return TextField(
                  controller: controller,
                  enabled: !sending,
                  maxLength: 500,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => onSend(),
                  decoration: InputDecoration(
                    hintText: 'Ask about your lab results...',
                    filled: true,
                    fillColor: colors.surfaceContainerHighest,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                      borderSide: BorderSide(color: colors.outlineVariant),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                      borderSide: BorderSide(color: colors.outlineVariant),
                    ),
                    counterText: len >= 400 ? '$len / 500' : '',
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              final canSend = !sending && value.text.trim().isNotEmpty;
              return IconButton.filled(
                tooltip: 'Send question',
                onPressed: canSend ? onSend : null,
                icon: const Icon(Icons.send_rounded),
              );
            },
          ),
        ],
      ),
    );
  }
}
