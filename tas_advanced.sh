#!/usr/bin/env bash
set -euo pipefail

# ---------------------------
# Tasmota Standby Integral Logger (Advanced Filtering)
# ---------------------------
# Defaults:
IP="${1:-192.168.1.241}"   # Tasmota IP
DURATION="${2:-300}"       # Total duration (sec)   [default 300 = 5 min]
INTERVAL="${3:-1}"         # Sampling interval (sec) [default 1 sec]
OUTFILE="${4:-tasmota_int.csv}"  # Output CSV
METHOD="${5:-trapezoid}"   # "rect" or "trapezoid" (default trapezoid)
FILTER="${6:-advanced}"    # "none", "median", "pf", "advanced", "percentile" (default advanced)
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
[[ "$FILTER" == "none" || "$FILTER" == "median" || "$FILTER" == "pf" || "$FILTER" == "advanced" || "$FILTER" == "percentile" ]] || \
  die "Filter must be 'none', 'median', 'pf', 'advanced', or 'percentile'"
is_int "$STABILIZE" || die "Stabilization period must be integer: $STABILIZE"

# Device access test
echo "Testing device access: http://$IP ..."
if ! curl -sS --max-time 3 "http://$IP/cm?cmnd=Status%200" >/dev/null; then
  die "Cannot access device (IP: $IP). Is power on / network accessible?"
fi

# Configure Tasmota display resolutions + initial Status 8
echo "Configuring Tasmota (PowerRes/VoltageRes/CurrentRes/EnergyRes + Status 8)..."
CFG=$(curl -sS --max-time 5 "http://$IP/cm?cmnd=Backlog%20PowerRes%202;VoltageRes%201;CurrentRes%203;EnergyRes%204;Status%208") || die "Configuration commands could not be sent"
echo "$CFG" | jq . >/dev/null 2>&1 || die "Device did not return expected JSON (Backlog/Status 8)."

# Output file header
echo "iso_time,elapsed_s,voltage_V,current_A,pf,power_display_W,p_float_W,filtered_W,outlier_flag,avg_W,cum_Wh" > "$OUTFILE"

start_ts=$(date +%s)

# Integral variables
cum_watt_seconds="0.0"
prev_ts=""
prev_p=""

# Advanced filtering variables
power_buffer=()
buffer_size=10
buffer_idx=0
power_history=()

# Calculate median from array
get_median() {
  local arr=("$@")
  local sorted=$(printf '%s\n' "${arr[@]}" | sort -n)
  local count=$(echo "$sorted" | wc -l)
  local mid=$((count / 2))
  if (( count % 2 == 0 )); then
    local val1=$(echo "$sorted" | sed -n "${mid}p")
    local val2=$(echo "$sorted" | sed -n "$((mid+1))p")
    awk -v v1="$val1" -v v2="$val2" 'BEGIN{printf "%.6f", (v1+v2)/2.0}'
  else
    echo "$sorted" | sed -n "$((mid+1))p"
  fi
}

# Calculate percentile
get_percentile() {
  local percentile=$1
  shift
  local arr=("$@")
  local sorted=$(printf '%s\n' "${arr[@]}" | sort -n)
  local count=$(echo "$sorted" | wc -l)
  local idx=$(awk -v count="$count" -v p="$percentile" 'BEGIN{printf "%d", (count * p / 100) + 0.5}')
  (( idx < 1 )) && idx=1
  (( idx > count )) && idx=$count
  echo "$sorted" | sed -n "${idx}p"
}

