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
| `x86_64_uefi` | Default PC with UEFI firmware. The kernel and initramfs are loaded directly. |
| `bananapi_m1` | `bpim2u`, a related board. U-Boot isn't tested. |
| `rpi` | `raspi0` |
| `rpi3` | `raspi3b` in 32-bit mode with one core |
| `rpi3_64` | `raspi3b` |
| `rpi4` | `raspi4b` |
| `rpi5` | `virt` with the Raspberry Pi 5 kernel. The root filesystem runs from a RAM disk and the data partition isn't tested. |

To run the test locally, install the [Nerves build tools](https://hexdocs.pm/nerves/installation.html) and Docker:

```sh
smoke_test/test.sh rpi4 path/to/nerves_containers_rpi4 path/to/system-artifact.tar.gz
```

## Upstream updates

`update.yml` checks for a new upstream release each night. If there is one, it merges the release into an `upstream/<version>` branch, lets Claude resolve conflicts and review the merge, and opens a pull request. If CI fails on that branch, Claude tries to fix the build, up to three times per pull request. A maintainer merges the pull request.

- Use a merge commit. Squashing or rebasing loses the upstream history, and the next update will conflict.
- To skip a release, close its pull request and keep the branch. To retry a release, delete the branch and run the workflow again.
- `update/guide.md` tells Claude which of our changes to preserve.

Claude runs with a read-only GitHub token. A separate job pushes the branch with a token from the `nerves-containers-updates` GitHub App and rejects changes to `.github`.

The workflow needs the organization secrets `CLAUDE_CODE_OAUTH_TOKEN`, `UPDATE_APP_CLIENT_ID` and `UPDATE_APP_PRIVATE_KEY`.

## Kernel updates

`kernel.yml` keeps the x86 systems on the latest Linux LTS release. It checks kernel.org each night and opens a pull request from the `kernel-update` branch. If a newer release appears before the merge, it updates the same pull request and keeps commits added by maintainers. It also proposes a new LTS series when kernel.org lists one.

To skip a release, close its pull request. Claude isn't involved, so a maintainer has to fix failed builds.

The workflow needs the organization secrets `UPDATE_APP_CLIENT_ID` and `UPDATE_APP_PRIVATE_KEY`.
