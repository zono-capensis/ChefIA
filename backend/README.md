# ChefIA Backend Extractor ("RecipeMe")

Microservicio en **FastAPI** que extrae metadatos y subtítulos de videos públicos de **YouTube, Instagram, TikTok y Facebook** usando `yt-dlp` (sin descargar el archivo de video) y estructura la receta en español con **Gemini API** (`gemini-3.5-flash-lite`) compatible 1:1 con el modelo `Recipe` de la app Flutter.

## Requisitos previos

- Python 3.10 o superior
- Una clave de API de Gemini (`GEMINI_API_KEY`) obtenida en [Google AI Studio](https://aistudio.google.com/apikey)

## Instalación rápida en local

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate   # En Windows: .venv\Scripts\activate
pip install -r requirements.txt
```

Configura tus variables de entorno copiando `.env.example`:

```bash
cp .env.example .env
```

Edita `backend/.env` y pega tu `GEMINI_API_KEY`. (El archivo `.env` ya está ignorado en `.gitignore` para no subir secretos a Git.)

## Ejecutar el servidor

```bash
uvicorn main:app --reload --host 0.0.0.0 --port 8000
```

- Documentación interactiva Swagger UI: `http://localhost:8000/docs`
- Healthcheck: `http://localhost:8000/health`

> Si pruebas desde un emulador Android, apunta la app Flutter a `http://10.0.2.2:8000`. Desde un dispositivo físico en la misma red Wi-Fi, usa la IP local de tu PC (`http://<TU_IP>:8000`).

## Endpoints

### `GET /health`

Verifica que el servicio esté activo:

```bash
curl http://localhost:8000/health
# {"status":"ok"}
```

### `POST /extract`

Extrae una receta estructurada en español:

```bash
curl -X POST http://localhost:8000/extract \
  -H "Content-Type: application/json" \
  -d '{"url": "https://www.youtube.com/watch?v=..."}'
```

Respuestas esperadas:
- `200 OK`: JSON compatible con `Recipe.fromJson` en Flutter (`id`, `title`, `description`, `imageUrl`, `sourceUrl`, `sourcePlatform`, `servings`, `prepTimeMinutes`, `cookTimeMinutes`, `category`, `ingredients`, `instructions`, `nutrition`).
- `400 Bad Request`: URL inválida o plataforma no soportada.
- `422 Unprocessable Entity`: Video privado/no disponible o el contenido no corresponde a una receta clara.
- `500 / 502 / 503`: Falta `GEMINI_API_KEY`, error con Gemini o saturación temporal (el backend reintenta automáticamente hasta 3 veces con espera exponencial de `1s`, `2s`, `4s` ante respuestas `429` o `503`).

### `POST /translate`

Recibe un JSON `Recipe` (por ejemplo, traído en inglés desde TheMealDB o Spoonacular) y devuelve la misma receta traducida naturalmente al español, preservando intactos los números, unidades y valores nutricionales:

```bash
curl -X POST http://localhost:8000/translate \
  -H "Content-Type: application/json" \
  -d @receta.json
```

### `POST /generate`

Genera una receta estructurada en español usando `gemini-3.5-flash-lite` cuando una búsqueda (ej. `"ajiaco"` o `"salchicha"`) no arroja resultados en APIs externas:

```bash
curl -X POST http://localhost:8000/generate \
  -H "Content-Type: application/json" \
  -d '{"query": "ajiaco", "pantryIngredients": ["pollo", "papa"]}'
```

### `POST /adapt`

Evalúa si una receta puede adaptarse culinariamente a una dieta (`keto`, `sin_azucar`, `vegetariana`, `vegana`, `alta_proteina`), devolviendo `feasible: true` con la receta adaptada, nutrición recalculada y `adaptationNote`, o `feasible: false` con un mensaje claro. Incluye caché persistente en `backend/cache/adapted_recipes.json`.

### Imágenes de Unsplash

Configura `UNSPLASH_ACCESS_KEY` en `backend/.env` para que `POST /generate` adjunte automáticamente fotos reales (`urls.regular`, ping a `download_location` y atribución con UTM) con caché local en `backend/cache/unsplash_cache.json`.

Para poblar progresivamente el catálogo semilla por tandas (respetando el límite Demo de 50/hora):

```bash
python scripts/populate_unsplash_images.py --limit 40 --delay 1.2
```

## Despliegue en Render

El repositorio incluye `backend/Procfile` y un Blueprint `render.yaml` en la raíz del proyecto listos para **Render**.

### Opción 1: Blueprint (`render.yaml`)
1. En Render, crea un **New Blueprint Instance** conectando este repositorio.
2. Render detectará `render.yaml` (`rootDir: backend`, `healthCheckPath: /health`).
3. Completa las variables de entorno secretas en el panel:
   - `GEMINI_API_KEY` (obligatoria)
   - `UNSPLASH_ACCESS_KEY` (opcional, para fotos automáticas en `/generate`)

### Opción 2: Web Service manual
- **Root Directory**: `backend`
- **Build Command**: `pip install -r requirements.txt`
- **Start Command**: `uvicorn main:app --host 0.0.0.0 --port $PORT`
- **Health Check Path**: `/health`
- **Environment Variables**: `GEMINI_API_KEY`, `UNSPLASH_ACCESS_KEY` (no se requiere archivo `.env` físico).
