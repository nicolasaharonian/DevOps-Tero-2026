
# ---------- Etapa 1: construcción ----------
FROM python:3.12-slim AS builder

WORKDIR /app

RUN python -m venv /opt/venv

ENV PATH="/opt/venv/bin:$PATH"

COPY requirements.txt .

RUN pip install --no-cache-dir -r requirements.txt


# ---------- Etapa 2: ejecución ----------
FROM python:3.12-slim AS runtime
# Aplica los parches de seguridad publicados por Debian que la imagen base todavía no incluye.
# Si la caché de build reutiliza esta capa vieja, los parches nuevos no entran:
# cambiar esta línea obliga a volver a correrla (14/12/2026: OpenSSL y glibc).
RUN apt-get update && apt-get upgrade -y && apt-get clean && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY --from=builder /opt/venv /opt/venv

COPY app/ ./app/

RUN groupadd --system appgroup \
    && useradd --system --gid appgroup --no-create-home appuser \
    && chown -R appuser:appgroup /app

ENV PATH="/opt/venv/bin:$PATH"
ENV PYTHONUNBUFFERED=1
ENV PYTHONDONTWRITEBYTECODE=1
ENV PORT=8080

USER appuser

EXPOSE 8080

CMD ["sh", "-c", "exec uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8080}"]
