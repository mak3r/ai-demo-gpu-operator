#!/usr/bin/env bash
# Assertions for the GPU Operator demo. Exit non-zero on the first failure.
source "$(dirname "$0")/lib.sh"
require_cmds kubectl jq curl
use_kubeconfig
set +e
FAILS=0
check() { local name="$1"; shift; if "$@"; then ok "$name"; else err "$name"; FAILS=$((FAILS+1)); fi; }

ops_pods_ok() {
  kubectl get pods -n "$GPU_NS" --no-headers 2>/dev/null |
    awk '$3!="Running" && $3!="Completed"{bad=1; print "  not ready: "$1" "$3 > "/dev/stderr"} END{if (NR==0) print "  no pods in namespace" > "/dev/stderr"; exit (bad || NR==0)}'
}
gpu_allocatable() { (( $(allocatable_gpus) >= 1 )); }
gfd_labels() { kubectl get nodes -o json | jq -e '[.items[].metadata.labels["nvidia.com/gpu.product"]] | any' >/dev/null; }

vectoradd() {
  kubectl apply -f "$DEMO_DIR/manifests/namespace.yaml" >/dev/null
  kubectl delete job cuda-vectoradd -n "$DEMO_NS" --ignore-not-found >/dev/null
  kubectl apply -f "$DEMO_DIR/manifests/cuda-vectoradd.yaml" >/dev/null
  kubectl wait -n "$DEMO_NS" --for=condition=complete job/cuda-vectoradd --timeout=300s >/dev/null &&
  kubectl logs -n "$DEMO_NS" job/cuda-vectoradd | grep -q 'Test PASSED'
}

dcgm_metrics() {
  local pf out
  kubectl port-forward -n "$GPU_NS" svc/nvidia-dcgm-exporter 19400:9400 >/dev/null 2>&1 & pf=$!
  sleep 4
  out="$(curl -fsS localhost:19400/metrics 2>/dev/null)"
  kill "$pf" 2>/dev/null
  grep -q '^DCGM_FI_DEV_GPU_UTIL' <<<"$out" && grep -q '^DCGM_FI_DEV_FB_USED' <<<"$out"
}

prometheus_scrapes_dcgm() {
  [[ "${MONITORING:-1}" == 1 ]] || return 0
  local pf out
  local svc; svc="$(kubectl get svc -n monitoring -l app=kube-prometheus-stack-prometheus,self-monitor=true -o name | head -1)"
  [[ -n "$svc" ]] || svc=svc/kps-kube-prometheus-stack-prometheus
  kubectl port-forward -n monitoring "$svc" 19090:9090 >/dev/null 2>&1 & pf=$!
  sleep 4
  for _ in $(seq 12); do
    out="$(curl -fsS 'localhost:19090/api/v1/query?query=DCGM_FI_DEV_GPU_TEMP' 2>/dev/null)"
    jq -e '.data.result | length > 0' <<<"$out" >/dev/null && break
    sleep 10
  done
  kill "$pf" 2>/dev/null
  jq -e '.data.result | length > 0' <<<"$out" >/dev/null
}

timeslicing_roundtrip() {
  local phys; phys="$(physical_gpus)"
  "$DEMO_DIR/scripts/timeslicing.sh" on >/dev/null 2>&1 &&
  [[ "$(allocatable_gpus)" == $(( phys * TIME_SLICING_REPLICAS )) ]] &&
  { [[ "${KEEP_TIMESLICING:-0}" == 1 ]] || "$DEMO_DIR/scripts/timeslicing.sh" off >/dev/null 2>&1; }
}

log "testing GPU Operator on $CLUSTER_NAME-$TARGET"
check "all gpu-operator pods Running/Completed" ops_pods_ok
check "node advertises nvidia.com/gpu"            gpu_allocatable
check "GFD labels (nvidia.com/gpu.product)"       gfd_labels
check "cuda-vectoradd job: Test PASSED"           vectoradd
check "DCGM exporter serves GPU metrics"          dcgm_metrics
check "Prometheus has DCGM_FI_DEV_GPU_TEMP"       prometheus_scrapes_dcgm
check "time-slicing x$TIME_SLICING_REPLICAS on and off" timeslicing_roundtrip

echo
(( FAILS == 0 )) && { ok "all tests passed"; exit 0; }
err "$FAILS test(s) failed"; exit 1
