import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/local_storage_service.dart';
import '../../core/theme/app_theme.dart';
import '../../main.dart';

/// Non-blocking startup shell that paints immediately on frame 0 with a smooth
/// animated transition from the native splash screen while [SharedPreferences]
/// initializes asynchronously off the critical `main()` path.
class ChefIaBootstrapApp extends StatefulWidget {
  const ChefIaBootstrapApp({
    super.key,
    this.prefsLoader,
    this.minSplashDuration = const Duration(milliseconds: 350),
    this.extraOverrides = const [],
  });

  /// Optional loader override for deterministic widget tests.
  final Future<SharedPreferences> Function()? prefsLoader;

  /// Subtle minimum transition time so the handoff from native splash never flickers.
  final Duration minSplashDuration;

  /// Optional extra Riverpod overrides (used in tests).
  final List<dynamic> extraOverrides;

  @override
  State<ChefIaBootstrapApp> createState() => _ChefIaBootstrapAppState();
}

class _ChefIaBootstrapAppState extends State<ChefIaBootstrapApp> {
  SharedPreferences? _prefs;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final loader = widget.prefsLoader ?? SharedPreferences.getInstance;
    final results = await Future.wait<Object?>([
      loader(),
      if (widget.minSplashDuration > Duration.zero)
        Future<void>.delayed(widget.minSplashDuration),
    ]);

    if (!mounted) return;
    setState(() {
      _prefs = results.first as SharedPreferences;
    });
  }

  @override
  Widget build(BuildContext context) {
    final prefs = _prefs;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: prefs == null
          ? MaterialApp(
              key: const ValueKey('chefia-splash'),
              title: 'ChefIA',
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light,
              darkTheme: AppTheme.dark,
              home: const ChefIaSplashView(),
            )
          : ProviderScope(
              key: const ValueKey('chefia-app'),
              overrides: [
                sharedPreferencesProvider.overrideWithValue(prefs),
                ...widget.extraOverrides.cast(),
              ],
              child: const ChefIaApp(),
            ),
    );
  }
}

/// Lightweight animated splash transition matching the native Android/iOS splash screen.
class ChefIaSplashView extends StatefulWidget {
  const ChefIaSplashView({super.key});

  @override
  State<ChefIaSplashView> createState() => _ChefIaSplashViewState();
}

class _ChefIaSplashViewState extends State<ChefIaSplashView>
    with SingleTickerProviderStateMixin {
  static const Color _brandTerracotta = Color(0xFFC85A28);
  static const Color _brandCream = Color(0xFFFFFBF7);

  late final AnimationController _controller;
  late final Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.96, end: 1.04).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _brandTerracotta,
      body: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
          builder: (context, opacity, child) {
            return Opacity(
              opacity: opacity,
              child: child,
            );
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ScaleTransition(
                scale: _pulseAnimation,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(32),
                  child: Image.asset(
                    'assets/icon/app_icon.png',
                    width: 132,
                    height: 132,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => Container(
                      width: 132,
                      height: 132,
                      decoration: BoxDecoration(
                        color: _brandCream.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(32),
                      ),
                      child: const Icon(
                        Icons.soup_kitchen_rounded,
                        size: 64,
                        color: _brandCream,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'ChefIA',
                style: TextStyle(
                  color: _brandCream,
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Tu cocina inteligente',
                style: TextStyle(
                  color: _brandCream.withValues(alpha: 0.88),
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
