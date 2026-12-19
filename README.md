# ChefIA `v1.1.0`

Aplicación móvil de gestión de recetas y planificación de comidas hecha en **Flutter**, enfocada en cocina colombiana, latinoamericana y del día a día, respaldada por un backend ligero en **FastAPI** con **Gemini API** y **Unsplash API**.

## Características principales

- **Catálogo y búsqueda híbrida:** Combina un catálogo semilla de recetas colombianas y latinoamericanas (offline en JSON), búsqueda en línea y recetas guardadas o importadas desde videos de YouTube, Instagram, TikTok y Facebook (incluyendo *Share Intent* en Android).
- **Filtros combinables en Explorar:** Filtra por texto, tipo de comida (**`Desayuno`**, **`Almuerzo`**, **`Cena`**, **`Dulce`**) y etiquetas de dieta (**`Keto`**, **`Sin azúcar`**, **`Vegetariana`**, **`Vegana`**, **`Alta en proteína`**).
- **Generación y adaptación con IA (Gemini):**
  - **Generar receta con ChefIA** (`POST /generate`): disponible siempre al buscar (tanto cuando no hay coincidencias como al final de la lista de resultados cuando ya existen recetas).
  - **Adaptar receta** (`POST /adapt`): botón híbrido en el detalle de receta que evalúa primero si la adaptación a una de las 5 dietas tiene sentido culinario; si es viable, devuelve la receta adaptada con macros recalculados y nota de cambios, y si no lo es, sugiere explorar recetas nativas de esa dieta.
- **Tabla nutricional escalable (`Por porción` | `Por 100 g`):** Selector directo en `RecipeDetailScreen` que recalcula calorías y macronutrientes en tiempo real según las porciones elegidas o por cada 100 g, junto con conversión entre **Tazas/cdas** y **g/ml**.
- **Imágenes reales vía Unsplash API:** Fotos gastronómicas servidas por *hotlink* directo (`urls.regular`), disparo automático del evento de descarga (`download_location`) conforme a las reglas de producción de Unsplash, atribución clicable al fotógrafo y a Unsplash en la app, y *fallback* visual con degradado cálido y emoji de categoría cuando no hay imagen disponible.
- **Motor de cocina offline:** Pestaña dedicada **Mi despensa** organizada por categorías con emojis y coincidencias en Explorar (*"Con tus ingredientes"* / *"Otras recetas"*), **Modo Cocina** paso a paso, **Lista de compras**, traducción al español (`POST /translate`) y compartir recetas en texto plano.

---

## Backend en producción (FastAPI + Render)

El backend de ChefIA vive en [`backend/`](backend/) y está desplegado en **Render**:

- **URL pública:** `https://chefia-iodb.onrender.com`
- **Verificación de estado:** `GET https://chefia-iodb.onrender.com/health` → `{"status": "ok"}`

### Endpoints principales

| Método | Ruta | Descripción |
| --- | --- | --- |
| `GET` | `/health` | Comprueba que el servicio está activo (`{"status": "ok"}`). |
| `POST` | `/extract` | Extrae metadatos/subtítulos de un video con `yt-dlp` y estructura la receta en español con Gemini. |
| `POST` | `/generate` | Genera una receta completa en español con foto de Unsplash (con caché local). |
| `POST` | `/adapt` | Evalúa viabilidad culinaria y adapta una receta a una dieta objetivo (con caché local). |
| `POST` | `/translate` | Traduce recetas en inglés al español preservando cantidades, unidades y macros. |
| `POST` | `/validate-key` | Valida una API key personal de Gemini enviada en `X-Gemini-Api-Key` sin almacenarla. |

### Soporte BYOK obligatorio (API Key de Gemini por usuario)

