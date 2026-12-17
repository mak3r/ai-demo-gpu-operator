# Lesson 3: Drivers and CDI, or how a container gets a GPU

**Video** ~3 min · **Lab** ~10 min · `make lesson L=3`

## Learning objectives
- Compare the two driver strategies on SUSE: a precompiled driver container or a host-installed driver
- Explain how CDI injects GPU devices and libraries into a container at start
- Show that a pod without a GPU request gets no GPU

## Video

### Architecture
```mermaid
flowchart TB
  subgraph A["AWS: GPU_DRIVER_MODE=operator"]
    reg["registry.suse.com/third-party/nvidia/driver<br/>595-&lt;kernel&gt;-sles16.0<br/>(precompiled + signed by SUSE)"] --> dpod["driver pod<br/>loads nvidia.ko"]
  end
  subgraph L["Laptop: host driver"]
    zyp["zypper: nvidia-open-driver-G06-signed<br/>+ nvidia-compute-utils-G06"] --> hk["host nvidia.ko"]
  end
  dpod & hk --> tk["container toolkit<br/>writes CDI spec /var/run/cdi/nvidia.yaml"]
  pod["Pod: limits nvidia.com/gpu: 1"] --> dp["device plugin<br/>allocates GPU 0 → CDI name"]
  dp --> ctrd["containerd"]
  tk --> ctrd
  ctrd -- "inject /dev/nvidia0, libcuda.so, nvidia-smi" --> c["container<br/>(image has no driver!)"]
```

### Talk track
1. **(0:00)** "The container image has CUDA, but no driver. So where does the driver come from?"
2. **(0:20) Two driver strategies.** On AWS, SUSE publishes a precompiled, **signed** driver image for every
   SLES kernel, and the operator runs it. That means no compiler on the node, and it works with Secure Boot.
   The catch: the image tag must match the node's kernel. On the laptop the OS package provides the driver,
   and the operator is told `driver.enabled=false`.
3. **(1:30) CDI.** The toolkit writes a device spec. When the device plugin allocates a GPU, containerd
   injects exactly that device and the matching driver libraries.
4. **(2:30) Contrast.** The same image without a GPU request runs, but CUDA finds no device.

## Lab
```bash
make lesson L=3
```
| Step | What happens | Expect |
|------|--------------|--------|
| 4 | (AWS) driver pod image shown | tag contains your node's kernel, e.g. `595-6.12.0-160000.42-default-sles16.0` |
| 4 | `kubectl exec nvidia-smi -- nvidia-smi` | GPU table, although the image has no nvidia-smi |
| 6 | `cuda-vectoradd` Job logs | `Test PASSED` |
| 6 | `cuda-no-gpu` Job logs | a CUDA error: no device |

## What to observe
- On AWS: `make ssh CMD="lsmod | grep nvidia"` shows the module is loaded, while `rpm -qa | grep nvidia` shows no NVIDIA packages.
- `kubectl get nodes -o wide`: the KERNEL-VERSION column is what the driver tag must match.

## Knowledge check
1. What breaks if the node's kernel is updated and SUSE has not published a matching driver image yet? How does this repo catch that?
2. Why doesn't a pod need `runtimeClassName: nvidia` any more?

<details><summary>Answers</summary>

1. The driver pod can't pull an image, so no GPU is advertised. `gpu-operator.sh` checks the registry for each node's kernel before installing.
2. With CDI the device plugin names the devices, and containerd injects them through the default runtime.
</details>

## Reset
`kubectl delete job -n gpu-demo --all`
