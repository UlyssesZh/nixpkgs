{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.pcssagent;
  pidFile = "/run/pcssagent/pbeagent.pid";
  wrappedPackage = pkgs.symlinkJoin {
    name = "pcssagent-configured-${cfg.package.version}";
    paths = [ cfg.package ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      for command in PBEAgent pcssagent-config; do
        extraFlags=()
        if [ "$command" = PBEAgent ]; then
          # Let systemd supervise restarts requested through the public command.
          extraFlags=(--run ${lib.escapeShellArg ''
            case ''${1-} in
              start | stop | restart)
                if [[ $PCSSAGENT_HOME == ${lib.escapeShellArg cfg.stateDir} && $PCSSAGENT_PID_FILE == ${lib.escapeShellArg pidFile} ]]; then
                  [[ $(${lib.getExe' pkgs.coreutils "id"} -u) == 0 ]] || exit 4
                  exec ${lib.getExe' pkgs.systemd "systemctl"} "$1" PBEAgent.service
                fi
                ;;
            esac
          ''})
        fi
        wrapProgram "$out/bin/$command" \
          --set-default PCSSAGENT_HOME ${lib.escapeShellArg cfg.stateDir} \
          --set-default PCSSAGENT_PID_FILE ${lib.escapeShellArg pidFile} \
          "''${extraFlags[@]}"
      done
    '';
  };
in
{
  options.services.pcssagent = {
    enable = lib.mkEnableOption "PowerChute Serial Shutdown Agent";

    package = lib.mkPackageOption pkgs "pcssagent" { };

    stateDir = lib.mkOption {
      type = lib.types.path;
      default = "/var/lib/pcssagent";
      example = "/srv/pcssagent";
      description = ''
        Directory for PowerChute configuration, credentials, logs, and UPS data.
        Both PBEAgent and pcssagent-config use this directory by default.

        After enabling the service, run {command}`sudo pcssagent-config` to
        configure credentials and the UPS connection. The service starts only
        after this initial configuration has created m11.cfg.
      '';
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to open TCP port 6547 for the HTTPS management interface.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ wrappedPackage ];
    services.udev.packages = [ cfg.package ];

    # Create the state directory before the administrator runs initial setup.
    systemd.tmpfiles.settings.pcssagent."${cfg.stateDir}".d = {
      mode = "0700";
      user = "root";
      group = "root";
    };

    systemd.services.PBEAgent = {
      description = "PowerChute Serial Shutdown Agent";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];
      unitConfig.ConditionPathExists = "${cfg.stateDir}/m11.cfg";
      environment = {
        PCSSAGENT_HOME = cfg.stateDir;
        PCSSAGENT_PID_FILE = pidFile;
      };
      serviceConfig = {
        Type = "forking";
        # Root is required to access the UPS and shut down the host.
        User = "root";
        UMask = "0077";
        RuntimeDirectory = "pcssagent";
        RuntimeDirectoryMode = "0700";
        PIDFile = pidFile;
        WorkingDirectory = cfg.stateDir;
        ExecStart = "${cfg.package}/bin/PBEAgent start";
        ExecStop = "${cfg.package}/bin/PBEAgent stop";
        ExecReload = "${cfg.package}/bin/PBEAgent restart";
        # The JVM converts SIGTERM into this exit status on orderly shutdown.
        SuccessExitStatus = [ 143 ];
        TimeoutStopSec = 40;
      };
    };

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [ 6547 ];
  };

  meta.maintainers = with lib.maintainers; [ ulysseszhan ];
}
