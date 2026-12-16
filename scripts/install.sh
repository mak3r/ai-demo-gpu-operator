#!/usr/bin/env bash
# Install kube-prometheus-stack (optional) and the NVIDIA GPU Operator.
source "$(dirname "$0")/lib.sh"
require_cmds helm kubectl jq
use_kubeconfig

if [[ "${MONITORING:-1}" == 1 ]]; then
  log "installing kube-prometheus-stack ${KPS_VERSION} (Prometheus + Grafana) first, so its CRDs exist for the DCGM ServiceMonitor"
  helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update >/dev/null
  helm upgrade --install kps prometheus-community/kube-prometheus-stack --version "$KPS_VERSION" \
    --namespace monitoring --create-namespace --wait --timeout 10m \
    -f "$DEMO_DIR/values/kube-prometheus-stack.yaml"
  ok "monitoring installed"
fi

"$PLATFORM_DIR/scripts/gpu-operator.sh" install
kubectl apply -f "$DEMO_DIR/manifests/namespace.yaml" >/dev/null
ok "install complete. Next: make test  or  make demo"
