# NixMox Terraform Manifest Reader
# Outputs string values for Terraform external data source
# Usage: nix eval -f terraform/terraform-manifest.nix --json

let
  pkgs = import <nixpkgs> {};
  lib = pkgs.lib;

  # Import the service manifest data
  manifestData = import ../nixos/service-manifest.nix;

  # Import the schema module
  schemaModule = import ../nixos/modules/manifest/default.nix;

  # Evaluate the manifest against the schema
  # This ensures that what Terraform sees is validated and has defaults applied
  eval = lib.evalModules {
    modules = [
      schemaModule
      {
        nixmox.manifest = manifestData;
      }
    ];
  };

  # The validated manifest configuration
  manifest = eval.config.nixmox.manifest;

  # Extract network configuration
  network = manifest.network;

  # Extract core services (Phase 1)
  coreServices = manifest.core_services;

  # Extract application services (Phase 2 & 3)
  appServices = manifest.services;

  # All services combined - no more phases, just all services
  allServices = coreServices // appServices;

  # Convert container specs to JSON strings
  containersToJson = services: builtins.toJSON (builtins.mapAttrs (serviceName: serviceConfig: {
    vmid = serviceConfig.vmid;
    hostname = serviceConfig.hostname;
    cores = serviceConfig.resources.cores;
    memory = serviceConfig.resources.memory;
    disk_gb = serviceConfig.resources.disk_gb;
    ip = serviceConfig.ip;
    gw = network.gateway;
    vlan_tag = toString network.vlan_tag;
    onboot = serviceConfig.onboot;
    start = serviceConfig.start;
  }) services);

  # Convert network config to JSON string
  networkToJson = builtins.toJSON {
    dns_server = network.dns_server;
    gateway = network.gateway;
    network_cidr = network.network_cidr;
    vlan_tag = network.vlan_tag;
    domain = network.domain;
    ssh_keys = network.ssh_keys;
  };

  # Convert DNS records to JSON string
  dnsRecordsToJson = builtins.toJSON (builtins.mapAttrs (name: config: {
    domain = config.hostname;
    ip = config.ip;
  }) allServices);

  # Helper to get domain for a service
  getServiceDomain = name: config:
    if config.interface.proxy != null then
        # Check if proxy is a single config (has domain) or attrs of configs
        if config.interface.proxy ? domain then
             config.interface.proxy.domain
        else if config.interface.proxy ? grafana then
             config.interface.proxy.grafana.domain # Fallback for monitoring special case
        else
             config.hostname
    else
        config.hostname;

  # Generate OIDC application configurations from manifest
  generateOIDCApps = builtins.toJSON (builtins.listToAttrs (map (name: {
    name = name;
    value = let 
      config = allServices.${name};
      serviceDomain = getServiceDomain name config;
    in {
      name = name;
      domain = serviceDomain;
      oidc_client_id = config.interface.auth.oidc.client_id;
      oidc_client_type = config.interface.auth.oidc.client_type;
      oidc_scopes = config.interface.auth.oidc.scopes;
      redirect_uris = config.interface.auth.oidc.redirect_uris;
      launch_url = "https://${serviceDomain}";
      open_in_new_tab = true;
    };
  }) (builtins.filter (name:
    let config = allServices.${name} or {}; in
    (config.interface.auth != null) &&
    (config.interface.auth.type == "oidc") &&
    (config.interface.auth.oidc != null)
  ) (builtins.attrNames allServices))));

  # Generate Proxy provider configurations from manifest
  generateProxyApps = builtins.toJSON (builtins.listToAttrs (builtins.concatMap (name: 
    let
        config = allServices.${name};
        proxy = config.interface.proxy;
    in
    if proxy == null then [] else
    # If single proxy
    if proxy ? domain then
       (if (proxy.auth != null && proxy.auth.type == "forward_auth") then
        [{
          name = name;
          value = {
            name = name;
            domain = proxy.domain;
            external_host = "https://${proxy.domain}";
            launch_url = "https://${proxy.domain}";
            open_in_new_tab = true;
          };
        }]
        else [])
    # If multi proxy
    else
        builtins.map (proxyName: {
          name = "${name}-${proxyName}";
          value = let
            proxyConfig = proxy.${proxyName};
            serviceDomain = proxyConfig.domain;
          in {
            name = "${name}-${proxyName}";
            domain = serviceDomain;
            external_host = "https://${serviceDomain}";
            launch_url = "https://${serviceDomain}";
            open_in_new_tab = true;
          };
        }) (builtins.filter (proxyName:
          let proxyConfig = proxy.${proxyName}; in
          (proxyConfig.auth != null && proxyConfig.auth.type == "forward_auth")
        ) (builtins.attrNames proxy))
  ) (builtins.attrNames allServices)));

  # Generate outpost configuration from manifest
  generateOutpostConfig = builtins.toJSON {
    ldap = network.outposts.ldap or {};
    radius = (network.outposts.radius or {}) // {
      client_networks = "192.168.99.0/24";
      shared_secret = "changeme-radius-secret";
    };
  };

in {
  # All container specifications as JSON string (no phases)
  all_containers = containersToJson allServices;               # All services

  # Network configuration as JSON string
  network_config = networkToJson;

  # DNS records as JSON string
  dns_records = dnsRecordsToJson;

  # Service counts
  total_services = toString (builtins.length (builtins.attrNames allServices));
  phase1_count = toString (builtins.length (builtins.attrNames coreServices));
  phase2_count = "0";
  phase3_count = toString (builtins.length (builtins.attrNames appServices));

  # Network info
  network_domain = network.domain;
  network_cidr = network.network_cidr;
  network_gateway = network.gateway;
  network_vlan = toString network.vlan_tag;

  # Authentik configurations
  oidc_apps = generateOIDCApps;
  proxy_apps = generateProxyApps;
  outpost_config = generateOutpostConfig;

  # LDAP and RADIUS app configurations
  ldap_app = builtins.toJSON {
    name = "LDAP";
    slug = "ldap";
    meta_description = "LDAP authentication service";
    meta_launch_url = "";
    open_in_new_tab = false;
  };
  radius_app = builtins.toJSON {
    name = "RADIUS";
    slug = "radius";
    meta_description = "RADIUS authentication service";
    meta_launch_url = "";
    open_in_new_tab = false;
  };

  # Authentik service info
  authentik_url = "http://${coreServices.authentik.ip}:9000";
}
