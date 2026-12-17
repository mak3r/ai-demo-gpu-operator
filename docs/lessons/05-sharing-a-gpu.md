# Lesson 5: Sharing a GPU with time-slicing, MPS and MIG

**Video** ~3 min · **Lab** ~10 min · `make lesson L=5`

## Learning objectives
- Configure time-slicing so one GPU appears as N schedulable GPUs
- Explain what is and isn't shared and isolated with time-slicing, MPS, MIG and vGPU
- Decide which technique fits dev/test, multi-tenant inference, or VMs

## Video

### Architecture
```mermaid
flowchart TB
  cm["ConfigMap time-slicing-config<br/>replicas: 4"] --> cp["ClusterPolicy<br/>devicePlugin.config"]
  cp --> dp["device plugin<br/>advertises nvidia.com/gpu: 4"]
  dp --> p1["pod 1"] & p2["pod 2"] & p3["pod 3"] & p4["pod 4"]
  p1 & p2 & p3 & p4 -- "take turns<br/>(context switching)" --> gpu["ONE physical GPU<br/>shared memory, no isolation"]
```

| Technique | Memory isolation | Fault isolation | Hardware | Typical use |
|-----------|------------------|-----------------|----------|-------------|
| Time-slicing | ✗ | ✗ | any | dev/test, light or bursty work |
| MPS | partial (limits) | ✗ | Volta+ | many small concurrent processes |
| MIG | ✓ hardware | ✓ | A100/A30/H100/H200/B200 | multi-tenant production |
| vGPU | ✓ | ✓ | NVAIE license | VMs |

### Talk track
1. **(0:00)** "One GPU, four teams. Do you buy four GPUs?"
2. **(0:20)** Time-slicing is a device-plugin setting. A GPU advertised as 4 lets 4 pods each "get a GPU".
   They take turns, and each one can use all of the memory, including another pod's share.
3. **(1:30)** MIG splits large data-center GPUs into isolated slices in hardware. Neither the L4 nor
   the 4060 supports it. GFD reports `mig.capable=false`.
4. **(2:30)** Time-slicing gets pods scheduled, but does it get more work done? Lesson 6 measures that.

## Lab
```bash
make lesson L=5
```
| Step | What happens | Expect |
|------|--------------|--------|
| 8 | `timeslicing.sh on` | allocatable `nvidia.com/gpu` changes from 1 to 4, and the product label ends in `-SHARED` |
| 8 | 4 `gpu-sharers` pods | all Running on the same node and the same GPU |
| 8 | Grafana | one GPU, with utilization from all 4 |
| 9 | `mig.capable` label | `false` |

## Knowledge check
1. With time-slicing at 4, can one pod use all 24 GB of the L4? What happens to the others?
2. Why would a dashboard show 4 GPUs allocated while the cluster has 1?

<details><summary>Answers</summary>

1. Yes. There is no memory isolation, so the other pods can fail with out-of-memory errors.
2. The scheduler counts the advertised replicas, not physical GPUs. Capacity planning must use physical metrics (DCGM).
</details>

## Reset
`make timeslicing-off` (the lab does this for you at the end of step 8)
