#!/bin/zsh
# vm-disk-options.sh: measure how Tart's disk options (--root-disk-opts) change disk
# speed in a VM, with disk-speed.sh, unattended.
#
#   zsh ~/mac-setup/speed-tests/vm-disk-options.sh IMAGE [options]
#
# Clones IMAGE (a local VM, such as golden-gate-vanilla) to a throwaway VM, and for
# each setting starts it without a window, waits until it's idle, and runs
# disk-speed.sh in it several times. The VM restarts between settings, so no cache
# carries over. This Mac's own disk is measured before and after, to show whether
# its SSD slowed down from all the writing. Prints the median per setting at the end.
#     --runs 3                       disk-speed.sh runs per setting
#     --settings "default sync=none caching=cached caching=cached,sync=none default"
#                                    settings in order ("default" = no --root-disk-opts)
#     --bridged en0                  bridged networking (when Tart's NAT gives no IP)
#     --cpu 4 --memory 8             VM size (default 4 CPUs, 8 GB)
#     --out FILE                     results CSV (default: vm-disk-options-results.csv here); each row
#                                    also has the image size and this Mac's file cache, free memory and swap
#     --keep                         keep the VM afterwards
# The VM needs an "admin" user with Remote Login on and passwordless sudo, as Cirrus
# Labs images have. Needs tart, fio (copied into the VM; it uses only macOS's own
# libraries) and an SSH key (~/.ssh/id_ed25519). Each run writes about 30 GB.
# (Help text ends on the line above.)

set -euo pipefail

SELF=${0:A}
HERE=${SELF:h}
REPO=${HERE:h}
KEY=$HOME/.ssh/id_ed25519
SSH_OPTS=(-i $KEY -o IdentitiesOnly=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
  -o LogLevel=ERROR -o ConnectTimeout=5)
MIN_FREE_GB=80   # stop if this Mac has less free space than this (sync=none can make the image balloon)

usage() { sed -n '2,/Help text ends/p' "$SELF" | sed '$d' | sed 's/^# \{0,1\}//'; }
die()   { print -P "%F{red}$*%f" >&2; exit 1; }
say()   { print -P "%F{blue}==>%f $*"; }

IMAGE="" RUNS=3 BRIDGED="" CPU=4 MEMORY=8 KEEP=0
SETTINGS=(default sync=none caching=cached caching=cached,sync=none default)
OUT=$HERE/vm-disk-options-results.csv
while (( $# )); do
  case "$1" in
    --runs)     RUNS=${2:?}; shift ;;
    --settings) SETTINGS=(${=2}); shift ;;
    --bridged)  BRIDGED=${2:?}; shift ;;
    --cpu)      CPU=${2:?}; shift ;;
    --memory)   MEMORY=${2:?}; shift ;;
    --out)      OUT=${2:?}; shift ;;
    --keep)     KEEP=1 ;;
    -h|--help)  usage; exit 0 ;;
    -*)         die "Unknown option: $1 (see --help)" ;;
    *)          IMAGE=$1 ;;
  esac
  shift
done
[[ -n "$IMAGE" ]] || { usage; exit 1; }
command -v tart >/dev/null || die "tart isn't installed"
FIO=$(command -v fio) || die "fio isn't installed on this Mac: brew install fio"
[[ -f $KEY.pub ]] || die "Needs an SSH key at $KEY (ssh-keygen -t ed25519)"
tart list --quiet 2>/dev/null | grep -qx -- "$IMAGE" || die "No local VM called $IMAGE"

