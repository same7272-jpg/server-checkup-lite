#!/usr/bin/env bash
# server-checkup-lite.sh — free lite version (CPU, memory, disk, systemd)
# Full version adds security (SELinux, firewalld, SSH, auditd, accounts), updates,
# network/NTP checks, daily cron + mail, and 3 PDF guides.
# Primary target: Rocky Linux / RHEL / AlmaLinux 8-9 (CentOS 7 also works). Ubuntu/Debian supported too.
# Changes nothing on the system. Safe to run on production.
# Usage: sudo ./server-checkup.sh [--no-color] [--md report.md]
# Thresholds can be overridden with env vars, e.g. DISK_WARN=80 ./server-checkup.sh
set -u
LC_ALL=C; export LC_ALL

DISK_WARN=${DISK_WARN:-80}; DISK_CRIT=${DISK_CRIT:-90}
INODE_WARN=${INODE_WARN:-80}
MEM_WARN=${MEM_WARN:-85}
SWAP_WARN=${SWAP_WARN:-50}
LOAD_WARN_PER_CPU=${LOAD_WARN_PER_CPU:-1.0}
AUTHFAIL_WARN=${AUTHFAIL_WARN:-20}

COLOR=1; MD=""
while [ $# -gt 0 ]; do
  case "$1" in
    --no-color) COLOR=0 ;;
    --md) MD="${2:-}"; shift ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
  esac; shift
done
[ -t 1 ] || COLOR=0
if [ "$COLOR" = 1 ]; then R=$'\e[31m'; Y=$'\e[33m'; G=$'\e[32m'; B=$'\e[1m'; N=$'\e[0m'; else R=; Y=; G=; B=; N=; fi

OK=0; WARN=0; CRIT=0; REPORT=""
have() { command -v "$1" >/dev/null 2>&1; }
log()  { REPORT+="$1"$'\n'; }
section() { printf '\n%s== %s ==%s\n' "$B" "$1" "$N"; log ""; log "## $1"; }
ok()   { OK=$((OK+1));   printf '  %s[ OK ]%s %s\n' "$G" "$N" "$1"; log "- OK: $1"; }
warn() { WARN=$((WARN+1)); printf '  %s[WARN]%s %s\n' "$Y" "$N" "$1"; log "- **WARN**: $1"; }
crit() { CRIT=$((CRIT+1)); printf '  %s[CRIT]%s %s\n' "$R" "$N" "$1"; log "- **CRIT**: $1"; }
info() { printf '         %s\n' "$1"; log "  - $1"; }

printf '%sServer checkup — %s — %s%s\n' "$B" "$(hostname)" "$(date '+%Y-%m-%d %H:%M:%S %Z')" "$N"
log "# Server checkup: $(hostname) ($(date '+%Y-%m-%d %H:%M %Z'))"
[ "$(id -u)" -ne 0 ] && echo "  (not root: some checks will be skipped)"

# ---------- CPU / Load ----------
section "CPU & Load"
CPUS=$(nproc 2>/dev/null || grep -c ^processor /proc/cpuinfo)
read -r L1 L5 L15 _ < /proc/loadavg
LIMIT=$(awk -v c="$CPUS" -v f="$LOAD_WARN_PER_CPU" 'BEGIN{print c*f}')
if awk -v l="$L5" -v m="$LIMIT" 'BEGIN{exit !(l>m)}'; then warn "Load (5m) $L5 > $LIMIT for $CPUS CPUs"; else ok "Load 1/5/15m: $L1 $L5 $L15 ($CPUS CPUs)"; fi
if have ps; then
ZOMB=$(ps -eo stat= 2>/dev/null | grep -c '^Z')
[ "$ZOMB" -gt 0 ] && warn "$ZOMB zombie process(es)" || ok "No zombie processes"
info "Top CPU: $(ps -eo comm,%cpu --sort=-%cpu 2>/dev/null | sed -n '2,4p' | awk '{printf "%s(%s%%) ",$1,$2}')"
else info "ps not found (install procps-ng) — process checks skipped"; fi

