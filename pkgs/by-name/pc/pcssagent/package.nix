{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  libarchive,
  makeWrapper,
  unzip,
  jdk21_headless,
  coreutils,
  gnused,
  util-linux,
  systemd,
  gnugrep,
  ncurses,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "pcssagent";
  version = "1.6.1-301";

  src = fetchurl {
    name = "pcssagent-${finalAttrs.version}.tar.gz";
    url = "https://download.se.com/files?p_enDocType=Software+-+Release&p_Doc_Ref=SPD-PCSS_LNX_EN&p_File_Name=pcssagent-${finalAttrs.version}-EN.x86_64.tar.gz";
    hash = "sha256-/llvZw8JenJ3pGedD/a3R1vWU09Mf0vSivwhNdgDKr8=";
  };

  nativeBuildInputs = [
    autoPatchelfHook
    libarchive
    makeWrapper
    unzip
  ];
  buildInputs = [ stdenv.cc.cc.lib ];

  sourceRoot = ".";
  postUnpack = ''
    # The RPM contains directories without owner write/execute permissions.
    bsdtar --extract --file pcssagent-*.rpm --no-same-permissions
    chmod -R u+rwX opt
  '';

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/share" "$out/bin" "$out/libexec/pcssagent" "$out/lib/udev/rules.d"
    cp -r opt/APC/PowerChuteSerialShutdown/Agent "$out/share/pcssagent"
    agent="$out/share/pcssagent"

    # Generate upstream's configuration interface with its interactive prompts.
    pushd "$agent"
    RPM_INSTALL_PREFIX="$agent" LANG=en_US.UTF-8 bash ./CreateScripts.sh x86_64
    popd
    mv "$agent/config.sh" "$out/libexec/pcssagent/config.sh"
    configScript="$out/libexec/pcssagent/config.sh"
    substituteInPlace "$configScript" \
      --replace-fail "$agent/../jre/bin/java" \
        '${lib.getExe' jdk21_headless "java"} -Djava.library.path='"$agent/lib/linux64" \
      --replace-fail "$agent" '"$PCSSAGENT_HOME"' \
      --replace-fail 'if [ -x /usr/bin/systemctl ]; then' \
        'if ${lib.getExe' systemd "systemctl"} cat PBEAgent.service >/dev/null 2>&1; then' \
      --replace-fail 'systemctl start PBEAgent' '${lib.getExe' systemd "systemctl"} start PBEAgent' \
      --replace-fail '/etc/init.d/PBEAgent' "$out/bin/PBEAgent"
    # The launcher stops the agent before refreshing links to packaged files.
    sed -i '/^# Stop agent if running$/,/^# Prepare to change parameters$/c\
    # Stopped by the configuration launcher.' "$configScript"
    patchShebangs "$configScript"

    install -m644 "$agent/50-se-ups.rules" "$agent/99-se-ups.rules" "$out/lib/udev/rules.d/"
    # The udev rules are installed above in their standard location.
    rm "$agent/50-se-ups.rules" "$agent/99-se-ups.rules"
    # NixOS does not use HAL device policies.
    rm "$agent/50-se-ups-policy.fdi"
    # The NixOS module supplies a unit with Nix paths and a runtime PID file.
    rm "$agent/PBEAgent.service"
    # Keep the generated configuration script and use our state-aware controller.
    rm "$agent/CreateScripts.sh" "$agent/bin/startup"
    # Nix manages Java installation instead of this installer.
    rm "$agent/InstallJava.sh"
    # Use jdk21_headless instead of the bundled Java runtime.
    rm "$agent/jrelnx.zip"
    cp -r EULA "$agent/"

    # Load the serial JNI library from java.library.path instead of extracting
    # an unpatched ELF library from the JAR at runtime.
    unzip -p "$agent/lib/nrjavaserial-5.2.1.jar" \
      native/linux/x86_64/libNRJavaSerial.so > "$agent/lib/linux64/libNRJavaSerial.so"
    ln -s libPocoFoundation.so.95 "$agent/lib/linux64/libPocoFoundation.so"

    substituteInPlace "$agent/bin/shutdown" \
      --replace-fail /bin/sleep ${lib.getExe' coreutils "sleep"} \
      --replace-fail /sbin/shutdown ${lib.getExe' systemd "shutdown"}
    substituteInPlace "$agent/bin/notifier" \
      --replace-fail 'PATH=/bin:/sbin:/usr/bin:/usr/sbin:/etc:/usr/ccs/bin' \
        'PATH=${
          lib.makeBinPath [
            coreutils
            gnused
            util-linux
          ]
        }'
    patchShebangs "$agent/bin" "$agent/cmdfiles"

    for script in ${./state.sh} ${./PBEAgent.sh} ${./launcher.sh}; do
      target="$out/libexec/pcssagent/$(stripHash "$script")"
      substitute "$script" "$target" \
        --subst-var out \
        --subst-var-by java ${lib.getExe' jdk21_headless "java"}
      chmod +x "$target"
      patchShebangs "$target"
    done
    for entry in PBEAgent:PBEAgent.sh pcssagent-config:launcher.sh; do
      makeWrapper "$out/libexec/pcssagent/''${entry#*:}" "$out/bin/''${entry%%:*}" \
        --prefix PATH : ${
          lib.makeBinPath [
            coreutils
            gnugrep
            ncurses
            util-linux
          ]
        }
    done

    runHook postInstall
  '';

  passthru = {
    updateScript = ./update.sh;
  };

  meta = {
    description = "PowerChute Serial Shutdown Agent for APC UPS devices";
    homepage = "https://www.se.com/us/en/product-range/137943580-powerchute-serial-shutdown/";
    longDescription = ''
      PowerChute monitors a UPS connected over USB or a serial cable and shuts
      down the host when necessary. Run pcssagent-config to configure the UPS
      and credentials. PBEAgent supports start, stop, restart, and status.
      Both commands use /var/lib/pcssagent for writable state; PCSSAGENT_HOME
      overrides this directory. On NixOS, services.pcssagent manages the state
      directory, USB device rules, and systemd service.
    '';
    license = lib.licenses.unfree;
    sourceProvenance = with lib.sourceTypes; [
      binaryNativeCode
      binaryBytecode
    ];
    maintainers = with lib.maintainers; [ ulysseszhan ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "PBEAgent";
  };
})
