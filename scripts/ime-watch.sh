#!/usr/bin/env bash
pid=""
while sleep 0.2; do
  state=$(fcitx5-remote 2>/dev/null)
  if [ "$state" = "2" ] && [ -z "$pid" ]; then
    python3 ~/scripts/ime-overlay.py &
    pid=$!
  elif [ "$state" != "2" ] && [ -n "$pid" ]; then
    kill "$pid" 2>/dev/null
    pid=""
  fi
done
