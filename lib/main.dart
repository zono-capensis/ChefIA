import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/providers/settings_provider.dart';
import 'core/router/app_router.dart';
import 'core/services/local_storage_service.dart';
import 'core/services/share_intent_service.dart';
import 'core/theme/app_theme.dart';
import 'features/importer/importer_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const ChefIaApp(),
    ),
  );
}

class ChefIaApp extends ConsumerStatefulWidget {
  const ChefIaApp({super.key});

  @override
  ConsumerState<ChefIaApp> createState() => _ChefIaAppState();
}

class _ChefIaAppState extends ConsumerState<ChefIaApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(shareIntentServiceProvider).initialize(
        onSharedUrl: _handleIncomingSharedUrl,
      );
    });
  }

  void _handleIncomingSharedUrl(String url) {
    if (!mounted) return;
    ref.read(appRouterProvider).go('/import');
    ref.read(importerProvider.notifier).receiveSharedUrl(url, autoImport: true);
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(
      settingsProvider.select((settings) => settings.themeMode),
    );

    return MaterialApp.router(
      title: 'ChefIA',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      routerConfig: router,
    );
  }
}
