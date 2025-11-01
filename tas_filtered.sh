#!/usr/bin/env bash
set -euo pipefail

# ---------------------------
# Tasmota Standby Integral Logger (with Spike Filtering)
# ---------------------------
# Defaults:
IP="${1:-192.168.1.241}"   # Tasmota IP
DURATION="${2:-300}"       # Total duration (sec)   [default 300 = 5 min]
INTERVAL="${3:-1}"         # Sampling interval (sec) [default 1 sec]
OUTFILE="${4:-tasmota_int.csv}"  # Output CSV
METHOD="${5:-trapezoid}"   # "rect" or "trapezoid" (default trapezoid)
FILTER="${6:-median}"      # "none", "median", or "pf" (default median)
STABILIZE="${7:-60}"       # Stabilization period in seconds (default 60)

# ---------------------------
# Helpers
# ---------------------------
die() { echo "Error: $*" >&2; exit 1; }

check_dep() {
  command -v "$1" >/dev/null 2>&1 || die "'$1' is not installed. Install: sudo apt-get install $1"
}

is_int() { [[ "$1" =~ ^[0-9]+$ ]]; }
is_num() { [[ "$1" =~ ^-?[0-9]+([.][0-9]+)?$ ]]; }

# ---------------------------
# Checks
# ---------------------------
check_dep curl
check_dep jq

