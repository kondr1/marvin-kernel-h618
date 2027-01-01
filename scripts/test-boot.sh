#!/usr/bin/env bash
set -e

# Exercise boot.cmd with a mock MMC and the U-Boot 2026.07 command syntax.
loadaddr=1000
kernel_addr_r=40080000
fdt_addr_r=4fa00000
setenv() { printf -v "$1" '%s' "$2"; }
run() { eval "${!1}"; }
test() {
    if [[ $1 == -e ]]; then [[ $* == '-e mmc 0:1 marvin.ab' ]]
    else builtin test "$@"; fi
}
setexpr() {
    case $3 in
        +) printf -v "$1" %x "$((16#$2 + 16#$4))" ;;
        -) printf -v "$1" %x "$((16#$2 - 16#$4))" ;;
        *) exit 1 ;;
    esac
}
itest.l() { [[ $2 == '==' && ${words[${1:1}]} == "$3" ]]; }
mw.l() { [[ $* == '1200 0 80' ]] || exit 1; words[1200]=0; }
mmc() {
    case "$*" in
        "dev 0"|"read 1000 8 3") ;;
        "write 1200 9 1") [[ $fail_write == no ]] || return 1; cleared=yes ;;
        "read 1200 9 1") [[ $cleared == yes ]] ;;
        "read $kernel_addr_r $expected_kernel 1f800") got_kernel=yes ;;
        "read $fdt_addr_r $expected_dtb 800") got_dtb=yes ;;
        *) echo "unexpected mmc $*" >&2; exit 1 ;;
    esac
}
part() {
    case "$*" in
        "start mmc 0 2 base") base=10000 ;;
        "start mmc 0 3 base") base=50000 ;;
        "size mmc 0 $expected length") length=40000 ;;
        "uuid mmc 0:$expected uuid") uuid=abcd-0$expected ;;
        *) echo "unexpected part $*" >&2; exit 1 ;;
    esac
}
wdt() { watchdog=yes; }
reset() { exit 1; }
booti() {
    [[ $* == "$kernel_addr_r - $fdt_addr_r" && $got_kernel == yes && $got_dtb == yes ]]
    [[ $bootargs == *" root=PARTUUID=abcd-0$expected "* && $bootargs == *" marvin.slot=$expected marvin.trial=$is_trial" ]]
    if [[ $is_trial == 1 ]]; then [[ $cleared == yes && $watchdog == yes ]]
    else [[ -z $watchdog ]]; fi
    exit 0
}
check_boot() (
    words[1000]=$1
    words[1200]=$2
    words[1400]=$3
    expected=$4
    is_trial=$5
    fail_write=${6:-no}
    if [[ $expected == 2 ]]; then expected_kernel=30000; expected_dtb=4f800
    else expected_kernel=70000; expected_dtb=8f800; fi
    source uboot/boot.cmd
    exit 1
)
a=0x4141564d
b=0x4242564d
check_boot "$a" 0 0 2 0
check_boot "$b" 0 0 3 0
check_boot "$a" "$b" 0 3 1
check_boot "$b" "$a" 0 2 1
check_boot 0 0 "$b" 3 0
check_boot "$a" "$b" 0 2 0 yes
