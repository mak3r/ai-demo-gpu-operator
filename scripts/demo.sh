#!/usr/bin/env bash
# Narrated walkthrough of the NVIDIA GPU Operator. Run after 'make install'.
#   make demo            interactive, pauses between steps
#   make demo STEP=6     start at step 6
#   DEMO_AUTO=1 make demo  no pauses
source "$(dirname "$0")/lib.sh"
require_cmds kubectl jq curl
use_kubeconfig
START="${1:-1}"
# LESSON=n runs only the steps that belong to that lesson (docs/lessons/)
case "${LESSON:-}" in
  "") STEPS="" ;;
  1) STEPS="1 3" ;;      # GPU software stack and operator architecture
  2) STEPS="2 5" ;;      # hardware discovery: NFD and GFD
  3) STEPS="4 6" ;;      # drivers and CDI: how a container gets a GPU
  4) STEPS="7" ;;        # GPU telemetry
  5) STEPS="8 9" ;;      # sharing a GPU: time-slicing, MPS, MIG
  *) die "unknown LESSON=$LESSON (1-5; lesson 6 is 'make act1')" ;;
esac

title() { printf '\n%s━━━ %s ━━━%s\n' "$C_BLU" "$*" "$C_RST"; }
say()   { printf '%s\n' "$*" | fold -s -w 100; }
step()  {
  local n="$1"; shift
  if [[ -n "$STEPS" ]]; then [[ " $STEPS " == *" $n "* ]] || return 1
  else (( n >= START )) || return 1; fi
  title "Step $n: $*"
}

if step 1 "The cluster before GPUs are 'visible'"; then
  say "Kubernetes knows nothing about GPUs out of the box. A node only advertises nvidia.com/gpu once a device plugin registers it. The GPU Operator automates the whole software stack needed for that."
  run kubectl get nodes -o wide
  run kubectl get nodes -o custom-columns='NODE:.metadata.name,CPU:.status.capacity.cpu,MEM:.status.capacity.memory,GPU:.status.allocatable.nvidia\.com/gpu'
  pause
fi

if step 2 "Node Feature Discovery finds the hardware"; then
  say "NFD (deployed by the operator) inspects PCI devices and labels nodes. 10de is NVIDIA's PCI vendor ID. The operator only targets nodes with this label."
  run kubectl get nodes -L feature.node.kubernetes.io/pci-10de.present,nvidia.com/gpu.present
  pause
fi

if step 3 "Operator components"; then
  say "One ClusterPolicy resource drives a set of DaemonSets, which run on every GPU node:
  - nvidia-driver-daemonset     kernel driver (SUSE precompiled container), or skipped if the host has a driver
  - nvidia-container-toolkit    configures containerd plus CDI so containers can get GPU devices
  - nvidia-device-plugin        advertises nvidia.com/gpu to the kubelet
  - gpu-feature-discovery       labels: product, memory, CUDA version, MIG capability
  - nvidia-dcgm-exporter        GPU telemetry for Prometheus
  - nvidia-operator-validator   runs CUDA checks before the node is marked ready
They start in dependency order: driver, then toolkit, then device plugin."
  run kubectl get clusterpolicies.nvidia.com
  run kubectl get ds -n "$GPU_NS"
  run kubectl get pods -n "$GPU_NS" -o wide
  pause
fi

if step 4 "The driver and nvidia-smi from inside a pod"; then
  mode="${GPU_DRIVER_MODE:-operator}"; [[ "$TARGET" == laptop ]] && mode=host
  if [[ "$mode" == operator ]]; then
    say "Driver mode: operator. The kernel module was loaded by a container. The image tag matches the node's kernel, e.g. registry.suse.com/third-party/nvidia/driver:595-<kernel>-sles16.0. The host OS has no NVIDIA packages installed."
    run kubectl get pods -n "$GPU_NS" -l app=nvidia-driver-daemonset -o jsonpath='{range .items[*]}{.metadata.name}{"  "}{.spec.containers[0].image}{"\n"}{end}'
  else
    say "Driver mode: host. The NVIDIA driver is installed on the OS with zypper, and the operator runs with driver.enabled=false."
  fi
  say "Now a pod that requests 1 GPU. The nvidia-smi binary is not in the image: the toolkit injects it (CDI)."
  run kubectl apply -f "$DEMO_DIR/manifests/nvidia-smi.yaml"
  kubectl wait -n "$DEMO_NS" --for=condition=Ready pod/nvidia-smi --timeout=180s >/dev/null
  run kubectl exec -n "$DEMO_NS" nvidia-smi -- nvidia-smi
  run kubectl delete pod -n "$DEMO_NS" nvidia-smi --wait=false
  pause
