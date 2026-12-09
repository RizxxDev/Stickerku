import 'sticker_item.dart';

class StickerPack {
  static const int minWhatsAppStickers = 3;
  static const int maxWhatsAppStickers = 30;

  final String identifier;
  final String name;
  final String author;
  final String trayImageFile;
  final bool isAnimated;
  final String imageDataVersion;
  final List<StickerItem> stickers;
  final int createdAtMs;

  const StickerPack({
    required this.identifier,
    required this.name,
    required this.author,
    this.trayImageFile = 'tray.png',
    required this.isAnimated,
    this.imageDataVersion = '1',
    this.stickers = const [],
    required this.createdAtMs,
  });

  int get stickerCount => stickers.length;

  int get missingForWhatsApp =>
      (minWhatsAppStickers - stickerCount).clamp(0, minWhatsAppStickers);

  bool get isReadyForWhatsApp =>
      stickerCount >= minWhatsAppStickers &&
      stickerCount <= maxWhatsAppStickers;

  bool get isFull => stickerCount >= maxWhatsAppStickers;

  bool get hasAudioStickers => stickers.any((s) => s.hasAudio);

  bool get hasPlaceholders => stickers.any((s) => s.isPlaceholder);

  StickerPack copyWith({
    String? identifier,
    String? name,
    String? author,
    String? trayImageFile,
    bool? isAnimated,
    String? imageDataVersion,
    List<StickerItem>? stickers,
    int? createdAtMs,
  }) {
    return StickerPack(
      identifier: identifier ?? this.identifier,
      name: name ?? this.name,
      author: author ?? this.author,
      trayImageFile: trayImageFile ?? this.trayImageFile,
      isAnimated: isAnimated ?? this.isAnimated,
      imageDataVersion: imageDataVersion ?? this.imageDataVersion,
      stickers: stickers ?? this.stickers,
      createdAtMs: createdAtMs ?? this.createdAtMs,
    );
  }

  /// Serializes to exact schema expected by Kotlin [StickerContentProvider].
  Map<String, dynamic> toJson() => {
        'identifier': identifier,
        'name': name,
        'publisher': author,
        'tray_image_file': trayImageFile,
        'image_data_version': imageDataVersion,
        'avoid_cache': false,
        'animated_sticker_pack': isAnimated,
        'android_play_store_link': '',
        'ios_app_store_link': '',
        'publisher_email': '',
        'publisher_website': '',
        'privacy_policy_website': '',
        'license_agreement_website': '',
        'created_at_ms': createdAtMs,
        'stickers': stickers.map((s) => s.toJson()).toList(),
      };

  factory StickerPack.fromJson(Map<String, dynamic> json) {
    final list = (json['stickers'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map(StickerItem.fromJson)
            .toList() ??
        [];
    return StickerPack(
      identifier: json['identifier']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Pack StikerKu',
      author: json['publisher']?.toString() ?? 'StikerKu',
      trayImageFile: json['tray_image_file']?.toString() ?? 'tray.png',
      isAnimated: json['animated_sticker_pack'] == true,
      imageDataVersion: json['image_data_version']?.toString() ?? '1',
      stickers: list,
      createdAtMs: (json['created_at_ms'] as num?)?.toInt() ?? 0,
    );
  }

  /// Generates a WhatsApp-safe pack identifier (letters, numbers, _, -).
  static String createSafeIdentifier(String seedName) {
    final sanitized = seedName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final prefix = sanitized.isEmpty ? 'pack' : sanitized.substring(0, sanitized.length.clamp(0, 18));
    final stamp = DateTime.now().millisecondsSinceEpoch;
    return '${prefix}_$stamp';
  }
}
