#!/usr/bin/env bash
# Container entrypoint for Scream P100 (Qwen4-35B-A3B on q4e).
# First start runs setup.sh in /data: clones Strata v0.2.9, downloads the model (~36 GB) and the
# picture projector, builds the picture encoder, and writes profile.json + profile-one.json.
# Later starts reuse everything in /data and go straight to the server.
set -euo pipefail

REPO=/app/Scream-P100
DATA=${DATA_DIR:-/data}
HOST=${HOST:-0.0.0.0}
PORT=${PORT:-8080}
MODEL=${SCREAM_MODEL:-qwen4_35b}
QUANT=${SCREAM_QUANT:-q4_k_xl}
PROFILE=${SCREAM_PROFILE:-profile.json}

mkdir -p "$DATA"

if [ "${SCREAM_SKIP_SETUP:-0}" != "1" ]; then
  if [ "$MODEL" != "qwen4_35b" ]; then
    echo "scream-p100: this image builds q4e for Qwen4-35B-A3B (SCREAM_MODEL=qwen4_35b); got '$MODEL'" >&2
    exit 1
  fi

  setup_args=(--model qwen4_35b --engine q4e --quant "$QUANT")
  [ "${SCREAM_NO_PICTURES:-0}" = "1" ] && setup_args+=(--no-pictures)
  [ -n "${SCREAM_GPU:-}" ] && setup_args+=(--gpu "$SCREAM_GPU")
  [ -n "${SCREAM_MODELS_DIR:-}" ] && setup_args+=(--models "$SCREAM_MODELS_DIR")

  echo "scream-p100: preparing $DATA (${setup_args[*]})"
  echo "scream-p100: the first run downloads about 37 GB into $DATA; later starts skip finished steps"
  bash "$REPO/setup.sh" "$DATA" "${setup_args[@]}"
fi

CFG="$DATA/$PROFILE"
if [ ! -f "$CFG" ]; then
  if [ -f "$DATA/profile.json" ]; then
    echo "scream-p100: $CFG not found, using $DATA/profile.json" >&2
    CFG="$DATA/profile.json"
  else
    echo "scream-p100: no run config in $DATA (looked for $PROFILE and profile.json); run setup.sh first" >&2
    exit 1
  fi
fi

# run.sh would otherwise try numactl --interleave=all on a two-node host; skip it if the container's
# seccomp policy blocks the NUMA syscalls (the engine still does its own per-card NUMA placement).
if command -v numactl >/dev/null 2>&1 && ! numactl --interleave=all true >/dev/null 2>&1; then
  export SCREAM_NUMA=0
fi

echo "scream-p100: starting OpenAI-compatible API on http://$HOST:$PORT/v1 with $CFG"
cd "$REPO"
# shellcheck disable=SC2086
exec bash "$REPO/run.sh" "$DATA" --host "$HOST" --port "$PORT" --config "$CFG" ${SCREAM_RUN_ARGS:-}
