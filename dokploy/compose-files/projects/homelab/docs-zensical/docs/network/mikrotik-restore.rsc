########################################################################
# MikroTik CRS310-8G+2S+IN - RESTORE SCRIPT (rebuild after a wipe)
#
# Source: live "/export terse", 2026-12-20 23:27, RouterOS 7.25.3,
# plus /user, /interface list member, /interface bridge vlan/host,
# /ip address, /ip route and /system device-mode output (2026-12-20/21).
# Checked against the export of 2026-12-21 00:28 (network/mikrotik.rsc):
# same config. Re-check after every router change.
# Binary backup of the same state: crs310.backup (2026-12-21 00:30) -
# for Option A below.
#
# This file mirrors the live router after the cleanup of 2026-12-21:
#   - 192.168.1.2/24 moved from `ether2` (a bridge port) to `bridge`
#   - removed the inactive dhcp-client on ether7 ("client1")
#   - removed the duplicate "accept in-interface=vlan-10" input rule and
#     the "drop in-interface-list=!all" rule (it matched nothing)
# Left out on purpose: the default /interface ovpn-server entry (RouterOS
# creates it by itself).
# Checked after the cleanup (2026-12-21): /ip address print (192.168.1.2
# on bridge) and /ip firewall filter print (7 input rules) match this
# file; /ping 1.1.1.1 from the router works.
#
# No secrets in here. Passwords come from Infisical:
#   admin password -> infisical:/homelab/network/mikrotik-admin-password
#
# ---------------------------------------------------------------------
# HOW TO RESTORE
#
# Option A - same physical router, binary backup available (fastest,
# restores everything including users and passwords):
#   /system backup load name=crs310.backup
#
# Option B - new or wiped router (this script):
#   1. Connect by WinBox over MAC, or by cable to a spare port. Log in as
#      admin (default password: the sticker on the unit).
#   2. Upgrade RouterOS to 7.25.x or newer first (this file uses 7.25 syntax),
#      then the boot firmware:  /system routerboard upgrade  + reboot.
#   3. Upload this file:  scp mikrotik-restore.rsc admin@<router-ip>:
#   4. Reset with no default config and run this file once it is up:
#        /system reset-configuration no-defaults=yes skip-backup=yes \
#            run-after-reset=mikrotik-restore.rsc
#      (or on an already-empty router:  /import mikrotik-restore.rsc)
#   5. Set the admin password (from Infisical):  /password
#   6. Check /system device-mode print shows mode=advanced (it is not
#      part of the config; changing it needs a button press on the unit).
#   7. Run the checks at the end of this file.
#
# Not on this router, check them separately after a rebuild:
#   - Home router (192.168.1.1): Telefonica/Movistar "Router WiFi 6 Plus",
#     model GPT-2742GX4X5v6, firmware GL_g2.5_100XNT0b23_2, MAC
#     2C:96:82:A3:2B:B8 (seen on ether1). Needs static routes for
#     192.168.10.0/24, .20.0/24, .30.0/24 and .40.0/24 via 192.168.1.2
#     (present, 2026-12-21). Admin password: sticker under the router
#     unless changed. TODO: store it in Infisical
#     (infisical:/homelab/network/home-router-admin-password).
#   - SODOLA (192.168.1.3): port 8 trunk, native VLAN 1, tagged 10 + 40;
#     ports 1-3 (onboard NICs) and port 4 (pi-1) access VLAN 10.
########################################################################

# Give the interfaces time to come up when run via run-after-reset.
:delay 15s

# --- 0. System -------------------------------------------------------
/system identity set name=CRS310
/system clock set time-zone-name=America/Bogota

# --- 1. Interface lists ----------------------------------------------
# Live, but no firewall rule uses them any more. WARNING: LAN holds the
# bridge PORTS. The firewall sees traffic as coming from `bridge` or
# `vlan-XX`, never from a port, so "drop in-interface-list=!LAN" drops
# ALL management. That rule caused the 2026-12-20 lockout. Don't reuse
# these lists in firewall rules as they are.
/interface list
add name=WAN
add name=LAN
/interface list member
add list=WAN interface=ether1
add list=LAN interface=ether2
add list=LAN interface=ether3
add list=LAN interface=ether4
add list=LAN interface=ether5
add list=LAN interface=ether6
add list=LAN interface=ether7
add list=LAN interface=ether8
add list=LAN interface=sfp-sfpplus1
add list=LAN interface=sfp-sfpplus2

/interface detect-internet set detect-interface-list=all

# --- 2. Bridge and ports (vlan-filtering stays off until step 5) -----
# admin-mac pins the bridge MAC to the original unit's. On a replacement
# unit keep it (the lab keeps seeing the same gateway MAC) unless the old
# unit is still on the network.
/interface bridge
add name=bridge admin-mac=04:F4:1C:0C:60:A2 auto-mac=no vlan-filtering=no comment=defconf

