# shellcheck shell=bash
# Common setup for ai-demo-gpu-operator scripts.
DEMO_DIR="${DEMO_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
PLATFORM_DIR="${PLATFORM_DIR:-$DEMO_DIR/.platform}"
[[ -f "$PLATFORM_DIR/lib/common.sh" ]] || { echo "platform not found at $PLATFORM_DIR: run 'make platform'" >&2; exit 1; }
export DEMO_DIR PLATFORM_DIR
# shellcheck source=/dev/null
source "$PLATFORM_DIR/lib/common.sh"
load_config
export GPU_NS=gpu-operator
export DEMO_NS=gpu-demo
: "${TIME_SLICING_REPLICAS:=4}"
export TIME_SLICING_REPLICAS

# Render a manifest with ${VARS} substituted (envsubst without the dependency)
render() { perl -pe 's/\$\{(\w+)\}/exists $ENV{$1} ? $ENV{$1} : $&/ge' "$DEMO_DIR/manifests/$1"; }

physical_gpus() {
  kubectl get nodes -o json | jq '[.items[].metadata.labels["nvidia.com/gpu.count"] // "0" | tonumber] | add'
}
allocatable_gpus() {
  kubectl get nodes -o json | jq '[.items[].status.allocatable["nvidia.com/gpu"] // "0" | tonumber] | add'
}
