#!/usr/bin/env bash
#
# Build and push the Hello World container image.
#
# Usage:
#   ./build-image.sh                          # build with default tag v1.0.0
#   ./build-image.sh v1.0.1                   # build with custom tag
#   IMAGE_REPO=ghcr.io/me/hello ./build-image.sh v1.0.1
#
set -euo pipefail

IMAGE_REPO="${IMAGE_REPO:-myrepo/helloworld}"
IMAGE_TAG="${1:-v1.0.0}"
APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/app"

cd "${APP_DIR}"

echo "Building ${IMAGE_REPO}:${IMAGE_TAG}..."
docker build -t "${IMAGE_REPO}:${IMAGE_TAG}" .

echo
echo "Built image: ${IMAGE_REPO}:${IMAGE_TAG}"
echo
echo "To push:"
echo "  docker push ${IMAGE_REPO}:${IMAGE_TAG}"
echo
echo "To load into local cluster:"
echo "  minikube image load ${IMAGE_REPO}:${IMAGE_TAG}"
echo "  kind load docker-image ${IMAGE_REPO}:${IMAGE_TAG} --name <cluster-name>"
echo "  k3d image import ${IMAGE_REPO}:${IMAGE_TAG} -c <cluster-name>"
echo
echo "Don't forget to update the image tag in manifests/04-deployment.yaml"
