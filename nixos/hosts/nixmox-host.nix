# NixMox Generic Host Template
# This template dynamically generates host configuration from the service manifest
# Usage: nixmox-host { serviceName = "postgresql"; manifest = manifest; }

{ serviceName, manifest, ... }:

# Return a module function that accepts config, lib, pkgs
{ config, lib, pkgs, ... }:

let
  # Use the validated manifest from config
  manifestConfig = config.nixmox.manifest;

  # Get service configuration from validated manifest
  serviceConfig = (manifestConfig.core_services or {}).${serviceName} or (manifestConfig.services or {}).${serviceName};
  
  # Get network configuration from validated manifest
  network = manifestConfig.network;
  baseDomain = network.domain;
  
  # Get service interface configuration
  interface = serviceConfig.interface;
  
  # Generate firewall rules based on service interface
  generateFirewallRules = serviceConfig:
    let
      # Default firewall rules
      defaultRules = {
        allowedTCPPorts = [];
        allowedUDPPorts = [];
      };
      
      # Add database port if service has database interface
      dbRules = if interface.db != null then {
        allowedTCPPorts = [ (interface.db.port or 5432) ];
      } else {};
      
      # Add proxy port if service has proxy interface
      proxyRules = if interface.proxy != null then {
        # Check if proxy is single or multiple
        allowedTCPPorts = if interface.proxy ? port then
          [ (interface.proxy.port or 8080) ]
        else
          # Multiple proxies not directly supported for port extraction in this simple logic yet,
          # but usually proxied ports are internal. If they need to be exposed, they should be in 'ports'.
          [];
      } else {};
      
      # Add health check port if specified
      healthRules = if interface.health != null && interface.health.port != null then {
        allowedTCPPorts = [ interface.health.port ];
      } else {};
      
      # Add ports from manifest ports array
      portsRules = if serviceConfig.ports != [] then {
        allowedTCPPorts = serviceConfig.ports;
      } else {};
      
      # Merge all rules
      mergedRules = defaultRules // dbRules // proxyRules // healthRules // portsRules;
    in
    mergedRules;
  
  # Generate service-specific imports
  generateImports = serviceName:
    let
      # Core imports for all hosts
      coreImports = [
        ../modules/core.nix
      ];
      
      # Service module import (if it exists)
      serviceModule = ../modules/${serviceName};
      
      # Check if service module exists (this will fail gracefully if it doesn't)
      # Note: builtins.pathExists check happens at eval time based on path provided in the wrapper call (which is outside this function)
      # But here we are inside the module function.
      # We rely on the wrapper's `generateImports` logic if we wanted to be dynamic,
      # but imports must be static relative to `config`.
      # So we can't use `config` here to decide imports.
      # We MUST use the `serviceName` argument passed to the wrapper.

      serviceImports = if builtins.pathExists serviceModule then [ serviceModule ] else [];
    in
    coreImports ++ serviceImports;
in
{
  imports = generateImports serviceName;
  
  # Host-specific configuration
  networking.hostName = serviceConfig.hostname;
  networking.domain = baseDomain;
  
  # Enable common services (SSH, monitoring, etc.)
  services.nixmox.enable = true;
  
  # Configure SSH keys from manifest
  services.nixmox.sshKeys = {
    nixmox = network.ssh_keys.nixmox or [];
    root = network.ssh_keys.root or [];
  };
  
  # Enable the specific service
  services.nixmox.${serviceName}.enable = true;
  
  # Dynamic firewall rules
  networking.firewall = generateFirewallRules serviceConfig;
}
