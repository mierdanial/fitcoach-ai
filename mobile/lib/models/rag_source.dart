import 'training_plan.dart';

class RagSource {
  final String source;
  final String chunkId;
  final double score;
  final String text;

  const RagSource({
    required this.source,
    required this.chunkId,
    required this.score,
    required this.text,
  });

  factory RagSource.fromJson(
    Map<String, dynamic> json,
  ) {
    return RagSource(
      source: json['source']?.toString() ?? '',
      chunkId: json['chunk_id']?.toString() ?? '',
      score: (json['score'] ?? 0).toDouble(),
      text: json['text']?.toString() ?? '',
    );
  }
}

class PlanGenerationResult {
  final TrainingPlan plan;
  final List<RagSource> sources;

  const PlanGenerationResult({
    required this.plan,
    required this.sources,
  });
}

class ChatResult {
  final String reply;
  final List<RagSource> sources;

  const ChatResult({
    required this.reply,
    required this.sources,
  });
}