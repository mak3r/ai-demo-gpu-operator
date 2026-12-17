# GPU Operator: short trainings

Each lesson stands alone and has the same parts:

- **Video (2–4 min):** an architecture diagram and a talk track, recorded once.
- **Lab (5–15 min):** one command runs it with narrated pauses: `make lesson L=<n>`.
- **What to observe**, a **knowledge check** (answers folded), and **reset** steps.

Lessons build on each other but can be taught alone once `make install` has run.

| # | Lesson | Video | Lab | Command |
|---|--------|-------|-----|---------|
| 0 | [The lab environment](https://github.com/mak3r/ai-demo-platform/blob/main/docs/lessons/00-lab-environment.md) (platform repo) | 3 min | 15 min | `make platform-up` |
| 1 | [The GPU software stack and the operator](01-gpu-stack-and-operator.md) | 4 min | 5 min | `make lesson L=1` |
| 2 | [Hardware discovery: NFD and GFD](02-hardware-discovery.md) | 2 min | 5 min | `make lesson L=2` |
| 3 | [Drivers and CDI: how a container gets a GPU](03-drivers-and-cdi.md) | 3 min | 10 min | `make lesson L=3` |
| 4 | [GPU telemetry: DCGM, Prometheus, Grafana](04-gpu-telemetry.md) | 3 min | 10 min | `make lesson L=4` |
| 5 | [Sharing a GPU: time-slicing, MPS, MIG](05-sharing-a-gpu.md) | 3 min | 10 min | `make lesson L=5` |
| 6 | [Act 1: four clients, one GPU](06-act1-four-clients-one-gpu.md) | 3 min | 15 min | `make act1` |
| → | **Act 2: four clients, one Triton server**, in [ai-demo-triton](https://github.com/mak3r/ai-demo-triton/blob/main/docs/lessons/02-act2-dynamic-batching.md) | 3 min | 10 min | `make act2` (there) |

**Acts 1 and 2** are a pair that uses the **same workload** (4 clients sending image-classification
requests) and the **same measurements**. Only the serving architecture changes. Act 1 ends with a
problem, and Act 2 solves it. Record the Act 2 video as "what changed since Act 1".

## Recording tips
- Every diagram is Mermaid. GitHub renders it, and you can paste it into https://mermaid.live to
  export a PNG or SVG for slides.
- Keep a terminal and the Grafana dashboard (`make grafana`) side by side. Lessons 4–6 use both.
- Run `DEMO_AUTO=1 make lesson L=n` once beforehand to pre-pull images, so the recording has no waiting.
- Both targets work. The laptop (RTX 4060, 8 GB) shows the same behavior as AWS (L4, 24 GB) with smaller numbers.
