/// Where read-aloud audio comes from.
enum ReadAloudEngineKind { system, neural }

/// A downloadable neural voice reported by the Android service.
class NeuralVoice {
  const NeuralVoice({
    required this.id,
    required this.label,
    required this.downloaded,
  });

  final String id;
  final String label;
  final bool downloaded;

  factory NeuralVoice.fromJson(Map<Object?, Object?> json) => NeuralVoice(
    id: json['id'] as String,
    label: json['label'] as String? ?? json['id'] as String,
    downloaded: json['downloaded'] as bool? ?? false,
  );
}
