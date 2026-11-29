{
  runCommand,
  lib,
  subtitleedit,
  ffmpeg,
  xvfb-run,
  xdotool,
  imagemagick,
  python3,
  mesa,
  makeFontsConf,
  dejavu_fonts,
}:

runCommand "subtitleedit-video-playback"
  {
    __structuredAttrs = true;
    strictDeps = true;
    nativeBuildInputs = [
      ffmpeg
      xvfb-run
      xdotool
      imagemagick
      (python3.withPackages (ps: [ ps.pillow ]))
    ];
    env = {
      FONTCONFIG_FILE = makeFontsConf { fontDirectories = [ dejavu_fonts ]; };
      LIBGL_ALWAYS_SOFTWARE = "1";
      LIBGL_DRIVERS_PATH = "${mesa}/lib/dri";
      __GLX_VENDOR_LIBRARY_NAME = "mesa";
      __EGL_VENDOR_LIBRARY_FILENAMES = "${mesa}/share/glvnd/egl_vendor.d/50_mesa.json";
      LD_LIBRARY_PATH = lib.makeLibraryPath [ mesa ];
    };
  }
  ''
    export HOME=$TMPDIR/home
    export XDG_CONFIG_HOME=$HOME/.config
    mkdir -p "$XDG_CONFIG_HOME" screenshots

    # The left half identifies the playback position; the right half keeps moving
    # so that comparing two screenshots also verifies pause.
    ffmpeg -hide_banner -loglevel error \
      -f lavfi -i 'testsrc2=size=640x360:rate=25:duration=12' \
      -f lavfi -i 'sine=frequency=440:sample_rate=48000:duration=12' \
      -vf "hue=s=0,drawbox=x=0:y=0:w=320:h=360:color=red:t=fill:enable='lt(t,3)',drawbox=x=0:y=0:w=320:h=360:color=lime:t=fill:enable='between(t,3,6)',drawbox=x=0:y=0:w=320:h=360:color=blue:t=fill:enable='gte(t,6)'" \
      -c:v libx264 -pix_fmt yuv420p -c:a aac colors.mp4

    xvfb-run -s '-screen 0 1280x900x24 +extension GLX' \
      python ${./test-video-playback.py} ${lib.getExe subtitleedit} "$PWD/colors.mp4" "$PWD/screenshots" \
      || { cat screenshots/subtitleedit.log; exit 1; }
    cp -r screenshots "$out"
  ''
