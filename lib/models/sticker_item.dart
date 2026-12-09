import 'sticker_type.dart';

class StickerItem {
  final String id;
  final String name;
  final String imageFile;
  final List<String> emojis;
  final StickerType type;
  final String? audioPath;
  final int audioDurationMs;
  final String? previewPngPath;
  final List<String> renderedFramePaths;
  final int frameDurationMs;
  final bool isPlaceholder;
  final int createdAtMs;

  const StickerItem({
    required this.id,
    required this.name,
    required this.imageFile,
    this.emojis = const ['😀', '✨'],
    required this.type,
    this.audioPath,
    this.audioDurationMs = 0,
    this.previewPngPath,
    this.renderedFramePaths = const [],
    this.frameDurationMs = 110,
    this.isPlaceholder = false,
    required this.createdAtMs,
  });

  bool get hasAudio => audioPath != null && audioPath!.isNotEmpty;

  bool get isAnimated => type.isAnimated;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'image_file': imageFile,
        'emojis': emojis,
        'type': type.name,
        'audio_path': audioPath,
        'audio_duration_ms': audioDurationMs,
        'preview_png_path': previewPngPath,
        'rendered_frame_paths': renderedFramePaths,
        'frame_duration_ms': frameDurationMs,
        'is_placeholder': isPlaceholder,
        'created_at_ms': createdAtMs,
      };

  factory StickerItem.fromJson(Map<String, dynamic> json) {
    final rawEmojis = (json['emojis'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        const ['😀', '✨'];
    final rawFrames = (json['rendered_frame_paths'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        const [];
    return StickerItem(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Stiker',
      imageFile: json['image_file']?.toString() ?? '',
      emojis: rawEmojis.isEmpty ? const ['😀', '✨'] : rawEmojis,
      type: StickerType.fromName(json['type']?.toString()),
      audioPath: json['audio_path']?.toString(),
      audioDurationMs: (json['audio_duration_ms'] as num?)?.toInt() ?? 0,
      previewPngPath: json['preview_png_path']?.toString(),
      renderedFramePaths: rawFrames,
      frameDurationMs: (json['frame_duration_ms'] as num?)?.toInt() ?? 110,
      isPlaceholder: json['is_placeholder'] == true,
      createdAtMs: (json['created_at_ms'] as num?)?.toInt() ?? 0,
    );
  }
}
