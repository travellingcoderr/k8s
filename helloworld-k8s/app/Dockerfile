# Multi-stage build for a minimal final image
FROM python:3.12-slim AS builder

WORKDIR /build
COPY requirements.txt .
RUN pip install --user --no-cache-dir -r requirements.txt

# ---- Final stage ----
FROM python:3.12-slim

# Create a non-root user
RUN groupadd -r app && useradd -r -g app -u 1000 app

WORKDIR /app

# Copy installed Python packages from builder
COPY --from=builder /root/.local /home/app/.local
ENV PATH=/home/app/.local/bin:$PATH
ENV PYTHONUNBUFFERED=1

COPY app.py /app/

USER 1000
EXPOSE 5000

CMD ["python", "/app/app.py"]
