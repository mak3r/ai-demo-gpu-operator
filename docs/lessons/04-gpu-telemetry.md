# Lesson 4: GPU telemetry with DCGM, Prometheus and Grafana

**Video** ~3 min · **Lab** ~10 min · `make lesson L=4` and `make grafana`

## Learning objectives
- Trace a GPU metric from the hardware to a Grafana panel
- Read the five metrics that matter most for inference capacity
- Use the dashboard you will rely on in Acts 1 and 2

## Video

### Architecture
```mermaid
flowchart LR
  gpu["GPU"] --> dcgm["DCGM exporter<br/>(operator DaemonSet)<br/>:9400/metrics"]
  dcgm -- "ServiceMonitor<br/>scrape every 15s" --> prom["Prometheus<br/>(kube-prometheus-stack)"]
  prom --> graf["Grafana<br/>NVIDIA DCGM dashboard #12239"]
  later["Later: vLLM / Triton / NIM<br/>request metrics"] -.-> prom
```

### Talk track
1. **(0:00)** "Is the GPU busy? Is the model too big? Is the hardware healthy? You can't size inference without numbers."
2. **(0:20)** DCGM is NVIDIA's management library. The exporter publishes it in Prometheus format.
3. **(1:00) The five metrics:**
   - `DCGM_FI_DEV_GPU_UTIL`: is the GPU busy?
   - `DCGM_FI_DEV_FB_USED` / `FB_FREE`: does the model fit, and how much room is left?
   - `DCGM_FI_DEV_POWER_USAGE`: a good real proxy for how hard the GPU is working
   - `DCGM_FI_DEV_GPU_TEMP`: thermals, which matter on the laptop
   - `DCGM_FI_DEV_XID_ERRORS`: driver or hardware faults, worth alerting on
4. **(2:15)** Prometheus discovers the exporter through a ServiceMonitor, and Grafana draws the dashboard.
   Every later inference server adds its own metrics to this same Prometheus.

## Lab
```bash
make lesson L=4         # curl the raw metrics
make grafana            # second terminal: http://localhost:3000 (password printed)
```
Then open **Dashboards → NVIDIA → NVIDIA DCGM Exporter Dashboard** and run
`make lesson L=3` in the first terminal. Watch utilization spike during `cuda-vectoradd`.

## What to observe
- Utilization is near 0 at idle. A short spike appears when the vectoradd job runs.
- FB used stays tiny for vectoradd. Note this baseline, because Act 1 fills it.

## Knowledge check
1. Utilization is 100% but power is low. What might be happening?
2. Which metric tells you whether a second copy of a model will fit?

<details><summary>Answers</summary>

1. GPU_UTIL means "a kernel was running at some point in the sample period", not "the GPU was fully used". Small or memory-bound kernels show high util at low power. That is a teaser for batching in Act 2.
2. `DCGM_FI_DEV_FB_FREE` (frame buffer = GPU memory).
</details>

## Reset
Stop the port-forward with Ctrl-C.