# pvid is 1 unless set.
/interface bridge port
add bridge=bridge interface=ether1 comment="uplink to home router"
add bridge=bridge interface=ether2 comment="pvemaster1 (HP Elite Mini 800 G9) - trunk"
add bridge=bridge interface=ether3 comment="pvenode1 (Dell OptiPlex) - trunk"
# ether4: no link on 2026-12-21 (pvenode2 off or unplugged).
add bridge=bridge interface=ether4 comment="pvenode2 (HP Pro Mini) - trunk"
add bridge=bridge interface=ether5 pvid=20 comment="UGREEN DXP2800 NAS - access VLAN20"
add bridge=bridge interface=ether6 comment=KVM
# ether7: empty (no link), plain VLAN 1 port. pi-1 is NOT here: its MAC
# (98:fe:54:19:79:69) is learned on ether8, VLAN 10: it is on SODOLA
# port 4 (access VLAN 10), 2026-12-21.
add bridge=bridge interface=ether7 comment=defconf
add bridge=bridge interface=ether8 comment=defconf
add bridge=bridge interface=sfp-sfpplus1 comment=defconf
add bridge=bridge interface=sfp-sfpplus2 comment=defconf

# --- 3. VLAN table ---------------------------------------------------
# ether8 (SODOLA) carries VLAN 10 for pi-1 (SODOLA port 4) and the
# onboard NICs (SODOLA ports 1-3, WoL). The only MAC seen on VLAN 40 via
# ether8 is the SODOLA's own (1C:2A:A3:2F:71:6D, also on VLAN 1).
# TODO: if no SODOLA port is on VLAN 40 any more, drop ether8 from VLAN 40
# here and on the router, and VLAN 40 from SODOLA port 8.
/interface bridge vlan
add bridge=bridge vlan-ids=1  comment="VLAN1 - DEFAULT" \
    untagged=bridge,ether1,ether2,ether3,ether4,ether6,ether7,ether8,sfp-sfpplus1,sfp-sfpplus2
add bridge=bridge vlan-ids=10 comment=VLAN10-MGMT tagged=bridge,ether2,ether3,ether4,ether8
add bridge=bridge vlan-ids=20 comment=VLAN20-NAS  tagged=bridge,ether2,ether3,ether4 untagged=ether5
add bridge=bridge vlan-ids=30 comment=VLAN30-K8S  tagged=bridge,ether2,ether3,ether4
add bridge=bridge vlan-ids=40 comment="VLAN40 - APPS" tagged=bridge,ether2,ether3,ether4,ether8

# --- 4. VLAN interfaces (L3) -----------------------------------------
/interface vlan
add name=vlan-10 interface=bridge vlan-id=10 comment=VLAN10-MGMT
add name=vlan-20 interface=bridge vlan-id=20 comment=VLAN20-NAS
add name=vlan-30 interface=bridge vlan-id=30 comment=VLAN30-K8S
add name=vlan-40 interface=bridge vlan-id=40 comment="VLAN40 - APPS"

# --- 5. Turn VLAN filtering on (after the table is complete) ---------
/interface bridge set bridge vlan-filtering=yes

# --- 6. IP addresses -------------------------------------------------
/ip address
add address=192.168.1.2/24  interface=bridge  comment="Switch mgmt on existing LAN"
add address=192.168.10.1/24 interface=vlan-10 comment="VLAN-10 - MNT"
add address=192.168.20.1/24 interface=vlan-20 comment="VLAN-20 - NAS"
add address=192.168.30.1/24 interface=vlan-30 comment="VLAN-30 - K8S"
add address=192.168.40.1/24 interface=vlan-40 comment="VLAN40 - APPS"

# --- 7. Default route ------------------------------------------------
/ip route
add dst-address=0.0.0.0/0 gateway=192.168.1.1 comment="Default route via existing home router"

# --- 8. NAT ----------------------------------------------------------
/ip firewall nat
add chain=srcnat src-address=192.168.10.0/24 out-interface=bridge action=masquerade comment="mgmt -> internet"
add chain=srcnat src-address=192.168.20.0/24 out-interface=bridge action=masquerade comment="storage -> internet"
add chain=srcnat src-address=192.168.30.0/24 out-interface=bridge action=masquerade comment="k8s -> internet"
add chain=srcnat src-address=192.168.40.0/24 out-interface=bridge action=masquerade comment="apps -> internet"

