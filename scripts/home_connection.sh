#!/usr/bin/env bash
# The crawl goes out through the owner's home PC (Tailscale exit node).
#   check   stop the run unless the connection is in India
#   leave   stop using it, so uploads stay off the home connection
# Logs here are public: print the country only, never an address.
set -uo pipefail
case "${1:-}" in
  check)
    for _ in 1 2 3 4 5 6; do
      c="$(curl -s --max-time 20 https://ipinfo.io/country | tr -cd 'A-Z' | head -c 2 || true)"
      [ "$c" != IN ] || { echo "Using the home PC's connection (country: IN)."; exit 0; }
      sleep 10
    done
    echo "::error::The home PC is not reachable (off, asleep, or Tailscale is not running). Nothing was crawled."; exit 1 ;;
  leave)
    command -v tailscale > /dev/null || exit 0
    sudo timeout 60 tailscale set --exit-node= || sudo timeout 60 tailscale down ;;
esac
