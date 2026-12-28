# Fusionne bootloader + partitions + application pour Wokwi.
Import("env")
from os.path import isfile, join


def find_esptool(env):
    platform = env.PioPlatform()
    for pkg, name in (("tool-esptool", "esptool"), ("tool-esptoolpy", "esptool.py")):
        try:
            directory = platform.get_package_dir(pkg)
        except Exception:
            directory = None
        if directory:
            candidate = join(directory, name)
            if isfile(candidate):
                return candidate
    return "esptool"


def merge_firmware(source, target, env):
    board = env.BoardConfig()
    build_dir = env.subst("$BUILD_DIR")
    merged = join(build_dir, "firmware.merged.bin")
    esptool = find_esptool(env)
    images = [(offset, env.subst(path)) for offset, path in env.get("FLASH_EXTRA_IMAGES", [])]
    images.append((env.subst("$ESP32_APP_OFFSET"), str(target[0])))
    launcher = ['"%s"' % esptool] if not esptool.endswith(".py") else ['"$PYTHONEXE"', '"%s"' % esptool]
    cmd = launcher + [
        "--chip",
        board.get("build.mcu", "esp32s3"),
        "merge-bin",
        "-o",
        '"%s"' % merged,
        "--flash-mode",
        board.get("build.flash_mode", "dio"),
        "--flash-size",
        board.get("upload.flash_size", "4MB"),
    ]
    for offset, path in images:
        cmd += [offset if isinstance(offset, str) else hex(offset), '"%s"' % path]
    env.Execute(env.VerboseAction(" ".join(cmd), "Merging firmware images into %s" % merged))


env.AddPostAction("$BUILD_DIR/${PROGNAME}.bin", merge_firmware)
