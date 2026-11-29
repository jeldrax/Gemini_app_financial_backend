#========================Etapa 1: Compilación (TypeScript + módulos nativos SQLite)=================================
FROM node:24-slim AS builder

WORKDIR /app

# necesario para compialr better-sqlite3
RUN apt-get update \
  && apt-get install -y --no-install-recommends python3 make g++ \
  && rm -rf /var/lib/apt/lists/*

COPY package.json package-lock.json ./
RUN npm ci

COPY tsconfig*.json nest-cli.json ./
COPY src/ ./src/
RUN npm run build

#=========================Etapa 2: Imagen final liviana de producción=================================
FROM node:24-slim AS runner

WORKDIR /app

ENV NODE_ENV=production \
    PORT=8000 \
    DB_PATH=/app/data/gastos.db \
    TZ=America/Mexico_City

RUN apt-get update \
  && apt-get install -y --no-install-recommends python3 make g++ tzdata \
  && rm -rf /var/lib/apt/lists/*

COPY package.json package-lock.json ./
RUN npm ci --omit=dev \
  && apt-get purge -y python3 make g++ \
  && apt-get autoremove -y \
  && rm -rf /var/lib/apt/lists/*

COPY --from=builder /app/dist ./dist
RUN mkdir -p /app/data

EXPOSE 8000

# healthcheck nativo para TrueNAS
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:' + (process.env.PORT || 8000) + '/api/health').then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))"

CMD ["node", "dist/main"]
