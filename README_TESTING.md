# Testing Guide

## Scripts Overview

### 1. `pow_control.sh` - POW Output Control
Simple helper to control Tasmota POW relay:
```bash
./pow_control.sh [IP] [on|off|status]
```

### 2. `tas_advanced.sh` - Advanced Filtering Script
Enhanced version with multiple filtering options:
```bash
./tas_advanced.sh [IP] [DURATION] [INTERVAL] [OUTFILE] [METHOD] [FILTER] [STABILIZE]
```

**Filter Options:**
- `none`: No filtering
- `median`: 10-sample rolling median
- `pf`: Power factor filter (PF > 0.5)
- `advanced`: Outlier detection with 3-sigma rule + spike detection (>5W)
- `percentile`: 25th percentile filter (most robust)

### 3. `run_tests.sh` - Automated Test Suite
Runs all test scenarios automatically:
```bash
./run_tests.sh [IP] [DURATION] [INTERVAL] [OUTPUT_DIR]
```

**Test Scenarios:**
1. No Load (OFF) - Original script
2. No Load (OFF) - Advanced filtering
3. No Load (OFF) - Percentile filtering
4. Small Load (ON) - Original script
5. Small Load (ON) - Advanced filtering
6. Small Load (ON) - Percentile filtering

## Quick Test (5 minutes)

```bash
# Run all automated tests
./run_tests.sh 192.168.1.241 300 1
```

## Manual Testing

### Test 1: No Load (output OFF)
```bash
# Turn off output
./pow_control.sh 192.168.1.241 off

# Wait a few seconds, then run test
./tas_advanced.sh 192.168.1.241 300 1 no_load_test.csv trapezoid advanced 60
```

### Test 2: Small Load (output ON)
```bash
# Turn on output
./pow_control.sh 192.168.1.241 on

# Wait a few seconds, then run test
./tas_advanced.sh 192.168.1.241 300 1 load_test.csv trapezoid advanced 60
```

## Filter Comparison

### Original Script (`tas.sh`)
- No filtering
- Records all readings including spikes
- Best for: Raw data collection

### Advanced Filter (`tas_advanced.sh` with `advanced`)
- Outlier detection (3-sigma rule)
- Spike filtering (>5W threshold)
- Median smoothing for outliers
- Best for: Standby measurements with noise

### Percentile Filter (`tas_advanced.sh` with `percentile`)
- Uses 25th percentile (most robust)
- Ignores extreme values automatically
- Best for: Noisy data with many outliers

## Expected Results

### No Load (OFF)
- **Original**: Should show ~0.9W average (inflated by spikes)
- **Advanced**: Should show ~0.0W average (after filtering)
- **Percentile**: Should show ~0.0W average (robust to spikes)

### Small Load (ON)
- **Original**: Should show ~1.5W average (with zeros)
- **Advanced**: Should show consistent reading (filtered zeros)
- **Percentile**: Should show stable reading

## Analysis

After running tests, check the summary:
```bash
cat test_results_*/summary.txt
```

Compare CSV files:
```bash
# Count outliers
awk -F, 'NR>1 && $9==1 {count++} END {print "Outliers detected:", count}' test_results_*/load_advanced.csv

# Compare averages
tail -1 test_results_*/no_load_*.csv | awk -F, '{print $1, $(NF-1)}'
```

