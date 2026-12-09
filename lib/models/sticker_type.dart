enum StickerType {
  noAudio,
  withAudio,
  animated,
  animatedWithAudio;

  bool get hasAudio =>
      this == StickerType.withAudio || this == StickerType.animatedWithAudio;

  bool get isAnimated =>
      this == StickerType.animated || this == StickerType.animatedWithAudio;

  String get label {
    switch (this) {
      case StickerType.noAudio:
        return 'No Audio';
      case StickerType.withAudio:
        return 'With Audio';
      case StickerType.animated:
        return 'Bergerak';
      case StickerType.animatedWithAudio:
        return 'Bergerak + Audio';
    }
  }

  static StickerType fromFlags({
    required bool isAnimated,
    required bool hasAudio,
  }) {
    if (isAnimated && hasAudio) return StickerType.animatedWithAudio;
    if (isAnimated) return StickerType.animated;
    if (hasAudio) return StickerType.withAudio;
    return StickerType.noAudio;
  }

  static StickerType fromName(String? value) {
    return StickerType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => StickerType.noAudio,
    );
  }
}

enum MotionPreset {
  none,
  bounce,
  shake,
  pulse,
  wiggle,
  blinkText;

  String get label {
    switch (this) {
      case MotionPreset.none:
        return 'Diam';
      case MotionPreset.bounce:
        return 'Memantul';
      case MotionPreset.shake:
        return 'Goyang';
      case MotionPreset.pulse:
        return 'Detak';
      case MotionPreset.wiggle:
        return 'Miring';
      case MotionPreset.blinkText:
        return 'Teks Kedip';
    }
  }

  static MotionPreset fromName(String? value) {
    return MotionPreset.values.firstWhere(
      (e) => e.name == value,
      orElse: () => MotionPreset.none,
    );
  }
}

enum CropShape {
  square,
  rounded,
  circle,
  heart,
  star;

  String get label {
    switch (this) {
      case CropShape.square:
        return 'Kotak 1:1';
      case CropShape.rounded:
        return 'Sudut Bulat';
      case CropShape.circle:
        return 'Lingkaran';
      case CropShape.heart:
        return 'Hati';
      case CropShape.star:
        return 'Bintang';
    }
  }
}

enum EditorTool {
  crop,
  cutout,
  outline,
  brush,
  text,
  emoji,
  motion,
  audio;

  String get label {
    switch (this) {
      case EditorTool.crop:
        return 'Crop';
      case EditorTool.cutout:
        return 'Hapus BG';
      case EditorTool.outline:
        return 'Outline';
      case EditorTool.brush:
        return 'Kuas';
      case EditorTool.text:
        return 'Teks';
      case EditorTool.emoji:
        return 'Emoji';
      case EditorTool.motion:
        return 'Gerak';
      case EditorTool.audio:
        return 'Audio';
    }
  }
}

enum HomeFilter {
  all,
  noAudio,
  withAudio,
  animated;

  String get label {
    switch (this) {
      case HomeFilter.all:
        return 'Semua';
      case HomeFilter.noAudio:
        return 'No Audio';
      case HomeFilter.withAudio:
        return 'With Audio';
      case HomeFilter.animated:
        return 'Bergerak';
    }
  }
}
