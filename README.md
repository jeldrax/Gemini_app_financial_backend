# Gemini Financial Backend (`gemini-backend`)

API REST privada para gestión de finanzas personales bajo la regla configurable **50/30/20** (`Necesidades`, `Gustos`, `Ahorro`), construida con **NestJS 12**, **SQLite (modo WAL)**, **Firebase Admin Auth** y **Google Gemini (`@google/genai`)** para extracción estructurada por texto y notas de voz, diseñada para desplegarse en contenedor **Docker** sobre **TrueNAS SCALE** y consumirse de forma privada mediante **Tailscale**.

---

## Stack Tecnológico

- **Runtime y Framework:** Node.js 24 + NestJS 12 (TypeScript)
- **Base de datos:** SQLite embebido (`better-sqlite3`) en modo `WAL` (*Write-Ahead Logging*)
- **Autenticación:** Verificación de JWT de Firebase (`firebase-admin` v14) mediante guard global (`FirebaseAuthGuard`)
- **IA Generativa:** `@google/genai` con salida JSON estructurada, temperatura `0.0` y defensas anti-*Prompt Injection*
- **Seguridad HTTP:** `helmet`, cabeceras `Cache-Control: no-store`, `ValidationPipe` estricto y `@nestjs/throttler`

---

## Requisitos Previos

1. **Node.js 24+** y `npm` (si compilas fuera de Docker en Linux, asegúrate de contar con `python3`, `make` y `g++` para compilar el binario nativo de `better-sqlite3`).
2. **Clave de API de Gemini** generada en Google AI Studio (`GEMINI_API_KEY`).
3. **Credenciales Service Account de Firebase** (*Configuración del proyecto → Cuentas de servicio → Generar nueva clave privada*), de donde obtendrás `project_id`, `client_email` y `private_key`.
4. *(Para despliegue en servidor)* **Docker** + **Docker Compose** (o **TrueNAS SCALE 24.10+**) y **Tailscale** activo en el servidor.

---

## Variables de Entorno (`.env`)

Crea un archivo `.env` en la raíz de `gemini-backend/` (nunca lo subas a Git; ya está excluido en `.gitignore` y `.dockerignore`):

```env
# Puerto interno del servidor HTTP
PORT=8000

# Zona horaria para cortes mensuales en SQLite
TZ=America/Mexico_City

# Ruta del archivo SQLite (opcional en local; en Docker usa /app/data/gastos.db)
DB_PATH=./data/gastos.db

# Google Gemini API
GEMINI_API_KEY="TU_GEMINI_API_KEY"
# Opcional: forzar un modelo específico (por defecto usa gemini-2.5-flash con respaldo)
# GEMINI_MODEL="gemini-2.5-flash"

# Firebase Admin SDK (Service Account)
FIREBASE_PROJECT_ID="tu-proyecto-firebase"
FIREBASE_CLIENT_EMAIL="firebase-adminsdk-xxxxx@tu-proyecto-firebase.iam.gserviceaccount.com"
FIREBASE_PRIVATE_KEY="-----BEGIN PRIVATE KEY-----\nTU_CLAVE_PRIVADA_AQUI\n-----END PRIVATE KEY-----\n"
```

> **Importante sobre `FIREBASE_PRIVATE_KEY`:** Mantén siempre las **comillas dobles** y los saltos de línea literales `\n` tal como vienen en el JSON descargado de Firebase. Si se rompen o faltan comillas, Firebase Admin fallará al iniciar o devolverá `401 Unauthorized` en todas las rutas.

---

## Instalación y Ejecución Local (Desarrollo)

```bash
cd gemini-backend

# 1. Instalar dependencias
npm install

# 2. Verificar compilación TypeScript
npm run build

# 3. Levantar en modo desarrollo con recarga automática
npm run start:dev
```

### Comprobación rápida local

En otra terminal:

```bash
# 1. Ruta pública de salud -> debe responder 200 OK
curl -i http://127.0.0.1:8000/api/health

# 2. Ruta protegida sin token -> debe responder 401 Unauthorized
curl -i http://127.0.0.1:8000/api/budget
```

---

## Despliegue en Docker y TrueNAS SCALE

### Opción A: Docker Compose estándar

```bash
cd gemini-backend
docker compose up -d --build
docker compose ps
```

### Opción B: Servidor TrueNAS SCALE (`config/truenas-custom-app.yaml`)

1. **Crear carpeta persistente en tu pool ZFS** (reemplaza `<tu_pool>` por el nombre real de tu pool):
   ```bash
   sudo mkdir -p /mnt/<tu_pool>/apps/gemini-backend/data
   sudo chown -R <tu_usuario_ssh>: /mnt/<tu_pool>/apps/gemini-backend
   ```
2. **Sincronizar el código desde tu PC** preservando `.env` y la carpeta `data/` de SQLite:
   ```bash
   rsync -avz --delete \
     --exclude='node_modules/' \
     --exclude='dist/' \
     --exclude='data/' \
     --exclude='.env' \
     --exclude='.git/' \
     ./gemini-backend/ \
     <tu_usuario_ssh>@<ip_truenas>:/mnt/<tu_pool>/apps/gemini-backend/
   ```
