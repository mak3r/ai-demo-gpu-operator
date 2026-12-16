#!/usr/bin/env bash
# Turn GPU time-slicing on/off via the ClusterPolicy device plugin config.
source "$(dirname "$0")/lib.sh"
use_kubeconfig
phys="$(physical_gpus)"
case "${1:-on}" in
on)
  log "time-slicing: each physical GPU -> $TIME_SLICING_REPLICAS schedulable nvidia.com/gpu"
  render time-slicing-config.yaml | kubectl apply -f -
  kubectl patch clusterpolicies.nvidia.com/cluster-policy --type merge \
    -p '{"spec":{"devicePlugin":{"config":{"name":"time-slicing-config","default":"any"}}}}'
  want=$(( phys * TIME_SLICING_REPLICAS ))
  ;;
off)
  log "time-slicing off"
  kubectl patch clusterpolicies.nvidia.com/cluster-policy --type json \
    -p '[{"op":"remove","path":"/spec/devicePlugin/config"}]' 2>/dev/null || true
  kubectl delete configmap time-slicing-config -n "$GPU_NS" --ignore-not-found
  want=$phys
  ;;
*) die "usage: $0 on|off";;
esac
wait_for 300 "allocatable nvidia.com/gpu = $want" bash -c "source '$DEMO_DIR/scripts/lib.sh'; [[ \$(allocatable_gpus) == $want ]]"
kubectl get nodes -o custom-columns='NODE:.metadata.name,ALLOCATABLE:.status.allocatable.nvidia\.com/gpu,REPLICAS:.metadata.labels.nvidia\.com/gpu\.replicas,PRODUCT:.metadata.labels.nvidia\.com/gpu\.product'
