#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# ADR-064. Run from an idle Apple Silicon Mac on AC power. Uses only installed models.
set -euo pipefail
cd "$(dirname "$0")/../src-tauri"
id=mmarco-mMiniLMv2-L12-H384-v1
bin=${CARGO_TARGET_DIR:-target}/release/examples

case "${1:-}" in
  timing)
    cargo build --locked --release --features bench-metal --example rerank_bench
    for pairs in 5 30; do
      for batch in 1 "$pairs"; do
        for device in cpu metal; do
          args=("$id" --pairs "$pairs" --tokens 512 --trial "$device:$batch")
          # One process per case. Loading the CPU reference would inflate peak RSS.
          /usr/bin/time -l "$bin/rerank_bench" "${args[@]}"
          "$bin/rerank_bench" "${args[@]}" --check
        done
      done
    done
    ;;
  eval)
    trial=${2:?supply the device and batch size, e.g. metal:8}
    cargo build --locked --release --features bench-metal --example eval
    tmp=$(mktemp -d)
    trap 'rm -f "$tmp/reference.json"; rmdir "$tmp"' EXIT
    check_set() {
      local lang=$1
      shift
      echo "== $lang $trial =="
      "$bin/eval" "$@" --rerank "$id:5:512" --trial "$trial" --baseline "../evals/baselines/$lang.json"
      # main has only the top-5 baseline. Compare top 30 with the app's CPU scorer at top 30.
      "$bin/eval" "$@" --rerank "$id:30:512" --save "$tmp/reference.json"
      "$bin/eval" "$@" --rerank "$id:30:512" --trial "$trial" --baseline "$tmp/reference.json" --during-generation
    }
    check_set en
    check_set ko --model multilingual-e5-small ../evals/ko/queries.jsonl ../evals/ko/corpus ../evals/corpus
    for lang in ja zh; do
      check_set "$lang" --model multilingual-e5-small "../evals/$lang/queries.jsonl" ../evals/ja/corpus ../evals/zh/corpus
    done
    ;;
  *)
    echo "usage: bash scripts/bench-rerank.sh timing | eval <cpu:1|metal:8>" >&2
    exit 2
    ;;
esac
