# Lesson 1: The GPU software stack and the operator

**Video** ~4 min · **Lab** ~5 min · `make lesson L=1`

## Learning objectives
- List the five software layers a pod needs before it can use an NVIDIA GPU
- Explain what the GPU Operator automates and why that matters for "day 2"
- Identify each operator component in a running cluster

## Video

### Architecture
```mermaid
flowchart TB
  subgraph node["GPU node (SLES 16 + RKE2, or Tumbleweed + k3s)"]
    direction TB
    hw["NVIDIA GPU (L4 / RTX 4060)"]
    drv["1. Kernel driver<br/>nvidia.ko"]
    lib["2. User-space libs<br/>libcuda, libnvidia-ml"]
    tk["3. Container toolkit<br/>containerd hook + CDI specs"]
    dp["4. Device plugin<br/>advertises nvidia.com/gpu"]
    mon["5. Labels + telemetry<br/>GFD, DCGM exporter"]
    kubelet["kubelet"]
    hw --- drv --- lib --- tk
    dp --> kubelet
    tk --> kubelet
    mon -.-> kubelet
  end
  cp["ClusterPolicy<br/>(one custom resource)"] --> op["GPU Operator<br/>controller"]
  op -- "deploys + orders<br/>DaemonSets" --> node
```

### Talk track
1. **(0:00) Hook.** "Plug a GPU into a Kubernetes node and Kubernetes ignores it. Let's see why."
2. **(0:20) Five layers.** Walk the stack from the bottom: the kernel driver must match the kernel. User-space
   libraries must match the driver. The container runtime needs a hook to inject devices. The kubelet
   needs a device plugin to count GPUs. Operators need labels and metrics.
3. **(1:30) Without an operator:** you install and keep every layer in sync on every node, again after
   every kernel update, for every new node.
4. **(2:00) With the operator:** you declare one `ClusterPolicy`. The operator runs each layer as a
   DaemonSet, in dependency order, and re-checks it continuously (driver, then toolkit, then validator,
   then device plugin, GFD and DCGM).
5. **(3:00) Day 2:** new nodes, kernel updates and driver upgrades are all reconciled. *"This is
   the foundation under every inference server in this series."*

**On-screen callout:** the diagram, then `kubectl get ds -n gpu-operator` showing one DaemonSet per layer.

## Lab
```bash
make lesson L=1            # add TARGET=laptop for the laptop
```
| Step | You run (shown by the script) | Expect |
|------|-------------------------------|--------|
| 1 | `kubectl get nodes` with a GPU column | `nvidia.com/gpu` = 1 (it was empty before the operator) |
| 3 | `kubectl get clusterpolicies.nvidia.com` | `cluster-policy`, state `ready` |
| 3 | `kubectl get ds -n gpu-operator` | driver*, toolkit, device-plugin, gfd, dcgm-exporter, validator, nfd |

## What to observe
- On the **laptop** there is **no driver DaemonSet**, because the host already has the Tumbleweed driver (`driver.enabled=false`).
  On **AWS**, the driver runs **in a container**.
- Pod ages show the start order: each later layer waits for the one before it.

## Knowledge check
1. Why must the kernel driver be rebuilt or replaced after a kernel update?
2. Which component makes `nvidia.com/gpu` appear in `kubectl describe node`?
3. Name one thing the operator does on day 2 that a one-time install script doesn't.

<details><summary>Answers</summary>

1. Kernel modules are built against a specific kernel ABI and version.
2. The device plugin, which registers the resource with the kubelet.
3. It reconciles: it redeploys after a kernel or driver change, and configures new nodes automatically.
</details>

## Reset
Nothing to reset: this lesson only reads state.
