#!/usr/bin/env bash
# Act 1: four clients, one GPU (time-slicing). See docs/lessons/06-act1-four-clients-one-gpu.md
#   scripts/act1.sh run      phase A (1 client -> 1 server) then phase B (N -> N, time-sliced)
#   scripts/act1.sh report   print the comparison table from results/act1-<target>.csv
#   scripts/act1.sh clean    remove servers/clients, turn time-slicing off
# DEMO_AUTO=1 skips the narration pauses.
source "$(dirname "$0")/lib.sh"
require_cmds kubectl jq curl awk
use_kubeconfig

NS=act1
: "${ACT1_CLIENTS:=4}" "${ACT1_MEASURE_MS:=10000}" "${TRITON_VERSION:=26.11}"
: "${MODEL_URL:=https://huggingface.co/onnxmodelzoo/resnet50-v1-12/resolve/main/resnet50-v1-12.onnx}"
export ACT1_MEASURE_MS TRITON_VERSION MODEL_URL
RESULTS="$DEMO_DIR/results/act1-$TARGET.csv"
A1="$DEMO_DIR/manifests/act1"

say() { printf '%s\n' "$*" | fold -s -w 100; }
title() { printf '\n%s━━━ %s ━━━%s\n' "$C_BLU" "$*" "$C_RST"; }

# Query Prometheus (through a short-lived port-forward); prints a number or "n/a"
PF_PID=""
prom_start() {
  local svc; svc="$(kubectl get svc -n monitoring -l app=kube-prometheus-stack-prometheus,self-monitor=true -o name | head -1)"
  [[ -n "$svc" ]] || return 1
  kubectl port-forward -n monitoring "$svc" 19091:9090 >/dev/null 2>&1 & PF_PID=$!
  sleep 3
}
prom_stop() { if [[ -n "$PF_PID" ]]; then kill "$PF_PID" 2>/dev/null; wait "$PF_PID" 2>/dev/null || true; fi; PF_PID=""; }
prom() {
  curl -fsS --get 'http://localhost:19091/api/v1/query' --data-urlencode "query=$1" 2>/dev/null |
    jq -r '.data.result[0].value[1] // "n/a" | if . == "n/a" then . else (tonumber * 10 | round / 10 | tostring) end' 2>/dev/null || echo n/a
}

deploy_servers() { # replicas
  REPLICAS="$1" render act1/triton.yaml | kubectl apply -f - >/dev/null
  log "waiting for $1 Triton server(s) to be Ready (first run pulls a ~10 GB image and downloads the model)"
  wait_for 1800 "$1 Triton server(s) Ready" bash -c \
    "[[ \$(kubectl get sts triton -n $NS -o jsonpath='{.status.readyReplicas}') == $1 ]]"
  kubectl get pods -n "$NS" -l app=triton -o wide
}

# run_clients <phase> <n>: runs the perf_analyzer Job and appends one row to $RESULTS
run_clients() {
  local phase="$1" n="$2" logs start secs job
  job="clients-$(tr '[:upper:]' '[:lower:]' <<<"$phase")"     # k8s names must be lowercase
  kubectl delete job "$job" -n "$NS" --ignore-not-found >/dev/null
  PHASE="$(tr '[:upper:]' '[:lower:]' <<<"$phase")" CLIENTS="$n" render act1/clients.yaml | kubectl apply -f - >/dev/null
  log "phase $phase: $n client(s) measuring (perf_analyzer, concurrency 1 each)"
  wait_for 1800 "$job pod running (first run pulls the perf_analyzer SDK image)" bash -c \
    "kubectl get pods -n $NS -l job-name=$job -o jsonpath='{.items[0].status.phase}' | grep -Eq 'Running|Succeeded'"
  start=$(date +%s)
  kubectl wait -n "$NS" --for=condition=complete "job/$job" --timeout=900s >/dev/null ||
    { kubectl logs -n "$NS" "job/$job" | tail -30; die "$job failed"; }
  secs=$(( $(date +%s) - start + 5 ))
  logs="$(kubectl logs -n "$NS" "job/$job")"
  echo "$logs" > "$DEMO_DIR/results/act1-$TARGET-$phase.log"

  # GPU numbers over the measurement window
  local util fb
  if prom_start; then
    util="$(prom "avg(avg_over_time(DCGM_FI_DEV_GPU_UTIL[${secs}s]))")"
    fb="$(prom "max(max_over_time(DCGM_FI_DEV_FB_USED[${secs}s]))")"
    prom_stop
  else util=n/a; fb=n/a; fi

  # perf_analyzer CSV: header row then one data row per client; latencies in microseconds
  echo "$logs" | awk -F, -v phase="$phase" -v n="$n" -v util="$util" -v fb="$fb" '
    /^=== client [0-9]+ csv/ {incsv=1; hdr=0; next}
    /^=== end/ {incsv=0; next}
    incsv && !hdr { for (i=1;i<=NF;i++) col[$i]=i; hdr=1; next }
    incsv && hdr && NF>1 {
      k++; ips+=$col["Inferences/Second"]; p50+=$col["p50 latency"]; p95+=$col["p95 latency"]
    }
    END {
      if (k==0) { print "no client results parsed" > "/dev/stderr"; exit 1 }
      printf "%s,%d,%d,%.1f,%.1f,%.2f,%.2f,%s,%s\n", phase, n, k, ips, ips/k, p50/k/1000, p95/k/1000, util, fb
    }' >> "$RESULTS"
  ok "phase $phase recorded: $(tail -1 "$RESULTS")"
}

