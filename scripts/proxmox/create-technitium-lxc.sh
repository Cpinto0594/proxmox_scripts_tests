#!/usr/bin/env bash
# Create a Debian LXC on a Proxmox VE node and install Technitium DNS Server in it.
#
# Run as root on the Proxmox node that should host the container.
# Docs: dokploy/compose-files/projects/homelab/docs-zensical/docs/services/technitium-dns-lxc.md
#
# All settings come from environment variables (see usage below). IP and GATEWAY
# are required so the script never grabs an address that is already in use.

set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  IP=192.168.10.3/24 GATEWAY=192.168.10.1 ./create-technitium-lxc.sh

Required:
  IP                  Container IPv4 in CIDR form, e.g. 192.168.10.3/24
  GATEWAY             Default gateway for that VLAN

Prompted for when not set (Enter = default shown in brackets):
  CT_HOSTNAME         Container hostname            [technitium-dns-2]
  DNS_SERVER_DOMAIN   Technitium's own FQDN         [dns2.home.capilabs.dev]
  TEMPLATE            Container image (CT template) [latest TEMPLATE_PATTERN match]
                      Pick from a numbered list of Debian/Ubuntu templates, or
                      set e.g. TEMPLATE=debian-12-standard_12.7-1_amd64.tar.zst
  ADMIN_PASSWORD      New password for the web console 'admin' user (min. 8 chars,
                      no default)
  ROOT_PASSWORD       Password for the container's OS 'root' user (min. 8 chars,
                      no default)
Without a terminal, CT_HOSTNAME/DNS_SERVER_DOMAIN/TEMPLATE fall back to their
defaults; ADMIN_PASSWORD and ROOT_PASSWORD must be set.

Optional (default):
  CTID                Container ID (next free ID in the cluster)
  BRIDGE              vmbr1
  VLAN                10            (empty = untagged)
  CORES               1
  MEMORY              512           (MiB)
  SWAP                512           (MiB)
  DISK_GB             10
  STORAGE             local-lvm     (rootfs storage)
  TEMPLATE_STORAGE    local         (where CT templates are stored)
  TEMPLATE_PATTERN    debian-12-standard  (picks the default TEMPLATE)
  NAMESERVER          1.1.1.1       (the container's own resolver)
  SEARCHDOMAIN        home.capilabs.dev
  TIMEZONE            America/Bogota
  SSH_KEY_FILE        (none)        public key file for root, e.g. ~/.ssh/id_ed25519.pub
  ROOT_SSH_PASSWORD   1             1 = root can log in over SSH with ROOT_PASSWORD
                                    (PermitRootLogin yes); 0 = keys only (Debian default)
  TAGS               dns;infra
  FORWARDERS          1.1.1.1,8.8.8.8
  FORWARDER_PROTOCOL  Udp           (Udp, Tcp, Tls, Https, Quic)
  RECURSION           AllowOnlyForPrivateNetworks
  ENABLE_BLOCKING     true
  BLOCK_LIST_URLS     (none)        comma-separated
  RESTORE_BACKUP      (none)        path to a Technitium backup .zip to restore
  FORCE               0             1 = skip the "IP already answers ping" check
EOF
}

[[ "${1:-}" == "-h" || "${1:-}" == "--help" ]] && { usage; exit 0; }

log()  { printf '\e[1;34m==>\e[0m %s\n' "$*"; }
warn() { printf '\e[1;33mWARN:\e[0m %s\n' "$*" >&2; }
die()  { printf '\e[1;31mERROR:\e[0m %s\n' "$*" >&2; exit 1; }

