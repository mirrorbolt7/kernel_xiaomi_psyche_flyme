#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# shellcheck source=../versions.env
source "${REPO_ROOT}/versions.env"

KSU_MODE="none"
SELINUX_MODE="permissive"
FLASH_DTB="false"
ENABLE_DEBUGFS="false"
OUT_DIR="${REPO_ROOT}/dist"
WORK_DIR="${REPO_ROOT}/work"

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]
  --ksu <none|bakasu>            Root integration mode (default: none)
  --selinux <permissive|enforcing> SELinux mode (default: permissive)
  --flash-dtb <true|false>       Include compiled DTB inside AnyKernel3 zip (default: false)
  --debugfs <true|false>         Enable CONFIG_DEBUG_FS for bringup debugging (default: false)
  --out-dir <path>               Output directory for artifacts (default: ./dist)
  --work-dir <path>              Scratch directory for clones/builds (default: ./work)
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --ksu)
      KSU_MODE="${2:?missing value for --ksu}"
      shift 2
      ;;
    --selinux)
      SELINUX_MODE="${2:?missing value for --selinux}"
      shift 2
      ;;
    --flash-dtb)
      FLASH_DTB="${2:?missing value for --flash-dtb}"
      shift 2
      ;;
    --debugfs)
      ENABLE_DEBUGFS="${2:?missing value for --debugfs}"
      shift 2
      ;;
    --out-dir)
      OUT_DIR="${2:?missing value for --out-dir}"
      shift 2
      ;;
    --work-dir)
      WORK_DIR="${2:?missing value for --work-dir}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

case "$KSU_MODE" in
  none)   KSU_LABEL="NoKSU" ;;
  bakasu) KSU_LABEL="BakaSU" ;;
  *) echo "ERROR: --ksu must be 'none' or 'bakasu' (got '$KSU_MODE')" >&2; exit 2 ;;
esac

case "$SELINUX_MODE" in
  permissive) SELINUX_LABEL="Permissive" ;;
  enforcing)  SELINUX_LABEL="Enforcing" ;;
  *) echo "ERROR: --selinux must be 'permissive' or 'enforcing' (got '$SELINUX_MODE')" >&2; exit 2 ;;
esac

case "$FLASH_DTB" in
  true|false) ;;
  *) echo "ERROR: --flash-dtb must be 'true' or 'false' (got '$FLASH_DTB')" >&2; exit 2 ;;
esac

case "$ENABLE_DEBUGFS" in
  true|false) ;;
  *) echo "ERROR: --debugfs must be 'true' or 'false' (got '$ENABLE_DEBUGFS')" >&2; exit 2 ;;
esac

for tool in git make clang ld.lld llvm-ar llvm-nm aarch64-linux-gnu-ld arm-linux-gnueabi-ld python3 curl zip tar sha256sum; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "ERROR: required tool not found in PATH: $tool" >&2
    exit 1
  fi
done

mkdir -p "$OUT_DIR" "$WORK_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
WORK_DIR="$(cd "$WORK_DIR" && pwd)"

KERNEL_DIR="${WORK_DIR}/kernel"
ANYKERNEL_DIR="${WORK_DIR}/anykernel"

fetch_pinned_repo() {
  local repo_url="$1"
  local commit_sha="$2"
  local dest_dir="$3"

  echo "==> Fetching ${repo_url} @ ${commit_sha} into ${dest_dir}"
  rm -rf "$dest_dir"
  mkdir -p "$dest_dir"
  (
    cd "$dest_dir"
    git init -q
    git remote add origin "$repo_url"
    git fetch --depth 1 origin "$commit_sha"
    git checkout --force -q FETCH_HEAD
  )
  local actual_sha
  actual_sha="$(git -C "$dest_dir" rev-parse HEAD)"
  if [ "$actual_sha" != "$commit_sha" ]; then
    echo "ERROR: expected commit ${commit_sha}, got ${actual_sha}" >&2
    exit 1
  fi
}

apply_patch_strict() {
  local patch_file="$1"
  echo "==> Checking patch: $(basename "$patch_file")"
  (
    cd "$KERNEL_DIR"
    git apply --check "$patch_file"
    echo "==> Applying patch: $(basename "$patch_file")"
    git apply "$patch_file"
  )
}

