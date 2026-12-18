import 'package:material_ui/material_ui.dart';

/// Origin platform of a recipe in ChefIA.
enum SourcePlatform {
  api,
  youtube,
  tiktok,
  instagram,
  facebook,
  manual;

  String get label => switch (this) {
    SourcePlatform.api => 'Recetario ChefIA',
    SourcePlatform.youtube => 'YouTube',
    SourcePlatform.tiktok => 'TikTok',
    SourcePlatform.instagram => 'Instagram',
    SourcePlatform.facebook => 'Facebook',
    SourcePlatform.manual => 'Creación manual',
  };

  String get shortLabel => switch (this) {
    SourcePlatform.api => 'ChefIA',
    SourcePlatform.youtube => 'YouTube',
    SourcePlatform.tiktok => 'TikTok',
    SourcePlatform.instagram => 'Instagram',
    SourcePlatform.facebook => 'Facebook',
    SourcePlatform.manual => 'Manual',
  };

  IconData get icon => switch (this) {
    SourcePlatform.api => Icons.auto_awesome_outlined,
    SourcePlatform.youtube => Icons.play_circle_outline,
    SourcePlatform.tiktok => Icons.music_note_outlined,
    SourcePlatform.instagram => Icons.photo_camera_outlined,
    SourcePlatform.facebook => Icons.public_outlined,
    SourcePlatform.manual => Icons.edit_note_outlined,
  };

  Color get accentColor => switch (this) {
    SourcePlatform.api => const Color(0xFFC85A28),
    SourcePlatform.youtube => const Color(0xFFD93025),
    SourcePlatform.tiktok => const Color(0xFF1F2421),
    SourcePlatform.instagram => const Color(0xFFC13584),
    SourcePlatform.facebook => const Color(0xFF1877F2),
    SourcePlatform.manual => const Color(0xFF4F7552),
  };

  /// Detects a supported social platform from a pasted URL.
  static SourcePlatform? detectFromUrl(String rawUrl) {
    final normalized = rawUrl.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    if (normalized.contains('youtube.com') || normalized.contains('youtu.be')) {
      return SourcePlatform.youtube;
    }
    if (normalized.contains('instagram.com') || normalized.contains('instagr.am')) {
      return SourcePlatform.instagram;
    }
    if (normalized.contains('tiktok.com')) {
      return SourcePlatform.tiktok;
    }
    if (normalized.contains('facebook.com') || normalized.contains('fb.watch')) {
      return SourcePlatform.facebook;
    }
    return null;
  }
}