# Simple IP format check
if ! [[ "$IP" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
  die "IP address appears invalid: $IP"
fi

is_int "$DURATION" || die "Duration (sec) must be integer: $DURATION"
is_int "$INTERVAL" || die "Interval (sec) must be integer: $INTERVAL"
(( DURATION >= INTERVAL )) || die "Duration cannot be less than interval"
[[ "$METHOD" == "rect" || "$METHOD" == "trapezoid" ]] || die "Method must be 'rect' or 'trapezoid'"
[[ "$FILTER" == "none" || "$FILTER" == "median" || "$FILTER" == "pf" ]] || die "Filter must be 'none', 'median', or 'pf'"
is_int "$STABILIZE" || die "Stabilization period must be integer: $STABILIZE"

# Device access test
echo "Testing device access: http://$IP ..."
if ! curl -sS --max-time 3 "http://$IP/cm?cmnd=Status%200" >/dev/null; then
  die "Cannot access device (IP: $IP). Is power on / network accessible?"
fi

# Configure Tasmota display resolutions + initial Status 8
echo "Configuring Tasmota (PowerRes/VoltageRes/CurrentRes/EnergyRes + Status 8)..."
# Send in single request via Backlog
CFG=$(curl -sS --max-time 5 "http://$IP/cm?cmnd=Backlog%20PowerRes%202;VoltageRes%201;CurrentRes%203;EnergyRes%204;Status%208") || die "Configuration commands could not be sent"
# Basic validation: did JSON come back?
echo "$CFG" | jq . >/dev/null 2>&1 || die "Device did not return expected JSON (Backlog/Status 8)."

# Output file header
echo "iso_time,elapsed_s,voltage_V,current_A,pf,power_display_W,p_float_W,filtered_W,avg_W,cum_Wh" > "$OUTFILE"

start_ts=$(date +%s)

# Integral variables
cum_watt_seconds="0.0"
prev_ts=""
prev_p=""

# Filtering variables
power_buffer=()
buffer_size=5
buffer_idx=0

# Calculate median from array
get_median() {
  local sorted=$(printf '%s\n' "$@" | sort -n)
  local count=$(echo "$sorted" | wc -l)
  local mid=$((count / 2))
  if (( count % 2 == 0 )); then
    echo "$sorted" | sed -n "${mid}p"
  else
    local val1=$(echo "$sorted" | sed -n "${mid}p")
    local val2=$(echo "$sorted" | sed -n "$((mid+1))p")
    awk -v v1="$val1" -v v2="$val2" 'BEGIN{printf "%.6f", (v1+v2)/2.0}'
  fi
}

# Filter power reading
filter_power() {
  local power=$1
  local pf=$2
  
  case "$FILTER" in
    "none")
      echo "$power"
      ;;
    "median")
      # Add to buffer
      power_buffer[$buffer_idx]="$power"
      buffer_idx=$(( (buffer_idx + 1) % buffer_size ))
      
      # If buffer not full, return original
      if (( ${#power_buffer[@]} < buffer_size )); then
        echo "$power"
      else
        get_median "${power_buffer[@]}"
      fi
      ;;
    "pf")
      # Filter by power factor - real loads typically have PF > 0.5
      if (( $(awk -v pf="$pf" 'BEGIN{print (pf > 0.5) ? 1 : 0}') )); then
        echo "$power"
      else
        echo "0.0"
      fi
      ;;
    *)
      echo "$power"
      ;;
  esac
}

# Catch SIGINT/SIGTERM: write summary
finalize() {
  echo -e "\n\n---------------------------------------------"
  if [[ -s "$OUTFILE" ]]; then
    last=$(tail -n 1 "$OUTFILE")
    final_elapsed=$(echo "$last" | awk -F, '{print $2}')
    final_avg=$(echo "$last"     | awk -F, '{print $(NF-1)}')
    final_wh=$(echo "$last"      | awk -F, '{print $(NF)}')
    echo "Measurement finished: $OUTFILE"
    echo "Actual measurement duration (s): $final_elapsed"
    echo "Cumulative Energy (Wh):   $final_wh"
    echo "Average Power (W):        $final_avg"
    echo "Filter mode: $FILTER"
    echo "Stabilization period: ${STABILIZE}s"
  else
    echo "No rows were written."
  fi
  echo "---------------------------------------------"
}
trap finalize INT TERM

echo "Tasmota POW integral measurement: IP=$IP, duration=${DURATION}s, interval=${INTERVAL}s, method=$METHOD, filter=$FILTER"

# Measurement loop
while :; do
  now=$(date +%s)
  elapsed=$(( now - start_ts ))
  (( elapsed > DURATION )) && break

  # Status 8 (ENERGY)
  json=$(curl -sS --max-time 3 "http://$IP/cm?cmnd=Status%208") || { sleep "$INTERVAL"; continue; }

  iso_time=$(echo "$json" | jq -r '.StatusSNS.Time // empty')
  V=$(echo       "$json" | jq -r '.StatusSNS.ENERGY.Voltage // empty')
  I=$(echo       "$json" | jq -r '.StatusSNS.ENERGY.Current // empty')
  PF=$(echo      "$json" | jq -r '.StatusSNS.ENERGY.Factor  // empty')
  Pdisp=$(echo   "$json" | jq -r '.StatusSNS.ENERGY.Power   // empty')  # for display

  # Health checks
  if [[ -z "$iso_time" || "$iso_time" == "null" ]]; then sleep "$INTERVAL"; continue; fi
  for n in V I PF Pdisp; do
    val="${!n}"
    [[ -z "$val" || "$val" == "null" ]] && { sleep "$INTERVAL"; continue 2; }
    is_num "$val" || { sleep "$INTERVAL"; continue 2; }
  done

  # P_float = V * I * PF
  Pfloat=$(awk -v v="$V" -v i="$I" -v pf="$PF" 'BEGIN{printf "%.6f", v*i*pf}')
  
  # Apply filtering (skip during stabilization period)
  Pfiltered="$Pfloat"
  if (( elapsed >= STABILIZE )); then
    Pfiltered=$(filter_power "$Pfloat" "$PF")
  else
    # During stabilization, don't integrate
    Pfiltered="0.0"
  fi

  # dt and integral (only if past stabilization and filtered power is valid)
  if [[ -z "$prev_ts" ]]; then
    prev_ts="$now"
    prev_p="$Pfiltered"
  else
    dt=$(( now - prev_ts ))
    if (( dt > 0 && elapsed >= STABILIZE )); then
      if [[ "$METHOD" == "rect" ]]; then
        add=$(awk -v p="$Pfiltered" -v t="$dt" 'BEGIN{printf "%.8f", p*t}')
      else
        add=$(awk -v p1="$prev_p" -v p2="$Pfiltered" -v t="$dt" 'BEGIN{printf "%.8f", ((p1+p2)/2.0)*t}')
      fi
      cum_watt_seconds=$(awk -v a="$cum_watt_seconds" -v b="$add" 'BEGIN{printf "%.8f", a+b}')
    fi
    prev_ts="$now"
    prev_p="$Pfiltered"
  fi

  # Average W and cumulative Wh
  # Only count elapsed time after stabilization
  effective_elapsed=$(( elapsed > STABILIZE ? elapsed - STABILIZE : 0 ))
  avgW=$(awk -v ws="$cum_watt_seconds" -v el="$effective_elapsed" 'BEGIN{printf "%.6f", (el>0? ws/el : 0)}')
  cumWh=$(awk -v ws="$cum_watt_seconds" 'BEGIN{printf "%.6f", ws/3600.0}')

  # CSV
  echo "$iso_time,$elapsed,$V,$I,$PF,$Pdisp,$Pfloat,$Pfiltered,$avgW,$cumWh" >> "$OUTFILE"

  # Live output in terminal
  printf "%-19s  t:%4ds  V:%6.1f  I:%7.3f  PF:%4.2f  P:%7.3fW  Pfilt:%7.3fW  Avg:%7.3fW  cum:%0.5fWh\r" \
       "$iso_time" "$elapsed" "$V" "$I" "$PF" "$Pfloat" "$Pfiltered" "$avgW" "$cumWh"

  sleep "$INTERVAL"
done

# Normal finish
finalize

