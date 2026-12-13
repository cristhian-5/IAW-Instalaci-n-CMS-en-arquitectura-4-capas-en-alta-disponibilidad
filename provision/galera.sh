#!/usr/bin/env bash
set -e

echo "=== Configurando Nodo Galera ${NODE_NAME} (${NODE_IP}) ==="
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y mariadb-server galera-4 rsync

# Detener MariaDB para configurar el clúster limpiamente
systemctl stop mariadb

# Escuchar solo en la IP de la red interna
sed -i "s/^bind-address.*/bind-address = ${NODE_IP}/" /etc/mysql/mariadb.conf.d/50-server.cnf

# Configuración del clúster Galera
cat << EOF > /etc/mysql/mariadb.conf.d/60-galera.cnf
[mysqld]
binlog_format=ROW
default-storage-engine=innodb
innodb_autoinc_lock_mode=2
bind-address=${NODE_IP}

wsrep_on=ON
wsrep_provider=/usr/lib/galera/libgalera_smm.so
wsrep_cluster_name="galera_cristhian"
wsrep_cluster_address="gcomm://${IP_DB1},${IP_DB2},${IP_DB3}"

wsrep_sst_method=rsync
wsrep_node_address="${NODE_IP}"
wsrep_node_name="${NODE_NAME}"
EOF

# Si es el nodo 1, inicializar el clúster (bootstrap) y crear BBDD y usuarios
if [ "${NODE_ID}" == "1" ]; then
  if [ ! -f /var/lib/mysql/.galera_bootstrapped ]; then
    galera_new_cluster
    touch /var/lib/mysql/.galera_bootstrapped
  else
    systemctl start mariadb
  fi

  if mysql -u root -e "SELECT 1;" >/dev/null 2>&1; then
    MYSQL_CMD="mysql -u root"
  else
    MYSQL_CMD="mysql -u root -p${DB_ROOT_PASS}"
  fi

  $MYSQL_CMD << EOF
ALTER USER 'root'@'localhost' IDENTIFIED BY '${DB_ROOT_PASS}';
CREATE DATABASE IF NOT EXISTS ${DB_NAME} CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${DB_USER}'@'${IP_HAPROXY}' IDENTIFIED BY '${DB_PASS}';
GRANT ALL PRIVILEGES ON ${DB_NAME}.* TO '${DB_USER}'@'${IP_HAPROXY}';
CREATE USER IF NOT EXISTS '${HAPROXY_CHECK_USER}'@'${IP_HAPROXY}';
FLUSH PRIVILEGES;
EOF
else
  systemctl start mariadb
fi

systemctl enable mariadb