# Calculate standard deviation
get_stddev() {
  local arr=("$@")
  local count=${#arr[@]}
  (( count == 0 )) && { echo "0.0"; return; }
  
  # Calculate mean
  local sum=0
  for val in "${arr[@]}"; do
    sum=$(awk -v s="$sum" -v v="$val" 'BEGIN{printf "%.8f", s+v}')
  done
  local mean=$(awk -v s="$sum" -v c="$count" 'BEGIN{printf "%.8f", s/c}')
  
  # Calculate variance
  local variance=0
  for val in "${arr[@]}"; do
    local diff=$(awk -v v="$val" -v m="$mean" 'BEGIN{printf "%.8f", (v-m)*(v-m)}')
    variance=$(awk -v v="$variance" -v d="$diff" 'BEGIN{printf "%.8f", v+d}')
  done
  variance=$(awk -v v="$variance" -v c="$count" 'BEGIN{printf "%.8f", v/c}')
  
  # Calculate stddev
  awk -v v="$variance" 'BEGIN{printf "%.8f", sqrt(v)}'
}

# Advanced filter with outlier detection
filter_advanced() {
  local power=$1
  local pf=$2
  
  # Add to buffer
  power_buffer[$buffer_idx]="$power"
  buffer_idx=$(( (buffer_idx + 1) % buffer_size ))
  
  # Keep history for statistics
  power_history+=("$power")
  (( ${#power_history[@]} > 100 )) && power_history=("${power_history[@]:1}")
  
  # Not enough data yet
  if (( ${#power_buffer[@]} < buffer_size || ${#power_history[@]} < 20 )); then
    echo "$power"
    return
  fi
  
  # Calculate median and statistics
  local median=$(get_median "${power_buffer[@]}")
  local stddev=$(get_stddev "${power_buffer[@]}")
  local mean=$(awk 'BEGIN{s=0; c=0} {s+=$1; c++} END{if(c>0) printf "%.6f", s/c}' <<< "$(printf '%s\n' "${power_buffer[@]}")")
  
  # Outlier detection: if reading is > 3 stddev from mean or > 5W (likely spike)
  local diff_from_mean=$(awk -v p="$power" -v m="$mean" 'BEGIN{printf "%.6f", (p>m ? p-m : m-p)}')
  local is_outlier=0
  
  if (( $(awk -v diff="$diff_from_mean" -v sd="$stddev" 'BEGIN{print (diff > sd * 3) ? 1 : 0}') )) || \
     (( $(awk -v p="$power" 'BEGIN{print (p > 5.0) ? 1 : 0}') )); then
    is_outlier=1
  fi
  
  # If outlier, use median instead
  if (( is_outlier )); then
    echo "$median"
  else
    echo "$power"
  fi
}

# Percentile-based filter
filter_percentile() {
  local power=$1
  
  # Add to history
  power_history+=("$power")
  (( ${#power_history[@]} > 100 )) && power_history=("${power_history[@]:1}")
  
  if (( ${#power_history[@]} < 20 )); then
    echo "$power"
    return
  fi
  
  # Use 25th percentile (more robust than median for noisy data)
  get_percentile 25 "${power_history[@]}"
}

# Filter power reading
filter_power() {
  local power=$1
  local pf=$2
  local outlier_flag=0
  local filtered_power="$power"
  
  case "$FILTER" in
    "none")
      filtered_power="$power"
      ;;
    "median")
      power_buffer[$buffer_idx]="$power"
      buffer_idx=$(( (buffer_idx + 1) % buffer_size ))
      if (( ${#power_buffer[@]} >= buffer_size )); then
        filtered_power=$(get_median "${power_buffer[@]}")
      fi
      ;;
    "pf")
      if (( $(awk -v pf="$pf" 'BEGIN{print (pf > 0.5) ? 1 : 0}') )); then
        filtered_power="$power"
      else
        filtered_power="0.0"
      fi
      ;;
    "advanced")
      filtered_power=$(filter_advanced "$power" "$pf")
      # Check if outlier (different from original by > 1W or if using median)
      local diff=$(awk -v p="$power" -v f="$filtered_power" 'BEGIN{d=(p>f?p-f:f-p); print (d>1.0) ? 1 : 0}')
      if (( diff == 1 )); then
        outlier_flag=1
      fi
      ;;
    "percentile")
      filtered_power=$(filter_percentile "$power")
      ;;
    *)
      filtered_power="$power"
      ;;
  esac
  
  echo "$filtered_power|$outlier_flag"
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
  [[ -f /tmp/filter_outlier_flag_$$ ]] && rm -f /tmp/filter_outlier_flag_$$
}
trap finalize INT TERM

echo "Tasmota POW integral measurement: IP=$IP, duration=${DURATION}s, interval=${INTERVAL}s, method=$METHOD, filter=$FILTER, stabilize=${STABILIZE}s"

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
  Pdisp=$(echo   "$json" | jq -r '.StatusSNS.ENERGY.Power   // empty')

  # Health checks
  if [[ -z "$iso_time" || "$iso_time" == "null" ]]; then sleep "$INTERVAL"; continue; fi
  for n in V I PF Pdisp; do
    val="${!n}"
    [[ -z "$val" || "$val" == "null" ]] && { sleep "$INTERVAL"; continue 2; }
    is_num "$val" || { sleep "$INTERVAL"; continue 2; }
  done

  # P_float = V * I * PF
  Pfloat=$(awk -v v="$V" -v i="$I" -v pf="$PF" 'BEGIN{printf "%.6f", v*i*pf}')
  
  # Apply filtering
  Pfiltered="$Pfloat"
  outlier_flag=0
  
  if (( elapsed >= STABILIZE )); then
    result=$(filter_power "$Pfloat" "$PF")
    Pfiltered=$(echo "$result" | cut -d'|' -f1)
    outlier_flag=$(echo "$result" | cut -d'|' -f2)
  else
    Pfiltered="0.0"
  fi

  # dt and integral (only if past stabilization)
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
  effective_elapsed=$(( elapsed > STABILIZE ? elapsed - STABILIZE : 0 ))
  avgW=$(awk -v ws="$cum_watt_seconds" -v el="$effective_elapsed" 'BEGIN{printf "%.6f", (el>0? ws/el : 0)}')
  cumWh=$(awk -v ws="$cum_watt_seconds" 'BEGIN{printf "%.6f", ws/3600.0}')

  # CSV
  echo "$iso_time,$elapsed,$V,$I,$PF,$Pdisp,$Pfloat,$Pfiltered,$outlier_flag,$avgW,$cumWh" >> "$OUTFILE"

  # Live output in terminal
  local outlier_mark=""
  (( outlier_flag == 1 )) && outlier_mark="[OUTLIER]"
  printf "%-19s  t:%4ds  P:%7.3fW  Pfilt:%7.3fW  Avg:%7.3fW  %s\r" \
       "$iso_time" "$elapsed" "$Pfloat" "$Pfiltered" "$avgW" "$outlier_mark"

  sleep "$INTERVAL"
done

# Normal finish
finalize


