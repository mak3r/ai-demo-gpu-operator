#!/usr/bin/env bash
# Remove everything this demo installed; the cluster stays.
source "$(dirname "$0")/lib.sh"
use_kubeconfig
kubectl delete ns "$DEMO_NS" --ignore-not-found --wait=false
"$PLATFORM_DIR/scripts/gpu-operator.sh" uninstall
if helm status kps -n monitoring >/dev/null 2>&1; then
  helm uninstall kps -n monitoring --wait
  kubectl delete ns monitoring --ignore-not-found
fi
ok "demo uninstalled (cluster still running: 'make down' to destroy)"
