# Lesson 6, Act 1: four clients, one GPU (time-slicing)

> **Status: verified on the laptop (RTX 4060, k3s v1.37.3, driver 580) on 2026-12-16 and on AWS (L4, RKE2 v1.37.3, driver 595) on 2026-12-17, with Triton 26.11.**

**Video** ~3 min · **Lab** ~15 min · `make act1`

## Story
Four applications each need image classification. The simplest approach gives each one its own model
server and lets time-slicing share the GPU. It works. **But how well does it use the GPU?**
Act 1 measures that. [Act 2 (ai-demo-triton)](https://github.com/mak3r/ai-demo-triton/blob/main/docs/lessons/02-act2-dynamic-batching.md)
serves the **same four clients** a different way.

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

## Lab
```bash
make act1            # add TARGET=laptop for the laptop; DEMO_AUTO=1 skips pauses
make grafana         # (optional, 2nd terminal) watch GPU util and memory step up
make act1-report     # re-print the table later
make act1-clean      # remove servers and clients, turn time-slicing off
```
| Phase | Setup | Measure |
|-------|-------|---------|
| A: baseline | time-slicing off, 1 client → 1 server | img/s, p50/p95 latency, GPU util, GPU memory |
| B: four copies | time-slicing ×4, 4 clients → 4 servers | the same, per client and in total |
| Report | a table with a **B / A** column | throughput, latency and memory ratios |

**What runs:**
- **Servers:** a StatefulSet `triton` in namespace `act1`. Each pod is a Triton server (`nvcr.io/nvidia/tritonserver:<TRITON_VERSION>-py3`).
  An init container downloads ResNet-50 (ONNX) into the pod, so every pod holds **its own copy**.
  The model config has **no `dynamic_batching`**.
- **Clients:** a Job running `perf_analyzer` (from the `-py3-sdk` image). Client *i* targets `triton-i`
  with concurrency 1: send a request, wait for the answer, repeat.
- **GPU numbers:** queried from Prometheus (DCGM) over each measurement window.

Results go to `results/act1-<target>.csv` (raw perf_analyzer logs alongside) so Act 2 can print a
before/after table. Settings in `config.env`: `TRITON_VERSION`, `ACT1_CLIENTS`, `ACT1_MEASURE_MS`, `MODEL_URL`.

**First run:** the Triton images are large (server and SDK together are tens of GB), so the first run
mostly waits on pulls. Run it once before recording. Triton 26.11 is built on CUDA 13.5. On a driver-580
host (the laptop), it relies on CUDA minor-version compatibility. If the servers fail to start, set
`TRITON_VERSION` to an older release.

## Reference results

Laptop, RTX 4060 Laptop GPU (8 GB), ResNet-50 ONNX FP32, batch 1, concurrency 1 per client:

|                                | A: 1 server | B: 4 servers | B / A |
|--------------------------------|------------:|-------------:|------:|
| Total throughput (img/s)       | 300.9 | 344.3 | **1.14×** |
| Per-client throughput (img/s)  | 300.9 | 86.1  | 0.29× |
| p50 latency per request (ms)   | 3.21  | 11.97 | 3.73× |
| p95 latency per request (ms)   | 3.53  | 12.06 | 3.42× |
| GPU utilization (avg %)        | 49.3  | 66.7  | 1.35× |
| GPU memory used (MiB)          | 457   | 1783  | **3.90×** |

**The headline for the video:** *4× the model copies and 3.9× the GPU memory bought **14% more
throughput**, and every client got about 3.7× slower.* Even a single server left the GPU about half idle
(49%), because one image at a time can't fill it. That idle capacity is what Act 2's batching
captures.

AWS g6.xlarge, NVIDIA L4 (24 GB), same workload:

|                                | A: 1 server | B: 4 servers | B / A |
|--------------------------------|------------:|-------------:|------:|
| Total throughput (img/s)       | 387.6 | 499.5 | **1.29×** |
| Per-client throughput (img/s)  | 387.6 | 124.9 | 0.32× |
| p50 latency per request (ms)   | 2.50  | 7.72  | 3.09× |
| p95 latency per request (ms)   | 3.05  | 10.76 | 3.53× |
| GPU utilization (avg %)        | 71    | 55    | 0.77× |
| GPU memory used (MiB)          | 536   | 2135  | **3.98×** |

Both GPUs show the same shape: a small throughput gain, about 4× the memory and about 3× the latency.
On the L4, *GPU utilization went down* with four servers. That makes a good discussion point for
lesson 4's "util ≠ efficiency": DCGM's util counts the time a kernel is running, and context switches
plus a short, coarse sample window (Prometheus scrapes every ~15 s) make it a poor gauge of work done.
Use throughput as the measure.

Numbers vary from run to run.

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
