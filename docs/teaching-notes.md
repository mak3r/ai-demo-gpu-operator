# Teaching notes: NVIDIA GPU Operator

## 1. The problem (5 min)
To run a CUDA container on Kubernetes, every GPU node needs:
1. **Kernel driver** (`nvidia.ko` and related modules), matched to the running kernel
2. **User-space libraries** (`libcuda.so`, `libnvidia-ml.so`) and the same driver version inside containers
3. **Container runtime hook** so containerd can inject `/dev/nvidia*` and the libraries. Today this uses **CDI** (Container Device Interface) specs.
4. **Device plugin** so the kubelet can count, advertise and allocate `nvidia.com/gpu`
5. **Monitoring** (DCGM) and **labels** (GFD) so schedulers and operators can see the GPUs

Doing this by hand on every node, and again after every kernel update, is the pain the operator removes.

**Talking point:** the operator runs the "day 2" lifecycle as well as the install. Kernel updates, driver upgrades and new nodes joining are all reconciled.

## 2. Component order (show `kubectl get pods -n gpu-operator -w` during install)
NFD labels the node, then the driver comes up, then the toolkit, then the operator-validator checks
the driver and toolkit, then the device plugin, GFD, DCGM exporter and the CUDA validator.
Each later stage waits on an init container that checks the stage before it. That ordering is why
the first install takes several minutes.

## 3. Driver strategies on SUSE
- **Precompiled driver container** (AWS default): SUSE builds and **signs** a driver image for each SLES kernel
  (`registry.suse.com/third-party/nvidia/driver:<branch>-<kernel>-sles16.0`). There is no compiler on the
  node and no DKMS, and it works with Secure Boot. The catch is that an image must exist for your exact
  kernel. `gpu-operator.sh` checks this before installing.
- **Host driver** (laptop, AWS fallback): `zypper install nvidia-open-driver-G06-signed-kmp-default nvidia-compute-utils-G06`.
  It is simple and familiar, but upgrades become an OS-management task.
- Ask the audience which strategy fits immutable OSes (SL Micro) and which fits pet servers.

## 4. CDI vs runtimeClass
GPU Operator 25.10+ uses CDI by default. The device plugin returns CDI device names and containerd
injects exactly those devices. With CDI, `runtimeClassName: nvidia` is no longer needed.
Step 6 of the demo shows that a pod **without** a GPU request gets no GPU.

## 5. Sharing GPUs
| Technique | Isolation | Hardware | Use for |
|-----------|-----------|----------|---------|
| Time-slicing | none (shared memory, context switching) | any | dev/test, light or bursty inference |
| MPS | some memory limits, shared address space | Volta+ | many small concurrent inference processes |
| MIG | full hardware (memory, cache, SMs) | A100, A30, H100, H200, B200 | multi-tenant production |
| vGPU | VM-level | NVAIE license | VMs (KubeVirt / Harvester) |

The L4 does not support MIG, and neither does the RTX 4060. Discuss MIG conceptually and show
the `nvidia.com/mig.capable=false` label.

## 6. Observability
Show these DCGM metrics: `DCGM_FI_DEV_GPU_UTIL`, `DCGM_FI_DEV_FB_USED`, `DCGM_FI_DEV_POWER_USAGE`,
`DCGM_FI_DEV_GPU_TEMP`, and `DCGM_FI_DEV_XID_ERRORS` (hardware or driver faults, worth alerting on).
For inference, **memory used** and **utilization** drive capacity planning. Later demos (vLLM, Triton)
add request-level metrics on top.

## 7. Troubleshooting crib sheet
| Symptom | Look at |
|---------|---------|
| Driver pod `ImagePullBackOff` | No precompiled image for the kernel. Check `kubectl get nodes -o wide` (KERNEL-VERSION) against registry tags. |
| Toolkit pod CrashLoop | containerd socket path (`/run/k3s/containerd/containerd.sock` for RKE2/k3s) |
| `nvidia.com/gpu` stays 0 | `kubectl logs -n gpu-operator ds/nvidia-device-plugin-daemonset`, then the validator pod logs |
| Pod Pending, `Insufficient nvidia.com/gpu` | Every GPU is allocated. Use time-slicing or add nodes. |
| Laptop: no GPU in pods | `nvidia-smi` on the host first, then check Secure Boot/MOK enrollment |
| RKE2 restarted during install | Expected: the toolkit reloads containerd, which restarts RKE2 |

Useful commands:
```bash
kubectl get clusterpolicies.nvidia.com cluster-policy -o jsonpath='{.status.state}'
kubectl describe node | grep -A8 Allocatable
kubectl logs -n gpu-operator -l app=nvidia-operator-validator --all-containers
make ssh   # then: sudo journalctl -u rke2-server -f
```

## 8. Exercises
1. Set `TIME_SLICING_REPLICAS=8`, deploy 9 sharers, and explain why one is Pending.
2. Pin a pod to GPU nodes using only GFD labels (nodeSelector `nvidia.com/gpu.product`).
3. Find the driver version three ways: a GFD label, `nvidia-smi` in a pod, and the DCGM metric labels.
4. Switch AWS to `GPU_DRIVER_MODE=host`, rebuild, and compare the pods in `gpu-operator`.
5. Scale to `GPU_AGENT_COUNT=1` with a CPU server (`SERVER_INSTANCE_TYPE=m7i.xlarge`), then observe
   that the operator only deploys to the GPU node.
