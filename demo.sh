#!/bin/bash
socat STDIO,raw,echo=0 TCP4:192.168.4.205:5000
socat TCP-LISTEN:5000,fork SYSTEM:"echo \$SOCAT_PEERADDR"
socat STDIO,raw,echo=0 SOCKS4:192.168.4.101:192.168.4.205:5000,socksport=1080

sysctl -w net.ipv4.conf.wgcf.src_valid_mark=1
sysctl net.ipv4.conf.wgcf.rp_filter

sysctl -w net.ipv4.conf.wgcf.rp_filter=0

tcpdump -n -i wgcf 

nft monitor trace

ip route add default dev wgcf scope global src 10.0.0.199 table 100
ip rule add fwmark 51820 table 100