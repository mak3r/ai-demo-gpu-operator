# ai-demo-gpu-operator

Learn and teach the **NVIDIA GPU Operator**, the foundation of every GPU inference
stack on Kubernetes. It runs on **SUSE RKE2 + SLES 16** (AWS g6.xlarge, NVIDIA L4) or
**k3s on openSUSE Tumbleweed** (RTX 4060 laptop).

Part of the [ai-demo-platform](https://github.com/mak3r/ai-demo-platform) series.

## What you'll learn

- Why Kubernetes needs a driver, a container toolkit and a device plugin before a pod can use a GPU
- How the operator deploys and orders those pieces from one `ClusterPolicy`
- Two driver strategies: SUSE **precompiled driver containers** or a **host-installed** driver
- Scheduling GPU workloads (`nvidia.com/gpu`), and what happens without a request (CDI)
- Node labels from NFD and GPU Feature Discovery
- GPU telemetry with **DCGM exporter**, Prometheus and Grafana
- Sharing a GPU with **time-slicing**, its trade-offs, and how **MIG** differs

## Short trainings

The material is also split into **standalone lessons**, each with a 2–4 minute video segment (an architecture
diagram and a talk track) and a one-command lab: [docs/lessons/](docs/lessons/README.md).
`make lesson L=3` runs only lesson 3's steps.

## Time and cost

| Target | Setup | Demo | Cost |
|--------|-------|------|------|
| AWS g6.xlarge | ~15 min cluster + ~8 min operator | 30–45 min | ~$0.85/h while running (auto-poweroff after `TTL_HOURS`) |
| Laptop | ~3 min k3s + ~5 min operator | 30–45 min | free |

## Prerequisites

Everything is in the platform's [Prerequisites](https://github.com/mak3r/ai-demo-platform#prerequisites)
section. In short: tofu, kubectl, helm, aws cli, jq, an AWS profile, and `SCC_REGCODE`. Check with:

```bash
make prereqs              # TARGET=aws by default
make prereqs TARGET=laptop
```

## Run it

```bash
git clone git@github.com:mak3r/ai-demo-gpu-operator.git && cd ai-demo-gpu-operator
make platform             # fetches ai-demo-platform at PLATFORM_REF into .platform/
cp .platform/.env.example .env   # fill in SCC_REGCODE, AWS_PROFILE, ...
make all                  # prereqs, cluster, monitoring + GPU Operator, tests
make demo                 # narrated walkthrough (Enter to advance)
make grafana              # (other terminal) http://localhost:3000 for the DCGM dashboard
make clean                # uninstall + destroy the cluster
```

Laptop: add `TARGET=laptop` to each command, or put `TARGET=laptop` in `.env`.

The cluster is shared with the other demos (`CLUSTER_NAME=aidemo`). To keep it for the next
demo, run `make uninstall` instead of `make clean`.

| Target | Does |
|--------|------|
| `make install` | kube-prometheus-stack (`MONITORING=1`), then the GPU Operator through the platform's `gpu-operator.sh` |
| `make test` | asserts operator pods are healthy, `nvidia.com/gpu` is allocatable, GFD labels exist, the CUDA vectoradd job passes, DCGM metrics are served and scraped, and the time-slicing round trip works |
| `make demo` | 9 narrated steps (`STEP=n` to jump, `DEMO_AUTO=1` for no pauses) |
| `make timeslicing` / `timeslicing-off` | share each GPU as `TIME_SLICING_REPLICAS` (default 4) |

## Architecture

```
                         ClusterPolicy (nvidia.com/v1)
                                   │ reconciled by gpu-operator
   ┌───────────────┬───────────────┼────────────────┬─────────────────┬──────────────┐
   ▼               ▼               ▼                ▼                 ▼              ▼
 NFD           driver          container         device plugin       GFD          DCGM exporter
 (pci-10de     (SUSE           toolkit           (nvidia.com/gpu     (gpu.product  (:9400/metrics)
  label)       precompiled)    (containerd+CDI)   → kubelet)          labels)         │
                                                                                      ▼
                                                                kube-prometheus-stack → Grafana
```

Driver modes (`GPU_DRIVER_MODE`, set in the platform):

| | operator (AWS default) | host (laptop) |
|---|---|---|
| Kernel module from | `registry.suse.com/third-party/nvidia/driver:595-<kernel>-sles16.0` | zypper (`nvidia-open-driver-G06-signed-kmp`) |
| Driver upgrades | change `GPU_DRIVER_VERSION` and roll the operator | OS package update + reboot |
| Values | `driver.usePrecompiled: true` | `driver.enabled: false` |

## Files

```
manifests/   cuda-vectoradd, no-gpu-request, nvidia-smi pod, time-slicing ConfigMap, gpu-sharers
values/      kube-prometheus-stack.yaml (DCGM Grafana dashboard 12239)
scripts/     install, demo, test, timeslicing, grafana, uninstall
docs/        teaching-notes.md: concepts, talking points, troubleshooting, exercises
```

## Developing against a local platform checkout

```bash
make all PLATFORM_DIR=../ai-demo-platform
```

## License

Apache-2.0
