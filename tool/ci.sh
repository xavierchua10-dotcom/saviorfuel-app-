#!/usr/bin/env bash
# Runs a build step; if it fails, copies the useful lines into GitHub
# annotations so the errors can be read without downloading the log.
name="$1"; shift
log="$RUNNER_TEMP/$name.log"
"$@" > "$log" 2>&1
code=$?
cat "$log"
if [ "$code" -ne 0 ]; then
  msg=$(grep -E "error •|^lib/.*Error|^e:|^error|What went wrong|Exception|Error:|✗" -A3 "$log" | head -150)
  [ -z "$msg" ] && msg=$(tail -60 "$log")
  for i in 0 1 2 3 4 5 6 7 8; do
    part="${msg:$((i * 3500)):3500}"
    [ -z "$part" ] && break
    part="${part//'%'/%25}"; part="${part//$'\r'/}"; part="${part//$'\n'/%0A}"
    echo "::error title=$name $i::$part"
  done
fi
exit "$code"