**ChefIA no incluye una API key compartida de Gemini en el servidor.** Para usar las funciones con IA (generar recetas, adaptar dietas, traducir recetas o importar desde videos), cada usuario debe ingresar su propia clave gratuita de **Google AI Studio** ([aistudio.google.com](https://aistudio.google.com)) en **Ajustes → API Key de Gemini**:

- **Almacenamiento seguro local:** la clave se guarda únicamente en el dispositivo mediante `flutter_secure_storage` (Keystore / Keychain).
- **Envío por petición sin almacenamiento en servidor:** la app la envía en el header HTTP `X-Gemini-Api-Key`; el backend exige este header en todos los endpoints de IA (respondiendo `401 Unauthorized` si falta) y nunca la guarda en archivos, caché ni logs.

### Notas de producción y variables de entorno

- **Reposo en plan gratuito de Render:** Tras un periodo de inactividad, la primera petición puede tardar **~30–50 segundos** mientras el servicio despierta. La app usa timeouts HTTP de 60–90 s para no cortar la conexión durante ese arranque en frío.
- **Resolución automática de URL:** En modo *release* (y al migrar desde versiones locales anteriores), la app reemplaza automáticamente cualquier IP local guardada por `https://chefia-iodb.onrender.com`. Desde **Ajustes** es posible configurar otra URL manualmente para depuración local o pulsar **Restablecer** para volver a producción.
- **Variables de entorno en Render** (configuradas en el panel sin subir secretos al repositorio):
  - `UNSPLASH_ACCESS_KEY` *(obligatoria para fotos automáticas)* — Access Key de Unsplash Developers.
  - `GEMINI_MODEL` y `GEMINI_GENERATE_MODEL` *(opcionales)* — modelos de Gemini por defecto definidos en [`render.yaml`](render.yaml). *(No se configura una `GEMINI_API_KEY` compartida en el servidor; cada cliente envía la suya mediante `X-Gemini-Api-Key`.)*

---

## Integración con MacroLab (Deep Link)

Desde la tarjeta de **Información nutricional** en `RecipeDetailScreen`, el botón **"Registrar en MacroLab"** envía los valores actualmente visibles en pantalla (respetando tanto las porciones escaladas como el selector `Por porción` / `Por 100 g`) directamente a **MacroLab** usando el esquema:

```text
macrolab://add-food?name=<titulo>&calories=<cal>&protein=<prot>&carbs=<carbs>&fat=<fat>&serving=<etiqueta>&weight=<peso>
```

En MacroLab, los alimentos importados desde ChefIA se precargan automáticamente en la categoría **"Comidas completas"**. Si MacroLab no está instalada en el dispositivo, la app muestra un aviso discreto al usuario.

---

## Integración con FormLab (Deep Links entrantes)

ChefIA recibe Deep Links desde **FormLab** mediante el esquema personalizado `chefia://recipes` (usando `app_links` tanto en arranque en frío como en caliente con `singleTop`):

```text
chefia://recipes?filter=high_protein&post_workout=true&kcal_burned=350
```

- `filter=high_protein`: navega automáticamente a **Explorar** con el filtro **Alta en proteína** activo.
- `post_workout=true` y `kcal_burned=<n>`: muestra un banner descartable de contexto post-entreno (ej. *"Post-entreno: ~350 kcal quemadas"*).

### Cómo probarlo con `adb`

Con la app instalada en un emulador o dispositivo Android conectado por USB:

```bash
adb shell am start -W -a android.intent.action.VIEW \
  -d "chefia://recipes?filter=high_protein&post_workout=true&kcal_burned=350" \
  com.zonocapensis.chef_ia
```

---

## Desarrollo local y despliegue

### 1. Backend local (FastAPI)

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate   # En Windows: .venv\Scripts\activate
pip install -r requirements.txt
cp .env.example .env        # Completa UNSPLASH_ACCESS_KEY (y GEMINI_MODEL si deseas)
uvicorn main:app --host 0.0.0.0 --port 8000 --reload
```

Consulta más detalles en [`backend/README.md`](backend/README.md).

### 2. Aplicación Flutter

```bash
flutter pub get
flutter run
```

Por defecto la app apunta a `https://chefia-iodb.onrender.com`. Si deseas probar contra tu backend local sin cambiar Ajustes, puedes pasar la URL en compilación:

```bash
flutter run --dart-define=IMPORT_API_BASE_URL=http://10.0.2.2:8000
```

### 3. Despliegue automático en Render

El repositorio incluye [`render.yaml`](render.yaml) y [`backend/Procfile`](backend/Procfile). Cada `push` a la rama **`main`** dispara automáticamente un nuevo despliegue del backend en **Render**.
