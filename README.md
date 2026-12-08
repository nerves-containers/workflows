# Workflows

Shared GitHub Actions workflows for the [nerves_containers](https://github.com/nerves-containers) systems.

`system.yml` builds a Nerves system, boots it in QEMU and creates a draft release for version tags.

## Boot test

`smoke_test` is a small Nerves app. It checks the data partition and cgroups, starts balena-engine and runs a container with a memory limit and a published port.

QEMU doesn't emulate the Raspberry Pi bootloader, so the Raspberry Pi tests load the kernel directly. They don't test `config.txt`, `autoboot.txt` or switching between firmware slots.

| System | QEMU machine |
|---|---|
| `qemu_aarch64` | `virt`, boots from disk |
| `x86_64` | Default PC, boots from disk |
| `rpi` | `raspi0` |
| `rpi3` | `raspi3b` in 32-bit mode with one core |
| `rpi3_64` | `raspi3b` |
| `rpi4` | `raspi4b` |
| `rpi5` | `virt` with the Raspberry Pi 5 kernel. The root filesystem runs from a RAM disk and the data partition isn't tested. |

To run the test locally, install the [Nerves build tools](https://hexdocs.pm/nerves/installation.html) and Docker:

```sh
smoke_test/test.sh rpi4 path/to/nerves_containers_rpi4 path/to/system-artifact.tar.gz
```
