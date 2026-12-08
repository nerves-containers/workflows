#!/usr/bin/env python3
"""Write firmware to a disk image, boot it in QEMU and wait for the result.

usage: run.py <board> <images dir of the system> <firmware>
"""

import os
import re
import selectors
import shutil
import subprocess
import sys
import tempfile
import time

TIMEOUT = int(os.environ.get("SMOKE_TEST_TIMEOUT", "1500"))


def virt(images, disk, tmp):
    return [
        "qemu-system-aarch64", "-M", "virt", "-cpu", "cortex-a53", "-smp", "2", "-m", "1G",
        "-kernel", f"{images}/little_loader.elf",
        "-global", "virtio-mmio.force-legacy=false",
        "-drive", f"if=none,file={disk},format=raw,id=disk",
        "-device", "virtio-blk-device,drive=disk,bus=virtio-mmio-bus.0",
    ]


def pc(images, disk, tmp):
    accel = ["-accel", "kvm"] if os.access("/dev/kvm", os.W_OK) else []
    return [
        "qemu-system-x86_64", *accel, "-smp", "2", "-m", "1G",
        "-drive", f"file={disk},format=raw,if=virtio",
    ]


def uefi(images, disk, tmp):
    """The firmware needs a boot entry that names the initramfs, so pass both files directly."""
    files = {name: unzip(f"data/{name}", tmp) for name in ("bzImage", "nerves_initramfs")}
    accel = ["-accel", "kvm"] if os.access("/dev/kvm", os.W_OK) else []
    return [
        # The system is compiled for Atom, which the default CPU doesn't support.
        "qemu-system-x86_64", *accel, "-cpu", "max", "-smp", "2", "-m", "2G", "-bios", "/usr/share/ovmf/OVMF.fd",
        "-kernel", files["bzImage"], "-initrd", files["nerves_initramfs"], "-append", "console=ttyS0",
        "-drive", f"file={disk},format=raw,if=virtio",
    ]


def bananapi_m1(images, disk, tmp):
    """QEMU has no Banana Pi M1. Boot the same kernel on the related M2 Ultra."""
    return [
        "qemu-system-arm", "-M", "bpim2u", "-kernel", f"{images}/zImage",
        "-dtb", f"{images}/sun8i-r40-bananapi-m2-ultra.dtb",
        "-append", "console=ttyS0,115200 root=/dev/mmcblk0p2 rootfstype=squashfs ro rootwait",
        "-drive", f"file={disk},format=raw,if=sd",
    ]


def raspi(qemu, machine, kernel, dtb, console="ttyAMA0", swap_mmc=False, options="", qemu_args=()):
    """QEMU doesn't emulate the Raspberry Pi bootloader, so pass it what config.txt
    and cmdline.txt would select."""

    def command(images, disk, tmp):
        tree = shutil.copy(f"{images}/{dtb}", tmp)
        if swap_mmc:
            # QEMU connects the SD card to the controller that Linux names mmc1.
            card, other = (fdt("get", tree, "/aliases", name) for name in ("mmc1", "mmc0"))
            fdt("put", tree, "/aliases", "mmc0", card)
            fdt("put", tree, "/aliases", "mmc1", other)
        return [
            qemu, "-M", machine, *qemu_args, "-kernel", f"{images}/{kernel}", "-dtb", tree,
            "-append", f"{kernel_cmdline(images)} console={console},115200 {options}",
            "-drive", f"file={disk},format=raw,if=sd",
        ]

    return command


def raspi5(images, disk, tmp):
    """QEMU has no Raspberry Pi 5. Boot its kernel on a generic machine and load the
    root filesystem into a RAM disk, since the kernel has no driver for the disks."""
    rootfs = unzip("data/rootfs.img", tmp)
    size = os.path.getsize(rootfs) // 1024 + 1024
    return [
        "qemu-system-aarch64", "-M", "virt,gic-version=2", "-cpu", "cortex-a76", "-smp", "2", "-m", "2G",
        "-kernel", f"{images}/Image", "-initrd", rootfs,
        "-append", f"root=/dev/ram0 ramdisk_size={size} rootfstype=squashfs ro"
        " cgroup_enable=memory smoke_test.tmpfs console=ttyAMA0",
    ]


