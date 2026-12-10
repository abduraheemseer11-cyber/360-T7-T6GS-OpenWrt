#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "Usage: $0 /path/to/source"
  exit 1
}

if [ $# -ne 1 ]; then
  usage
fi

ROOT="$1"

MK_FILE="$ROOT/target/linux/ramips/image/mt7621.mk"
DTS_DST="$ROOT/target/linux/ramips/dts/mt7621_qihoo_360t6gs.dts"
DTS_SRC="$(cd "$(dirname "$0")/.." && pwd)/mt7621_qihoo_360t6gs.dts"

if [ ! -f "$MK_FILE" ]; then
  echo "Missing file: $MK_FILE"
  exit 1
fi

if [ ! -f "$DTS_SRC" ]; then
  echo "Missing file: $DTS_SRC"
  exit 1
fi

# تم إضافة -wpad-basic-openssl و -wpad-openssl لإزالة الحزم الافتراضية، وإضافة wpad-mesh-openssl لدعم Mesh
PKGS="kmod-mt7915-firmware -wpad-basic-openssl -wpad-openssl wpad-mesh-openssl luci luci-app-sqm luci-app-ttyd luci-app-filebrowser luci-app-easymesh luci-app-client-manager"

cp "$DTS_SRC" "$DTS_DST"

tmp_file="$(mktemp)"
awk -v pkgs="$PKGS" '
function emit() {
  print "define Device/qihoo_360t6gs"
  print "  $(Device/nand)"
  print "  $(Device/uimage-lzma-loader)"
  print "  DEVICE_VENDOR := Qihoo"
  print "  DEVICE_MODEL := 360T6GS"
  print "  IMAGE_SIZE := 121520k"
  print "  IMAGES += firmware.bin"
  print "  IMAGE/firmware.bin := append-kernel | pad-to $$(KERNEL_SIZE) | append-ubi | check-size"
  print "  DEVICE_PACKAGES := " pkgs
  print "endef"
  print "TARGET_DEVICES += qihoo_360t6gs"
}
BEGIN { inblock=0; seen=0 }
/^define Device\/qihoo_360t6gs$/ {
  inblock=1
  seen=1
  emit()
  next
}
inblock && /^TARGET_DEVICES \+= qihoo_360t6gs$/ {
  inblock=0
  next
}
inblock { next }
{ print }
END {
  if (seen == 0) {
    print ""
    emit()
  }
}
' "$MK_FILE" > "$tmp_file"
mv "$tmp_file" "$MK_FILE"

PLATFORM_FILE="$ROOT/target/linux/ramips/mt7621/base-files/lib/upgrade/platform.sh"

if [ -f "$PLATFORM_FILE" ]; then
  tmp_file="$(mktemp)"
  awk '
  function emit_case() {
    print "\tqihoo,360t6gs)"
    print "\t\tCI_UBIPART=\"firmware\""
    print "\t\tCI_KERNPART=\"kernel\""
    print "\t\tnand_do_upgrade \"$1\""
    print "\t\t;;"
  }
  BEGIN { seen=0; have_prev=0 }
  /^[[:space:]]*qihoo,360t6gs\)/ { seen=1 }
  seen == 1 { if (have_prev) print prev; have_prev=0; print; next }
  /^[[:space:]]*default_do_upgrade "\$1"$/ && prev ~ /^[[:space:]]*\*\)$/ {
    emit_case()
    if (have_prev) print prev
    print
    have_prev=0
    next
  }
  { if (have_prev) print prev; prev=$0; have_prev=1 }
  END { if (have_prev) print prev }
  ' "$PLATFORM_FILE" > "$tmp_file"
  mv "$tmp_file" "$PLATFORM_FILE"
  echo "Patched platform.sh: qihoo_360t6gs -> nand_do_upgrade (CI_UBIPART=firmware, CI_KERNPART=kernel)"
else
  echo "Warning: $PLATFORM_FILE not found, skipped"
fi

# --- نسخ إعدادات الـ UCI المخصصة (99-custom-settings) ---
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
if [ -d "$REPO_DIR/files" ]; then
    cp -a "$REPO_DIR/files" "$ROOT/"
    chmod +x "$ROOT/files/etc/uci-defaults/99-custom-settings"
    echo "Custom UCI defaults (files) injected successfully!"
else
    echo "Warning: files directory not found in $REPO_DIR!"
fi

echo "Applied NAND patch to: $ROOT"
