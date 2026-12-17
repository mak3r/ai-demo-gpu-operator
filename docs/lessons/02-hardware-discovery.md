# Lesson 2: Hardware discovery with NFD and GFD

**Video** ~2 min · **Lab** ~5 min · `make lesson L=2`

## Learning objectives
- Explain how the cluster knows which nodes have NVIDIA GPUs
- Use GPU Feature Discovery labels to target a GPU model, memory size or capability

## Video

### Architecture
```mermaid
flowchart LR
  pci["PCI bus<br/>vendor 10de = NVIDIA"] --> nfd["Node Feature Discovery<br/>(worker DaemonSet)"]
  nfd -- "feature.node.kubernetes.io/pci-10de.present=true" --> node[(Node labels)]
  node -- "selects GPU nodes" --> op["GPU Operator"]
  op --> gfd["GPU Feature Discovery"]
  gfd -- "nvidia.com/gpu.product=NVIDIA-L4<br/>nvidia.com/gpu.memory=23034<br/>nvidia.com/mig.capable=false ..." --> node
  node --> sched["Scheduler<br/>nodeSelector / affinity"]
```

### Talk track
1. **(0:00)** "How does the operator know where to put its drivers? It asks the hardware."
2. **(0:20)** NFD reads PCI IDs and labels nodes. `10de` is NVIDIA's vendor ID. The operator only targets
   nodes that carry this label, so CPU-only nodes stay untouched.
3. **(1:00)** Once the driver is up, GFD adds rich labels: product, memory, CUDA version, compute
   capability, MIG capability.
4. **(1:30)** Workloads then ask for *what they need*, e.g. `nodeSelector: nvidia.com/gpu.product: NVIDIA-L4`.

## Lab
```bash
make lesson L=2
```
| Step | Command | Expect |
|------|---------|--------|
| 2 | `kubectl get nodes -L feature.node.kubernetes.io/pci-10de.present,nvidia.com/gpu.present` | `true` on GPU nodes |
| 5 | GFD labels as JSON | product, memory, `cuda.driver.major`, `mig.capable` |

## What to observe
- AWS shows `NVIDIA-L4` with about 23 GB. The laptop shows `NVIDIA-GeForce-RTX-4060-Laptop-GPU` with about 8 GB.
- Non-GPU nodes (e.g. a CPU-only control plane, or the laptop's extra edge node) have no `nvidia.com/*` labels.

## Knowledge check
1. What would happen to the operator's DaemonSets on a node without the `pci-10de` label?
2. Write a nodeSelector for "any GPU with at least compute capability 8.9" using GFD labels. *(Hint: `nvidia.com/gpu.compute.major` and `.minor`)*

<details><summary>Answers</summary>

1. They don't schedule there: the operator's node selection requires the NVIDIA PCI label.
2. You need node affinity with `Gt`/`In` expressions on `nvidia.com/gpu.compute.major`/`minor`. A nodeSelector can only match exactly.
</details>

## Reset
Nothing to reset.
