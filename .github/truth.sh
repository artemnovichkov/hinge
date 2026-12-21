#!/bin/bash
# Compares three witnesses of a fold: the active flag, the backlight and the picture.
# usage: truth.sh <udid> <hinge> <outdir> <rounds> <budget seconds>
U=$1 H=$2 OUT=$3 ROUNDS=$4 BUDGET=$5; mkdir -p "$OUT"
log() { echo "@ $(date +%T) $*"; }
state() { # good display; sets FLAG_OK LIGHT_OK ST TOOK
  local t=$SECONDS
  read -r FLAG_OK LIGHT_OK ST <<< "$(xcrun devicectl device info displays -d "$U" -q -j - 2>/dev/null | jq -r --arg good "$1" '
    [.result.displays[] | select(.type.integrated)] | sort_by(.name)
    | (map(select(.name == $good))[0]) as $g | (map(select(.name != $good))[0]) as $o
    | "\($g.active == true and $o.active != true) \($g.backlightState != "off" and $o.backlightState == "off") "
      + (map("\(.name)[active=\(if has("active") then .active else "none" end) light=\(.backlightState)]") | join(" "))')"
  TOOK=$((SECONDS - t)); [[ -n "$ST" ]] || ST="unreadable"
}
shots() {
  local d f
  for d in LCD LCD-1; do
    f="$OUT/$1-$d.png"
    xcrun simctl io "$U" screenshot --display="$d" "$f" >/dev/null 2>&1
    log "    shot $1 $d: $(stat -f %z "$f" 2>/dev/null || echo failed) bytes"
  done
}
[[ "$LAUNCH" != yes ]] || xcrun simctl launch "$U" com.apple.Preferences >/dev/null 2>&1
log "app launched first: $LAUNCH"
for ((r = 1; r <= ROUNDS; r++)); do
  log "round $r load$(uptime | sed 's/.*averages://')"
  for a in 180 0; do
    [[ $a == 0 ]] && good=LCD || good=LCD-1
    s=$SECONDS; "$H" -d "$U" -t 5 "$a" >/dev/null 2>&1; log "  set $a rc=$? took $((SECONDS - s))s"
    start=$SECONDS prev="" flag="" light="" reads=0
    late=0
    # Ends on a read that began after the limit: a single read can outlast it.
    while [[ $late -eq 0 ]]; do
      [[ $((SECONDS - start)) -lt 60 ]] || late=1
      state "$good"; now=$((SECONDS - start)) reads=$((reads + 1))
      [[ "$ST" == "$prev" ]] || log "    +${now}s (read ${TOOK}s) $ST"
      prev="$ST"
      [[ -n "$flag" || "$FLAG_OK" != true ]] || flag=$now
      [[ -n "$light" || "$LIGHT_OK" != true ]] || light=$now
      [[ -z "$flag" || -z "$light" ]] || break
      sleep 0.3
    done
    log "  RESULT angle=$a flag=${flag:-never} light=${light:-never} reads=$reads"
    if [[ -z "$flag" || -z "$light" || $r -eq 1 ]]; then shots "r$r-$a"; fi
    if [[ -z "$flag" && "$LAUNCH" != yes && -z "$opened" ]]; then
      opened=1
      log "  STUCK, opening an app"; xcrun simctl launch "$U" com.apple.Preferences 2>&1 | head -1
      for ((i = 0; i < 20; i++)); do state "$good"; [[ "$FLAG_OK" != true ]] || break; sleep 0.5; done
      log "    without folding again: $ST"
      if [[ "$FLAG_OK" != true ]]; then "$H" -d "$U" -t 5 "$a" >/dev/null 2>&1; for ((i = 0; i < 20; i++)); do state "$good"; [[ "$FLAG_OK" != true ]] || break; sleep 0.5; done; log "    after the same angle: $ST"; fi
    fi
  done
  [[ $SECONDS -lt $BUDGET ]] || break
done