report() {
  [[ -f "$RESULTS" ]] || die "no results yet: run 'make act1' first"
  title "Act 1 results ($TARGET): $(nvidia_product)"
  awk -F, '
    NR==1 {next}
    { ph[$1]=$0; split($0, r, ","); tot[$1]=r[4]; per[$1]=r[5]; p50[$1]=r[6]; p95[$1]=r[7]; ut[$1]=r[8]; fb[$1]=r[9]; srv[$1]=r[2] }
    END {
      printf "%-34s %14s %14s %10s\n", "", "A: 1 server", "B: " srv["B"] " servers", "B / A"
      row("Total throughput (img/s)", tot)
      row("Per-client throughput (img/s)", per)
      row("p50 latency per request (ms)", p50)
      row("p95 latency per request (ms)", p95)
      row("GPU utilization (avg %)", ut)
      row("GPU memory used (MiB)", fb)
    }
    function row(name, a,   r) {
      r = (a["A"]+0 > 0 && a["B"] != "n/a") ? sprintf("%.2fx", a["B"]/a["A"]) : "-"
      printf "%-34s %14s %14s %10s\n", name, a["A"], a["B"], r
    }' "$RESULTS"
  echo
  dim "raw: $RESULTS (perf_analyzer logs: results/act1-$TARGET-{A,B}.log)"
}

nvidia_product() {
  kubectl get nodes -o jsonpath='{.items[0].metadata.labels.nvidia\.com/gpu\.product}' 2>/dev/null | sed 's/-SHARED$//'
}

clean() {
  kubectl delete ns "$NS" --ignore-not-found --wait=true >/dev/null && ok "act1 namespace removed"
  "$DEMO_DIR/scripts/timeslicing.sh" off >/dev/null 2>&1 && ok "time-slicing off"
}

run() {
  helm status gpu-operator -n "$GPU_NS" >/dev/null 2>&1 || die "GPU Operator not installed: run 'make install' first"
  mkdir -p "$DEMO_DIR/results"
  echo "phase,servers,clients,total_img_s,per_client_img_s,p50_ms,p95_ms,gpu_util_pct,fb_used_mib" > "$RESULTS"

  title "Act 1: four clients, one GPU"
  say "Four applications each need image classification (ResNet-50). The simplest approach gives each one its own model server, and time-slicing lets all four share one GPU. Let's measure what that costs."
  kubectl apply -f "$A1/namespace.yaml" -f "$A1/model-config.yaml" >/dev/null

  title "Phase A: baseline, 1 client → 1 server"
  say "One Triton server, one copy of ResNet-50, batching OFF. One client sends a request, waits for the answer, then sends the next."
  "$DEMO_DIR/scripts/timeslicing.sh" off >/dev/null 2>&1 || true
  deploy_servers 1
  pause
  run_clients A 1

  title "Phase B: $ACT1_CLIENTS clients → $ACT1_CLIENTS servers on one time-sliced GPU"
  say "Turn on time-slicing (Lesson 5) so one GPU looks like $ACT1_CLIENTS. Then run $ACT1_CLIENTS servers, each with its OWN copy of the model, and $ACT1_CLIENTS clients, one per server."
  TIME_SLICING_REPLICAS="$ACT1_CLIENTS" "$DEMO_DIR/scripts/timeslicing.sh" on
  deploy_servers "$ACT1_CLIENTS"
  say "Predict before we measure: with $ACT1_CLIENTS servers, will total throughput be ${ACT1_CLIENTS}x phase A?"
  pause
  run_clients B "$ACT1_CLIENTS"

  report
  say "Look at the B / A column. Memory grows with every copy of the model. Total throughput does NOT grow ${ACT1_CLIENTS}x, because the GPU switches between ${ACT1_CLIENTS} contexts and each request is too small to fill it. Per-client throughput drops and latency rises. Act 2 (ai-demo-triton) serves these same ${ACT1_CLIENTS} clients from ONE server that batches their requests."
  dim "Grafana (make grafana) shows the same story over time. When done: make act1-clean"
}

case "${1:-run}" in
  run) run ;;
  report) report ;;
  clean) clean ;;
  *) die "usage: $0 run|report|clean" ;;
esac