fi

if step 5 "GPU Feature Discovery labels"; then
  say "Schedulers and users can target GPUs by model, memory or capability through these labels, e.g. nodeSelector nvidia.com/gpu.product: NVIDIA-L4."
  run bash -c "kubectl get nodes -o json | jq '.items[].metadata.labels | with_entries(select(.key|startswith(\"nvidia.com/\")))'"
  pause
fi

if step 6 "Schedule a CUDA workload"; then
  say "A Job that requests nvidia.com/gpu: 1 runs a CUDA vector add."
  kubectl delete job -n "$DEMO_NS" cuda-vectoradd cuda-no-gpu --ignore-not-found >/dev/null
  run cat "$DEMO_DIR/manifests/cuda-vectoradd.yaml"
  run kubectl apply -f "$DEMO_DIR/manifests/cuda-vectoradd.yaml"
  kubectl wait -n "$DEMO_NS" --for=condition=complete job/cuda-vectoradd --timeout=300s >/dev/null
  run kubectl logs -n "$DEMO_NS" job/cuda-vectoradd
  say "Contrast: the same image WITHOUT a GPU request. No device is injected, so CUDA cannot find one."
  run kubectl apply -f "$DEMO_DIR/manifests/no-gpu-request.yaml"
  kubectl wait -n "$DEMO_NS" --for=condition=failed job/cuda-no-gpu --timeout=180s >/dev/null 2>&1 || true
  run kubectl logs -n "$DEMO_NS" job/cuda-no-gpu || true
  pause
fi

if step 7 "GPU telemetry with DCGM"; then
  say "DCGM exporter publishes per-GPU metrics: utilization, memory, temperature, power, XID errors. Prometheus scrapes them through a ServiceMonitor."
  kubectl port-forward -n "$GPU_NS" svc/nvidia-dcgm-exporter 19400:9400 >/dev/null 2>&1 & pf=$!
  sleep 3
  run bash -c "curl -s localhost:19400/metrics | grep -E '^DCGM_FI_DEV_(GPU_UTIL|FB_USED|FB_FREE|GPU_TEMP|POWER_USAGE)' | cut -c1-160"
  kill "$pf" 2>/dev/null || true
  say "Grafana dashboard: in another terminal run 'make grafana', then open NVIDIA > NVIDIA DCGM Exporter Dashboard."
  pause
fi

if step 8 "Sharing a GPU with time-slicing"; then
  say "One L4 normally means exactly one pod with nvidia.com/gpu: 1. Time-slicing makes the device plugin advertise $TIME_SLICING_REPLICAS replicas per GPU. Pods then take turns on the GPU. There is NO memory isolation: one pod can OOM the others. It suits dev/test and light inference."
  run "$DEMO_DIR/scripts/timeslicing.sh" on
  run bash -c "source '$DEMO_DIR/scripts/lib.sh'; render gpu-sharers.yaml | kubectl apply -f -"
  kubectl rollout status -n "$DEMO_NS" deploy/gpu-sharers --timeout=300s
  run kubectl get pods -n "$DEMO_NS" -l app=gpu-sharers -o wide
  say "All $TIME_SLICING_REPLICAS pods are Running on the same physical GPU. Watch GPU utilization in Grafana now."
  pause
  run kubectl delete deploy -n "$DEMO_NS" gpu-sharers
  run "$DEMO_DIR/scripts/timeslicing.sh" off
  pause
fi

if step 9 "MIG and what is next"; then
  say "MIG (Multi-Instance GPU) partitions A100/H100/H200/B200 GPUs into hardware-isolated slices that each have their own memory. The L4 and the RTX 4060 do not support MIG; GFD reports this:"
  run kubectl get nodes -L nvidia.com/mig.capable,nvidia.com/gpu.product
  say "On MIG GPUs the operator's mig-manager applies a profile through the label nvidia.com/mig.config=all-1g.10gb. See docs/teaching-notes.md.
Next demo: ai-demo-ollama, which serves an LLM on this GPU."
fi
ok "demo complete"
