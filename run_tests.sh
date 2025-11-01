#!/usr/bin/env bash
# Automated test script for no-load and small-load scenarios

set -euo pipefail

IP="${1:-192.168.1.241}"
TEST_DURATION="${2:-300}"  # 5 minutes default
INTERVAL="${3:-1}"
TEST_DIR="${4:-test_results_$(date +%Y%m%d_%H%M%S)}"

mkdir -p "$TEST_DIR"

echo "=========================================="
echo "Tasmota POW Automated Test Suite"
echo "=========================================="
echo "IP: $IP"
echo "Duration: ${TEST_DURATION}s"
echo "Output directory: $TEST_DIR"
echo ""

# Helper function to control POW
pow_control() {
  local action=$1
  case "$action" in
    "on")
      curl -sS --max-time 3 "http://$IP/cm?cmnd=Power%201" >/dev/null
      sleep 2  # Wait for relay to settle
      ;;
    "off")
      curl -sS --max-time 3 "http://$IP/cm?cmnd=Power%200" >/dev/null
      sleep 2  # Wait for relay to settle
      ;;
  esac
}

# Test 1: No Load (output OFF) - Original script
echo "Test 1: No Load (output OFF) - Original script"
echo "----------------------------------------"
pow_control off
sleep 3
echo "Running test... (${TEST_DURATION}s)"
timeout $((TEST_DURATION + 10)) ./tas.sh "$IP" "$TEST_DURATION" "$INTERVAL" "$TEST_DIR/no_load_original.csv" || true
echo ""

# Test 2: No Load (output OFF) - Advanced filtering
echo "Test 2: No Load (output OFF) - Advanced filtering"
echo "----------------------------------------"
pow_control off
sleep 3
echo "Running test... (${TEST_DURATION}s)"
timeout $((TEST_DURATION + 10)) ./tas_advanced.sh "$IP" "$TEST_DURATION" "$INTERVAL" "$TEST_DIR/no_load_advanced.csv" trapezoid advanced 60 || true
echo ""

# Test 3: No Load (output OFF) - Percentile filtering
echo "Test 3: No Load (output OFF) - Percentile filtering"
echo "----------------------------------------"
pow_control off
sleep 3
echo "Running test... (${TEST_DURATION}s)"
timeout $((TEST_DURATION + 10)) ./tas_advanced.sh "$IP" "$TEST_DURATION" "$INTERVAL" "$TEST_DIR/no_load_percentile.csv" trapezoid percentile 60 || true
echo ""

# Test 4: Small Load (output ON) - Original script
echo "Test 4: Small Load (output ON) - Original script"
echo "----------------------------------------"
pow_control on
sleep 3
echo "Running test... (${TEST_DURATION}s)"
timeout $((TEST_DURATION + 10)) ./tas.sh "$IP" "$TEST_DURATION" "$INTERVAL" "$TEST_DIR/load_original.csv" || true
echo ""

# Test 5: Small Load (output ON) - Advanced filtering
echo "Test 5: Small Load (output ON) - Advanced filtering"
echo "----------------------------------------"
pow_control on
sleep 3
echo "Running test... (${TEST_DURATION}s)"
timeout $((TEST_DURATION + 10)) ./tas_advanced.sh "$IP" "$TEST_DURATION" "$INTERVAL" "$TEST_DIR/load_advanced.csv" trapezoid advanced 60 || true
echo ""

# Test 6: Small Load (output ON) - Percentile filtering
echo "Test 6: Small Load (output ON) - Percentile filtering"
echo "----------------------------------------"
pow_control on
sleep 3
echo "Running test... (${TEST_DURATION}s)"
timeout $((TEST_DURATION + 10)) ./tas_advanced.sh "$IP" "$TEST_DURATION" "$INTERVAL" "$TEST_DIR/load_percentile.csv" trapezoid percentile 60 || true
echo ""

# Generate summary report
echo "=========================================="
echo "Test Summary"
echo "=========================================="
cat > "$TEST_DIR/summary.txt" <<EOF
Test Configuration:
- IP: $IP
- Duration: ${TEST_DURATION}s
- Interval: ${INTERVAL}s
- Date: $(date)

Results:
EOF

for csv in "$TEST_DIR"/*.csv; do
  if [[ -f "$csv" ]]; then
    basename=$(basename "$csv" .csv)
    last_line=$(tail -n 1 "$csv" 2>/dev/null || echo "")
    if [[ -n "$last_line" ]]; then
      avg=$(echo "$last_line" | awk -F, '{print $(NF-1)}')
      wh=$(echo "$last_line" | awk -F, '{print $NF}')
      total_samples=$(tail -n +2 "$csv" 2>/dev/null | wc -l || echo "0")
      samples_above_05=$(awk -F, 'NR>1 && $7>0.5 {count++} END {print count+0}' "$csv" 2>/dev/null || echo "0")
      zero_readings=$(awk -F, 'NR>1 && $7==0.0 {count++} END {print count+0}' "$csv" 2>/dev/null || echo "0")
      
      echo "$basename:" >> "$TEST_DIR/summary.txt"
      echo "  Average Power: ${avg}W" >> "$TEST_DIR/summary.txt"
      echo "  Cumulative Energy: ${wh}Wh" >> "$TEST_DIR/summary.txt"
      echo "  Total Samples: $total_samples" >> "$TEST_DIR/summary.txt"
      echo "  Samples > 0.5W: $samples_above_05 ($(awk -v s="$samples_above_05" -v t="$total_samples" 'BEGIN{printf "%.1f", (t>0? s*100/t : 0)}')%)" >> "$TEST_DIR/summary.txt"
      echo "  Zero Readings: $zero_readings ($(awk -v z="$zero_readings" -v t="$total_samples" 'BEGIN{printf "%.1f", (t>0? z*100/t : 0)}')%)" >> "$TEST_DIR/summary.txt"
      echo "" >> "$TEST_DIR/summary.txt"
    fi
  fi
done

cat "$TEST_DIR/summary.txt"
echo ""
echo "Detailed results saved in: $TEST_DIR"
echo "=========================================="