3. **Crear `/mnt/<tu_pool>/apps/gemini-backend/.env` en TrueNAS** y restringir sus permisos:
   ```bash
   chmod 600 /mnt/<tu_pool>/apps/gemini-backend/.env
   ```
4. **Revisar el puerto externo en `config/truenas-custom-app.yaml`:**
   - Por defecto el contenedor escucha internamente en `PORT=8000`.
   - Si el puerto `8000` del host TrueNAS ya está ocupado por otro servicio, mapea otro puerto libre en `ports:` (por ejemplo `"8001:8000"`) sin cambiar `PORT=8000` interno ni el `HEALTHCHECK`.
5. **Levantar el contenedor** (por SSH o desde *Apps → Install via YAML* en TrueNAS):
   ```bash
   cd /mnt/<tu_pool>/apps/gemini-backend
   sudo docker compose -f config/truenas-custom-app.yaml up -d --build
   sudo docker ps --filter name=gemini_financial_backend
   ```
6. **Verificar estado `(healthy)` y acceso vía Tailscale:**
   ```bash
   curl -i http://<ip-tailscale-truenas>:8001/api/health
   ```

---

## Endpoints Disponibles (Prefijo `/api`)

Todas las rutas requieren cabecera `Authorization: Bearer <Firebase_ID_Token>` excepto `GET /api/health`.

| Método | Ruta | Auth | Límite | Descripción |
| :--- | :--- | :-: | :-: | :--- |
| `GET` | `/api/health` | Pública (`@Public`) | 60/min | Estado del contenedor para Docker `HEALTHCHECK` y prueba de latencia desde Flutter. |
| `GET` | `/api/budget` | Bearer JWT | 60/min | Obtiene presupuesto mensual y porcentajes del usuario (`2400` y `50/30/20` por defecto). |
| `PUT` | `/api/budget` | Bearer JWT | 60/min | Actualiza `monthly_income`, `needs_percent`, `wants_percent` y `savings_percent` (deben sumar `100`). |
| `GET` | `/api/dashboard/net-spend` | Bearer JWT | 60/min | Suma gastos y resta ingresos **del mes en curso** agrupados por categoría. |
| `GET` | `/api/transactions?limite=100` | Bearer JWT | 60/min | Lista los movimientos recientes del usuario autenticado (`1` a `200`). |
| `POST` | `/api/transactions/manual` | Bearer JWT | 60/min | Registra un ingreso o gasto manual exacto sin pasar por IA. |
| `DELETE` | `/api/transactions/:id` | Bearer JWT | 60/min | Elimina un movimiento verificando que pertenezca al `user_id` autenticado. |
| `POST` | `/api/transactions/ingest-text` | Bearer JWT | **20/min** | Extrae monto, concepto, categoría, método y tipo con Gemini desde texto libre. |
| `POST` | `/api/transactions/ingest-voice` | Bearer JWT | **20/min** | Procesa nota de voz (`multipart/form-data`, campo `audio`, máx. 5 MB) en RAM con Gemini. |

---

## Qué Debes Tomar en Cuenta al Implementar o Modificar el Backend

1. **Aislamiento multiusuario estricto:** Ningún DTO recibe `user_id` desde el cliente. El identificador siempre proviene del token verificado por `FirebaseAuthGuard` (`@CurrentUser()`), evitando que un usuario lea, modifique o borre registros ajenos.
2. **`ValidationPipe` estricto (`whitelist: true`, `forbidNonWhitelisted: true`):** NestJS rechaza con `400 Bad Request` cualquier propiedad JSON que no esté declarada en el DTO correspondiente (por ejemplo, `PUT /api/budget` solo acepta los 4 campos numéricos definidos en `UpdateBudgetDto`, sin `currency_code`).
3. **Persistencia y cierre limpio de SQLite WAL:** La base de datos crea archivos `.db`, `.db-wal` y `.db-shm` dentro del volumen montado (`/app/data`). `app.enableShutdownHooks()` garantiza que al detener o reiniciar el contenedor (`SIGTERM`), SQLite haga *checkpoint* y cierre conexiones sin corromper datos. Asegúrate de que el dataset en TrueNAS tenga permisos de escritura en `data/`.
4. **Cero almacenamiento de audio en disco:** `POST /api/transactions/ingest-voice` usa `memoryStorage()` de Multer con límite de `5 MB` y lista blanca de MIME types (`audio/m4a`, `audio/mp4`, `audio/aac`, `audio/mpeg`, `audio/wav`, `audio/ogg`, `audio/webm`). El buffer vive únicamente en RAM mientras responde Gemini.
5. **Regla contable anti-duplicidad (`IGNORAR`) y anti-*Prompt Injection*:** Los pagos de tarjeta de crédito o traspasos entre cuentas propias se clasifican como `categoria: "IGNORAR"` y se devuelven al cliente con `id: null` sin insertarse en SQLite, evitando duplicar gastos ya registrados. Entradas maliciosas o ambiguas devuelven `422 Unprocessable Entity`.
6. **Zona horaria (`TZ`):** El corte mensual de `/api/dashboard/net-spend` usa `localtime` en SQLite. Mantén `TZ` configurada en `.env` y en el YAML de Docker (ej. `America/Mexico_City`) para que el cambio de mes coincida con tu hora local.
