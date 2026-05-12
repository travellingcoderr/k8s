"""
Hello World API - sample Flask service for Kubernetes deployment.

Exposes:
  GET /          - returns greeting from env var
  GET /healthz   - liveness probe
  GET /ready     - readiness probe
  GET /metrics   - Prometheus metrics (optional)
"""
import os
import logging
from flask import Flask, jsonify

app = Flask(__name__)

GREETING = os.environ.get("GREETING", "Hello")
LOG_LEVEL = os.environ.get("LOG_LEVEL", "info").upper()
API_KEY = os.environ.get("API_KEY", "")  # injected from Secret; never log this

logging.basicConfig(
    level=getattr(logging, LOG_LEVEL, logging.INFO),
    format='{"time":"%(asctime)s","level":"%(levelname)s","msg":"%(message)s"}'
)
log = logging.getLogger(__name__)


@app.route("/")
def hello():
    log.info("request received")
    return jsonify(message=f"{GREETING}, World!"), 200


@app.route("/healthz")
def healthz():
    # Liveness: am I alive at all?
    return jsonify(status="ok"), 200


@app.route("/ready")
def ready():
    # Readiness: am I ready to serve traffic?
    # In a real app, check DB/cache/downstream service connectivity here.
    return jsonify(status="ready"), 200


@app.route("/metrics")
def metrics():
    # Stub - in production, use prometheus_client to expose real metrics
    return "# HELP helloworld_requests_total Total requests\n# TYPE helloworld_requests_total counter\nhelloworld_requests_total 1\n", 200, {"Content-Type": "text/plain"}


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)
