# 2026-12-21 00:28:54 by RouterOS 7.25.3
# software id = NDQP-QSTA
#
# model = CRS310-8G+2S+
# serial number = HJH0AZ5YDP7
/interface list
add name=WAN
add name=LAN
/interface detect-internet
set detect-interface-list=all
/ip dhcp-server network
add address=192.168.10.0/24 dns-server=192.168.10.2,192.168.10.3,192.168.10.4 \
    gateway=192.168.10.1
add address=192.168.20.0/24 dns-server=192.168.10.2,192.168.10.3,192.168.10.4 \
    gateway=192.168.20.1
add address=192.168.30.0/24 dns-server=192.168.10.2,192.168.10.3,192.168.10.4 \
    gateway=192.168.30.1
add address=192.168.40.0/24 dns-server=192.168.10.2,192.168.10.3,192.168.10.4 \
    gateway=192.168.40.1
/ip pool
add comment=pool-mgmt name=pool-mgmt ranges=192.168.10.100-192.168.10.200
add comment=pool-storage name=pool-storage ranges=\
    192.168.20.100-192.168.20.200
add comment=pool-k8s name=pool-k8s ranges=192.168.30.100-192.168.30.200
add comment=pool-apps name=pool-apps ranges=192.168.40.100-192.168.40.200
/ip service
set ftp disabled=yes
set ssh available-from=192.168.1.0/24,192.168.10.0/24
set telnet disabled=yes
set www available-from=192.168.1.0/24,192.168.10.0/24
set winbox available-from=192.168.1.0/24,192.168.10.0/24
set api disabled=yes
set api-ssl disabled=yes
/interface bridge
add admin-mac=04:F4:1C:0C:60:A2 auto-mac=no comment=defconf name=bridge \
    vlan-filtering=yes
/interface vlan
add comment=VLAN10-MGMT interface=bridge name=vlan-10 vlan-id=10
add comment=VLAN20-NAS interface=bridge name=vlan-20 vlan-id=20
add comment=VLAN30-K8S interface=bridge name=vlan-30 vlan-id=30
add comment="VLAN40 - APPS" interface=bridge name=vlan-40 vlan-id=40
/interface list member
add interface=ether1 list=WAN
add interface=ether2 list=LAN
add interface=ether3 list=LAN
add interface=ether4 list=LAN
add interface=ether5 list=LAN
add interface=ether6 list=LAN
add interface=ether7 list=LAN
add interface=ether8 list=LAN
add interface=sfp-sfpplus1 list=LAN
add interface=sfp-sfpplus2 list=LAN
/interface ovpn-server server
add mac-address=FE:48:83:06:0F:B8 name=ovpn-server1
/ip address
add address=192.168.10.1/24 comment="VLAN-10 - MNT" interface=vlan-10 \
    network=192.168.10.0
add address=192.168.20.1/24 comment="VLAN-20 - NAS" interface=vlan-20 \
    network=192.168.20.0
add address=192.168.30.1/24 comment="VLAN-30 - K8S" interface=vlan-30 \
    network=192.168.30.0
add address=192.168.1.2/24 comment="Switch mgmt on existing LAN" interface=\
    bridge network=192.168.1.0
add address=192.168.40.1/24 comment="VLAN40 - APPS" interface=vlan-40 \
    network=192.168.40.0
/ip arp
add address=192.168.20.2 interface=vlan-20 mac-address=6C:1F:F7:E2:E7:D6
/ip dhcp-server
add address-pool=pool-storage comment="dhcp2 - VLAN20 - NAS" interface=\
    vlan-20 lease-time=1d name="dhcp2 - VLAN20 - NAS"
add address-pool=pool-mgmt comment="dhcp1 - VLAN10 - MGMT" interface=vlan-10 \
    lease-time=1d name="dhcp1 - VLAN10 - MGMT"
add address-pool=pool-k8s comment="dhcp3 - VLAN30 - K8S" interface=vlan-30 \
    lease-time=1d name="dhcp3 - VLAN30 - K8S"
add address-pool=pool-apps comment="dhcp4-VLAN40 - APPS" interface=vlan-40 \
    lease-time=1d name="dhcp4-VLAN40 - APPS"
/ip dns
set allow-remote-requests=yes servers=8.8.8.8,1.1.1.1
/ip firewall filter
add action=accept chain=input connection-state=established,related
add action=accept chain=input protocol=icmp
add action=accept chain=input in-interface=bridge
add action=accept chain=input comment="Accept from MGMT VLAN" in-interface=\
    vlan-10
add action=drop chain=input comment="no switch mgmt from storage VLAN" \
    in-interface=vlan-20
add action=drop chain=input comment="no switch mgmt from k8s VLAN" \
    in-interface=vlan-30
add action=drop chain=input comment="no switch mgmt from apps VLAN" \
    in-interface=vlan-40
/ip firewall nat
add action=masquerade chain=srcnat comment="mgmt -> internet" out-interface=\
    bridge src-address=192.168.10.0/24
add action=masquerade chain=srcnat comment="storage -> internet" \
    out-interface=bridge src-address=192.168.20.0/24
add action=masquerade chain=srcnat comment="k8s -> internet" out-interface=\
    bridge src-address=192.168.30.0/24
add action=masquerade chain=srcnat comment="apps -> internet" out-interface=\
    bridge src-address=192.168.40.0/24
/ip route
add comment="Default route via existing home router" disabled=no dst-address=\
    0.0.0.0/0 gateway=192.168.1.1 routing-table=main suppress-hw-offload=no
/system clock
set time-zone-name=America/Bogota
/interface bridge port
add bridge=bridge comment="uplink to home router" interface=ether1
add bridge=bridge comment="pvemaster1 (HP Elite Mini 800 G9) - trunk" \
    interface=ether2
add bridge=bridge comment="pvenode1 (Dell OptiPlex) - trunk" interface=ether3
add bridge=bridge comment="pvenode2 (HP Pro Mini) - trunk" interface=ether4
add bridge=bridge comment="UGREEN DXP2800 NAS - access VLAN20" interface=\
    ether5 pvid=20
add bridge=bridge comment=KVM interface=ether6
add bridge=bridge comment=defconf interface=ether7
add bridge=bridge comment=defconf interface=ether8
add bridge=bridge comment=defconf interface=sfp-sfpplus1
add bridge=bridge comment=defconf interface=sfp-sfpplus2
/interface bridge vlan
add bridge=bridge comment=VLAN10-MGMT tagged=\
    bridge,ether2,ether3,ether4,ether8 vlan-ids=10
add bridge=bridge comment=VLAN20-NAS tagged=bridge,ether2,ether3,ether4 \
    untagged=ether5 vlan-ids=20
add bridge=bridge comment=VLAN30-K8S tagged=bridge,ether2,ether3,ether4 \
    vlan-ids=30
add bridge=bridge comment="VLAN1 - DEFAULT" untagged="bridge,ether1,ether2,eth\
    er3,ether4,ether6,ether7,ether8,sfp-sfpplus1,sfp-sfpplus2" vlan-ids=1
add bridge=bridge comment="VLAN40 - APPS" tagged=\
    ether2,ether3,ether4,bridge,ether8 vlan-ids=40
