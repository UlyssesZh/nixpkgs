{ lib, ... }:
{
  name = "pcssagent";
  meta.maintainers = with lib.maintainers; [ ulysseszhan ];
  node.pkgsReadOnly = false;

  defaults =
    { pkgs, ... }:
    {
      nixpkgs.config.allowUnfree = true;
      services.pcssagent.enable = true;
      environment.systemPackages = [ pkgs.curl ];
      virtualisation.memorySize = 1536;
    };

  nodes = {
    default_state = { };
    custom_state.services.pcssagent = {
      stateDir = "/srv/powerchute state";
      openFirewall = true;
    };
  };

  testScript = { nodes, ... }: ''
    import shlex

    start_all()
    cases = [
        (default_state, "/var/lib/pcssagent"),
        (custom_state, "/srv/powerchute state"),
    ]
    pid_file = "/run/pcssagent/pbeagent.pid"
    base_agent = "${nodes.default_state.services.pcssagent.package}/bin/PBEAgent"
    configure = "pcssagent-config user=SmokeTest pass=TestPass12345! signal=serial port=/dev/null"

    for node, state_dir in cases:
        state = shlex.quote(state_dir)
        with subtest(f"initial setup on {node.name}"):
            node.wait_for_unit("multi-user.target")
            node.succeed(f"test $(stat -c %a {state}) = 700")
            node.succeed("test -x /run/current-system/sw/bin/PBEAgent")
            node.succeed("test -x /run/current-system/sw/bin/pcssagent-config")
            node.succeed("test ! -e /run/current-system/sw/bin/pcssagent")
            node.succeed("grep -F 051d /etc/udev/rules.d/50-se-ups.rules")
            node.succeed("test -e /etc/udev/rules.d/99-se-ups.rules")
            node.fail("systemctl is-active --quiet PBEAgent.service")
            assert node.execute("PBEAgent")[0] == 2
            assert node.execute("PBEAgent status")[0] == 3
            node.succeed("PBEAgent stop")
            # /dev/null exercises setup and the web interface without a UPS.
            node.succeed(configure)
            node.succeed(f"test -s {state}/m11.cfg")
            node.succeed(f"touch {state}/cmdfiles/preserve-me")
            node.succeed("systemctl start PBEAgent.service")
            node.wait_for_unit("PBEAgent.service")
            node.wait_for_open_port(6547)
            node.succeed("curl --fail --insecure https://localhost:6547/ -o /dev/null")
            assert "Running." in node.succeed("PBEAgent status")
            original_pid = node.succeed(f"cat {pid_file}").strip()
            node.succeed("PBEAgent start")
            assert node.succeed(f"cat {pid_file}").strip() == original_pid

    with subtest("management firewall"):
        default_state.succeed("nc -z -w 5 custom_state 6547")
        custom_state.fail("nc -z -w 3 default_state 6547")
        custom_state.succeed("test ! -e /var/lib/pcssagent")

    for node, state_dir in cases:
        state = shlex.quote(state_dir)
        with subtest(f"lifecycle and configuration on {node.name}"):
            original_pid = node.succeed(f"cat {pid_file}").strip()
            node.succeed("systemctl restart PBEAgent.service")
            node.wait_for_open_port(6547)
            assert node.succeed(f"cat {pid_file}").strip() != original_pid
            node.succeed("PBEAgent restart")
            node.wait_for_unit("PBEAgent.service")
            node.wait_for_open_port(6547)
            node.succeed("systemctl reload PBEAgent.service")
            node.wait_for_unit("PBEAgent.service")
            node.wait_for_open_port(6547)
            # Like upstream config.sh, configuration first stops a running agent.
            node.succeed(configure)
            node.wait_until_fails("systemctl is-active --quiet PBEAgent.service")
            assert node.execute("PBEAgent status")[0] == 3
            node.succeed(f"test -e {state}/cmdfiles/preserve-me")
            node.succeed("systemctl start PBEAgent.service")
            node.wait_for_open_port(6547)
            node.succeed("systemctl stop PBEAgent.service")

        with subtest(f"standalone upstream commands on {node.name}"):
            agent = f"env PCSSAGENT_HOME={state} {base_agent}"
            standalone_pid = f"{state}/pbeagent.pid"
            node.succeed(f"{agent} start")
            node.wait_for_open_port(6547)
            original_pid = node.succeed(f"cat {standalone_pid}").strip()
            node.succeed(f"{agent} restart")
            node.wait_for_open_port(6547)
            assert node.succeed(f"cat {standalone_pid}").strip() != original_pid
            node.succeed(f"{agent} stop", f"{agent} stop")
            assert node.execute(f"{agent} status")[0] == 3
            # A stale PID must not cause an unrelated process to be signalled.
            node.succeed(f"echo 1 > {standalone_pid}", f"{agent} stop", "kill -0 1")

    with subtest("persistent custom state"):
        custom_state.shutdown()
        custom_state.start()
        custom_state.wait_for_unit("PBEAgent.service")
        custom_state.wait_for_open_port(6547)
        custom_state.succeed("test -e '/srv/powerchute state/cmdfiles/preserve-me'")
        custom_state.succeed("test ! -e /var/lib/pcssagent")
  '';
}
