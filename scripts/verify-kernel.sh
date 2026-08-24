#!/usr/bin/env bash
# Verifies the built kernel.
#
# The main merge_config trap: when an option's dependencies are not satisfied,
# it is silently dropped from the resulting .config, the build still succeeds,
# and the missing BTF only shows up on the board when dae refuses to start.
# That is why this checks the resulting .config and the vmlinux sections rather
# than the mere fact that a build happened.
#
# Usage: verify-kernel.sh <build-directory>
set -euo pipefail

build=${1:?build directory required}
config="$build/.config"
vmlinux="$build/vmlinux"
readelf_bin=${READELF:-aarch64-linux-gnu-readelf}

errors=0

fail() {
	echo "ERROR: $1" >&2
	errors=$((errors + 1))
}

[ -f "$config" ] || {
	echo "ERROR: missing $config" >&2
	exit 1
}

# Options without which the product does not work. The list is deliberately
# short: only things whose absence breaks a function belong here, not
# optimizations.
required="
CONFIG_BPF_SYSCALL
CONFIG_BPF_JIT
CONFIG_DEBUG_INFO_BTF
CONFIG_NET_CLS_BPF
CONFIG_NET_SCH_INGRESS
CONFIG_CGROUPS
CONFIG_NF_TABLES
CONFIG_NFT_NAT
CONFIG_NFT_MASQ
CONFIG_CFG80211
CONFIG_MAC80211
CONFIG_BRCMFMAC
CONFIG_RTW88_8812AU
CONFIG_RTL8XXXU
CONFIG_DEVTMPFS_MOUNT
CONFIG_SQUASHFS
CONFIG_MMC_SUNXI
CONFIG_USB_EHCI_HCD_PLATFORM
CONFIG_USB_OHCI_HCD_PLATFORM
CONFIG_PHY_SUN4I_USB
CONFIG_SERIAL_8250_DW
CONFIG_USB_G_SERIAL
CONFIG_LEDS_GPIO
CONFIG_LEDS_TRIGGER_HEARTBEAT
"

# Options nothing can load at runtime. There is no /sbin/modprobe on gokrazy,
# so the kernel's own request_module goes nowhere, and our loader resolves
# modules from devices that have no driver — a subsystem with no device behind
# it is never asked for. Either way the module sits in the image, unreachable
# at the moment it is needed, and the failure surfaces far from its cause.
#
# IPV6 and VETH are both =m in the arm64 defconfig and were both shipped that
# way once: the board came up with no /proc/sys/net/ipv6 and AF_INET6 sockets
# rejected outright. dae needs IPv6 to create a control plane at all and veth
# for its own dataplane pair, so as modules they take dae with them.
builtin="
CONFIG_CRYPTO_CCM
CONFIG_CRYPTO_CMAC
CONFIG_CRYPTO_SHA256
CONFIG_NFT_NAT
CONFIG_NFT_MASQ
CONFIG_NF_NAT
CONFIG_IPV6
CONFIG_VETH
"

# Options needed before userspace can load anything. gokrazy's init opens
# /dev/watchdog once at startup; as a module the driver arrives seconds later and
# the appliance runs with no watchdog at all.
builtin_early="
CONFIG_SUNXI_WATCHDOG
"

for opt in $builtin; do
	grep -qE "^$opt=y$" "$config" ||
		fail "option $opt must be built in (=y): nothing can modprobe it at runtime"
done

for opt in $builtin_early; do
	grep -qE "^$opt=y$" "$config" ||
		fail "option $opt must be built in (=y): it is needed before userspace loads modules"
done

for opt in $required; do
	grep -qE "^$opt=(y|m)$" "$config" ||
		fail "option $opt is not enabled in the resulting .config"
done

# Options that must stay off. Enabling one of these does not break the build —
# it breaks the board, and only at runtime.
forbidden="
CONFIG_RESET_GPIO
"

for opt in $forbidden; do
	if grep -qE "^$opt=(y|m)$" "$config"; then
		fail "option $opt is enabled; see config/wifi.config for why it must not be"
	fi
done

# DEBUG_INFO_REDUCED strips out the very types pahole builds BTF from.
if grep -qE "^CONFIG_DEBUG_INFO_REDUCED=y$" "$config"; then
	fail "CONFIG_DEBUG_INFO_REDUCED=y — BTF would be incomplete"
fi

# An option being present in the config does not mean BTF was actually
# generated: without pahole in the container the build succeeds but the section
# is missing.
if [ -f "$vmlinux" ]; then
	if "$readelf_bin" -S "$vmlinux" 2>/dev/null | grep -q '\.BTF'; then
		echo "ok: the .BTF section is present in vmlinux"
	else
		fail "vmlinux has no .BTF section — dae will not load eBPF"
	fi
else
	fail "missing $vmlinux, nothing to check BTF against"
fi

if [ "$errors" -gt 0 ]; then
	echo "Failed: $errors error(s)" >&2
	exit 1
fi

echo "Kernel verification passed"
