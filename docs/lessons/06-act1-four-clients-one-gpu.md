# Lesson 6, Act 1: four clients, one GPU (time-slicing)

> **Status: lesson design. `make act1` is in development.** The architecture, talk track and
> measurements below are the spec the lab is built to.

**Video** ~3 min · **Lab** ~15 min · `make act1`

## Story
Four applications each need image classification. The simplest approach gives each one its own model
server and lets time-slicing share the GPU. It works. **But how well does it use the GPU?**
Act 1 measures that. Act 2 (demo-triton) serves the **same four clients** a different way.

## Learning objectives
- Measure the throughput, latency and memory cost of "one model copy per client"
- Explain why time-sliced pods don't add up to more GPU work
- Set the baseline numbers that Act 2 improves on

## Video

### Architecture
```mermaid
flowchart LR
  subgraph clients["4 clients (load generators)"]
    c1["client 1"]; c2["client 2"]; c3["client 3"]; c4["client 4"]
  end
  subgraph gpu["1 physical GPU, time-sliced into 4"]
    s1["server 1<br/>ResNet-50 copy"]; s2["server 2<br/>ResNet-50 copy"]
    s3["server 3<br/>ResNet-50 copy"]; s4["server 4<br/>ResNet-50 copy"]
  end
  c1 --> s1; c2 --> s2; c3 --> s3; c4 --> s4
  gpu --> m["Grafana: GPU util, memory ×4,<br/>req/s and p95 latency per client"]
```

**Key design choice:** each "server" is a **Triton Inference Server with batching turned off**, one model
instance per pod. Act 2 uses the same Triton software. Only the architecture changes, so the
comparison is fair.

### Talk track
1. **(0:00)** "Four apps, one GPU. The quickest path is one model server per app plus time-slicing (Lesson 5)."
2. **(0:30)** Walk the diagram: 4 clients, 4 servers, 4 copies of the same model, one GPU taking turns.
3. **(1:15) Predict first:** ask the audience what total throughput 4 servers will reach compared with 1.
4. **(1:45) Reveal** on the dashboard:
   - GPU memory ≈ 4 × one model plus per-process overhead
   - total req/s ≈ the same as one server, sometimes worse (context switching)
   - per-client latency ≈ 4× worse
5. **(2:30) The problem:** "We paid for 4 copies and got 1 GPU's worth of work, served slower. The GPU
   runs many small requests one at a time. What if a single server could **combine** them?" → Act 2.

## Lab (planned flow for `make act1`)
| Phase | Setup | Measure |
|-------|-------|---------|
| A: baseline | time-slicing off, 1 client → 1 server | req/s, p50/p95 latency, GPU util, FB used |
| B: four copies | time-slicing ×4, 4 clients → 4 servers | the same metrics, per client and in total |
| C: compare | the script prints a table | B total ÷ A, memory ratio, latency ratio |

Results are written to `results/act1-<target>.csv` so Act 2 can show a before/after table.

## What to observe
- **Memory:** a near-4× jump in `FB_USED`. On the 8 GB laptop you can see the headroom disappear.
- **Throughput:** the total stays flat while each client gets slower.
- **Utilization:** it can look high in both phases. Lesson 4's caveat about util ≠ efficiency applies here.

## Knowledge check
1. Why doesn't time-slicing increase total throughput for this workload?
2. Name two costs of "one model copy per client" besides throughput.
3. What would you need for the 4 clients to share **one** model copy?

<details><summary>Answers</summary>

1. The GPU still executes one context at a time, and each request is too small to fill the GPU alone.
2. GPU memory (N copies of weights) and per-pod overhead or cold start. Also, no isolation (Lesson 5).
3. A shared inference server that queues requests from all clients, and ideally batches them. That is Act 2.
</details>

## Reset
`make act1-clean` (removes the servers and clients, and turns time-slicing off)
