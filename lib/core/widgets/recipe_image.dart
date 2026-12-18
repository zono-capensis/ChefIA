import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/text_normalizer.dart';

/// Displays a recipe network image with a warm culinary placeholder and
/// a styled gradient + category emoji fallback when no image is available.
class RecipeImage extends StatelessWidget {
  const RecipeImage({
    super.key,
    required this.imageUrl,
    this.category,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.borderRadius,
  });

  final String imageUrl;
  final String? category;
  final BoxFit fit;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;

  /// Maps ChefIA recipe categories to an expressive culinary emoji fallback.
  static String emojiForCategory(String? category) {
    final norm = TextNormalizer.normalize(category ?? '');
    return switch (norm) {
      'desayuno' || 'desayunos' => '🍳',
      'dulce' || 'postres' || 'postre' => '🍰',
      'saludable' => '🥗',
      _ => '🍲',
    };
  }

  @override
  Widget build(BuildContext context) {
    final child = imageUrl.trim().isEmpty
        ? _ImageFallback(
            width: width,
            height: height,
            category: category,
          )
        : CachedNetworkImage(
            imageUrl: imageUrl,
            width: width,
            height: height,
            fit: fit,
            fadeInDuration: const Duration(milliseconds: 220),
            placeholder: (context, url) => _ImagePlaceholder(
              width: width,
              height: height,
            ),
            errorWidget: (context, url, error) => _ImageFallback(
              width: width,
              height: height,
              category: category,
            ),
          );

    if (borderRadius != null) {
      return ClipRRect(borderRadius: borderRadius!, child: child);
    }
    return child;
  }
}

class _ImagePlaceholder extends StatelessWidget {
  const _ImagePlaceholder({this.width, this.height});

  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colorScheme.surfaceContainerHigh,
            colorScheme.surfaceContainer,
          ],
        ),
      ),
      child: Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: colorScheme.primary.withValues(alpha: 0.7),
          ),
        ),
      ),
    );
  }
}

class _ImageFallback extends StatelessWidget {
  const _ImageFallback({
    this.width,
    this.height,
    this.category,
  });

  final double? width;
  final double? height;
  final String? category;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final emoji = RecipeImage.emojiForCategory(category);

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colorScheme.primaryContainer,
            colorScheme.tertiaryContainer,
          ],
        ),
      ),
      child: Center(
        child: Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: colorScheme.surface.withValues(alpha: 0.32),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            emoji,
            style: const TextStyle(fontSize: 36),
          ),
        ),
      ),
    );
  }
}