# --- 9. DHCP (VLANs 10-40) -------------------------------------------
/ip pool
add name=pool-mgmt    ranges=192.168.10.100-192.168.10.200 comment=pool-mgmt
add name=pool-storage ranges=192.168.20.100-192.168.20.200 comment=pool-storage
add name=pool-k8s     ranges=192.168.30.100-192.168.30.200 comment=pool-k8s
add name=pool-apps    ranges=192.168.40.100-192.168.40.200 comment=pool-apps

/ip dhcp-server
add name="dhcp1 - VLAN10 - MGMT" interface=vlan-10 address-pool=pool-mgmt    lease-time=1d comment="dhcp1 - VLAN10 - MGMT"
add name="dhcp2 - VLAN20 - NAS"  interface=vlan-20 address-pool=pool-storage lease-time=1d comment="dhcp2 - VLAN20 - NAS"
add name="dhcp3 - VLAN30 - K8S"  interface=vlan-30 address-pool=pool-k8s     lease-time=1d comment="dhcp3 - VLAN30 - K8S"
add name="dhcp4-VLAN40 - APPS"   interface=vlan-40 address-pool=pool-apps    lease-time=1d comment="dhcp4-VLAN40 - APPS"

/ip dhcp-server network
add address=192.168.10.0/24 gateway=192.168.10.1 dns-server=192.168.10.2,192.168.10.3,192.168.10.4
add address=192.168.20.0/24 gateway=192.168.20.1 dns-server=192.168.10.2,192.168.10.3,192.168.10.4
add address=192.168.30.0/24 gateway=192.168.30.1 dns-server=192.168.10.2,192.168.10.3,192.168.10.4
add address=192.168.40.0/24 gateway=192.168.40.1 dns-server=192.168.10.2,192.168.10.3,192.168.10.4

# No static leases on the live router (2026-12-20).

# --- 10. Router's own DNS resolver -----------------------------------
/ip dns
set allow-remote-requests=yes servers=8.8.8.8,1.1.1.1

# --- 10b. Static ARP entry for the NAS (Wake-on-LAN) ----------------
# Added 2026-12-21, after the 2026-12-20 export. Lets UpSnap's unicast
# magic packet reach the NAS while it is off. See platforms/nas.md.
/ip arp
add address=192.168.20.2 mac-address=6C:1F:F7:E2:E7:D6 interface=vlan-20

# --- 11. Input firewall ----------------------------------------------
# Rebuilt by hand on 2026-12-20 (22:46-22:55) over WinBox-by-MAC, after
# the "drop !LAN" lockout. Management is allowed from VLAN 1 (`bridge`)
# and VLAN 10, dropped from VLANs 20/30/40. Anything else (e.g. a
# future interface) is allowed: there is no catch-all drop.
# No forward-chain rules: every VLAN can reach every other VLAN.
/ip firewall filter
add chain=input action=accept connection-state=established,related
add chain=input action=accept protocol=icmp
add chain=input action=accept in-interface=bridge
add chain=input action=accept in-interface=vlan-10 comment="Accept from MGMT VLAN"
add chain=input action=drop in-interface=vlan-20 comment="no switch mgmt from storage VLAN"
add chain=input action=drop in-interface=vlan-30 comment="no switch mgmt from k8s VLAN"
add chain=input action=drop in-interface=vlan-40 comment="no switch mgmt from apps VLAN"

# --- 12. Services ----------------------------------------------------
# Hardened by the owner on 2026-12-21. www-ssl stays off (default).
# reverse-proxy (443) is left at its default (on, no address limit).
# If something can't reach the router, see network/mikrotik.md, section 11.
/ip service disable telnet,ftp,api,api-ssl
/ip service set ssh,winbox,www address=192.168.1.0/24,192.168.10.0/24

# --- 13. Users -------------------------------------------------------
# Live: only `admin` (group full), no SSH keys, no certificates.
# admin: set the password by hand from Infisical (step 5 above).
# upsnap: planned, not live yet. See platforms/nas.md, Step 4.
# /user group add name=wol policy=ssh,read,test comment="UpSnap: /tool wol only"
# /user add name=upsnap group=wol address=192.168.10.2/32 comment="UpSnap on pi-1, WoL relay"
# /user ssh-keys import public-key-file=upsnap.pub user=upsnap

########################################################################
# CHECKS after the restore
#   /interface bridge port print
#   /interface bridge vlan print
#   /interface vlan print
#   /ip address print          (no "I" = invalid flag on any line)
#   /ip route print            (default route active, flag "A")
#   /ip dhcp-server print
#   /ip firewall filter print
#   /ip service print
#   /ip arp print where address=192.168.20.2   (no D flag = static)
#   /ping 192.168.1.1 count=3
#   /ping 1.1.1.1 count=3
# From a VLAN 1 workstation: ping 192.168.10.1, then ssh admin@192.168.1.2
# From pi-1: ping 192.168.1.1 and 1.1.1.1 (inter-VLAN + internet)
########################################################################
