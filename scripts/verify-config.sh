#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 3 ] || [ "$#" -gt 4 ]; then
  echo "Usage: $0 <config_file> <ksu_mode:none|bakasu> <selinux_mode:permissive|enforcing> [debugfs:true|false]" >&2
  exit 2
fi

CONFIG_FILE="$1"
KSU_MODE="$2"
SELINUX_MODE="$3"
DEBUGFS_MODE="${4:-false}"

if [ ! -f "$CONFIG_FILE" ]; then
  echo "ERROR: config file not found: $CONFIG_FILE" >&2
  exit 1
fi

FAILURES=0

assert_exact() {
  local line="$1"
  if ! grep -Fxq "$line" "$CONFIG_FILE"; then
    echo "FAIL: missing expected config line: $line" >&2
    FAILURES=$((FAILURES + 1))
  fi
}

assert_absent_or_unset() {
  local sym="$1"
  if grep -Eq "^${sym}=(y|m)$" "$CONFIG_FILE"; then
    echo "FAIL: expected ${sym} to be disabled, but it is enabled" >&2
    FAILURES=$((FAILURES + 1))
  fi
}

echo "==> Verifying resolved kernel config: $CONFIG_FILE (ksu=$KSU_MODE, selinux=$SELINUX_MODE, debugfs=$DEBUGFS_MODE)"

# Device & HyperOS / MIUI vendor hardware stack
assert_exact "CONFIG_MACH_XIAOMI_PSYCHE=y"
assert_exact "CONFIG_BOARD_XIAOMI=y"
assert_exact "CONFIG_TOUCHSCREEN_XIAOMI_TOUCHFEATURE=y"
assert_exact "CONFIG_TECHPACK_CAMERA_XIAOMI_PSYCHE=y"
assert_exact "CONFIG_XIAOMI_MIUI=y"
assert_exact "CONFIG_MIGT=y"
assert_exact "CONFIG_MILLET=y"
assert_exact "CONFIG_BINDER_OPT=y"
assert_exact "CONFIG_SF_BINDER=y"
assert_exact "CONFIG_RTMM=y"
assert_absent_or_unset "CONFIG_MI_MEMORY_SYSFS"

# Flyme /system compatibility (no MIUI micd)
assert_exact 'CONFIG_STATIC_USERMODEHELPER_PATH=""'

# EROFS, OverlayFS & F2FS for FlymeAIOS 2 partitions
assert_exact "CONFIG_EROFS_FS=y"
assert_exact "CONFIG_EROFS_FS_XATTR=y"
assert_exact "CONFIG_EROFS_FS_POSIX_ACL=y"
assert_exact "CONFIG_EROFS_FS_SECURITY=y"
assert_exact "CONFIG_EROFS_FS_ZIP=y"
assert_exact "CONFIG_EROFS_FS_PCPU_KTHREAD=y"
assert_exact "CONFIG_EROFS_FS_PCPU_KTHREAD_HIPRI=y"
assert_exact "CONFIG_OVERLAY_FS=y"
assert_exact "CONFIG_F2FS_FS=y"
assert_exact "CONFIG_F2FS_FS_COMPRESSION=y"
assert_exact "CONFIG_F2FS_FS_SECURITY=y"

# Android 15+ eBPF (Linux 5.10 backport)
assert_exact "CONFIG_BPF_SYSCALL=y"
assert_exact "CONFIG_CGROUP_BPF=y"
assert_exact "CONFIG_BPF_JIT=y"
assert_exact "CONFIG_BPF_JIT_ALWAYS_ON=y"
assert_exact "CONFIG_BPF_LSM=y"

# Memory, ThinLTO, networking & crash diagnostics
assert_exact "CONFIG_LTO_CLANG=y"
assert_exact "CONFIG_THINLTO=y"
assert_exact "CONFIG_ZRAM=y"
assert_exact "CONFIG_ZRAM_WRITEBACK=y"
assert_exact "CONFIG_CRYPTO_ZSTD=y"
assert_exact "CONFIG_CRYPTO_LZ4=y"
assert_exact "CONFIG_TCP_CONG_ADVANCED=y"
assert_exact "CONFIG_TCP_CONG_BBR=y"
assert_exact "CONFIG_MODULE_SIG_SHA512=y"
assert_exact "CONFIG_PSTORE=y"
assert_exact "CONFIG_PSTORE_CONSOLE=y"
assert_exact "CONFIG_PSTORE_PMSG=y"
assert_exact "CONFIG_PSTORE_RAM=y"
assert_absent_or_unset "CONFIG_DEBUG_INFO"
assert_absent_or_unset "CONFIG_LOCALVERSION_AUTO"

# Root / KSU mode
case "$KSU_MODE" in
  bakasu)
    assert_exact "CONFIG_KSU=y"
    assert_exact "CONFIG_KSU_SUSFS=y"
    assert_exact "CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y"
    assert_absent_or_unset "CONFIG_KSU_MANUAL_HOOK"
    ;;
  none)
    assert_absent_or_unset "CONFIG_KSU"
    ;;
  *)
    echo "ERROR: unsupported ksu_mode: $KSU_MODE" >&2
    exit 2
    ;;
esac

# SELinux mode
case "$SELINUX_MODE" in
  permissive)
    assert_exact "CONFIG_SECURITY_SELINUX=y"
    assert_exact "CONFIG_SECURITY_SELINUX_DEVELOP=y"
    ;;
  enforcing)
    assert_exact "CONFIG_SECURITY_SELINUX=y"
    ;;
  *)
    echo "ERROR: unsupported selinux_mode: $SELINUX_MODE" >&2
    exit 2
    ;;
esac

# DebugFS toggle
case "$DEBUGFS_MODE" in
  true)
    assert_exact "CONFIG_DEBUG_FS=y"
    ;;
  false)
    assert_absent_or_unset "CONFIG_DEBUG_FS"
    ;;
  *)
    echo "ERROR: unsupported debugfs mode: $DEBUGFS_MODE" >&2
    exit 2
    ;;
esac

if [ "$FAILURES" -gt 0 ]; then
  echo "ERROR: Kernel config verification failed with ${FAILURES} issue(s)." >&2
  exit 1
fi

echo "==> Kernel config verification PASSED (0 issues)."
