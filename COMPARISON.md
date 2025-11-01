# Tasmota POW Behavior Comparison: No Load vs Small Load

## Test Conditions

- **Duration**: 5 minutes (300 seconds)
- **Sampling interval**: 1 second
- **No load test**: Nothing connected to POW module
- **Load test**: Small load connected (smaller than LED lamp)

## Key Findings

### No Load Test

| Metric | Value |
|--------|-------|
| Total samples | 286 |
| Samples with power > 0.5W | 94 (32.9%) |
| Zero power readings | 192 (67.1%) |
| Final average power | 0.907W |
| Power range | 0.000W - 13.680W |
| Typical spike pattern | 1-3W spikes every 30-60s |

### Small Load Test

| Metric | Value |
|--------|-------|
| Total samples | 286 |
| Samples with power > 0.5W | 216 (75.5%) |
| Zero power readings | 70 (24.5%) |
| Final average power | 1.555W |
| Power range | 0.000W - 5.258W |
| Typical power range | 1.2W - 3.0W (when active) |

## Analysis

### Spike Behavior Comparison

1. **No Load**:
   - Large initial spike: 10-14W (t=2-11s)
   - Periodic small spikes: 1-3W every 30-60s
   - Final spike: 5-6W (t=295-300s)
   - Most time: PF=0.00, I=0.000, P=0.000W
   - Average inflated by false spikes to 0.907W

2. **Small Load Connected**:
   - More consistent readings: 1.5-2.5W most of the time
   - Still experiences periodic drops to 0W (24.5% of time)
   - Higher power factor when active: PF=0.10-0.41 (vs 0.08-0.13 for spikes)
   - Some large spikes still occur: 3-5W occasionally
   - Final period: Extended 0W readings (t=278-300s)

### Key Differences

1. **Power Factor**:
   - **No load spikes**: PF typically 0.08-0.13
   - **Real load**: PF typically 0.10-0.41 when active

2. **Consistency**:
   - **No load**: 67% of time at 0W
   - **Load**: 75% of time showing power > 0.5W

3. **Spike Frequency**:
   - Both tests show periodic spikes and drops
   - With load, spikes are less frequent but still present

## Problem Identification

### Issue: False Zero Readings with Load Connected

Even with a load connected, the device shows 0W readings 24.5% of the time. This suggests:

1. **Measurement instability**: Tasmota POW module may have trouble measuring very low currents consistently
2. **Sensor resolution**: Current readings below a threshold may be read as 0
3. **Power factor fluctuations**: When PF drops to 0.00, calculated power becomes 0W even with current present

### Impact on Standby Measurements

For devices with standby power < 0.5W (like TVs):
- False spikes inflate average power
- False zeros underestimate actual consumption
- Need filtering to get accurate measurements

## Recommendations

### For Standby Measurements (< 0.5W)

1. **Use filtered script** (`tas_filtered.sh`):
   ```bash
   ./tas_filtered.sh IP DURATION INTERVAL OUTFILE median 60
   ```

2. **Extended measurements**: 10-30 minutes minimum

3. **Filtering options**:
   - **Median filter**: Smooths out spikes (recommended)
   - **Power factor filter**: Removes readings with PF < 0.5 (may miss capacitive loads)

4. **Post-processing**: Analyze CSV to:
   - Remove outliers beyond 3 standard deviations
   - Calculate percentile-based averages (25th, median, 75th)
   - Report stable periods separately

### Expected Accuracy

With proper filtering:
- **No load**: Should measure ~0.0W (after filtering spikes)
- **Real standby**: 0.1-0.5W range should be measurable
- **Measurement error**: ±10-20% due to sensor limitations

## Conclusion

The Tasmota POW module exhibits significant measurement instability at low power levels:
- False spikes appear even with no load
- False zeros occur even with load connected
- Both phenomena make accurate standby measurements challenging

**Solution**: Use filtered measurement script with median filtering and extended measurement duration (10-30 minutes) to get reliable standby power measurements.