apply_fragment() {
  local frag_file="$1"
  local cfg_file="$2"
  echo "==> Applying config fragment: $(basename "$frag_file")"
  while IFS= read -r raw_line || [ -n "$raw_line" ]; do
    local line="${raw_line%$'\r'}"
    case "$line" in
      ""|\#*)
        if [[ "$line" =~ ^#\ CONFIG_([A-Za-z0-9_]+)\ is\ not\ set$ ]]; then
          "${KERNEL_DIR}/scripts/config" --file "$cfg_file" -d "${BASH_REMATCH[1]}"
        fi
        ;;
      CONFIG_*=y)
        local sym="${line#CONFIG_}"
        sym="${sym%=y}"
        "${KERNEL_DIR}/scripts/config" --file "$cfg_file" -e "$sym"
        ;;
      CONFIG_*=m)
        local sym="${line#CONFIG_}"
        sym="${sym%=m}"
        "${KERNEL_DIR}/scripts/config" --file "$cfg_file" -m "$sym"
        ;;
      CONFIG_*=\"*\")
        local sym="${line#CONFIG_}"
        sym="${sym%%=*}"
        local val="${line#*=}"
        val="${val#\"}"
        val="${val%\"}"
        "${KERNEL_DIR}/scripts/config" --file "$cfg_file" --set-str "$sym" "$val"
        ;;
      CONFIG_*=*)
        local sym="${line#CONFIG_}"
        sym="${sym%%=*}"
        local val="${line#*=}"
        "${KERNEL_DIR}/scripts/config" --file "$cfg_file" --set-val "$sym" "$val"
        ;;
      *)
        echo "ERROR: unrecognized line in ${frag_file}: ${line}" >&2
        exit 1
        ;;
    esac
  done < "$frag_file"
}

fetch_pinned_repo "$KERNEL_REPO" "$KERNEL_COMMIT" "$KERNEL_DIR"
fetch_pinned_repo "$ANYKERNEL_REPO" "$ANYKERNEL_COMMIT" "$ANYKERNEL_DIR"

