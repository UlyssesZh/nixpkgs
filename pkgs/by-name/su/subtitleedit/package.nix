{
  lib,
  buildDotnetModule,
  fetchFromGitHub,
  callPackage,
  dotnetCorePackages,
  ffmpeg,
  fontconfig,
  libGL,
  libxcursor,
  libxi,
  libxrandr,
  mpv-unwrapped,
  nix-update-script,
}:

buildDotnetModule (finalAttrs: {
  pname = "subtitleedit";
  version = "5.4.0";

  __structuredAttrs = true;
  strictDeps = true;

  src = fetchFromGitHub {
    owner = "SubtitleEdit";
    repo = "subtitleedit";
    tag = "v${finalAttrs.version}";
    hash = "sha256-jaufgTAWcjR3D0y1Z+47iJkYtdfibuWzngLKkRe1z/4=";
  };

  dotnet-sdk = dotnetCorePackages.sdk_10_0;
  dotnet-runtime = dotnetCorePackages.runtime_10_0;
  nugetDeps = ./deps.json;
  projectFile = "src/ui/UI.csproj";
  executables = [ "SubtitleEdit" ];

  postPatch = ''
    # libmpv discovery checks File.Exists, so LD_LIBRARY_PATH alone is insufficient.
    substituteInPlace src/ui/Logic/VideoPlayers/LibMpvDynamic/LibMpvDynamicPlayer.cs \
      --replace-fail '"/app/lib"' '"${lib.getLib mpv-unwrapped}/lib"'
  '';

  runtimeDeps = [
    fontconfig
    libGL
    libxcursor
    libxi
    libxrandr
    # Also retain libmpv in the closure: the path embedded in the assembly is UTF-16.
    mpv-unwrapped
  ];

  makeWrapperArgs = [
    "--prefix"
    "PATH"
    ":"
    (lib.makeBinPath [ ffmpeg ])
  ];

  postInstall = ''
    install -Dm644 installer/flatpak/dk.nikse.subtitleedit.desktop \
      $out/share/applications/dk.nikse.subtitleedit.desktop
    for size in 16 24 32 48 64 128; do
      install -Dm644 installer/flatpak/icons/dk.nikse.subtitleedit-$size.png \
        $out/share/icons/hicolor/''${size}x''${size}/apps/dk.nikse.subtitleedit.png
    done
  '';

  passthru = {
    updateScript = nix-update-script { };
    tests.video-playback = callPackage ./test.nix { subtitleedit = finalAttrs.finalPackage; };
  };

  meta = {
    description = "Subtitle editor";
    homepage = "https://github.com/SubtitleEdit/subtitleedit";
    changelog = "https://github.com/SubtitleEdit/subtitleedit/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mit;
    maintainers = with lib.maintainers; [ ulysseszhan ];
    mainProgram = "SubtitleEdit";
    platforms = lib.platforms.linux;
  };
})
