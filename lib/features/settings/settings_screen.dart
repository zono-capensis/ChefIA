import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants/api_config.dart';
import '../../core/models/measurement_unit.dart';
import '../../core/providers/gemini_key_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../importer/importer_providers.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  static final Uri _aiStudioUri = Uri.parse('https://aistudio.google.com/apikey');

  late final TextEditingController _serverUrlController;
  late final TextEditingController _geminiKeyController;
  bool _testingConnection = false;
  bool _testingGeminiKey = false;
  bool _obscureGeminiKey = true;
  bool _hasEditedGeminiKey = false;

  @override
  void initState() {
    super.initState();
    _serverUrlController = TextEditingController(
      text: ref.read(settingsProvider).importApiBaseUrl,
    );
    _geminiKeyController = TextEditingController(
      text: ref.read(geminiApiKeyProvider).apiKey ?? '',
    );
  }

  @override
  void dispose() {
    _serverUrlController.dispose();
    _geminiKeyController.dispose();
    super.dispose();
  }

  Future<void> _saveGeminiApiKey() async {
    final raw = _geminiKeyController.text.trim();
    if (raw.isEmpty) {
      await _deleteGeminiApiKey();
      return;
    }

    await ref.read(geminiApiKeyProvider.notifier).saveKey(raw);
    if (!mounted) return;
    _hasEditedGeminiKey = false;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          content: Text(
            'API key de Gemini guardada de forma segura en este dispositivo.',
          ),
        ),
      );
  }

  Future<void> _deleteGeminiApiKey() async {
    await ref.read(geminiApiKeyProvider.notifier).deleteKey();
    if (!mounted) return;
    _geminiKeyController.clear();
    _hasEditedGeminiKey = false;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          content: Text(
            'API key eliminada. Ahora se usará la clave del servidor.',
          ),
        ),
      );
  }

  Future<void> _testGeminiApiKey() async {
    final candidateKey = _geminiKeyController.text.trim();
    if (candidateKey.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            duration: Duration(seconds: 2),
            content: Text('Escribe tu API key de Gemini antes de probarla.'),
          ),
        );
      return;
    }

    final baseUrl = ApiConfig.normalizeBaseUrl(_serverUrlController.text);
    setState(() => _testingGeminiKey = true);
    final result = await ref
        .read(recipeImportServiceProvider)
        .validateGeminiKey(baseUrl: baseUrl, apiKey: candidateKey);
    if (!mounted) return;
    setState(() => _testingGeminiKey = false);

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 3),
          content: Text(result.message),
        ),
      );
  }

  Future<void> _openAiStudio() async {
    try {
      await launchUrl(_aiStudioUri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            duration: Duration(seconds: 2),
            content: Text('Abre aistudio.google.com desde tu navegador.'),
          ),
        );
    }
  }

  void _saveServerUrl() {
    final raw = _serverUrlController.text.trim();
    if (raw.isNotEmpty &&
        !raw.startsWith('http://') &&
        !raw.startsWith('https://')) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'La URL debe comenzar con http:// o https:// (ej. https://chefia-iodb.onrender.com).',
            ),
          ),
        );
      return;
    }

    ref.read(settingsProvider.notifier).setImportApiBaseUrl(raw);
    final updated = ref.read(settingsProvider).importApiBaseUrl;
    _serverUrlController.text = updated;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('URL del servidor guardada: $updated'),
        ),
      );
  }

  void _resetServerUrl() {
    ref.read(settingsProvider.notifier).resetImportApiBaseUrl();
    final defaultUrl = ref.read(settingsProvider).importApiBaseUrl;
    _serverUrlController.text = defaultUrl;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('URL restablecida a $defaultUrl'),
        ),
      );
  }

  Future<void> _testConnection() async {
    final candidateUrl = ApiConfig.normalizeBaseUrl(_serverUrlController.text);
    setState(() => _testingConnection = true);
    final ok = await ref
        .read(recipeImportServiceProvider)
        .checkHealth(candidateUrl);
    if (!mounted) return;
    setState(() => _testingConnection = false);

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Conexión exitosa con $candidateUrl'
                : 'No se pudo conectar a $candidateUrl/health',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final settings = ref.watch(settingsProvider);
    final geminiKeyState = ref.watch(geminiApiKeyProvider);

    ref.listen<GeminiApiKeyState>(geminiApiKeyProvider, (previous, next) {
      if (!_hasEditedGeminiKey &&
          next.isLoaded &&
          _geminiKeyController.text != (next.apiKey ?? '')) {
        _geminiKeyController.text = next.apiKey ?? '';
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ajustes'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          const _SectionHeader(title: 'Apariencia'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.palette_outlined,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tema de la aplicación',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Elige entre claro, oscuro o seguir el tema del dispositivo.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          icon: Icon(Icons.brightness_auto_outlined, size: 18),
                          label: Text('Sistema'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          icon: Icon(Icons.light_mode_outlined, size: 18),
                          label: Text('Claro'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          icon: Icon(Icons.dark_mode_outlined, size: 18),
                          label: Text('Oscuro'),
                        ),
                      ],
                      selected: {settings.themeMode},
                      onSelectionChanged: (selection) {
                        ref
                            .read(settingsProvider.notifier)
                            .setThemeMode(selection.first);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const _SectionHeader(title: 'Cocina y medidas'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.straighten_rounded,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Unidad predeterminada',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Se aplicará automáticamente al abrir cualquier receta.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<MeasurementUnit>(
                      segments: const [
                        ButtonSegment(
                          value: MeasurementUnit.cups,
                          icon: Icon(Icons.local_cafe_outlined, size: 18),
                          label: Text('Tazas y cdas'),
                        ),
                        ButtonSegment(
                          value: MeasurementUnit.metric,
                          icon: Icon(Icons.scale_outlined, size: 18),
                          label: Text('g / ml'),
                        ),
                      ],
                      selected: {settings.defaultUnit},
                      onSelectionChanged: (selection) {
                        ref
                            .read(settingsProvider.notifier)
                            .setDefaultUnit(selection.first);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const _SectionHeader(title: 'Servidor de importación (RecipeMe)'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.cloud_sync_outlined,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'URL del backend FastAPI',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Por defecto apunta al backend en producción. Para depurar en local usa http://10.0.2.2:8000 o la IP Wi-Fi de tu PC.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('server_url_field'),
                    controller: _serverUrlController,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _saveServerUrl(),
                    decoration: const InputDecoration(
                      labelText: 'URL del servidor',
                      hintText: 'https://chefia-iodb.onrender.com',
                      prefixIcon: Icon(Icons.dns_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _saveServerUrl,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 42),
                        ),
                        icon: const Icon(Icons.save_outlined, size: 18),
                        label: const Text('Guardar URL'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _testingConnection ? null : _testConnection,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 42),
                        ),
                        icon: _testingConnection
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.network_check_rounded,
                                size: 18,
                              ),
                        label: Text(
                          _testingConnection ? 'Probando...' : 'Probar',
                        ),
                      ),
                      TextButton(
                        onPressed: _resetServerUrl,
                        child: const Text('Restablecer'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const _SectionHeader(title: 'API Key de Gemini (opcional)'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.vpn_key_outlined,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tu clave personal de Gemini (BYOK)',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              geminiKeyState.hasKey
                                  ? 'Activa: usando tu API key personal.'
                                  : 'Opcional: usando la clave del servidor por defecto.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: geminiKeyState.hasKey
                                    ? colorScheme.primary
                                    : colorScheme.onSurfaceVariant,
                                fontWeight: geminiKeyState.hasKey
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Puedes crear una API key gratis en Google AI Studio (aistudio.google.com). '
                    'Tu clave solo se guarda de forma segura en este dispositivo y nunca se almacena en el servidor.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _openAiStudio,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                      label: const Text('Abrir aistudio.google.com'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('gemini_api_key_field'),
                    controller: _geminiKeyController,
                    obscureText: _obscureGeminiKey,
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => _hasEditedGeminiKey = true,
                    onSubmitted: (_) => _saveGeminiApiKey(),
                    decoration: InputDecoration(
                      labelText: 'API Key de Gemini',
                      hintText: 'AIza...',
                      prefixIcon: const Icon(Icons.key_rounded),
                      suffixIcon: IconButton(
                        tooltip: _obscureGeminiKey
                            ? 'Mostrar API key'
                            : 'Ocultar API key',
                        onPressed: () {
                          setState(() {
                            _obscureGeminiKey = !_obscureGeminiKey;
                          });
                        },
                        icon: Icon(
                          _obscureGeminiKey
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _saveGeminiApiKey,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 42),
                        ),
                        icon: const Icon(Icons.save_outlined, size: 18),
                        label: const Text('Guardar'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _testingGeminiKey ? null : _testGeminiApiKey,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 42),
                        ),
                        icon: _testingGeminiKey
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.verified_user_outlined, size: 18),
                        label: Text(
                          _testingGeminiKey ? 'Probando...' : 'Probar',
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _deleteGeminiApiKey,
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        label: const Text('Eliminar / Usar la del servidor'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const _SectionHeader(title: 'Acerca de ChefIA'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(
                    Icons.soup_kitchen_rounded,
                    color: colorScheme.primary,
                  ),
                  title: const Text('ChefIA'),
                  subtitle: const Text(
                    'Tu asistente de cocina en español',
                  ),
                  trailing: Text(
                    'v1.1.0',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: Icon(
                    Icons.offline_pin_outlined,
                    color: colorScheme.secondary,
                  ),
                  title: const Text('Almacenamiento local activo'),
                  subtitle: const Text(
                    'Tus recetas guardadas, Mi Despensa y ajustes se conservan en el dispositivo.',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
