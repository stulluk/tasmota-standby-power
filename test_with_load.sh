#!/usr/bin/env bash
set -euo pipefail

IP="${1:-192.168.1.241}"
DURATION=180  # 3 minutes
INTERVAL=1

# Control POW - turn ON
pow_control() {
  curl -sS --max-time 3 "http://$IP/cm?cmnd=Power%201" >/dev/null
  sleep 2
}

# Test function
run_test() {
  local output_file=$1
  
  echo "Starting With Load test (${DURATION}s)..."
  echo "Output is ON, measuring..."
  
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
  
  echo "Finished With Load test"
}

# Ensure output is ON
pow_control
sleep 3

# Run test
run_test "test_with_load_higher.csv"

# Analyze results
echo ""
echo "=========================================="
echo "WITH LOAD (Higher Load) - Analysis"
echo "=========================================="

total=$(tail -n +1 test_with_load_higher.csv 2>/dev/null | wc -l || echo "0")
zeros=$(awk -F, '$6==0.0 || $6<0.001 {count++} END {print count+0}' test_with_load_higher.csv 2>/dev/null || echo "0")
spikes_low_pf=$(awk -F, '$6>=1.0 && $4<0.5 {count++} END {print count+0}' test_with_load_higher.csv 2>/dev/null || echo "0")
spikes_normal=$(awk -F, '$6>=1.0 && $4>=0.5 {count++} END {print count+0}' test_with_load_higher.csv 2>/dev/null || echo "0")
mid_range=$(awk -F, '$6>=0.5 && $6<1.0 {count++} END {print count+0}' test_with_load_higher.csv 2>/dev/null || echo "0")
avg_power=$(awk -F, '{sum+=$6; count++} END {if(count>0) printf "%.3f", sum/count; else print "0.000"}' test_with_load_higher.csv 2>/dev/null || echo "0.000")
min_power=$(awk -F, 'NR>0 && $6>0 {if(min==0 || $6<min) min=$6} END {printf "%.3f", min+0}' test_with_load_higher.csv 2>/dev/null || echo "0.000")
max_power=$(awk -F, 'NR>0 {if($6>max) max=$6} END {printf "%.3f", max+0}' test_with_load_higher.csv 2>/dev/null || echo "0.000")

echo "Total samples: $total"
echo ""
echo "Power distribution:"
echo "  Zero (<0.001W):        $zeros ($(awk -v z="$zeros" -v t="$total" 'BEGIN{printf "%.1f", (t>0? z*100/t : 0)}')%)"
echo "  Mid range (0.5-1.0W): $mid_range ($(awk -v m="$mid_range" -v t="$total" 'BEGIN{printf "%.1f", (t>0? m*100/t : 0)}')%)"
echo "  Spikes >=1.0W (PF<0.5): $spikes_low_pf ($(awk -v s="$spikes_low_pf" -v t="$total" 'BEGIN{printf "%.1f", (t>0? s*100/t : 0)}')%)"
echo "  Spikes >=1.0W (PF>=0.5): $spikes_normal ($(awk -v s="$spikes_normal" -v t="$total" 'BEGIN{printf "%.1f", (t>0? s*100/t : 0)}')%)"
echo ""
echo "Power statistics:"
echo "  Minimum: ${min_power}W"
echo "  Maximum: ${max_power}W"
echo "  Average: ${avg_power}W"
echo ""
echo "False readings:"
false_total=$((zeros + spikes_low_pf))
false_pct=$(awk -v f="$false_total" -v t="$total" 'BEGIN{printf "%.1f", (t>0? f*100/t : 0)}')
echo "  Total false: $false_total ($false_pct%)"
echo "  - False zeros: $zeros ($(awk -v z="$zeros" -v t="$total" 'BEGIN{printf "%.1f", (t>0? z*100/t : 0)}')%)"
echo "  - False spikes (PF<0.5): $spikes_low_pf ($(awk -v s="$spikes_low_pf" -v t="$total" 'BEGIN{printf "%.1f", (t>0? s*100/t : 0)}')%)"

echo ""
echo "=========================================="

