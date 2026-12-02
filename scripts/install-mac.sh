#!/usr/bin/env bash
# Install the REAPER action and its Lua modules.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
case "${1:-}" in
    --help|-h)
        echo 'Usage: bash scripts/install-mac.sh [--resource-path "/path/to/REAPER"]'
        exit 0 ;;
    --resource-path)
        [[ $# == 2 && -n "$2" ]] || { echo "Supply one REAPER resource path." >&2; exit 2; }
        resource="$2" ;;
    "")
        case "$(uname -s)" in
            Darwin) resource="$HOME/Library/Application Support/REAPER" ;;
            Linux) resource="${XDG_CONFIG_HOME:-$HOME/.config}/REAPER" ;;
            *) echo "Supply the REAPER resource path with --resource-path." >&2; exit 2 ;;
        esac ;;
    *) echo "Unknown option. See --help." >&2; exit 2 ;;
esac
[[ -d "$resource" ]] || {
    echo "REAPER resource folder missing. Launch REAPER first, or pass --resource-path." >&2
    exit 1
}
dest="$resource/Scripts/YODO/PluginUsage"
install -d "$dest"
install -m 644 "$root/src/YODO Plugin Usage.lua" "$root/src/inventory.lua" "$root/src/filesystem.lua" "$dest"
printf 'Installed YODO Plugin Usage. Load this file through Actions > Show action list > New action > Load ReaScript:\n%s\n' \
    "$dest/YODO Plugin Usage.lua"