# ---- settings ---------------------------------------------------------------
IP="${IP:-}"
GATEWAY="${GATEWAY:-}"
CT_HOSTNAME="${CT_HOSTNAME:-}"
BRIDGE="${BRIDGE:-vmbr1}"
VLAN="${VLAN-10}"
CORES="${CORES:-1}"
MEMORY="${MEMORY:-512}"
SWAP="${SWAP:-512}"
DISK_GB="${DISK_GB:-10}"
STORAGE="${STORAGE:-local-lvm}"
TEMPLATE_STORAGE="${TEMPLATE_STORAGE:-local}"
TEMPLATE_PATTERN="${TEMPLATE_PATTERN:-debian-12-standard}"
TEMPLATE="${TEMPLATE:-}"
NAMESERVER="${NAMESERVER:-1.1.1.1}"
SEARCHDOMAIN="${SEARCHDOMAIN:-home.capilabs.dev}"
TIMEZONE="${TIMEZONE:-America/Bogota}"
SSH_KEY_FILE="${SSH_KEY_FILE:-}"
ROOT_SSH_PASSWORD="${ROOT_SSH_PASSWORD:-1}"
TAGS="${TAGS:-dns;infra}"
DNS_SERVER_DOMAIN="${DNS_SERVER_DOMAIN:-}"
FORWARDERS="${FORWARDERS:-1.1.1.1,8.8.8.8}"
FORWARDER_PROTOCOL="${FORWARDER_PROTOCOL:-Udp}"
RECURSION="${RECURSION:-AllowOnlyForPrivateNetworks}"
ENABLE_BLOCKING="${ENABLE_BLOCKING:-true}"
BLOCK_LIST_URLS="${BLOCK_LIST_URLS:-}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-}"
ROOT_PASSWORD="${ROOT_PASSWORD:-}"
RESTORE_BACKUP="${RESTORE_BACKUP:-}"
FORCE="${FORCE:-0}"

API="http://127.0.0.1:5380/api"

# ---- pre-flight checks ------------------------------------------------------
[[ $EUID -eq 0 ]] || die "run as root on a Proxmox node"
command -v pct   >/dev/null || die "pct not found - is this a Proxmox VE node?"
command -v pveam >/dev/null || die "pveam not found - is this a Proxmox VE node?"
# jq parses the Technitium API responses on this node; Proxmox doesn't ship it.
if ! command -v jq >/dev/null; then
  log "jq not found on $(hostname), installing it"
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq jq >/dev/null 2>&1 \
    || { apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq jq >/dev/null; } \
    || die "could not install jq - install it with: apt-get install jq"
  command -v jq >/dev/null || die "jq still not found after installing"
fi

