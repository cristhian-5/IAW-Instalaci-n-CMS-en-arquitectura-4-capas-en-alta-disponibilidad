#!/usr/bin/env bash
set -e

echo "=== Configurando Balanceador Frontal Nginx en ${IP_BALANCER} ==="
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y nginx

# Formato de log personalizado que registra a qué servidor web (upstream_addr) se envía cada petición
cat << 'EOF' > /etc/nginx/conf.d/upstream_log.conf
log_format balanceador_log '$remote_addr - $remote_user [$time_local] "$request" '
                           '$status $body_bytes_sent "$http_referer" '
                           '"$http_user_agent" -> Backend: $upstream_addr';
EOF

cat << EOF > /etc/nginx/sites-available/balanceador
upstream backend_webs {
    server ${IP_WEB1}:80 max_fails=2 fail_timeout=10s;
    server ${IP_WEB2}:80 max_fails=2 fail_timeout=10s;
}

server {
    listen 80;
    server_name _;

    access_log /var/log/nginx/access.log balanceador_log;

    location / {
        proxy_pass http://backend_webs;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header X-Forwarded-Host \$http_host;
    }
}
EOF

rm -f /etc/nginx/sites-enabled/default
ln -sf /etc/nginx/sites-available/balanceador /etc/nginx/sites-enabled/balanceador
nginx -t && systemctl restart nginx
systemctl enable nginx
