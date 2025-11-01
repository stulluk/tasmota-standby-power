# Tasmota POW Behavior Analysis

## Observation Summary

During a 5-minute measurement with **no load connected**, the following behavior was observed:

### Spike Pattern

1. **Initial large spike** (t=2-11s): 10-14W readings
2. **Periodic small spikes**: ~1-3W appearing every 30-60 seconds
3. **Final spike** (t=295-300s): 5-6W readings
4. **Between spikes**: Clean readings with PF=0.00, I=0.000, P=0.000W

### Statistics

- **Total samples**: 286
- **Samples with power > 0.5W**: 94 (32.9%)
- **Final average power**: 0.907W (inflated by spikes)
- **Actual standby**: Near 0W when no load is connected

### Spike Characteristics

Spikes typically show:
- Low power factor (PF: 0.08-0.50)
- Current readings: 0.047-0.075A
- Voltage: Normal (~227-228V)
- Duration: Usually 1-10 seconds
- Pattern: Sudden onset, then rapid drop to 0W

## Problem for Standby Measurements

For measuring devices with standby power < 0.5W (like TVs), these false spikes significantly interfere with accurate measurements. The spikes:
- Inflate the average power consumption
- Make it difficult to distinguish real standby consumption from device noise
- Appear randomly, making filtering challenging

## Recommendations

1. **Spike filtering**: Implement median filtering or outlier detection
2. **Stabilization period**: Ignore first 30-60 seconds after script start
3. **Statistical filtering**: Use percentile-based filtering (e.g., median, 25th percentile)
4. **Longer measurements**: For standby power, use 10-30 minute measurements to average out spikes
5. **Post-processing**: Analyze CSV data to remove spikes programmatically

## Suggested Improvements

### Option 1: Statistical Filtering (Recommended)
- Calculate rolling median over 5-10 samples
- Ignore readings that deviate significantly from median
- Use only stable readings (PF > 0.5 for real loads)

### Option 2: Outlier Detection
- Track moving average and standard deviation
- Flag readings beyond 2-3 standard deviations as outliers
- Exclude outliers from integration calculations

### Option 3: Stabilization Period
- Add configurable stabilization period (e.g., first 60s)
- Only start integration after stabilization
- Helps avoid initial large spikes

### Option 4: Power Factor Threshold
- Real standby loads typically have PF > 0.5
- Filter out readings with PF < 0.5 as likely noise
- May miss some real capacitive loads, but reduces false readings

## Next Steps

1. Test with actual load connected to compare behavior
2. Implement one or more filtering methods
3. Compare filtered vs unfiltered results
4. Document best practices for standby measurements