# ---------- Memory ----------
section "Memory"
MT=$(awk '/^MemTotal/{print $2}' /proc/meminfo); MA=$(awk '/^MemAvailable/{print $2}' /proc/meminfo)
MU=$(( (MT-MA)*100/MT ))
[ "$MU" -ge "$MEM_WARN" ] && warn "Memory used ${MU}% (available $((MA/1024)) MiB of $((MT/1024)) MiB)" || ok "Memory used ${MU}% of $((MT/1024)) MiB"
ST=$(awk '/^SwapTotal/{print $2}' /proc/meminfo); SF=$(awk '/^SwapFree/{print $2}' /proc/meminfo)
if [ "$ST" -gt 0 ]; then SU=$(( (ST-SF)*100/ST )); [ "$SU" -ge "$SWAP_WARN" ] && warn "Swap used ${SU}%" || ok "Swap used ${SU}%"; else info "No swap configured"; fi
if have dmesg && dmesg 2>/dev/null | grep -qi 'out of memory'; then warn "OOM killer events found in kernel log (dmesg)"; fi
have ps && info "Top memory: $(ps -eo comm,%mem --sort=-%mem 2>/dev/null | sed -n '2,4p' | awk '{printf "%s(%s%%) ",$1,$2}')"

# ---------- Disk ----------
section "Disk"
while read -r _ _ _ avail pct mnt; do
  p=${pct%\%}
  if awk -v m="$mnt" '$2==m && $4 ~ /^ro(,|$)/{f=1} END{exit !f}' /proc/mounts 2>/dev/null; then info "$mnt ${pct} used (read-only mount, not alerted)"; continue; fi
  if [ "$p" -ge "$DISK_CRIT" ]; then crit "$mnt is ${pct} full ($avail free)"
  elif [ "$p" -ge "$DISK_WARN" ]; then warn "$mnt is ${pct} full ($avail free)"
  else ok "$mnt ${pct} used ($avail free)"; fi
done < <(df -hP -x tmpfs -x devtmpfs -x squashfs -x overlay 2>/dev/null | awk 'NR>1')
while read -r _ _ _ _ ipct mnt; do
  p=${ipct%\%}; [ "$p" = "-" ] && continue
  [ "$p" -ge "$INODE_WARN" ] && warn "Inodes on $mnt ${ipct} used"
done < <(df -iP -x tmpfs -x devtmpfs -x squashfs -x overlay 2>/dev/null | awk 'NR>1')
ROM=$(awk '$4 ~ /^ro(,|$)/ && $3 !~ /^(squashfs|iso9660|proc|sysfs|cgroup2?|overlay)$/ && $2 !~ /^\/(sys|proc)(\/|$)/ {print $2}' /proc/mounts 2>/dev/null | tr '\n' ' ')
[ -n "$ROM" ] && warn "Read-only mount(s): $ROM"
if [ -d /var/log ]; then
  LOGSZ=$(du -sh /var/log 2>/dev/null | cut -f1); info "/var/log size: ${LOGSZ:-?}"
  BIG=$(find /var/log -type f -size +500M 2>/dev/null | head -3)
  [ -n "$BIG" ] && warn "Log files over 500 MB: $(printf '%s ' $BIG)"
fi

# ---------- Services ----------
section "Services"
if have systemctl && [ -d /run/systemd/system ]; then
  FAILED=$(systemctl --failed --no-legend --plain 2>/dev/null | awk '{print $1}' | tr '\n' ' ')
  [ -n "$FAILED" ] && crit "Failed units: $FAILED" || ok "No failed systemd units"
else info "systemd not available — skipped"; fi

# ---------- Summary ----------
printf '\n%sSummary:%s %s%d OK%s, %s%d WARN%s, %s%d CRIT%s\n' "$B" "$N" "$G" "$OK" "$N" "$Y" "$WARN" "$N" "$R" "$CRIT" "$N"
log ""; log "**Summary:** $OK OK, $WARN WARN, $CRIT CRIT"
[ -n "$MD" ] && printf '%s' "$REPORT" > "$MD" && echo "Markdown report saved to $MD"
[ "$CRIT" -gt 0 ] && exit 2; [ "$WARN" -gt 0 ] && exit 1; exit 0
