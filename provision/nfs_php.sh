#!/usr/bin/env bash
set -e

echo "=== Configurando Servidor NFS + PHP-FPM + WordPress en ${IP_NFS} ==="
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y nfs-kernel-server php-fpm php-mysql php-curl php-gd \
  php-mbstring php-xml php-xmlrpc php-soap php-intl php-zip curl unzip mariadb-client

PHP_VER=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')

# Configurar PHP-FPM para escuchar por socket TCP en la red interna (puerto 9000)
# y aceptar peticiones únicamente desde serverweb1 y serverweb2
POOL_CONF="/etc/php/${PHP_VER}/fpm/pool.d/www.conf"
sed -i "s|^listen = .*|listen = ${IP_NFS}:9000|" "${POOL_CONF}"
if grep -q "^;listen.allowed_clients" "${POOL_CONF}"; then
  sed -i "s|^;listen.allowed_clients = .*|listen.allowed_clients = ${IP_WEB1},${IP_WEB2}|" "${POOL_CONF}"
elif grep -q "^listen.allowed_clients" "${POOL_CONF}"; then
  sed -i "s|^listen.allowed_clients = .*|listen.allowed_clients = ${IP_WEB1},${IP_WEB2}|" "${POOL_CONF}"
else
  echo "listen.allowed_clients = ${IP_WEB1},${IP_WEB2}" >> "${POOL_CONF}"
fi

systemctl restart php${PHP_VER}-fpm
systemctl enable php${PHP_VER}-fpm

# Instalar WP-CLI si no existe
if [ ! -f /usr/local/bin/wp ]; then
  curl -sO https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
  chmod +x wp-cli.phar
  mv wp-cli.phar /usr/local/bin/wp
fi

# Descargar e instalar WordPress conectado a HAProxy
mkdir -p /var/www/wordpress
cd /var/www/wordpress

if [ ! -f /var/www/wordpress/wp-config.php ]; then
  wp core download --allow-root

  wp config create \
    --dbname="${DB_NAME}" \
    --dbuser="${DB_USER}" \
    --dbpass="${DB_PASS}" \
    --dbhost="${IP_HAPROXY}:3306" \
    --allow-root

  # Ajustes para funcionar detrás de un balanceador inverso
  wp config set FORCE_SSL_ADMIN false --raw --allow-root
  cat << 'EOF' >> /var/www/wordpress/wp-config.php

if (isset($_SERVER['HTTP_X_FORWARDED_PROTO']) && $_SERVER['HTTP_X_FORWARDED_PROTO'] === 'https') {
    $_SERVER['HTTPS'] = 'on';
}
if (isset($_SERVER['HTTP_X_FORWARDED_HOST'])) {
    $_SERVER['HTTP_HOST'] = $_SERVER['HTTP_X_FORWARDED_HOST'];
}
EOF

  wp core install \
    --url="${WP_URL}" \
    --title="${WP_TITLE}" \
    --admin_user="${WP_ADMIN_USER}" \
    --admin_password="${WP_ADMIN_PASS}" \
    --admin_email="${WP_ADMIN_EMAIL}" \
    --skip-email \
    --allow-root

  wp language core install es_ES --allow-root
  wp site switch-language es_ES --allow-root
  wp option update timezone_string "Europe/Madrid" --allow-root
  wp rewrite structure '/%postname%/' --hard --allow-root
  wp theme install astra --activate --allow-root
  wp post create --post_type=post --post_title="Despliegue en Alta Disponibilidad de ${SUFIJO}" --post_content="Entrada inicial creada automáticamente sobre arquitectura de 4 capas." --post_status=publish --allow-root
fi

chown -R www-data:www-data /var/www/wordpress
find /var/www/wordpress -type d -exec chmod 755 {} \;
find /var/www/wordpress -type f -exec chmod 644 {} \;
chmod 640 /var/www/wordpress/wp-config.php

# Exportar /var/www/wordpress por NFS únicamente a los 2 servidores web con root_squash
cat << EOF > /etc/exports
/var/www/wordpress ${IP_WEB1}(rw,sync,no_subtree_check,root_squash) ${IP_WEB2}(rw,sync,no_subtree_check,root_squash)
EOF

exportfs -ra
systemctl restart nfs-kernel-server
systemctl enable nfs-kernel-server