def unzip(name, tmp):
    """Extract a file from the firmware."""
    path = f"{tmp}/{os.path.basename(name)}"
    with open(path, "wb") as f:
        subprocess.run(["unzip", "-q", "-p", sys.argv[3], name], stdout=f, check=True)
    return path


def fdt(action, tree, *args):
    result = subprocess.run([f"fdt{action}", "-t", "s", tree, *args], check=True, capture_output=True, text=True)
    return result.stdout.strip()


BOARDS = {
    "qemu_aarch64": virt,
    "x86_64": pc,
    "x86_64_uefi": uefi,
    "bananapi_m1": bananapi_m1,
    "rpi": raspi("qemu-system-arm", "raspi0", "zImage", "bcm2708-rpi-zero.dtb",
                 # This driver crashes because QEMU doesn't emulate its registers.
                 options="initcall_blacklist=bcm2835_power_driver_init"),
    # The system uses ARMv8 instructions, so it needs a Cortex-A53 in 32-bit mode.
    # Booting hangs intermittently in this mode if more than one core is enabled.
    "rpi3": raspi("qemu-system-aarch64", "raspi3b", "zImage", "bcm2710-rpi-3-b.dtb", "ttyAMA1",
                  options="maxcpus=1",
                  qemu_args=("-global", "cortex-a53-arm-cpu.aarch64=off", "-global", "bcm2837.enabled-cpus=1")),
    "rpi3_64": raspi("qemu-system-aarch64", "raspi3b", "Image", "bcm2710-rpi-3-b.dtb", "ttyAMA1"),
    "rpi4": raspi("qemu-system-aarch64", "raspi4b", "Image", "bcm2711-rpi-4-b.dtb", "ttyAMA1", swap_mmc=True),
    "rpi5": raspi5,
}


def kernel_cmdline(images):
    with open(f"{images}/cmdline-a.txt") as f:
        line = [line for line in f.read().splitlines() if line and not line.startswith("#")][-1]
    return re.sub(r"\b(quiet|console=\S+)\s*", "", line).strip()


def main():
    board, images, firmware = sys.argv[1:]
    with tempfile.TemporaryDirectory() as tmp:
        disk = f"{tmp}/disk.img"
        if board == "x86_64_uefi":
            # The data partition alone is 4 GiB, and GPT keeps a backup at the end of the disk.
            with open(disk, "wb") as f:
                f.truncate(8 << 30)
        subprocess.run(["fwup", "-q", "-a", "-i", firmware, "-d", disk, "-t", "complete"], check=True)
        # SD cards must have a power of two size.
        size = 1 << max(os.path.getsize(disk) - 1, (2 << 30) - 1).bit_length()
        os.truncate(disk, size)
        command = BOARDS[board](images, disk, tmp) + ["-nographic", "-no-reboot"]
        print(" ".join(command), flush=True)
        sys.exit(boot(command))


def boot(command):
    qemu = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    selector = selectors.DefaultSelector()
    selector.register(qemu.stdout, selectors.EVENT_READ)
    deadline = time.monotonic() + TIMEOUT
    output = b""
    try:
        while time.monotonic() < deadline:
            if not selector.select(timeout=5):
                continue
            data = os.read(qemu.stdout.fileno(), 65536)
            if not data:
                print("\nQEMU exited before the test finished")
                return 1
            sys.stdout.buffer.write(data)
            sys.stdout.flush()
            output = (output + data)[-200000:]
            if b"SMOKE_TEST PASSED" in output:
                return 0
            if b"SMOKE_TEST FAILED" in output or b"Kernel panic" in output:
                return 1
        print(f"\nNo result after {TIMEOUT} seconds")
        return 1
    finally:
        qemu.kill()
        qemu.wait()


if __name__ == "__main__":
    main()
