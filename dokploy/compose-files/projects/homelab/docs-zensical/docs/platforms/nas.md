# UGREEN DXP2800 (NAS)

Two-bay NAS that gives the Proxmox cluster its NFS storage.

| | |
|---|---|
| Model | UGREEN NASync DXP2800 |
| OS | UGOS Pro, on Debian 12 (bookworm): its sshd reports `OpenSSH_9.2p1 Debian-2+deb12u6`. TODO: record the UGOS version |
| Disks | 2× 4 TB CMR HDD, RAID 1, plus an M.2 SSD cache. See [hardware](../inventory/hardware.md#storage) |
| IP | `192.168.20.2`, VLAN 20 (MikroTik gateway `192.168.20.1`) |
| Switch port | MikroTik `ether5`, access VLAN 20. See the [switch port map](../inventory/hardware.md#switch-port-map) |
| MAC | TODO: record it (needed for Wake-on-LAN, step 1 below) |
| Role | Proxmox NFS storage: `images_nas` (no guest disks on it) and `backups_nas` (backups, ISOs, templates). See [Proxmox → Storage](proxmox.md#storage) |
| Tailscale | Not on the tailnet (VLAN 20 isn't advertised) |
| SSH | On since 2026-12-20, port 22. Host key `ED25519 SHA256:F6HOWg3oHXR5XwkuWA7dq5Vg9lNe4yZwrCTbN4iqLwY` |

## Remote power on/off (planned)

**Status:** in progress since 2026-12-20. Done: SSH on (step 1). Next: Wake-on-LAN and the MAC (steps 0–2).

**Short answer: yes, both work.**

- **Off:** UGOS Pro has an SSH server (Control Panel → Terminal), and the admin user can `sudo`.
  [UpSnap](../services/upsnap.md) can shut the NAS down over SSH the same way it does the Proxmox
  nodes: a key that can only run a small wrapper script.
- **On:** the DXP2800 supports Wake-on-LAN (UGOS Pro setting, off by default). The catch is the
  VLAN. The NAS is on VLAN 20 and UpSnap on `pi-1` is on VLAN 10, and
  [a magic packet doesn't cross VLANs](../gotchas.md#proxmox-storage-network). The MikroTik has a leg on VLAN 20, so it can
  send the packet: UpSnap asks the MikroTik to do it over SSH.

```mermaid
flowchart LR
    user[Browser<br/>upsnap.home.capilabs.dev] --> upsnap[UpSnap<br/>pi-1 · VLAN 10]
    upsnap -->|wake: SSH, user upsnap<br/>/tool wol interface=vlan-20| mt[MikroTik<br/>192.168.10.1]
    mt -->|magic packet<br/>broadcast on VLAN 20<br/>ether5| nas[DXP2800<br/>192.168.20.2]
    upsnap -.->|shutdown: SSH, forced command<br/>nas-power poweroff| nas
    upsnap -.->|status: ping, routed 10 → 20| nas
```

### Ways to send the magic packet onto VLAN 20

| Option | How | Verdict |
|---|---|---|
| **A. MikroTik relay** | UpSnap's custom wake command SSHes to the MikroTik and runs `/tool wol interface=vlan-20 mac=…` | **Recommended.** No network change. The MikroTik is already the [manual fallback](../network/usb-2.5g-adapters.md#wake-on-lan-onboard-nics) for the nodes |
| B. `pi-1` gets a VLAN 20 leg | Trunk `ether7` (VLAN 10 untagged + 20 tagged), add `eth0.20` on the Pi; UpSnap then broadcasts on VLAN 20 itself | Works, but puts the management Pi on the storage VLAN and changes the Pi's network for one device |
| C. Directed broadcast | Static ARP `192.168.20.254 → ff:ff:ff:ff:ff:ff` on `vlan-20`, and send the packet to `192.168.20.254` (UDP 9) | No SSH to the router, but UpSnap's built-in wake can't target that address, so it still needs a custom command and a `wakeonlan` binary in the container (TODO: check whether the image has one) |

### Step 0 — Facts to collect first

```bash
# on the MikroTik: the NAS's MAC
/ip arp print where address=192.168.20.2

# on the MikroTik: RouterOS version (ed25519 SSH keys need RouterOS 7.x; TODO: confirm the minimum)
/system resource print

# on pi-1: can VLAN 10 reach the NAS (ping for UpSnap's status, SSH for shutdown)?
ping -c 3 192.168.20.2
nc -zv 192.168.20.2 22
```

If ping or port 22 fails, check the MikroTik firewall for a rule between VLAN 10 and VLAN 20
(`/ip firewall filter print`). TODO: record whether there are any inter-VLAN filter rules.

### Step 1 — UGOS Pro settings (web UI)

1. **Wake-on-LAN:** turn it on. TODO: record the exact menu path (it's under Control Panel →
   Hardware & Power, or the device connection settings on newer UGOS Pro releases).
2. **SSH:** Control Panel → Terminal → enable SSH, port 22. Done 2026-12-20. At first port 22
   refused connections even with the toggle on; it answered after the owner re-checked the setting.
   TODO: record what fixed it. Check with `nc -vz 192.168.20.2 22`.
3. **Power recovery** (start up when power comes back): record the current value. It matters for
   the [UPS plan](../open-items.md) more than for this one.
4. Record the admin user's name (`<nas-admin>` below) and the NAS's MAC on this page.

### Step 2 — Test Wake-on-LAN by hand

Shut the NAS down from the UGOS web UI, wait until it's off, then:

```bash
# on the MikroTik
/tool wol interface=vlan-20 mac=<NAS-MAC>
```

It should boot within a minute. Also test after pulling the power cord and plugging it back in: on
many NICs WoL only works after a clean shutdown, not after a power loss. TODO: record both results.

**First try, 2026-12-20: the NAS didn't wake.** Being worked through with the checks below. TODO:
record the cause.

```bash
# on the NAS (powered on), as <nas-admin>: the NIC's name, MAC and WoL state (want "Wake-on: g")
ip -br link
sudo ethtool <iface> | grep -i wake

# on the NAS: does the magic packet arrive? Leave running, send /tool wol from the MikroTik
sudo tcpdump -ni <iface> -e 'udp port 9 or ether proto 0x0842'

# on the MikroTik: the interface name, and the NAS port's link while the NAS is off
/interface vlan print
/interface ethernet monitor ether5 once
```

If `ether5` shows no link while the NAS is off, its NIC has no standby power and WoL can't work
whatever UGOS says: check the BIOS power options.

### Step 3 — Shutdown key on the NAS

Reuse UpSnap's existing key (`~/docker/upsnap/ssh/id_ed25519` on `pi-1`, see
[UpSnap → Shutdown](../services/upsnap.md#shutdown)). On the NAS it gets a forced command and
`from="192.168.10.2"`, so it can power the NAS off and do nothing else.

```bash
# on the NAS, as <nas-admin> after `sudo -i`
cat > /usr/local/sbin/nas-power <<'EOF'
#!/bin/sh
# Forced command for UpSnap's key. Only "check" and "poweroff" are allowed.
case "$SSH_ORIGINAL_COMMAND" in
  check)    echo "ok $(hostname)" ;;
  poweroff) sudo -n /usr/bin/systemd-run --on-active=3s /bin/systemctl poweroff >/dev/null && echo "powering off" ;;
  *)        echo "denied: $SSH_ORIGINAL_COMMAND" >&2; exit 1 ;;
esac
EOF
chmod 755 /usr/local/sbin/nas-power

# let <nas-admin> run only that one command as root without a password
echo '<nas-admin> ALL=(root) NOPASSWD: /usr/bin/systemd-run --on-active=3s /bin/systemctl poweroff' > /etc/sudoers.d/nas-power
chmod 440 /etc/sudoers.d/nas-power
visudo -cf /etc/sudoers.d/nas-power

# check the paths the rule uses
command -v systemd-run systemctl
```

Then, as `<nas-admin>` (not root):

```bash
# on the NAS, as <nas-admin>
mkdir -p ~/.ssh && chmod 700 ~/.ssh
echo 'restrict,from="192.168.10.2",command="/usr/local/sbin/nas-power" ssh-ed25519 AAAA...key... upsnap-shutdown' >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
```

Why `systemd-run --on-active=3s`: the same reason as on the nodes. UpSnap marks the shutdown as
failed if `ssh` exits non-zero, which it does when the NAS drops the session mid-command.

TODO: check that a UGOS Pro update keeps `/usr/local/sbin/nas-power`, `/etc/sudoers.d/nas-power`
and `~/.ssh/authorized_keys`. If an update wipes them, keep a copy on `pi-1` and re-run this step.

Add the NAS to UpSnap's `known_hosts` and test without shutting down:

```bash
# on pi-1
cd ~/docker/upsnap
ssh-keyscan -q -t ed25519 192.168.20.2 | sudo tee -a ssh/known_hosts
docker exec upsnap ssh -i /ssh/id_ed25519 -o BatchMode=yes -o UserKnownHostsFile=/ssh/known_hosts \
  -o StrictHostKeyChecking=yes -o ConnectTimeout=5 <nas-admin>@192.168.20.2 check
# expected: ok <nas hostname>
```

### Step 4 — Wake user on the MikroTik

A RouterOS user can't be limited to one command, so the limit is a group with few rights, an
address restriction, and key-only login.

```bash
# on pi-1: copy UpSnap's public key to the MikroTik
scp ~/docker/upsnap/ssh/id_ed25519.pub admin@192.168.10.1:upsnap.pub
```

```bash
# on the MikroTik
/user group add name=wol policy=ssh,read,test comment="UpSnap: /tool wol only"
/user add name=upsnap group=wol address=192.168.10.2/32 comment="UpSnap on pi-1, WoL relay"
/user ssh-keys import public-key-file=upsnap.pub user=upsnap
```

The router drops SSH from any interface not in its `LAN` list
([live firewall](../network/mikrotik.md#10-firewall-input-chain)), so `vlan-10`
(where `pi-1` lives) must be in `LAN`:

```bash
# on the MikroTik
/interface list member print where list=LAN
```

TODO: confirm the smallest policy set `/tool wol` accepts (start with `ssh,read,test`; add `write`
only if it's refused). The `upsnap` user gets no password, so it can only log in with the key.

```bash
# on pi-1: MikroTik host key, then a test wake (safe while the NAS is running)
cd ~/docker/upsnap
ssh-keyscan -q 192.168.10.1 | sudo tee -a ssh/known_hosts
docker exec upsnap ssh -i /ssh/id_ed25519 -o BatchMode=yes -o UserKnownHostsFile=/ssh/known_hosts \
  -o StrictHostKeyChecking=yes -o ConnectTimeout=5 upsnap@192.168.10.1 \
  '/tool wol interface=vlan-20 mac=<NAS-MAC>'
```

### Step 5 — UpSnap device

**New device → manual:**

| Field | Value |
|---|---|
| Name | `nas` (DXP2800) |
| IP | `192.168.20.2` (status by ping, routed from VLAN 10) |
| MAC | `<NAS-MAC>` |
| Netmask | `255.255.255.0` |
| Wake command | `ssh -i /ssh/id_ed25519 -o BatchMode=yes -o UserKnownHostsFile=/ssh/known_hosts -o StrictHostKeyChecking=yes -o ConnectTimeout=5 upsnap@192.168.10.1 '/tool wol interface=vlan-20 mac=<NAS-MAC>'` |
| Wake timeout | about 180 s (the NAS answers ping late in its boot). TODO: measure |
| Shutdown command | `ssh -i /ssh/id_ed25519 -o BatchMode=yes -o UserKnownHostsFile=/ssh/known_hosts -o StrictHostKeyChecking=yes -o ConnectTimeout=5 <nas-admin>@{{ DEVICE_IP }} poweroff` |
| Shutdown timeout | about 180 s. TODO: measure |

Without the custom wake command, UpSnap would broadcast to `192.168.20.255` from VLAN 10, and the
MikroTik drops it. TODO: confirm the field names in the UpSnap 5 device settings.

### Step 6 — Before shutting the NAS down

Guests keep running: all guest disks are on `local-lvm`, not on the NAS. But while it's off:

- `images_nas` and `backups_nas` show as inactive on every node, and **backup jobs to
  `backups_nas` fail.** Don't shut it down during a backup window:

    ```bash
    # on any Proxmox node: scheduled backup jobs and their times
    grep -A6 '^vzdump' /etc/pve/jobs.cfg
    ```

- **A VM with an ISO from `backups_nas` in its CD drive can hang** on NFS I/O. Eject ISOs first:

    ```bash
    # on any Proxmox node: guests with media from the NAS
    grep -l 'backups_nas:iso' /etc/pve/nodes/*/qemu-server/*.conf
    ```

- **Order for the whole lab:** off = guests → nodes → NAS; on = NAS → nodes, so NFS storage is
  there when the nodes come up. Proxmox remounts the NFS storage by itself once the NAS answers.

### Done when

- [ ] Wake from UpSnap boots the NAS (from a clean shutdown, and TODO: after a power loss).
- [ ] Shutdown from UpSnap powers the NAS off and UpSnap shows it as off without a timeout.
- [ ] `check` works, and any other command over the key prints `denied`.
- [ ] The `upsnap` MikroTik user can't log in from any address but `192.168.10.2`.
- [ ] This page updated with the MAC, admin user, menu paths and timeouts, and the plan marked done.
