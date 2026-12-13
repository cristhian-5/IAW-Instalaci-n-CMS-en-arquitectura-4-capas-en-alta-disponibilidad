# -*- mode: ruby -*-
# vi: set ft=ruby :

env_vars = {}
if File.exist?(".env")
  File.readlines(".env").each do |line|
    line = line.strip
    next if line.empty? || line.start_with?("#")
    key, value = line.split("=", 2)
    env_vars[key] = value.gsub(/\A['"]|['"]\z/, "") if key && value
  end
end

SUFIJO = env_vars["SUFIJO"] || "Cristhian"

Vagrant.configure("2") do |config|
  config.vm.box = "debian/bookworm64"

  # 1. CAPA 4: Clúster MariaDB Galera (3 nodos)
  [
    { name: "serverdatos#{SUFIJO}",  ip: env_vars["IP_DB1"], node_id: "1" },
    { name: "serverdatos2#{SUFIJO}", ip: env_vars["IP_DB2"], node_id: "2" },
    { name: "serverdatos3#{SUFIJO}", ip: env_vars["IP_DB3"], node_id: "3" }
  ].each do |node|
    config.vm.define node[:name] do |vm|
      vm.vm.hostname = node[:name]
      vm.vm.network "private_network", ip: node[:ip], virtualbox__intnet: "red_ha_lemp"
      vm.vm.provider "virtualbox" do |vb|
        vb.name = node[:name]
        vb.memory = "1024"
        vb.cpus = 1
      end
      vm.vm.provision "shell", path: "provision/galera.sh", env: env_vars.merge("NODE_IP" => node[:ip], "NODE_NAME" => node[:name], "NODE_ID" => node[:node_id])
    end
  end

  # 2. CAPA 3: Balanceador de Base de Datos HAProxy
  config.vm.define "proxyBBDD#{SUFIJO}" do |vm|
    vm.vm.hostname = "proxyBBDD#{SUFIJO}"
    vm.vm.network "private_network", ip: env_vars["IP_HAPROXY"], virtualbox__intnet: "red_ha_lemp"
    vm.vm.provider "virtualbox" do |vb|
      vb.name = "proxyBBDD#{SUFIJO}"
      vb.memory = "512"
      vb.cpus = 1
    end
    vm.vm.provision "shell", path: "provision/haproxy.sh", env: env_vars
  end

  # 3. CAPA 2B: Servidor NFS + PHP-FPM
  config.vm.define "serverNFS#{SUFIJO}" do |vm|
    vm.vm.hostname = "serverNFS#{SUFIJO}"
    vm.vm.network "private_network", ip: env_vars["IP_NFS"], virtualbox__intnet: "red_ha_lemp"
    vm.vm.provider "virtualbox" do |vb|
      vb.name = "serverNFS#{SUFIJO}"
      vb.memory = "512"
      vb.cpus = 1
    end
    vm.vm.provision "shell", path: "provision/nfs_php.sh", env: env_vars
  end

  # 4. CAPA 2A: Servidores Web Nginx (2 nodos)
  [
    { name: "serverweb1#{SUFIJO}", ip: env_vars["IP_WEB1"] },
    { name: "serverweb2#{SUFIJO}", ip: env_vars["IP_WEB2"] }
  ].each do |web|
    config.vm.define web[:name] do |vm|
      vm.vm.hostname = web[:name]
      vm.vm.network "private_network", ip: web[:ip], virtualbox__intnet: "red_ha_lemp"
      vm.vm.provider "virtualbox" do |vb|
        vb.name = web[:name]
        vb.memory = "512"
        vb.cpus = 1
      end
      vm.vm.provision "shell", path: "provision/webserver.sh", env: env_vars
    end
  end

  # 5. CAPA 1: Balanceador Frontal Nginx (Única máquina expuesta al anfitrión)
  config.vm.define "balanceador#{SUFIJO}" do |vm|
    vm.vm.hostname = "balanceador#{SUFIJO}"
    vm.vm.network "private_network", ip: env_vars["IP_BALANCER"], virtualbox__intnet: "red_ha_lemp"
    vm.vm.network "forwarded_port", guest: 80, host: 8080, auto_correct: true
    vm.vm.provider "virtualbox" do |vb|
      vb.name = "balanceador#{SUFIJO}"
      vb.memory = "512"
      vb.cpus = 1
    end
    vm.vm.provision "shell", path: "provision/balancer.sh", env: env_vars
  end
end
