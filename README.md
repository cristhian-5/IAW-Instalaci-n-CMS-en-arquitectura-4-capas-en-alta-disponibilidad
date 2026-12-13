# Instalación de CMS en arquitectura de 4 capas en alta disponibilidad

**Autor:** Cristhian Carvajal Barragán  

---

## Índice

1. [Introducción y arquitectura](#1-introducción-y-arquitectura)
   - [Esquema de red y capas](#esquema-de-red-y-capas)
   - [Direccionamiento IP y recursos](#direccionamiento-ip-y-recursos)
2. [Estructura del proyecto y aprovisionamiento](#2-estructura-del-proyecto-y-aprovisionamiento)
3. [Instalación y configuración paso a paso](#3-instalación-y-configuración-paso-a-paso)
   - [Capa 4: Clúster MariaDB Galera](#capa-4-clúster-mariadb-galera)
   - [Capa 3: Balanceador de base de datos HAProxy](#capa-3-balanceador-de-base-de-datos-haproxy)
   - [Capa 2B: Servidor NFS y motor PHP-FPM](#capa-2b-servidor-nfs-y-motor-php-fpm)
   - [Capa 2A: Servidores Web Nginx](#capa-2a-servidores-web-nginx)
   - [Capa 1: Balanceador de carga frontal Nginx](#capa-1-balanceador-de-carga-frontal-nginx)
4. [Comprobaciones y despliegue](#4-comprobaciones-y-despliegue)
5. [Cómo volver a arrancar el clúster Galera después de apagar todo](#5-cómo-volver-a-arrancar-el-clúster-galera-después-de-apagar-todo)
6. [Problemas encontrados y soluciones](#6-problemas-encontrados-y-soluciones)
7. [Bibliografía y uso de IA](#7-bibliografía-y-uso-de-ia)

---

## 1. Introducción y arquitectura

En este proyecto he montado un entorno completo de **WordPress en alta disponibilidad** dividido en **4 capas** sobre una pila LEMP (Linux, Nginx, MariaDB y PHP-FPM). Toda la infraestructura se levanta de forma automatizada en local usando **Vagrant** y **VirtualBox** con máquinas **Debian 12 (`debian/bookworm64`)**, aprovisionadas mediante scripts de Bash idempotentes.

La idea principal es evitar puntos únicos de fallo y aislar las capas internas: únicamente el balanceador frontal tiene salida hacia la máquina anfitriona mediante redirección de puertos (`8080 -> 80`), mientras que los servidores web, el servidor NFS/PHP, HAProxy y los nodos de base de datos se comunican exclusivamente por una red interna aislada (`192.168.56.0/24`).

### Esquema de red y capas

```text
                    [ Máquina Anfitriona ]
                     http://localhost:8080
                              │ (Port Forwarding 8080 -> 80)
                              ▼
┌──────────────────────────────────────────────────────────┐
│ CAPA 1: Balanceador Frontal                              │
│ balanceadorCristhian (192.168.56.10) - Nginx             │
└───────────────────┬──────────────────┬───────────────────┘
                    │                  │
        ┌───────────▼──────┐    ┌──────▼───────────┐
        │ CAPA 2A: Web 1   │    │ CAPA 2A: Web 2   │
        │ serverweb1       │    │ serverweb2       │
        │ (192.168.56.11)  │    │ (192.168.56.12)  │
        └─────────┬────────┘    └────────┬─────────┘
                  │   (NFS + FastCGI)    │
                  └──────────┬───────────┘
                             ▼
┌──────────────────────────────────────────────────────────┐
│ CAPA 2B: Almacenamiento y Procesamiento PHP              │
│ serverNFSCristhian (192.168.56.15) - NFS + PHP 8.2-FPM   │
└────────────────────────────┬─────────────────────────────┘
                             │ (MySQL TCP :3306)
                             ▼
┌──────────────────────────────────────────────────────────┐
│ CAPA 3: Balanceador de Base de Datos                     │
│ proxyBBDDCristhian (192.168.56.20) - HAProxy             │
└───────────┬────────────────┼────────────────┬────────────┘
            │                │                │
            ▼                ▼                ▼
    ┌───────────────┐ ┌───────────────┐ ┌───────────────┐
    │ CAPA 4: DB 1  │ │ CAPA 4: DB 2  │ │ CAPA 4: DB 3  │
    │ serverdatos   │ │ serverdatos2  │ │ serverdatos3  │
    │ 192.168.56.31 │ │ 192.168.56.32 │ │ 192.168.56.33 │
    └───────────────┘ └───────────────┘ └───────────────┘
```

### Direccionamiento IP y recursos

| Capa | Nombre de la máquina | Rol | Dirección IP (Red interna) | RAM asignada | Puertos expuestos al anfitrión |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Capa 1** | `balanceadorCristhian` | Balanceador frontal Nginx | `192.168.56.10` | 512 MB | `80 -> 8080` (y SSH Vagrant) |
| **Capa 2A** | `serverweb1Cristhian` | Servidor web Nginx 1 | `192.168.56.11` | 512 MB | Ninguno (solo SSH Vagrant) |
| **Capa 2A** | `serverweb2Cristhian` | Servidor web Nginx 2 | `192.168.56.12` | 512 MB | Ninguno (solo SSH Vagrant) |
| **Capa 2B** | `serverNFSCristhian` | Servidor NFS + PHP-FPM | `192.168.56.15` | 512 MB | Ninguno (solo SSH Vagrant) |
| **Capa 3** | `proxyBBDDCristhian` | Balanceador BBDD HAProxy | `192.168.56.20` | 512 MB | Ninguno (solo SSH Vagrant) |
| **Capa 4** | `serverdatosCristhian` | Nodo 1 MariaDB Galera | `192.168.56.31` | 1024 MB | Ninguno (solo SSH Vagrant) |
| **Capa 4** | `serverdatos2Cristhian` | Nodo 2 MariaDB Galera | `192.168.56.32` | 1024 MB | Ninguno (solo SSH Vagrant) |
| **Capa 4** | `serverdatos3Cristhian` | Nodo 3 MariaDB Galera | `192.168.56.33` | 1024 MB | Ninguno (solo SSH Vagrant) |

> **Nota:** El consumo total de RAM de las 8 máquinas es de 5,5 GB. Si se ejecuta en un equipo anfitrión con poca memoria libre, se puede bajar la RAM de los tres nodos Galera a `768` MB en el `Vagrantfile`.

---

## 2. Estructura del proyecto y aprovisionamiento

Para mantener el código limpio, reutilizable y sin credenciales subidas al repositorio, he organizado los archivos de la siguiente manera:

```text
ha-lemp-cristhian/
├── .env                  # Variables reales y contraseñas (ignorado en Git)
├── .env.example          # Plantilla de variables sin contraseñas reales
├── .gitattributes        # Fuerza finales de línea LF en los scripts .sh
├── .gitignore            # Excluye .env, .vagrant/ y logs locales
├── Vagrantfile           # Definición y orden de arranque de las 8 máquinas
├── img/                  # Capturas de pantalla de la memoria técnica
└── provision/
    ├── galera.sh         # Instala y configura cada nodo del clúster MariaDB Galera
    ├── haproxy.sh        # Configura HAProxy para balancear las consultas SQL
    ├── nfs_php.sh        # Instala NFS, PHP-FPM por TCP y despliega WordPress con WP-CLI
    ├── webserver.sh      # Configura Nginx en los frontales web y monta la carpeta NFS
    └── balancer.sh       # Configura el proxy inverso frontal en Nginx
```

El `Vagrantfile` define las máquinas en un orden estricto de dependencias para que, al lanzar `vagrant up`, cada servicio encuentre ya levantada la capa inferior que necesita:

1. Primero se levantan los 3 nodos de datos (`serverdatosCristhian`, `serverdatos2Cristhian` y `serverdatos3Cristhian`).
2. Después arranca `proxyBBDDCristhian` para enrutar hacia el clúster ya formado.
3. A continuación se crea `serverNFSCristhian`, que instala WordPress conectándose a través de HAProxy y exporta el directorio por NFS.
4. Luego arrancan `serverweb1Cristhian` y `serverweb2Cristhian`, que montan la carpeta NFS nada más iniciarse.
5. Por último se levanta `balanceadorCristhian`, que empieza a repartir tráfico entre ambos servidores web.

---

## 3. Instalación y configuración paso a paso

Antes de levantar la infraestructura, se copia el fichero `.env.example` a `.env` para definir las direcciones IP y contraseñas del entorno sin exponer credenciales reales en GitHub.

### Capa 4: Clúster MariaDB Galera

El script `provision/galera.sh` instala `mariadb-server`, `galera-4` y `rsync` en los tres nodos de datos. Cada nodo se configura en `/etc/mysql/mariadb.conf.d/60-galera.cnf` para escuchar únicamente en su IP de la red interna y formar el clúster `galera_cristhian` con replicación síncrona mediante `rsync`.

En el primer nodo (`NODE_ID=1`) se inicializa el clúster con `galera_new_cluster` (dejando una marca de control para evitar reinicializarlo si se vuelve a ejecutar el aprovisionamiento), se crea la base de datos `wordpress` y se crean dos usuarios restringidos únicamente a la IP de HAProxy (`192.168.56.20`): el usuario de WordPress (`wp_user`) y un usuario sin privilegios (`haproxy_check`) para las comprobaciones de salud.

### Capa 3: Balanceador de base de datos HAProxy

El script `provision/haproxy.sh` instala HAProxy en `192.168.56.20` y configura un servicio en modo TCP sobre el puerto `3306`. Reparte las conexiones entre los tres nodos mediante algoritmo `roundrobin` y realiza comprobaciones de estado cada 2 segundos (`option mysql-check`). Si alguno de los nodos de datos cae, HAProxy lo saca de rotación automáticamente tras 3 fallos seguidos.

### Capa 2B: Servidor NFS y motor PHP-FPM

En `serverNFSCristhian` (`192.168.56.15`), el script `provision/nfs_php.sh` se encarga de tres tareas fundamentales:

1. **PHP-FPM por TCP:** Configura el pool `www.conf` de PHP 8.2-FPM para escuchar por red en `192.168.56.15:9000` en lugar de un socket Unix local, limitando los clientes permitidos (`listen.allowed_clients`) exclusivamente a `serverweb1Cristhian` y `serverweb2Cristhian`.
2. **Despliegue de WordPress:** Con `WP-CLI` descarga WordPress en `/var/www/wordpress`, genera el `wp-config.php` apuntando a HAProxy (`192.168.56.20:3306`), añade los ajustes para trabajar detrás de un proxy inverso (`HTTP_X_FORWARDED_HOST` y `HTTP_X_FORWARDED_PROTO`), instala el idioma español, activa el tema **Astra** y publica una entrada inicial.
3. **Exportación NFS:** Configura `/etc/exports` compartiendo `/var/www/wordpress` únicamente con los dos servidores web y manteniendo `root_squash` activo por seguridad.

### Capa 2A: Servidores Web Nginx

Los dos servidores web (`serverweb1Cristhian` y `serverweb2Cristhian`) comparten el mismo script (`provision/webserver.sh`). Instalan `nginx` y `nfs-common`, dejan configurado el montaje automático en `/etc/fstab` con `_netdev` y configuran el virtual host para:

- Enviar las peticiones `.php` al socket TCP `192.168.56.15:9000`.
- Incluir la cabecera `X-Served-By` con el hostname de cada máquina para identificar qué servidor responde.
- Registrar en sus logs la IP real del visitante a partir de la cabecera `X-Forwarded-For` enviada por el balanceador (`set_real_ip_from`).

### Capa 1: Balanceador de carga frontal Nginx

Por último, `provision/balancer.sh` configura `balanceadorCristhian` (`192.168.56.10`) como proxy inverso con un bloque `upstream` hacia los dos servidores web (`max_fails=2 fail_timeout=10s`) y define un formato de log personalizado (`balanceador_log`) que registra al final de cada petición en `/var/log/nginx/access.log` a qué servidor backend se ha enviado el tráfico.

---

## 4. Comprobaciones y despliegue

Al lanzar `vagrant up` desde la raíz del proyecto, las 8 máquinas se crean y aprovisionan en cascada sin errores:

![Despliegue completo con vagrant up](img/1_vagrant_up.png)

Con `vagrant status` y `vagrant port balanceadorCristhian` comprobamos que las 8 máquinas están activas y que el puerto `8080` únicamente está expuesto en el balanceador frontal:

![Estado de las máquinas y puertos mapeados](img/2_estado_puertos.png)

Entrando por SSH a los nodos de datos y consultando las variables de estado `wsrep_*`, verificamos que el clúster Galera tiene tamaño `3`, estado `Primary` y sincronización `Synced`:

![Estado del clúster Galera](img/3_cluster_galera.png)

Desde `serverNFSCristhian` comprobamos tanto el reparto Round-Robin de HAProxy (las consultas van saltando entre `serverdatos`, `serverdatos2` y `serverdatos3`) como el bloqueo de acceso directo a los nodos de base de datos:

![Reparto de HAProxy y bloqueo de conexión directa](img/4_haproxy_reparto_seguridad.png)

Verificamos también que PHP-FPM escucha en el puerto TCP `9000` en `serverNFSCristhian` y que los servidores web tienen montado correctamente el recurso compartido `/var/www/wordpress` mediante NFS:

![PHP-FPM TCP y montaje NFS](img/5_nfs_phpfpm.png)

Lanzando varias peticiones HTTP contra `http://localhost:8080` comprobamos cómo la cabecera `X-Served-By` alterna entre `serverweb1Cristhian` y `serverweb2Cristhian`, quedando reflejado tanto en el log del balanceador como en los logs de los servidores web (donde aparece la IP del cliente y no la del balanceador):

![Balanceo web, cabeceras y logs](img/6_balanceo_cabeceras_logs.png)

Finalmente, accediendo desde el navegador de la máquina anfitriona a `http://localhost:8080`, comprobamos que el portal WordPress carga con el título personalizado, el tema Astra y la entrada inicial publicada:

![WordPress funcionando en el navegador](img/7_wordpress_navegador.png)

---

## 5. Cómo volver a arrancar el clúster Galera después de apagar todo

Si se apagan todas las máquinas virtuales (`vagrant halt`) y se vuelven a encender (`vagrant up`), MariaDB Galera no arranca el servicio automáticamente por seguridad para evitar situaciones de *split-brain* (ya que ningún nodo sabe si los demás tienen datos más recientes).

Para volver a levantar el clúster correctamente hay que seguir estos pasos:

1. **Identificar el nodo más actualizado:** Entrar por SSH en los tres nodos (`serverdatosCristhian`, `serverdatos2Cristhian` y `serverdatos3Cristhian`) y revisar el fichero `/var/lib/mysql/grastate.dat`, fijándose en el valor `seqno` (el número más alto indica el último nodo en apagarse) y en `safe_to_bootstrap`.
2. **Habilitar el arranque si es necesario:** Si todos los nodos muestran `safe_to_bootstrap: 0`, editar `/var/lib/mysql/grastate.dat` únicamente en el nodo que tenga el `seqno` más alto (o en `serverdatosCristhian` si todos tienen el mismo) cambiando `safe_to_bootstrap: 0` por `safe_to_bootstrap: 1`.
3. **Inicializar el clúster en el nodo principal:** En ese nodo seleccionado, arrancar el clúster nuevo con `sudo galera_new_cluster`.
4. **Unir el resto de nodos:** Una vez arrancado el primero, iniciar el servicio de forma normal en los otros dos nodos con `sudo systemctl start mariadb`.
5. **Verificar:** Comprobar que `wsrep_cluster_size` vuelve a marcar `3`.

---

## 6. Problemas encontrados y soluciones

- **Permiso denegado al leer los logs de Nginx (`Permission denied`):** Al intentar leer `/var/log/nginx/access.log` con el usuario `vagrant` en el balanceador y en los servidores web, el sistema denegaba el acceso porque el archivo pertenece a `www-data:adm`. Se resolvió anteponiendo `sudo` al comando de lectura.
- **Saltos de línea CRLF en Windows al provisionar:** Al editar los scripts `.sh` desde Windows, Vagrant podía fallar al interpretarlos en Debian por los retornos de carro `\r\n`. Se solucionó añadiendo un fichero `.gitattributes` para forzar finales de línea Unix (`LF`).
- **Orden de arranque en el `Vagrantfile`:** Si los servidores web arrancaban antes de que `serverNFSCristhian` terminara de exportar `/var/www/wordpress`, el montaje fallaba. Se solucionó ordenando las definiciones de las máquinas en el `Vagrantfile` de abajo hacia arriba (Capa 4 -> Capa 3 -> Capa 2B -> Capa 2A -> Capa 1).

---

## 7. Bibliografía y uso de IA

### Documentación y recursos consultados
- Documentación oficial de Vagrant – Multi-Machine y redes privadas en VirtualBox: <https://developer.hashicorp.com/vagrant/docs/multi-machine> (Consultado en diciembre de 2026).
- Documentación oficial de MariaDB – Galera Cluster Getting Started & Bootstrap: <https://mariadb.com/kb/en/getting-started-with-mariadb-galera-cluster/> (Consultado en diciembre de 2026).
- Documentación oficial de HAProxy – TCP Load Balancing y MySQL Health Checks: <https://docs.haproxy.org/> (Consultado en diciembre de 2026).
- Documentación oficial de Nginx – HTTP Load Balancing (`ngx_http_upstream_module`) y `ngx_http_realip_module`: <https://nginx.org/en/docs/> (Consultado en diciembre de 2026).
- Documentación oficial de WP-CLI – Comandos de instalación y configuración: <https://developer.wordpress.org/cli/commands/> (Consultado en diciembre de 2026).

### Uso de herramientas de Inteligencia Artificial
- **Herramienta:** Google Gemini (diciembre de 2026).
- **Finalidad:** Utilizada como apoyo para estructurar los scripts de aprovisionamiento en Bash, revisar la sintaxis de los bloques de configuración de Nginx y HAProxy, y depurar los permisos de conexión entre capas.
