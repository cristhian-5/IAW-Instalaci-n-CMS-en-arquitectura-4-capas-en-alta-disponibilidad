#!/usr/bin/env bash
set -e

echo "=== Configurando HAProxy en ${IP_HAPROXY} ==="
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y haproxy

cat << EOF > /etc/haproxy/haproxy.cfg
global
    log /dev/log local0
    log /dev/log local1 notice
    chroot /var/lib/haproxy
    stats socket /run/haproxy/admin.sock mode 660 level admin
    stats timeout 30s
    user haproxy
    group haproxy
    daemon

defaults
    log     global
    mode    tcp
    option  tcplog
    option  dontlognull
    timeout connect 5000ms
    timeout client  50000ms
    timeout server  50000ms

listen mariadb_cluster
    bind ${IP_HAPROXY}:3306
    mode tcp
    balance roundrobin
    option mysql-check user ${HAPROXY_CHECK_USER}
    server db1 ${IP_DB1}:3306 check inter 2000 rise 2 fall 3
    server db2 ${IP_DB2}:3306 check inter 2000 rise 2 fall 3
    server db3 ${IP_DB3}:3306 check inter 2000 rise 2 fall 3
EOF

systemctl restart haproxy
systemctl enable haproxy
