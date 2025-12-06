{ config, lib, ... }:

with lib;

let
  # Submodules for various parts of the manifest

  # Resource limits
  resourcesSubmodule = types.submodule {
    options = {
      cores = mkOption { type = types.int; default = 2; };
      memory = mkOption { type = types.int; default = 2048; };
      disk_gb = mkOption { type = types.int; default = 16; };
    };
  };

  # Database configuration
  dbSubmodule = types.submodule {
    options = {
      host = mkOption { type = types.str; };
      name = mkOption { type = types.str; };
      owner = mkOption { type = types.str; };
      port = mkOption { type = types.int; default = 5432; };
      password = mkOption { type = types.nullOr types.str; default = null; };
      superuser = mkOption { type = types.bool; default = false; };
      extensions = mkOption { type = types.listOf types.str; default = []; };
      additionaldbs = mkOption { type = types.listOf types.str; default = []; };
    };
  };

  # Auth configuration
  oidcSubmodule = types.submodule {
    freeformType = types.attrsOf types.any;
    options = {
      client_id = mkOption { type = types.nullOr types.str; default = null; };
      client_type = mkOption { type = types.enum [ "public" "confidential" ]; default = "confidential"; };
      redirect_uris = mkOption { type = types.listOf types.str; default = []; };
      scopes = mkOption { type = types.listOf types.str; default = [ "openid" "email" "profile" ]; };
      username_claim = mkOption { type = types.str; default = "preferred_username"; };
      groups_claim = mkOption { type = types.str; default = "groups"; };
    };
  };

  authSubmodule = types.submodule {
    options = {
      type = mkOption { type = types.enum [ "oidc" "forward_auth" ]; };
      provider = mkOption { type = types.str; default = "authentik"; };
      oidc = mkOption { type = types.nullOr oidcSubmodule; default = null; };
      forward_auth_upstream = mkOption { type = types.nullOr types.str; default = null; };
    };
  };

  # Proxy configuration
  proxySubmodule = types.submodule {
    freeformType = types.attrsOf types.any;
    options = {
      domain = mkOption { type = types.str; };
      path = mkOption { type = types.str; default = "/"; };
      upstream = mkOption { type = types.str; };
      tls = mkOption { type = types.bool; default = true; };
      authz = mkOption { type = types.bool; default = false; };
      auth = mkOption { type = types.nullOr authSubmodule; default = null; };
      extra_config = mkOption { type = types.nullOr types.str; default = null; };
    };
  };

  # Health check configuration
  healthSubmodule = types.submodule {
    options = {
      startup = mkOption { type = types.str; };
      liveness = mkOption { type = types.str; };
      interval = mkOption { type = types.int; default = 30; };
      timeout = mkOption { type = types.int; default = 60; };
      retries = mkOption { type = types.int; default = 3; };
      port = mkOption { type = types.nullOr types.int; default = null; };
    };
  };

  # Interface configuration
  interfaceSubmodule = types.submodule {
    options = {
      terraform = mkOption { type = types.attrsOf types.any; default = {}; };

      # DB can be a single config or multiple named configs
      db = mkOption {
        type = types.nullOr dbSubmodule;
        default = null;
      };
      dbs = mkOption {
        type = types.attrsOf dbSubmodule;
        default = {};
      };

      # Auth config
      auth = mkOption { type = types.nullOr authSubmodule; default = null; };

      # Proxy can be a single config or multiple named configs
      proxy = mkOption {
        type = types.nullOr (types.either proxySubmodule (types.attrsOf proxySubmodule));
        default = null;
      };

      health = mkOption { type = types.nullOr healthSubmodule; default = null; };
    };
  };

  # Service definition
  serviceSubmodule = types.submodule {
    freeformType = types.attrsOf types.any; # Allow extra fields for now
    options = {
      enable = mkOption { type = types.bool; default = true; };
      ip = mkOption { type = types.str; };
      hostname = mkOption { type = types.str; };
      vmid = mkOption { type = types.int; };
      version = mkOption { type = types.str; default = "1.0"; };

      resources = mkOption { type = resourcesSubmodule; default = {}; };

      onboot = mkOption { type = types.bool; default = true; };
      start = mkOption { type = types.bool; default = true; };

      depends_on = mkOption { type = types.listOf types.str; default = []; };
      ports = mkOption { type = types.listOf types.int; default = []; };

      interface = mkOption { type = interfaceSubmodule; default = {}; };
    };
  };

in
{
  options.nixmox.manifest = {
    network = mkOption {
      description = "Network infrastructure configuration";
      type = types.submodule {
        freeformType = types.attrsOf types.any;
        options = {
          domain = mkOption { type = types.str; default = "nixmox.lan"; };
          dns_server = mkOption { type = types.str; };
          gateway = mkOption { type = types.str; };
          network_cidr = mkOption { type = types.str; };
          vlan_tag = mkOption { type = types.int; };
          ssh_keys = mkOption {
            type = types.attrsOf (types.listOf types.str);
            default = {};
          };
          outposts = mkOption {
            type = types.attrsOf (types.attrsOf types.any);
            default = {};
          };
        };
      };
    };

    core_services = mkOption {
      description = "Core services (always required, deployed first)";
      type = types.attrsOf serviceSubmodule;
      default = {};
    };

    services = mkOption {
      description = "Application services (deployed after core services)";
      type = types.attrsOf serviceSubmodule;
      default = {};
    };

    deployment_phases = mkOption {
      description = "Deployment phases and ordering";
      type = types.attrsOf (types.listOf types.str);
      default = {};
    };

    health_check_timeout = mkOption { type = types.int; default = 600; };
    retry_attempts = mkOption { type = types.int; default = 5; };
    retry_delay = mkOption { type = types.int; default = 15; };

    enable_rollback = mkOption { type = types.bool; default = true; };
    enable_health_monitoring = mkOption { type = types.bool; default = true; };
    enable_dependency_graphing = mkOption { type = types.bool; default = true; };
    enable_deployment_logging = mkOption { type = types.bool; default = true; };
  };
}
