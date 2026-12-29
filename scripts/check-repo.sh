#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

cd "$REPO_ROOT"

echo "==> Checking Unix LF line endings across repository text files"
CRLF_FOUND=0
while IFS= read -r -d '' file; do
  if LC_ALL=C grep -q $'\r' "$file"; then
    echo "FAIL: CRLF line endings detected in $file" >&2
    CRLF_FOUND=$((CRLF_FOUND + 1))
  fi
done < <(find . -maxdepth 4 -type f \
  \( -name '*.sh' -o -name '*.patch' -o -name '*.fragment' -o -name '*.yml' -o -name '*.yaml' -o -name '*.env' -o -name '*.py' -o -name '*.md' -o -name '.gitattributes' -o -name '.gitignore' \) \
  -not -path './work/*' -not -path './dist/*' -not -path './.git/*' -print0)

if [ "$CRLF_FOUND" -gt 0 ]; then
  echo "ERROR: ${CRLF_FOUND} file(s) contain CRLF line endings." >&2
  exit 1
fi

echo "==> Checking bash syntax on all shell scripts"
for sh_file in scripts/*.sh anykernel/anykernel.sh; do
  bash -n "$sh_file"
  echo "    OK: $sh_file"
done

echo "==> Validating versions.env shell sourcing"
bash -c 'set -euo pipefail; source ./versions.env; test -n "$TARGET_DEVICE" && test -n "$KERNEL_COMMIT" && test -n "$ANYKERNEL_COMMIT" && test -n "$BAKASU_COMMIT"'

echo "==> Running verify-config.sh positive and negative fixture checks"
TMP_FIXTURE_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_FIXTURE_DIR"' EXIT

cat > "${TMP_FIXTURE_DIR}/base.config" <<'EOF'
CONFIG_MACH_XIAOMI_PSYCHE=y
CONFIG_BOARD_XIAOMI=y
CONFIG_TOUCHSCREEN_XIAOMI_TOUCHFEATURE=y
CONFIG_TECHPACK_CAMERA_XIAOMI_PSYCHE=y
CONFIG_SECURITY_SELINUX=y
EOF
cat configs/flyme_psyche.fragment >> "${TMP_FIXTURE_DIR}/base.config"

# Positive: NoKSU + Enforcing + debugfs=false
bash scripts/verify-config.sh "${TMP_FIXTURE_DIR}/base.config" none enforcing false

# Positive: BakaSU + Permissive + debugfs=false
cp "${TMP_FIXTURE_DIR}/base.config" "${TMP_FIXTURE_DIR}/bakasu_perm.config"
cat configs/ksu_bakasu.fragment configs/selinux_permissive.fragment >> "${TMP_FIXTURE_DIR}/bakasu_perm.config"
bash scripts/verify-config.sh "${TMP_FIXTURE_DIR}/bakasu_perm.config" bakasu permissive false

# Negative: dropped EROFS_FS must fail
grep -v '^CONFIG_EROFS_FS=y$' "${TMP_FIXTURE_DIR}/base.config" > "${TMP_FIXTURE_DIR}/bad_erofs.config"
if bash scripts/verify-config.sh "${TMP_FIXTURE_DIR}/bad_erofs.config" none enforcing false >/dev/null 2>&1; then
  echo "FAIL: verify-config.sh accepted config missing CONFIG_EROFS_FS=y" >&2
  exit 1
fi

# Negative: mutually exclusive KSU_MANUAL_HOOK=y in bakasu mode must fail
cp "${TMP_FIXTURE_DIR}/bakasu_perm.config" "${TMP_FIXTURE_DIR}/bad_ksu.config"
echo "CONFIG_KSU_MANUAL_HOOK=y" >> "${TMP_FIXTURE_DIR}/bad_ksu.config"
if bash scripts/verify-config.sh "${TMP_FIXTURE_DIR}/bad_ksu.config" bakasu permissive false >/dev/null 2>&1; then
  echo "FAIL: verify-config.sh accepted conflicting CONFIG_KSU_MANUAL_HOOK=y" >&2
  exit 1
fi

echo "==> Running Python unittest suite"
python3 -B -m unittest discover -s tests -v

echo "==> All repository checks PASSED."
