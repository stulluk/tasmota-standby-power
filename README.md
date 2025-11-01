# Tasmota Standby Power Measurement

A bash script for measuring standby power consumption of devices using Tasmota POW modules. This tool calculates accurate average power consumption by integrating power readings over time, which is essential for measuring low standby power (< 0.5W) that devices like TVs consume when turned off.

## Features

- **Accurate integration**: Uses trapezoidal integration method to calculate cumulative energy consumption
- **Real-time monitoring**: Live terminal output showing voltage, current, power, and running averages
- **Configurable sampling**: Adjustable measurement duration and sampling interval
- **CSV export**: Saves all measurements to CSV for further analysis
- **Power factor aware**: Calculates actual power (V × I × PF) instead of relying on display values

## Requirements

- `curl` - for HTTP requests to Tasmota device
- `jq` - for JSON parsing
- `bash` - for script execution
- Tasmota POW module with network access

## Usage

```bash
./tas.sh [IP] [DURATION] [INTERVAL] [OUTFILE] [METHOD]
```

### Parameters

- `IP` - Tasmota device IP address (default: `192.168.1.241`)
- `DURATION` - Total measurement duration in seconds (default: `300` = 5 minutes)
- `INTERVAL` - Sampling interval in seconds (default: `1`)
- `OUTFILE` - Output CSV filename (default: `tasmota_int.csv`)
- `METHOD` - Integration method: `rect` or `trapezoid` (default: `trapezoid`)

### Examples

```bash
# Quick 15-second measurement
./tas.sh 192.168.1.241 15 1 output.csv

# 5-minute measurement with default settings
./tas.sh

# 10-minute measurement with 2-second intervals
./tas.sh 192.168.1.241 600 2 long_measurement.csv
```

## Output

The script generates a CSV file with the following columns:

- `iso_time` - ISO timestamp from Tasmota device
- `elapsed_s` - Elapsed time in seconds since start
- `voltage_V` - Voltage in volts
- `current_A` - Current in amperes
- `pf` - Power factor
- `power_display_W` - Power as displayed by Tasmota (may be rounded)
- `p_float_W` - Calculated power (V × I × PF)
- `avg_W` - Running average power in watts
- `cum_Wh` - Cumulative energy in watt-hours

## How It Works

1. The script configures Tasmota display resolutions for optimal precision
2. Periodically queries the device for energy data (Status 8)
3. Calculates actual power: `P = V × I × PF`
4. Integrates power over time to get cumulative energy
5. Computes running average power from the integral
6. Outputs results in real-time and saves to CSV

## Notes

- For accurate standby power measurements, let the device stabilize before starting measurements
- The script handles temporary connection failures gracefully
- Press Ctrl+C to stop early and see a summary
- Recommended minimum duration for standby measurements: 5 minutes

## License

This script is provided as-is for personal and educational use.

