# UGREEN DXP2800 (NAS)

Two-bay NAS that gives the Proxmox cluster its NFS storage.

| | |
|---|---|
| Model | UGREEN NASync DXP2800 |
| OS | UGOS Pro, on Debian 12 (bookworm): its sshd reports `OpenSSH_9.2p1 Debian-2+deb12u6`. TODO: record the UGOS version |
| Hostname | `DXP2800-305D` |
| Disks | 2× 4 TB CMR HDD, RAID 1, plus an M.2 SSD cache. See [hardware](../inventory/hardware.md#storage) |
| IP | `192.168.20.2`, VLAN 20 (MikroTik gateway `192.168.20.1`) |
| NIC / MAC | `eth0`, `6c:1f:f7:e2:e7:d6` (the only network port; NFS and Wake-on-LAN both use it) |
| Switch port | MikroTik `ether5`, access VLAN 20. See the [switch port map](../inventory/hardware.md#switch-port-map) |
| Role | Proxmox NFS storage: `images_nas` (no guest disks on it) and `backups_nas` (backups, ISOs, templates). See [Proxmox → Storage](proxmox.md#storage) |
| Backups from `pi-1` | NFS share `/volume1/restic_backups` for [Backrest](../pi-1/backrest.md), exported to `192.168.10.2` only |
| Tailscale | Not on the tailnet (VLAN 20 isn't advertised) |
| SSH | On since 2026-12-20, port 22. Host key `ED25519 SHA256:F6HOWg3oHXR5XwkuWA7dq5Vg9lNe4yZwrCTbN4iqLwY`. Admin user `wol_user` |
| Wake-on-LAN | On (UGOS setting). `ethtool eth0`: `Supports Wake-on: pumbg`, `Wake-on: g` |
| Remote power | [UpSnap](../services/upsnap.md) wakes it and shuts it down, since 2026-12-21. See [Remote power on/off](#remote-power-onoff) |

## Remote power on/off

**Status:** working since 2026-12-21. Wake and shutdown from UpSnap both tested by the owner on
2026-12-21.

- **On:** UpSnap's normal (built-in) wake. The NAS is on VLAN 20 and UpSnap on `pi-1` is on
  VLAN 10, and [a broadcast magic packet doesn't cross VLANs](../gotchas.md#proxmox-storage-network).
  So UpSnap sends it **unicast to `192.168.20.2`** (netmask `255.255.255.255` on the device), the
  MikroTik routes it like any other packet, and a **static ARP entry** on the router lets it deliver
  the packet to the NAS's MAC while the NAS is off.
- **Off:** UpSnap's existing SSH key logs in as `wol_user`. The key can only run
  `/usr/local/sbin/nas-power` (`check` or `poweroff`), the same pattern as on the
  [Proxmox nodes](../services/upsnap.md#shutdown). UGOS forces its own command on every SSH login,
  so an sshd drop-in overrides that for this one connection ([step 4](#step-4-override-ugoss-forcecommand-for-upsnap)).
- **Status:** UpSnap pings `192.168.20.2`, routed from VLAN 10.

```mermaid
flowchart LR
    user[Browser<br/>upsnap.home.capilabs.dev] --> upsnap[UpSnap<br/>pi-1 · 192.168.10.2 · VLAN 10]
    upsnap -->|wake: magic packet, UDP<br/>unicast to 192.168.20.2| mt[MikroTik<br/>routes 10 → 20]
    mt -->|static ARP<br/>192.168.20.2 → 6c:1f:f7:e2:e7:d6<br/>out ether5| nas[DXP2800<br/>192.168.20.2]
    upsnap -.->|shutdown: SSH wol_user<br/>forced command nas-power poweroff| nas
    upsnap -.->|status: ping| nas
```

### Why the static ARP entry

To deliver a packet to `192.168.20.2`, the router asks on VLAN 20 "who has 192.168.20.2?" and sends
the packet to the MAC that answers. It only remembers the answer for a short time. While the NAS is
off nothing answers, so the router drops the magic packet and the sleeping NIC never sees it. The
static entry makes the router remember the NAS's MAC permanently, so the packet reaches `ether5` and
the NIC wakes the NAS.

Side effects: none on other traffic (same IP, same MAC). If the NAS's NIC ever changes (a
replacement NAS), update the entry, or other VLANs can't reach the NAS.

### Options that were considered

| Option | How | Verdict |
|---|---|---|
| **A. Static ARP + unicast** | One `/ip arp` entry on the MikroTik; UpSnap's built-in wake with netmask `255.255.255.255` | **Chosen (2026-12-21).** One line on the router, no accounts, no custom wake command |
| B. MikroTik SSH relay | An `upsnap` user on the router (group with `ssh,read,test`, key only, from `192.168.10.2`); UpSnap's wake command runs `/tool wol interface=vlan-20 …` over SSH | Not used: owner didn't want a user on the router. Never applied |
| C. A Proxmox node relays it | `wake-nas` verb in the nodes' `upsnap-ssh` script running `etherwake -i vmbr1.20 …` (the nodes have VLAN 20 legs) | Not used: owner didn't want the nodes involved, and it needs a running node. Never applied |
| D. `pi-1` gets a VLAN 20 leg | Trunk `ether7`, add `eth0.20` on the Pi | Not used: changes the router port and puts the management Pi on the storage VLAN |
| E. Directed broadcast | Static ARP `192.168.20.254 → ff:ff:ff:ff:ff:ff` on `vlan-20` | Not used: also a router change, and needs a custom wake command |
| F. Unicast without the ARP entry | UpSnap netmask `255.255.255.255` only | Not reliable: works only while the router still remembers the NAS's MAC, a few minutes after it powers off |

### Step 1 — UGOS Pro settings (web UI)

1. **Wake-on-LAN:** on. Check on the NAS: `sudo ethtool eth0 | grep -i wake` shows `Wake-on: g`.
   TODO: record the exact menu path.
2. **SSH:** Control Panel → Terminal → enable SSH, port 22. Done 2026-12-20. At first port 22
   refused connections even with the toggle on; it answered after the owner re-checked the setting.
   TODO: record what fixed it. Check with `nc -vz 192.168.20.2 22`.
3. **Power recovery** (start up when power comes back): TODO: record the current value. It matters
   for the [UPS plan](../open-items.md).

`wol_user` is in UGOS's `admin` group, so it has full `sudo`. TODO: decide whether it can leave
`admin` (the sudo rule in step 3 names the user, and the drop-in in step 4 doesn't depend on the
group), and test SSH login from the workstation before relying on it; UGOS may require `admin` for
SSH.

### Step 2 — Static ARP entry on the MikroTik

Done 2026-12-21.

```bash
# on the MikroTik
/ip arp add address=192.168.20.2 mac-address=6C:1F:F7:E2:E7:D6 interface=vlan-20
/ip arp print where address=192.168.20.2
# expected: flags "C" only (no "D" = static), STATUS permanent
```

If `add` complains that the entry exists (the dynamic one), turn that one static instead:
`/ip arp make-static [find address=192.168.20.2]`. To undo: `/ip arp remove [find address=192.168.20.2]`.
Also listed on the [MikroTik page](../network/mikrotik.md#wake-on-lan-from-the-router).

### Step 3 — Shutdown key on the NAS

Reuses UpSnap's key (`~/docker/upsnap/ssh/id_ed25519` on `pi-1`, comment `upsnap-shutdown`, see
[UpSnap → Shutdown](../services/upsnap.md#shutdown)). Done 2026-12-20.

```bash
# on the NAS, as wol_user after `sudo -i`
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

# let wol_user run only that one command as root without a password
echo 'wol_user ALL=(root) NOPASSWD: /usr/bin/systemd-run --on-active=3s /bin/systemctl poweroff' > /etc/sudoers.d/nas-power
chmod 440 /etc/sudoers.d/nas-power
visudo -cf /etc/sudoers.d/nas-power
```

Then, as `wol_user` (not root), with the public key from `cat ~/docker/upsnap/ssh/id_ed25519.pub` on `pi-1`:

```bash
# on the NAS, as wol_user
mkdir -p ~/.ssh && chmod 700 ~/.ssh
echo 'restrict,from="192.168.10.2",command="/usr/local/sbin/nas-power" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKNKFH2IMYlMIEtY0kDdVp3nQNn2VD2fjy+OV4Jmjd6P upsnap-shutdown' >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
cat -n ~/.ssh/authorized_keys     # one line, starting with restrict,from=…
```

Why `systemd-run --on-active=3s`: the same reason as on the nodes. UpSnap marks the shutdown as
failed if `ssh` exits non-zero, which it does when the NAS drops the session mid-command.

**On its own this isn't enough on UGOS:** the first `check` test failed with
`/bin/bash: line 1: check: command not found`, because UGOS's `ForceCommand` replaces the key's
`command=`. Step 4 fixes that.

### Step 4 — Override UGOS's ForceCommand for UpSnap

UGOS's `/etc/ssh/sshd_config` (line 123) has `ForceCommand /etc/ssh/force_command.sh` for every
login. sshd's `ForceCommand` wins over `command=` in `authorized_keys`, so `nas-power` never ran.
UGOS's script:

- runs **any** command (`exec "$SHELL" -c "$SSH_ORIGINAL_COMMAND"`) or an interactive shell for
  users in the `admin` or `root` group, which includes `wol_user`;
- for other users allows only `rsync`, `scp`, `sftp-server` and `internal-sftp`, and refuses
  everything else (`/usr/sbin/nologin-origin`).

So before this step, UpSnap's key had a full shell as `wol_user`.

The fix is a drop-in. `sshd_config` includes `/etc/ssh/sshd_config.d/*.conf` on line 12, before
UGOS's line 123, and sshd keeps the first value it reads for a setting, so the drop-in's
`ForceCommand` wins. A `Match` block in an included file ends with that file. Done 2026-12-20:

```bash
# on the NAS, as wol_user. Keep the current SSH session open while doing this.
sudo tee /etc/ssh/sshd_config.d/50-upsnap.conf >/dev/null <<'EOF'
# UpSnap on pi-1: power check/off only.
# Overrides UGOS's ForceCommand /etc/ssh/force_command.sh (sshd_config line 123),
# which lets admin users run any command.
Match User wol_user Address 192.168.10.2
    ForceCommand /usr/local/sbin/nas-power
EOF

sudo sshd -t && echo "config OK"
# from pi-1: should be /usr/local/sbin/nas-power
sudo sshd -T -C user=wol_user,host=pi-1,addr=192.168.10.2 | grep -i '^forcecommand'
# from anywhere else: should still be /etc/ssh/force_command.sh
sudo sshd -T -C user=wol_user,host=other,addr=192.168.10.50 | grep -i '^forcecommand'

sudo systemctl reload ssh
```

Side effect: **every** SSH login as `wol_user` from `pi-1` gets `nas-power`, not only UpSnap's key.
For a shell on the NAS, connect from the workstation.

TODO: check whether a UGOS Pro update, or turning SSH off and on in the UI, rewrites `sshd_config`
or clears `sshd_config.d/`, `/usr/local/sbin/nas-power`, `/etc/sudoers.d/nas-power` or
`~/.ssh/authorized_keys`. If the drop-in is lost, UpSnap's key gets a full shell again. Check after
every update:

```bash
# on the NAS
ls -l /etc/ssh/sshd_config.d/50-upsnap.conf /usr/local/sbin/nas-power /etc/sudoers.d/nas-power
sudo sshd -T -C user=wol_user,host=pi-1,addr=192.168.10.2 | grep -i '^forcecommand'
```

### Step 5 — Test from pi-1 without shutting down

```bash
# on pi-1: trust the NAS's host key (done 2026-12-20)
cd ~/docker/upsnap
ssh-keyscan -q -t ed25519 192.168.20.2 | sudo tee -a ssh/known_hosts

# should print: ok DXP2800-305D
docker exec upsnap ssh -i /ssh/id_ed25519 -o BatchMode=yes -o UserKnownHostsFile=/ssh/known_hosts -o StrictHostKeyChecking=yes -o ConnectTimeout=5 wol_user@192.168.20.2 check

# should print: denied: hostname
docker exec upsnap ssh -i /ssh/id_ed25519 -o BatchMode=yes -o UserKnownHostsFile=/ssh/known_hosts -o StrictHostKeyChecking=yes -o ConnectTimeout=5 wol_user@192.168.20.2 hostname
```

Both passed on 2026-12-20. Paste each command as one line: when a `\` continuation broke, the Pi's
shell ran `check` on its own.

The client also prints `** WARNING: connection is not using a post-quantum key exchange algorithm`:
the container's OpenSSH is newer than the NAS's 9.2. Harmless, it goes to stderr. Newer clients can
silence it with `-o WarnWeakCrypto=no`. TODO: check the container's `ssh` accepts that option
before adding it.

### Step 6 — UpSnap device

**New device → manual** (2026-12-21):

| Field | Value |
|---|---|
| Name | `nas` |
| IP | `192.168.20.2` |
| MAC | `6C:1F:F7:E2:E7:D6` |
| Netmask | `255.255.255.255`, so UpSnap sends the magic packet to `192.168.20.2` itself instead of a broadcast |
| Wake command | empty (built-in wake) |
| Wake timeout | TODO: measure and record (the NAS answers ping late in its boot) |
| Shutdown command | `ssh -i /ssh/id_ed25519 -o BatchMode=yes -o UserKnownHostsFile=/ssh/known_hosts -o StrictHostKeyChecking=yes -o ConnectTimeout=5 wol_user@{{ DEVICE_IP }} poweroff` |
| Shutdown timeout | about 180 s suggested. TODO: record the value set and the measured time |

With the usual `255.255.255.0`, UpSnap would broadcast to `192.168.20.255` from VLAN 10, and the
router doesn't pass that on.

### Before shutting the NAS down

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

### Fallback: wake from the router

If `pi-1` or UpSnap is down:

```bash
# on the MikroTik
/tool wol interface=vlan-20 mac=6C:1F:F7:E2:E7:D6
```

Tested 2026-12-20: it woke the NAS from a clean shutdown. It sends a raw Wake-on-LAN frame
(EtherType `0x0842`) as a broadcast on VLAN 20, so it doesn't need the ARP entry.

### Troubleshooting Wake-on-LAN

The first `/tool wol` test on 2026-12-20 didn't wake the NAS. The checks below then showed the NIC
armed (`Wake-on: g`), the MAC the same on the NAS, in the router's ARP table and in the command, and
the packet arriving; a second try with `6C:1F:F7:E2:E7:D6` woke it. The likely cause of the first
failure is a mistyped MAC (it was entered before the real one was known). TODO: not proven.

```bash
# on the NAS (powered on): NIC name, MAC and WoL state (want "Wake-on: g")
ip -br link
sudo ethtool eth0 | grep -i wake

# on the MikroTik: the MAC the router has for the NAS, and the VLAN interface names
/ip arp print where address=192.168.20.2
/interface vlan print

# on the MikroTik, NAS off: the port should keep its link (no link = no standby power to the NIC,
# check the BIOS power options)
/interface ethernet monitor ether5 once
```

**Does the magic packet reach the NAS?** UGOS has no `tcpdump`. This sniffer uses only `python3`
and prints any frame on `eth0` that carries the magic pattern for the NAS's MAC, whether it comes as
UDP or as a raw `0x0842` frame. Leave it running, send the wake, stop with Ctrl-C:

```bash
# on the NAS
sudo python3 - <<'EOF'
import socket
mac = bytes.fromhex("6c1ff7e2e7d6")
magic = b"\xff"*6 + mac*16
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0003))
s.bind(("eth0", 0))
print("listening on eth0 for", mac.hex(":"))
while True:
    f = s.recv(65535)
    if magic in f:
        print("MAGIC PACKET from", f[6:12].hex(":"), "ethertype", f[12:14].hex(), "len", len(f))
EOF
```

On 2026-12-20, `/tool wol` from the router showed up as
`MAGIC PACKET from 04:f4:1c:0c:60:a2 ethertype 0842 len 116` (`04:f4:1c:0c:60:a2` is the router's
VLAN interfaces' MAC). Alternative with Docker:
`sudo docker run --rm --net=host nicolaka/netshoot tcpdump -ni eth0 -e 'udp port 9 or ether proto 0x0842'`.

| Symptom | Cause | Fix |
|---|---|---|
| `check` over the key prints `/bin/bash: line 1: check: command not found` | UGOS's `ForceCommand` overrides `command=`, and the key gets a shell | [Step 4](#step-4-override-ugoss-forcecommand-for-upsnap); check the drop-in is still there after a UGOS update |
| UpSnap's wake does nothing, `/tool wol` from the router works | ARP entry gone or wrong, or netmask not `255.255.255.255` | `/ip arp print where address=192.168.20.2` must show `permanent` with the NAS's MAC |
| `Host key verification failed` from UpSnap | NAS host key not in `~/docker/upsnap/ssh/known_hosts` (stored per IP) | Step 5 keyscan |
| `Permission denied (publickey)` | Key line missing or mangled (curly quotes from a paste), or `from=` isn't `192.168.10.2` | `cat -n ~/.ssh/authorized_keys` on the NAS |

### Done when

- [x] Wake from UpSnap boots the NAS from a clean shutdown (2026-12-21).
- [ ] Wake after a power loss (pull the cord, plug it back in, then wake). TODO.
- [x] Shutdown from UpSnap powers the NAS off and UpSnap shows it as off (2026-12-21).
- [x] `check` works over the key, and any other command prints `denied` (2026-12-20).
- [ ] Wake and shutdown timeouts measured and recorded. TODO.
- [ ] UGOS WoL menu path and power-recovery setting recorded. TODO.
