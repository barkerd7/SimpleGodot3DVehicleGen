#!/bin/bash
# Runs a command at idle CPU priority so the user's editor stays responsive;
# kills it if this script is terminated (e.g. by timeout).
"$@" &
p=$!
wp=$(cat /proc/$p/winpid 2>/dev/null)
trap '[ -n "$wp" ] && taskkill //F //PID $wp >/dev/null 2>&1; exit 124' TERM INT
[ -n "$wp" ] && powershell.exe -NoProfile -Command "try{(Get-Process -Id $wp).PriorityClass='Idle'}catch{}" >/dev/null 2>&1
wait $p