VM=disk-options-$$
TART_PID=""
cleanup() {
  [[ -n "$TART_PID" ]] && { tart stop $VM >/dev/null 2>&1 || true; }
  (( KEEP )) || tart delete $VM >/dev/null 2>&1 || true
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

vm() { ssh $SSH_OPTS -o BatchMode=yes admin@$IP "$@"; }
free_gb() { df -g / | awk 'NR==2 {print $4}'; }
image_gb() { du -sg ~/.tart/vms/$VM | cut -f1; }
# This Mac's memory: file cache in GB (where caching=cached keeps the VM's disk),
# free memory in percent, and swap used in MB.
host_memory() {
  local cache=$(vm_stat | awk '/page size of/ {ps=$8} /File-backed pages/ {gsub(/\./,"",$3); printf "%.1f", $3*ps/1073741824}')
  local free=$(memory_pressure -Q 2>/dev/null | awk -F': ' '/free percentage/ {gsub(/%/,"",$2); print $2}')
  local swap=$(sysctl -n vm.swapusage | awk '{for (i=1;i<=NF;i++) if ($i=="used") {gsub(/M/,"",$(i+2)); printf "%.0f", $(i+2)}}')
  print -r -- "$cache,$free,$swap"
}

# Start the VM with a setting ("default" = Tart's own), and wait for SSH.
boot() {
  local opts=(--no-graphics --dir=mac-setup:$REPO)
  [[ $1 == default ]] || opts+=(--root-disk-opts=$1)
  [[ -z "$BRIDGED" ]] || opts+=(--net-bridged=$BRIDGED)
  tart run $opts $VM >/dev/null 2>&1 &
  TART_PID=$!
  local resolver=() i
  [[ -z "$BRIDGED" ]] || resolver=(--resolver arp)
  for i in {1..90}; do
    IP=$(tart ip $resolver $VM 2>/dev/null) && nc -z -G 2 $IP 22 >/dev/null 2>&1 && return 0
    sleep 2
  done
  die "$VM didn't start, or has no network (try --bridged en0)"
}

# Shut the VM down from inside, so everything it wrote is saved (tart stop can cut it
# off before recent writes reach its disk), then make sure it has stopped.
shutdown() {
  vm 'sync; sudo shutdown -h now' >/dev/null 2>&1 || true
  local i
  for i in {1..60}; do
    kill -0 $TART_PID 2>/dev/null || break
    sleep 2
  done
  tart stop $VM >/dev/null 2>&1 || true
  wait $TART_PID 2>/dev/null || true
  TART_PID=""
}

# Copy fio into the VM if it isn't there (it uses only macOS's own libraries).
add_fio() {
  vm '[[ -x ~/bin/fio ]]' 2>/dev/null && return 0
  vm 'mkdir -p ~/bin'
  scp -q $SSH_OPTS $FIO admin@$IP:bin/fio
  vm 'chmod +x ~/bin/fio && sync && ~/bin/fio --version >/dev/null' || die "Couldn't add fio to the VM"
}

# Wait until the VM's 1-minute load is under 2 (startup work done), at most 10 minutes,
# then 30 seconds more.
wait_idle() {
  local i load
  sleep 60
  for i in {1..60}; do
    load=$(vm 'sysctl -n vm.loadavg' | awk '{print $2}')
    if (( ${load%.*} < 2 )); then print "  idle (load $load)"; sleep 30; return 0; fi
    sleep 10
  done
  print "  still busy after 10 minutes (load $load); going on"
}

# Log in with the key; the first time, add it with the password (admin) and set up the VM.
first_setup() {
  if ! vm true 2>/dev/null; then
    local askpass=$(mktemp)
    print -r -- '#!/bin/sh
echo "${VM_PASSWORD:-admin}"' > $askpass; chmod 700 $askpass
    SSH_ASKPASS=$askpass SSH_ASKPASS_REQUIRE=force ssh $SSH_OPTS -o PubkeyAuthentication=no admin@$IP \
      'mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys' < $KEY.pub \
      || { rm -f $askpass; die "Couldn't log in to the VM as admin (set VM_PASSWORD)"; }
    rm -f $askpass
  fi
  vm 'sudo -n true' 2>/dev/null || die "admin needs passwordless sudo in the VM"
  # Use the whole disk, stop Spotlight indexing (background disk activity), add fio.
  vm 'sudo diskutil apfs resizeContainer disk0s2 0 >/dev/null 2>&1 || true
      sudo mdutil -a -i off >/dev/null 2>&1 || true'
  add_fio
  vm 'print "  macOS $(sw_vers -productVersion), $(sysctl -n hw.ncpu) CPUs, $(( $(sysctl -n hw.memsize) / 1073741824 )) GB, $(df -h / | awk "NR==2 {print \$4}") free, $(fdesetup status)"'
}

# Run disk-speed.sh here or in the VM; print its CSV row.
host_speed() { zsh $HERE/disk-speed.sh | awk 'f {print; exit} /CSV row for results.csv/ {f=1}'; }
vm_speed() {
  vm "PATH=\$HOME/bin:\$PATH zsh '/Volumes/My Shared Files/mac-setup/speed-tests/disk-speed.sh'" \
    | tr -d '\r' | awk 'f {print; exit} /CSV row for results.csv/ {f=1}'
}

# Append a results row: setting, run, the five numbers from a disk-speed.sh CSV row, image size.
record() {
  local setting=$1 run=$2 row=$3 image=$4
  python3 -I -c '
import csv, sys
r = next(csv.reader([sys.argv[1]]))
print(",".join([sys.argv[2], sys.argv[3], sys.argv[4]] + r[9:14] + [sys.argv[5], sys.argv[6], sys.argv[7]]))
' "$row" "$(date +%FT%T)" "$setting" "$run" "$image" "$(free_gb)" "$(host_memory)" >> $OUT
}

[[ -f $OUT ]] || print "time,setting,run,seq_write_mbs,seq_read_mbs,seq_read_uncached_mbs,rand_read_iops,rand_write_iops,image_gb,host_free_gb,host_cache_gb,host_mem_free_pct,host_swap_mb" > $OUT
say "Results go to $OUT"

START=$(date +%FT%T)
host_row() {
  local row=$(host_speed)
  [[ -n "$row" ]] && record "$1" 1 "$row" "" || print -P "  %F{yellow}disk-speed.sh failed on this Mac%f"
}
say "This Mac's disk, before (quit heavy apps; leave the Mac alone until the end)"
host_row host-before

say "Cloning $IMAGE to $VM ($CPU CPUs, $MEMORY GB, 100 GB disk)"
tart clone $IMAGE $VM
tart set $VM --cpu $CPU --memory $(( MEMORY * 1024 )) --disk-size 100

boot default
first_setup
shutdown

n=0
for setting in $SETTINGS; do
  n=$(( n + 1 ))
  label="$n:${setting//,/+}"   # numbered, so a setting tested twice (default) stays apart; no commas (CSV)
  say "Setting $label"
  boot $setting
  add_fio
  wait_idle
  for r in {1..$RUNS}; do
    (( $(free_gb) >= MIN_FREE_GB )) || die "This Mac has under $MIN_FREE_GB GB free; stopping"
    row=$(vm_speed) || row=""
    [[ -n "$row" ]] || { print -P "  %F{yellow}run $r failed%f"; continue; }
    record $label $r "$row" $(image_gb)
    print "  run $r: $(tail -1 $OUT | cut -d, -f4-13)"
    sleep 30
  done
  shutdown
done

say "This Mac's disk, after"
host_row host-after

say "Medians (this session, from $OUT)"
python3 -I - $OUT $START <<'EOF'
import csv, sys, statistics
rows = [r for r in csv.DictReader(open(sys.argv[1])) if r["time"] >= sys.argv[2]]
cols = ["seq_write_mbs", "seq_read_mbs", "seq_read_uncached_mbs", "rand_read_iops", "rand_write_iops",
        "image_gb", "host_cache_gb", "host_mem_free_pct", "host_swap_mb"]
print(f"  {'setting':22} {'write':>7} {'read':>7} {'uncached':>9} {'rand R':>8} {'rand W':>8}"
      f" {'image GB':>9} {'cache GB':>9} {'mem free%':>9} {'swap MB':>8} {'runs':>5}")
seen = []
for r in rows:
    if r["setting"] not in seen:
        seen.append(r["setting"])
for s in seen:
    rs = [r for r in rows if r["setting"] == s]
    med = [statistics.median(float(r[c]) for r in rs if r[c]) if any(r[c] for r in rs) else 0 for c in cols]
    print(f"  {s:22} {med[0]:7,.0f} {med[1]:7,.0f} {med[2]:9,.0f} {med[3]:8,.0f} {med[4]:8,.0f}"
          f" {med[5]:9,.0f} {med[6]:9,.1f} {med[7]:9,.0f} {med[8]:8,.0f} {len(rs):5}")
EOF
