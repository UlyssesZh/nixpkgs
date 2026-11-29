from pathlib import Path
import subprocess
import sys
import time

from PIL import Image, ImageChops


executable, video, output = sys.argv[1:]
output = Path(output)


def screenshot(name):
    path = output / f"{name}.png"
    subprocess.run(["import", "-window", "root", str(path)], check=True)
    return Image.open(path).convert("RGB")


def color_bounds(image, channel):
    # Ignore antialiasing and video compression at the edges.
    channels = image.split()
    strong = channels[channel].point(lambda value: 255 if value > 220 else 0)
    for index in range(3):
        if index != channel:
            strong = ImageChops.multiply(
                strong, channels[index].point(lambda value: 255 if value < 30 else 0)
            )
    bounds = strong.getbbox()
    count = strong.histogram()[255]
    return bounds if count > 20000 else None


def wait_for_color(channel, name, timeout=30):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        assert app.poll() is None, "Subtitle Edit exited unexpectedly"
        image = screenshot(name)
        bounds = color_bounds(image, channel)
        if bounds:
            return image, bounds
        time.sleep(0.2)
    raise AssertionError(f"Video did not render {name} frames")


with (output / "subtitleedit.log").open("w") as log:
    app = subprocess.Popen([executable, "--video", video], stdout=log, stderr=log)
    try:
        # Exercise the default player, without pre-seeding Settings.json or
        # downloading a player into the user profile.
        _, bounds = wait_for_color(0, "loaded")
        windows = subprocess.check_output(
            ["xdotool", "search", "--onlyvisible", "--class", "SubtitleEdit"],
            text=True,
        ).splitlines()
        subprocess.run(["xdotool", "windowfocus", "--sync", windows[-1]], check=True)
        subprocess.run(["xdotool", "key", "space"], check=True)
        wait_for_color(1, "playing", timeout=15)
        subprocess.run(["xdotool", "key", "space"], check=True)
        time.sleep(0.5)
        paused = screenshot("paused")
        assert color_bounds(paused, 1), "Pause did not stop in the green segment"
        time.sleep(1)
        still_paused = screenshot("still-paused")
        # Include the moving test pattern in the right half of the player.
        left, top, right, bottom = bounds
        player = (left + 10, top + 10, min(left + 2 * (right - left) - 10, 1270), bottom - 10)
        assert ImageChops.difference(
            paused.crop(player), still_paused.crop(player)
        ).getbbox() is None, "Video continued playing after pause"
        subprocess.run(["xdotool", "key", "--repeat", "4", "--delay", "100", "Right"], check=True)
        wait_for_color(2, "seeked")
        print("Default libmpv player: load, play, pause, and seek passed")
    finally:
        app.terminate()
        try:
            app.wait(timeout=10)
        except subprocess.TimeoutExpired:
            app.kill()
            app.wait()
        error_log = Path.home() / ".config" / "Subtitle Edit" / "error-log.txt"
        if error_log.exists():
            print(error_log.read_text(), flush=True)