# Apply always-on patches (if any .patch files exist)
shopt -s nullglob
for p in "${REPO_ROOT}"/patches/always/*.patch; do
  apply_patch_strict "$p"
done
shopt -u nullglob

# Apply optional SELinux force-permissive patch ONLY when permissive mode is requested
if [ "$SELINUX_MODE" = "permissive" ]; then
  apply_patch_strict "${REPO_ROOT}/patches/optional/selinux-force-permissive.patch"
else
  echo "==> SELinux mode is enforcing: skipping optional permissive patch."
fi

# Optional BakaSU + SUSFS integration
if [ "$KSU_MODE" = "bakasu" ]; then
  echo "==> Integrating BakaSU @ ${BAKASU_COMMIT}"
  (
    cd "$KERNEL_DIR"
    curl -fsSL "$BAKASU_SETUP_URL" | bash -s "$BAKASU_COMMIT"
    actual_ksu_sha="$(git -C "${KERNEL_DIR}/KernelSU" rev-parse HEAD)"
    if [ "$actual_ksu_sha" != "$BAKASU_COMMIT" ]; then
      echo "ERROR: expected BakaSU commit ${BAKASU_COMMIT}, got ${actual_ksu_sha}" >&2
      exit 1
    fi
    if [ ! -f patch_sucompat.py ]; then
      echo "ERROR: expected patch_sucompat.py in upstream kernel tree" >&2
      exit 1
    fi
    echo "==> Hardening sucompat faccessat path via patch_sucompat.py"
    python3 patch_sucompat.py KernelSU/kernel/feature/sucompat.c
  )
else
  echo "==> Building clean NoKSU kernel (Magisk / APatch / clean bringup compatible)."
fi

# Apply HyperOS/MIUI vendor DTS smartfps/qsync adjustments (preserves psyche l3a panel dimensions & brightness)
DTS_SOURCE="${KERNEL_DIR}/arch/arm64/boot/dts/vendor/qcom"
echo "==> Applying MIUI/HyperOS smart-fps DTS adjustments in ${DTS_SOURCE}"
sed -i 's/\/\/ mi,mdss-dsi-pan-enable-smart-fps/mi,mdss-dsi-pan-enable-smart-fps/g' "${DTS_SOURCE}"/dsi-panel*
sed -i 's/\/\/ mi,mdss-dsi-smart-fps-max_framerate/mi,mdss-dsi-smart-fps-max_framerate/g' "${DTS_SOURCE}"/dsi-panel*
sed -i 's/\/\/ qcom,mdss-dsi-pan-enable-smart-fps/qcom,mdss-dsi-pan-enable-smart-fps/g' "${DTS_SOURCE}"/dsi-panel*
sed -i 's/qcom,mdss-dsi-qsync-min-refresh-rate/\/\/qcom,mdss-dsi-qsync-min-refresh-rate/g' "${DTS_SOURCE}"/dsi-panel*

# Configure ccache transparently via wrapper bin directory (no sudo required)
if command -v ccache >/dev/null 2>&1; then
  export CCACHE_DIR="${CCACHE_DIR:-$HOME/.cache/ccache_psyche}"
  mkdir -p "$CCACHE_DIR" "${WORK_DIR}/ccache-bin"
  ln -sf "$(command -v ccache)" "${WORK_DIR}/ccache-bin/clang"
  ln -sf "$(command -v ccache)" "${WORK_DIR}/ccache-bin/gcc"
  ln -sf "$(command -v ccache)" "${WORK_DIR}/ccache-bin/g++"
  export PATH="${WORK_DIR}/ccache-bin:${PATH}"
  echo "==> ccache enabled (CCACHE_DIR=${CCACHE_DIR})"
  ccache -z || true
fi

echo "==> Toolchain version:"
clang --version

MAKE_ARGS=(
  ARCH=arm64
  SUBARCH=arm64
  O=out
  CC=clang
  LD=ld.lld
  CROSS_COMPILE=aarch64-linux-gnu-
  CROSS_COMPILE_ARM32=arm-linux-gnueabi-
  CROSS_COMPILE_COMPAT=arm-linux-gnueabi-
  CLANG_TRIPLE=aarch64-linux-gnu-
)

BUILD_DATE="$(date -u +%Y%m%d)"
SHORT_SHA="${KERNEL_COMMIT:0:8}"
LOCAL_VERSION="${LOCALVERSION_BASE}-${BUILD_DATE}-${SHORT_SHA}"
ARTIFACT_BASE="FlymeAIOS2-${TARGET_DEVICE}-${KSU_LABEL}-${SELINUX_LABEL}-${BUILD_DATE}-${SHORT_SHA}"

echo "==> Generating base defconfig (${TARGET_DEVICE}_defconfig)"
rm -rf "${KERNEL_DIR}/out"
make -C "$KERNEL_DIR" "${MAKE_ARGS[@]}" "${TARGET_DEVICE}_defconfig"

OUT_CONFIG="${KERNEL_DIR}/out/.config"
apply_fragment "${REPO_ROOT}/configs/flyme_psyche.fragment" "$OUT_CONFIG"

if [ "$KSU_MODE" = "bakasu" ]; then
  apply_fragment "${REPO_ROOT}/configs/ksu_bakasu.fragment" "$OUT_CONFIG"
else
  "${KERNEL_DIR}/scripts/config" --file "$OUT_CONFIG" -d KSU
fi

if [ "$SELINUX_MODE" = "permissive" ]; then
  apply_fragment "${REPO_ROOT}/configs/selinux_permissive.fragment" "$OUT_CONFIG"
fi

if [ "$ENABLE_DEBUGFS" = "true" ]; then
  "${KERNEL_DIR}/scripts/config" --file "$OUT_CONFIG" -e DEBUG_FS
fi

"${KERNEL_DIR}/scripts/config" --file "$OUT_CONFIG" --set-str LOCALVERSION "$LOCAL_VERSION"

echo "==> Resolving dependencies with olddefconfig"
make -C "$KERNEL_DIR" "${MAKE_ARGS[@]}" olddefconfig

# Strictly verify all critical FlymeAIOS 2 / psyche / HyperOS config options survived olddefconfig
bash "${SCRIPT_DIR}/verify-config.sh" "$OUT_CONFIG" "$KSU_MODE" "$SELINUX_MODE" "$ENABLE_DEBUGFS"

echo "==> Compiling kernel with $(nproc) jobs..."
make -C "$KERNEL_DIR" "${MAKE_ARGS[@]}" -j"$(nproc)"

IMAGE_PATH="${KERNEL_DIR}/out/arch/arm64/boot/Image"
DTB_PATH="${KERNEL_DIR}/out/arch/arm64/boot/dtb"

if [ ! -f "$IMAGE_PATH" ]; then
  echo "ERROR: kernel build finished without producing ${IMAGE_PATH}" >&2
  exit 1
fi

echo "==> Concatenating compiled DTBs into ${DTB_PATH}"
find "${KERNEL_DIR}/out/arch/arm64/boot/dts" -name '*.dtb' | sort | xargs cat > "$DTB_PATH"
if [ ! -s "$DTB_PATH" ]; then
  echo "ERROR: generated DTB file is empty: ${DTB_PATH}" >&2
  exit 1
fi

if command -v ccache >/dev/null 2>&1; then
  ccache -s || true
fi

# Package AnyKernel3 flashable zip (psyche-locked, never touches dtbo)
echo "==> Packaging AnyKernel3 zip: ${ARTIFACT_BASE}.zip"
cp "${REPO_ROOT}/anykernel/anykernel.sh" "${ANYKERNEL_DIR}/anykernel.sh"
if [ "$FLASH_DTB" = "true" ]; then
  sed -i 's/^FLASH_DTB=0;/FLASH_DTB=1;/' "${ANYKERNEL_DIR}/anykernel.sh"
fi

rm -rf "${ANYKERNEL_DIR}/kernels"
mkdir -p "${ANYKERNEL_DIR}/kernels"
cp "$IMAGE_PATH" "${ANYKERNEL_DIR}/kernels/Image"
cp "$DTB_PATH" "${ANYKERNEL_DIR}/kernels/dtb"

ZIP_FILE="${ARTIFACT_BASE}.zip"
(
  cd "$ANYKERNEL_DIR"
  zip -r0 "${OUT_DIR}/${ZIP_FILE}" ./* -x '.git*' '.github*' 'out/*' '*.zip'
)

# Package collision-free raw archive (Image, dtb, defconfig) for boot.img repacking
RAW_TARBALL="raw-${ARTIFACT_BASE}.tar.gz"
RAW_STAGE="${WORK_DIR}/raw-stage"
rm -rf "$RAW_STAGE"
mkdir -p "$RAW_STAGE"
cp "$IMAGE_PATH" "${RAW_STAGE}/Image"
cp "$DTB_PATH" "${RAW_STAGE}/dtb"
cp "$OUT_CONFIG" "${RAW_STAGE}/defconfig"
tar -czf "${OUT_DIR}/${RAW_TARBALL}" -C "$RAW_STAGE" Image dtb defconfig

SUM_FILE="SHA256SUMS-${KSU_LABEL}-${SELINUX_LABEL}.txt"
(
  cd "$OUT_DIR"
  sha256sum "$ZIP_FILE" "$RAW_TARBALL" > "$SUM_FILE"
)

KERNEL_RELEASE="unknown"
if [ -f "${KERNEL_DIR}/out/include/config/kernel.release" ]; then
  KERNEL_RELEASE="$(cat "${KERNEL_DIR}/out/include/config/kernel.release")"
fi

ZIP_SIZE="$(du -h "${OUT_DIR}/${ZIP_FILE}" | cut -f1)"
IMAGE_SIZE="$(du -h "$IMAGE_PATH" | cut -f1)"

cat > "${OUT_DIR}/build-metadata.env" <<EOF
ARTIFACT_BASE="${ARTIFACT_BASE}"
KERNEL_RELEASE="${KERNEL_RELEASE}"
TARGET_DEVICE="${TARGET_DEVICE}"
KERNEL_COMMIT="${KERNEL_COMMIT}"
ANYKERNEL_COMMIT="${ANYKERNEL_COMMIT}"
KSU_MODE="${KSU_MODE}"
KSU_LABEL="${KSU_LABEL}"
SELINUX_MODE="${SELINUX_MODE}"
SELINUX_LABEL="${SELINUX_LABEL}"
FLASH_DTB="${FLASH_DTB}"
ENABLE_DEBUGFS="${ENABLE_DEBUGFS}"
ZIP_FILE="${ZIP_FILE}"
RAW_TARBALL="${RAW_TARBALL}"
SUM_FILE="${SUM_FILE}"
ZIP_SIZE="${ZIP_SIZE}"
IMAGE_SIZE="${IMAGE_SIZE}"
EOF

echo "==> Build complete!"
echo "    Kernel release : ${KERNEL_RELEASE}"
echo "    AnyKernel3 ZIP : ${OUT_DIR}/${ZIP_FILE} (${ZIP_SIZE})"
echo "    Raw bundle     : ${OUT_DIR}/${RAW_TARBALL} (Image ${IMAGE_SIZE})"
echo "    Checksums      : ${OUT_DIR}/${SUM_FILE}"
