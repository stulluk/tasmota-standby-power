#!/usr/bin/env bash
set -euo pipefail

IP="${1:-192.168.1.241}"
DURATION=180  # 3 minutes
INTERVAL=1

# Control POW
pow_control() {
  local action=$1
  case "$action" in
    "on")
      curl -sS --max-time 3 "http://$IP/cm?cmnd=Power%201" >/dev/null
      sleep 2
      ;;
    "off")
      curl -sS --max-time 3 "http://$IP/cm?cmnd=Power%200" >/dev/null
      sleep 2
      ;;
  esac
}

# Test function
run_test() {
  local test_name=$1
  local output_file=$2
  
  echo "Starting $test_name test (${DURATION}s)..."
  
  > "$output_file"  # Clear file
  start_ts=$(date +%s)
  
  while :; do
    now=$(date +%s)
    elapsed=$(( now - start_ts ))
    (( elapsed >= DURATION )) && break
    
    json=$(curl -sS --max-time 3 "http://$IP/cm?cmnd=Status%208" 2>/dev/null || echo "")
    if [[ -z "$json" ]]; then
      sleep "$INTERVAL"
      continue
    fi
    
    V=$(echo "$json" | jq -r '.StatusSNS.ENERGY.Voltage // 0')
    I=$(echo "$json" | jq -r '.StatusSNS.ENERGY.Current // 0')
    PF=$(echo "$json" | jq -r '.StatusSNS.ENERGY.Factor // 0')
    Pdisp=$(echo "$json" | jq -r '.StatusSNS.ENERGY.Power // 0')
    
    Pfloat=$(awk -v v="$V" -v i="$I" -v pf="$PF" 'BEGIN{printf "%.6f", v*i*pf}')
    
    echo "$elapsed,$V,$I,$PF,$Pdisp,$Pfloat" >> "$output_file"
    
    sleep "$INTERVAL"
  done
  
  echo "Finished $test_name test"
}

# Test 1: No Load (OFF)
echo "=========================================="
echo "Test 1: No Load (Output OFF)"
echo "=========================================="
pow_control off
sleep 3
run_test "No Load" "test_no_load.csv"

# Test 2: With Load (ON)
echo ""
echo "=========================================="
echo "Test 2: With Load (Output ON)"
echo "=========================================="
pow_control on
sleep 3
run_test "With Load" "test_with_load.csv"

# Analyze results
echo ""
echo "=========================================="
echo "Analysis Results"
echo "=========================================="

# No Load Analysis
echo ""
echo "NO LOAD (Output OFF):"
echo "---------------------"
total_no=$(tail -n +1 test_no_load.csv 2>/dev/null | wc -l || echo "0")
zeros_no=$(awk -F, '$6==0.0 || $6<0.001 {count++} END {print count+0}' test_no_load.csv 2>/dev/null || echo "0")
spikes_no=$(awk -F, '$6>=1.0 {count++} END {print count+0}' test_no_load.csv 2>/dev/null || echo "0")

echo "Total samples: $total_no"
echo "Zero readings (<0.001W): $zeros_no ($(awk -v z="$zeros_no" -v t="$total_no" 'BEGIN{printf "%.1f", (t>0? z*100/t : 0)}')%)"
echo "Spikes (>=1.0W): $spikes_no ($(awk -v s="$spikes_no" -v t="$total_no" 'BEGIN{printf "%.1f", (t>0? s*100/t : 0)}')%)"
echo "Total false readings: $((zeros_no + spikes_no)) ($(awk -v f=$((zeros_no + spikes_no)) -v t="$total_no" 'BEGIN{printf "%.1f", (t>0? f*100/t : 0)}')%)"

# With Load Analysis
echo ""
echo "WITH LOAD (Output ON):"
echo "----------------------"
total_load=$(tail -n +1 test_with_load.csv 2>/dev/null | wc -l || echo "0")
zeros_load=$(awk -F, '$6==0.0 || $6<0.001 {count++} END {print count+0}' test_with_load.csv 2>/dev/null || echo "0")
spikes_load=$(awk -F, '$6>=1.0 && ($6>=2.0 || $4<0.5) {count++} END {print count+0}' test_with_load.csv 2>/dev/null || echo "0")

# Average power calculation
avg_power=$(awk -F, '{sum+=$6; count++} END {if(count>0) printf "%.3f", sum/count; else print "0.000"}' test_with_load.csv 2>/dev/null || echo "0.000")

echo "Total samples: $total_load"
echo "Zero readings (<0.001W): $zeros_load ($(awk -v z="$zeros_load" -v t="$total_load" 'BEGIN{printf "%.1f", (t>0? z*100/t : 0)}')%)"
echo "Spikes (>=1.0W with low PF): $spikes_load ($(awk -v s="$spikes_load" -v t="$total_load" 'BEGIN{printf "%.1f", (t>0? s*100/t : 0)}')%)"
echo "Average power: ${avg_power}W"
echo "Total false readings: $((zeros_load + spikes_load)) ($(awk -v f=$((zeros_load + spikes_load)) -v t="$total_load" 'BEGIN{printf "%.1f", (t>0? f*100/t : 0)}')%)"

echo ""
echo "=========================================="

