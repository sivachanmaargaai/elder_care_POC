enum ReportChatRole { user, assistant }

class ChatHistoryTurn {
  final ReportChatRole role;
  final String content;

  const ChatHistoryTurn({required this.role, required this.content});

  String get apiRole =>
      role == ReportChatRole.user ? 'user' : 'assistant';

  Map<String, dynamic> toJson() => {
    'role': apiRole,
    'content': content,
  };
}

class ReportChatReply {
  final String reply;
  final List<String> suggestedQuestions;
  final bool isOutOfScope;

  const ReportChatReply({
    required this.reply,
    this.suggestedQuestions = const [],
    required this.isOutOfScope,
  });

  factory ReportChatReply.fromJson(Map<String, dynamic> json) {
    final rawReply = json['reply'];
    final rawOutOfScope = json['is_out_of_scope'];
    if (rawReply is! String || rawReply.trim().isEmpty || rawOutOfScope is! bool) {
      throw const FormatException('Invalid report assistant response.');
    }
    final rawSuggestions = json['suggested_questions'];
    final suggestions = rawSuggestions is List
        ? List<String>.unmodifiable(
            rawSuggestions
                .whereType<String>()
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .take(4),
          )
        : const <String>[];
    return ReportChatReply(
      reply: rawReply.trim(),
      suggestedQuestions: suggestions,
      isOutOfScope: rawOutOfScope,
    );
  }
}