[[ -n "$IP" ]]      || { usage; die "IP is required (CIDR, e.g. 192.168.10.3/24)"; }
[[ -n "$GATEWAY" ]] || { usage; die "GATEWAY is required"; }
[[ "$IP" == */* ]]  || die "IP must include the prefix length, e.g. ${IP}/24"
[[ -z "$SSH_KEY_FILE" || -r "$SSH_KEY_FILE" ]] || die "SSH_KEY_FILE not readable: $SSH_KEY_FILE"
[[ -z "$RESTORE_BACKUP" || -r "$RESTORE_BACKUP" ]] || die "RESTORE_BACKUP not readable: $RESTORE_BACKUP"
[[ "$ROOT_SSH_PASSWORD" == "0" || "$ROOT_SSH_PASSWORD" == "1" ]] \
  || die "ROOT_SSH_PASSWORD must be 0 or 1, got: $ROOT_SSH_PASSWORD"

CTID="${CTID:-$(pvesh get /cluster/nextid)}"
if pct status "$CTID" >/dev/null 2>&1 || qm status "$CTID" >/dev/null 2>&1; then
  die "ID $CTID is already used on this node"
fi
# Also catch IDs used on other cluster nodes.
if pvesh get /cluster/resources --type vm --output-format json 2>/dev/null \
     | grep -q "\"vmid\":${CTID}[,}]"; then
  die "ID $CTID is already used in the cluster"
fi

if [[ "$FORCE" != "1" ]] && ping -c1 -W1 "${IP%/*}" >/dev/null 2>&1; then
  die "${IP%/*} already answers ping - pick a free IP or set FORCE=1"
fi

# Prompt for whatever wasn't passed in. Defaults are for a *second* server, so
# accepting them never copies the production server's identity.
DEFAULT_CT_HOSTNAME="technitium-dns-2"
DEFAULT_DNS_SERVER_DOMAIN="dns2.home.capilabs.dev"
INTERACTIVE=0; [[ -t 0 ]] && INTERACTIVE=1

# ask VAR "Question" default  -> keeps VAR if already set, else prompts (Enter = default)
ask() {
  local var="$1" question="$2" default="$3" answer=""
  [[ -n "${!var}" ]] && return 0
  if [[ $INTERACTIVE -eq 1 ]]; then
    read -rp "${question} [${default}]: " answer
  fi
  printf -v "$var" '%s' "${answer:-$default}"
}

[[ -n "$ADMIN_PASSWORD" || $INTERACTIVE -eq 1 ]] \
  || die "ADMIN_PASSWORD must be set when not running interactively"
[[ -n "$ROOT_PASSWORD" || $INTERACTIVE -eq 1 ]] \
  || die "ROOT_PASSWORD must be set when not running interactively"

ask CT_HOSTNAME "Container hostname" "$DEFAULT_CT_HOSTNAME"
[[ "$CT_HOSTNAME" =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$ ]] \
  || die "CT_HOSTNAME must be a valid hostname (letters, digits, '-'), got: $CT_HOSTNAME"
ask DNS_SERVER_DOMAIN "Technitium DNS server domain" "$DEFAULT_DNS_SERVER_DOMAIN"
if [[ -z "$ADMIN_PASSWORD" ]]; then
  read -rsp "New Technitium admin password: " ADMIN_PASSWORD; echo
  read -rsp "Repeat password: " pw2; echo
  [[ "$ADMIN_PASSWORD" == "$pw2" ]] || die "passwords don't match"
fi
[[ ${#ADMIN_PASSWORD} -ge 8 ]] || die "admin password must be at least 8 characters"
if [[ -z "$ROOT_PASSWORD" ]]; then
  read -rsp "New container root password: " ROOT_PASSWORD; echo
  read -rsp "Repeat password: " pw2; echo
  [[ "$ROOT_PASSWORD" == "$pw2" ]] || die "passwords don't match"
fi
[[ ${#ROOT_PASSWORD} -ge 8 ]] || die "root password must be at least 8 characters"
[[ "$ROOT_PASSWORD" != *$'\n'* ]] || die "root password can't contain a newline"

# ---- template ---------------------------------------------------------------
log "Refreshing the template list"
pveam update >/dev/null || warn "pveam update failed, using the cached template list"
# The script installs packages with apt, so only offer Debian/Ubuntu images.
mapfile -t TEMPLATES < <(pveam available --section system | awk '{print $2}' \
                          | grep -E '^(debian|ubuntu)-' | sort -V)
[[ ${#TEMPLATES[@]} -gt 0 ]] || die "no Debian/Ubuntu templates found (see: pveam available --section system)"
DEFAULT_TEMPLATE="$(printf '%s\n' "${TEMPLATES[@]}" | grep -E "^${TEMPLATE_PATTERN}" | tail -n1 || true)"
[[ -n "$DEFAULT_TEMPLATE" ]] || DEFAULT_TEMPLATE="${TEMPLATES[-1]}"

if [[ -z "$TEMPLATE" && $INTERACTIVE -eq 1 ]]; then
  echo "Available container images:"
  for i in "${!TEMPLATES[@]}"; do
    mark=""; [[ "${TEMPLATES[$i]}" == "$DEFAULT_TEMPLATE" ]] && mark="  (default)"
    printf '  %2d) %s%s\n' "$((i + 1))" "${TEMPLATES[$i]}" "$mark"
  done
  while true; do
    read -rp "Container image - number or name [${DEFAULT_TEMPLATE}]: " answer
    if [[ -z "$answer" ]]; then
      TEMPLATE="$DEFAULT_TEMPLATE"; break
    elif [[ "$answer" =~ ^[0-9]+$ ]] && (( answer >= 1 && answer <= ${#TEMPLATES[@]} )); then
      TEMPLATE="${TEMPLATES[$((answer - 1))]}"; break
    elif printf '%s\n' "${TEMPLATES[@]}" | grep -qxF "$answer"; then
      TEMPLATE="$answer"; break
    fi
    warn "'$answer' is not in the list - enter 1-${#TEMPLATES[@]}, a name, or Enter for the default"
  done
fi
TEMPLATE="${TEMPLATE:-$DEFAULT_TEMPLATE}"
printf '%s\n' "${TEMPLATES[@]}" | grep -qxF "$TEMPLATE" \
  || pveam list "$TEMPLATE_STORAGE" | grep -q "vztmpl/${TEMPLATE}" \
  || die "unknown template '$TEMPLATE' (see: pveam available --section system)"
case "$TEMPLATE" in
  ubuntu-*) OSTYPE_PCT=ubuntu ;;
  debian-*) OSTYPE_PCT=debian ;;
  *) die "only Debian/Ubuntu templates are supported, got '$TEMPLATE'" ;;
esac
log "Using image ${TEMPLATE}"

if pveam list "$TEMPLATE_STORAGE" | grep -q "vztmpl/${TEMPLATE}"; then
  log "Template already present: ${TEMPLATE_STORAGE}:vztmpl/${TEMPLATE}"
else
  log "Downloading ${TEMPLATE} to ${TEMPLATE_STORAGE}"
  pveam download "$TEMPLATE_STORAGE" "$TEMPLATE"
fi

# ---- create the container ---------------------------------------------------
NET0="name=eth0,bridge=${BRIDGE},ip=${IP},gw=${GATEWAY},firewall=0"
[[ -n "$VLAN" ]] && NET0+=",tag=${VLAN}"

create_args=(
  "$CTID" "${TEMPLATE_STORAGE}:vztmpl/${TEMPLATE}"
  --hostname "$CT_HOSTNAME"
  --cores "$CORES" --memory "$MEMORY" --swap "$SWAP"
  --rootfs "${STORAGE}:${DISK_GB}"
  --net0 "$NET0"
  --nameserver "$NAMESERVER" --searchdomain "$SEARCHDOMAIN"
  --timezone "$TIMEZONE"
  --unprivileged 1 --features nesting=1
  --onboot 1 --startup order=1
  --ostype "$OSTYPE_PCT"
  --tags "$TAGS"
  --description "Technitium DNS Server - created by scripts/proxmox/create-technitium-lxc.sh"
)
[[ -n "$SSH_KEY_FILE" ]] && create_args+=(--ssh-public-keys "$SSH_KEY_FILE")

log "Creating LXC ${CTID} (${CT_HOSTNAME}) on $(hostname) - ${IP}, VLAN ${VLAN:-untagged}"
pct create "${create_args[@]}"
pct start "$CTID"

log "Waiting for the container network"
for _ in $(seq 1 30); do
  pct exec "$CTID" -- getent hosts download.technitium.com >/dev/null 2>&1 && break
  sleep 2
done
pct exec "$CTID" -- getent hosts download.technitium.com >/dev/null 2>&1 \
  || die "container ${CTID} can't resolve download.technitium.com - check IP/GATEWAY/VLAN/NAMESERVER"

log "Setting the container root password"
# Over stdin to chpasswd, not 'pct create --password', so it never shows up in a
# process list.
printf 'root:%s\n' "$ROOT_PASSWORD" | pct exec "$CTID" -- chpasswd \
  || die "setting the root password failed"

if [[ "$ROOT_SSH_PASSWORD" == "1" ]]; then
  log "Allowing root SSH login with the password"
  # Debian/Ubuntu default to PermitRootLogin prohibit-password (keys only). A drop-in
  # overrides it: sshd_config includes sshd_config.d/*.conf before its own settings.
  # The first value sshd reads wins, so the 10- prefix also beats later drop-ins such as
  # Ubuntu's 50-cloud-init.conf (PasswordAuthentication no).
  pct exec "$CTID" -- bash -c '
    set -e
    [ -x /usr/sbin/sshd ] || { apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq openssh-server; }
    mkdir -p /etc/ssh/sshd_config.d
    printf "PermitRootLogin yes\nPasswordAuthentication yes\n" > /etc/ssh/sshd_config.d/10-root-password-login.conf
    /usr/sbin/sshd -t
    systemctl try-restart ssh.service
  ' || die "enabling root SSH password login failed"
fi

# ---- install Technitium -----------------------------------------------------
log "Updating packages and installing curl, jq, dnsutils"
pct exec "$CTID" -- bash -c '
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get -y -qq upgrade
  apt-get -y -qq install curl ca-certificates jq dnsutils
'

log "Running the official Technitium installer"
pct exec "$CTID" -- bash -c 'curl -sSfL https://download.technitium.com/dns/install.sh | bash'

log "Waiting for the Technitium web service on :5380"
for _ in $(seq 1 60); do
  pct exec "$CTID" -- curl -fsS -o /dev/null "http://127.0.0.1:5380/" 2>/dev/null && break
  sleep 2
done
pct exec "$CTID" -- curl -fsS -o /dev/null "http://127.0.0.1:5380/" \
  || die "Technitium web service did not come up (pct exec ${CTID} -- systemctl status dns)"

# ---- configure through the API ----------------------------------------------
# Run curl inside the container and fail unless the API answers status=ok.
api() {
  local out
  out="$(pct exec "$CTID" -- curl -fsS "$@")" || die "API call failed: ${*: -1}"
  [[ "$(jq -r .status <<<"$out")" == "ok" ]] || die "API error: $(jq -c . <<<"$out")"
  printf '%s' "$out"
}

log "Logging in with the default admin/admin"
TOKEN="$(api -X POST "${API}/user/login" \
          --data-urlencode user=admin --data-urlencode pass=admin | jq -r .token)"
AUTH=(-H "Authorization: Bearer ${TOKEN}")

log "Changing the admin password"
# Password goes in over stdin so it never shows up in a process list.
printf '%s' "$ADMIN_PASSWORD" | pct exec "$CTID" -- curl -fsS "${AUTH[@]}" -X POST \
    "${API}/user/changePassword" --data-urlencode pass=admin --data-urlencode "newPass@-" \
  | jq -e '.status == "ok"' >/dev/null || die "changing the admin password failed"

log "Applying DNS settings"
settings=(
  --data-urlencode "dnsServerDomain=${DNS_SERVER_DOMAIN}"
  --data-urlencode "forwarders=${FORWARDERS}"
  --data-urlencode "forwarderProtocol=${FORWARDER_PROTOCOL}"
  --data-urlencode "recursion=${RECURSION}"
  --data-urlencode "enableBlocking=${ENABLE_BLOCKING}"
  --data-urlencode "useLocalTime=true"
)
[[ -n "$BLOCK_LIST_URLS" ]] && settings+=(--data-urlencode "blockListUrls=${BLOCK_LIST_URLS}")
api "${AUTH[@]}" -X POST "${API}/settings/set" "${settings[@]}" >/dev/null

if [[ -n "$RESTORE_BACKUP" ]]; then
  log "Restoring backup ${RESTORE_BACKUP}"
  pct push "$CTID" "$RESTORE_BACKUP" /root/technitium-backup.zip --perms 600
  restore_q="zones=true&allowedZones=true&blockedZones=true&dnsSettings=true&logSettings=true"
  restore_q+="&authConfig=true&apps=true&scopes=true&deleteExistingFiles=true"
  api "${AUTH[@]}" -X POST -F "file=@/root/technitium-backup.zip" \
      "${API}/settings/restore?${restore_q}" >/dev/null
  pct exec "$CTID" -- rm -f /root/technitium-backup.zip
  warn "Backup restored with authConfig=true: the admin password is now the one from the backup."
fi

pct exec "$CTID" -- curl -fsS "${AUTH[@]}" -X POST "${API}/user/logout" >/dev/null 2>&1 || true

# ---- smoke test -------------------------------------------------------------
log "Smoke test: resolving example.com through the new server"
if answer="$(pct exec "$CTID" -- dig +short +time=3 @127.0.0.1 example.com A)" && [[ -n "$answer" ]]; then
  echo "$answer"
else
  warn "dig returned nothing - check forwarders and the container's outbound DNS"
fi

# The wait loop above only proves the console answers on 127.0.0.1 inside the container.
# Check it from this node on the container's own IP, so a console bound to loopback only
# (Web Service Local Addresses = 127.0.0.1) fails here instead of after "Done".
log "Checking the web console from $(hostname) on http://${IP%/*}:5380"
console_ok=0
for _ in $(seq 1 10); do
  curl -fsS -o /dev/null -m 3 "http://${IP%/*}:5380/" 2>/dev/null && { console_ok=1; break; }
  sleep 2
done
if [[ $console_ok -eq 0 ]]; then
  listen="$(pct exec "$CTID" -- ss -Hltn 'sport = :5380' 2>/dev/null | awk '{print $4}' | paste -sd' ' -)"
  if [[ -n "$listen" ]] && ! grep -qvE '^(127\.0\.0\.1|\[::1\]):5380$' <<<"${listen// /$'\n'}"; then
    die "the web console listens on loopback only (${listen}). Set Settings > Web Service >
       Web Service Local Addresses to 0.0.0.0 and [::] (or the API: settings/set with
       webServiceLocalAddresses=0.0.0.0,[::]), then check: curl http://${IP%/*}:5380/"
  fi
  warn "the console isn't reachable from $(hostname) on ${IP%/*}:5380 (listening on: ${listen:-nothing})"
  warn "check routing/firewall between this node and VLAN ${VLAN:-untagged}, and: pct exec ${CTID} -- systemctl status dns"
fi

cat <<EOF

Done.
  Container : ${CTID} (${CT_HOSTNAME}) on $(hostname)
  DNS       : ${IP%/*}:53 (udp/tcp)
  Console   : http://${IP%/*}:5380  (user: admin)
  OS login  : root (pct enter ${CTID}, Proxmox console, or SSH$( [[ "$ROOT_SSH_PASSWORD" == "1" ]] && echo " with the root password or a key" || echo " with a key" ))

Next: see the "After install" section of docs/services/technitium-dns-lxc.md.
EOF
