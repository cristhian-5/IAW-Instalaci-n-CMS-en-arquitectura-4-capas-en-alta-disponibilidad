#!/usr/bin/env bash
set -e

echo "=== Configurando Servidor Web Nginx en $(hostname) ==="
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y nginx nfs-common

# Crear punto de montaje y añadir entrada persistente en /etc/fstab (idempotente)
mkdir -p /var/www/wordpress
FSTAB_LINE="${IP_NFS}:/var/www/wordpress /var/www/wordpress nfs defaults,_netdev 0 0"
if ! grep -qF "${IP_NFS}:/var/www/wordpress" /etc/fstab; then
  echo "${FSTAB_LINE}" >> /etc/fstab
fi
mount -a

# Configurar Nginx para:
# 1. Leer la IP real del cliente enviada por el balanceador (set_real_ip_from)
# 2. Añadir cabecera X-Served-By con el hostname de este servidor web
# 3. Enviar PHP por TCP al puerto 9000 de serverNFS
cat << EOF > /etc/nginx/sites-available/wordpress
server {
    listen 80;
    server_name _;
    root /var/www/wordpress;
    index index.php index.html;

    # Registrar la IP real del visitante y no la del balanceador
    set_real_ip_from ${IP_BALANCER};
    real_ip_header X-Forwarded-For;
    real_ip_recursive on;

    # Cabecera identificativa del servidor web que responde
    add_header X-Served-By \$hostname always;

    location / {
        try_files \$uri \$uri/ /index.php?\$args;
    }

    location ~ \.php$ {
        include fastcgi_params;
        fastcgi_pass ${IP_NFS}:9000;
        fastcgi_index index.php;
        fastcgi_param SCRIPT_FILENAME \$document_root\$fastcgi_script_name;
    }

    location ~ /\.ht {
        deny all;
    }
}
EOF

rm -f /etc/nginx/sites-enabled/default
ln -sf /etc/nginx/sites-available/wordpress /etc/nginx/sites-enabled/wordpress
nginx -t && systemctl restart nginx
systemctl enable nginx
