#!/usr/bin/env bash
# Helper script to control Tasmota POW output

IP="${1:-192.168.1.241}"
ACTION="${2:-status}"

case "$ACTION" in
  "on"|"1")
    curl -sS --max-time 3 "http://$IP/cm?cmnd=Power%201" | jq -r '.POWER // empty'
    ;;
  "off"|"0")
    curl -sS --max-time 3 "http://$IP/cm?cmnd=Power%200" | jq -r '.POWER // empty'
    ;;
  "status"|"state")
    curl -sS --max-time 3 "http://$IP/cm?cmnd=Power" | jq -r '.POWER // empty'
    ;;
  *)
    echo "Usage: $0 [IP] [on|off|status]"
    exit 1
    ;;
esac

