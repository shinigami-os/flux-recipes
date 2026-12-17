#!/usr/bin/python3 -I
# Kira: on a Clevo laptop, the firmware's own power profile (its fans and power limits) follows the power mode of
# power-profiles-daemon. It is set through tuxedo_io (tuxedo-drivers, in Kira's kernel), the call and the values
# Tuxedo Control Center uses for Clevo machines.
import fcntl
import struct
import subprocess
import time

DEVICE = "/dev/tuxedo_io"
W_CL_PERF_PROFILE = 0x4008EE15   # _IOW(0xEC + 2, 0x15, int32_t *), tuxedo_io_ioctl.h
# TCC's Clevo profiles: quiet 0, power_saving 1, performance 2 (the highest, the firmware's default), entertainment 3
FIRMWARE = {"power-saver": 1, "balanced": 3, "performance": 2}


def mode():
    try:
        out = subprocess.run(["powerprofilesctl", "get"], capture_output=True, text=True, timeout=10)
        return out.stdout.strip() if out.returncode == 0 else None
    except (OSError, subprocess.TimeoutExpired):
        return None


def apply(name):
    with open(DEVICE, "rb") as dev:
        fcntl.ioctl(dev, W_CL_PERF_PROFILE, struct.pack("i", FIRMWARE[name]))
    print("firmware profile for " + name, flush=True)


def main():
    applied = None
    while True:
        # every PropertiesChanged of the daemon: ActiveProfile is read again rather than parsed out of the signal
        watch = subprocess.Popen(["dbus-monitor", "--system",
                                  "type='signal',member='PropertiesChanged',path='/org/freedesktop/UPower/PowerProfiles'"],
                                 stdout=subprocess.PIPE, text=True)
        current = mode()
        if current in FIRMWARE and current != applied:
            apply(current)
            applied = current
        for line in watch.stdout:
            if "ActiveProfile" not in line:
                continue
            current = mode()
            if current in FIRMWARE and current != applied:
                apply(current)
                applied = current
        watch.wait()
        time.sleep(5)   # the bus or the daemon went away: look again


main()
