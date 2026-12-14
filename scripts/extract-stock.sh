#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
#
# 从 TB321FU 提取底仓需要的原厂文件到 device/.cache/firmware/。
#
#   xbl_config_a              分区镜像        gen-board-dts.py, check-tb321fu-memory-map.py
#   dtb/006.dtb               vendor_boot_a 里第 7 个 FDT   build-tb321fu-bootimg.py
#   live.dts                  运行中平板的 /sys/firmware/fdt 反编译   gen-board-dts.py
#   sm8650-lenovo-tb321fu.dtb MicroOS 板级设备树   gen-board-dts.py
#
# 用法：
#   scripts/extract-stock.sh --adb    平板已开机、USB 调试已开、已授权
#   scripts/extract-stock.sh --edl    平板在 9008（EDL）模式
#
# 只读。不写平板的任何分区。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "${ROOT}/device/board.toml" ]; then
  DEVICE="${ROOT}/device"
else
  DEVICE="${ROOT}"
fi
OUT="${DEVICE}/.cache/firmware"
DTB_SHA256="069b18f2f34da7b81ca95a3459add999d6f6a22e670b0ba2380fdcd27cf9869b"

MODE=""
case "${1:-}" in
  --adb) MODE=adb ;;
  --edl) MODE=edl ;;
  *) echo "用法: $0 --adb | --edl" >&2; exit 2 ;;
esac

say()  { printf '\n== %s\n' "$*"; }
fail() { printf '!! %s\n' "$*" >&2; exit 1; }

file_size() { stat -c%s "$1" 2>/dev/null || stat -f%z "$1"; }
sha256_file() {
  sha256sum "$1" 2>/dev/null | cut -d' ' -f1 \
    || shasum -a 256 "$1" | cut -d' ' -f1
}

status=0
command -v python3 >/dev/null || fail "缺少 python3"
if [ "$MODE" = adb ]; then
  for tool in adb dtc; do
    command -v "$tool" >/dev/null || fail "缺少 $tool"
  done
fi
[ -d "$DEVICE" ] || fail "找不到 ${DEVICE}（先准备 device 仓库）"

mkdir -p "${OUT}/dtb"
say "输出目录 ${OUT}"

# ---------------------------------------------------------------- 006.dtb
# 006.dtb 在 vendor_boot_a 里：那是一串首尾相接的 FDT，006.dtb 是第 7 个（从 0 数第 6 个）。
# 这台平板的 GPT 里没有 dtb / dtb_b 分区，dtbo_a 是 dt_table 容器但装的是 overlay，
# 两者都不是 006.dtb 的来源。
extract_006_from_vendor_boot() {
  local src="$1"
  python3 - "$src" "${OUT}/dtb/006.dtb" <<'PY'
import struct, sys, hashlib
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
FDT = b'\xd0\x0d\xfe\xed'
blobs = []
pos = 0
while (pos := data.find(FDT, pos)) >= 0:
    size = struct.unpack_from('>I', data, pos + 4)[0]
    blobs.append(data[pos:pos + size])
    pos += size
print(f'  {src} 里有 {len(blobs)} 个 FDT')
if len(blobs) < 7:
    raise SystemExit(f'{src}: 只有 {len(blobs)} 个 FDT，取不到第 7 个')
blob = blobs[6]
open(dst, 'wb').write(blob)
print(f'  写出 {dst}  {len(blob)} 字节  sha256 {hashlib.sha256(blob).hexdigest()[:16]}...')
PY
}

verify_006() {
  local got
  got="$(sha256_file "${OUT}/dtb/006.dtb")"
  if [ "$got" = "$DTB_SHA256" ]; then
    printf '   006.dtb sha256 与 board.toml 的 pin 一致\n'
  else
    printf '!! 006.dtb sha256 不匹配\n   实际 %s\n   期望 %s\n' "$got" "$DTB_SHA256" >&2
    printf '   这台平板的 vendor_boot_a 可能与底仓不同，build-tb321fu-bootimg.py 会拒绝。\n' >&2
    printf '   先确认机型确实是 TB321FU，再人工核对。\n' >&2
    return 1
  fi
}

# ---------------------------------------------------------------- adb 路径
if [ "$MODE" = adb ]; then
  say "adb：检查设备"
  # 不无限等待：没接平板时直接停下，而不是挂住。
  if command -v timeout >/dev/null; then
    wait_adb() { timeout 60 adb wait-for-device; }
  else
    wait_adb() { adb wait-for-device; }
  fi
  if ! wait_adb; then
    fail "60 秒内没有等到设备。确认：USB 线接好、平板已开机、USB 调试已开、已授权本机"
  fi
  model="$(adb shell getprop ro.product.model | tr -d '\r')"
  board="$(adb shell getprop ro.board.platform | tr -d '\r')"
  dev="$(adb shell getprop ro.product.device | tr -d '\r')"
  echo "   model=${model} board=${board} device=${dev}"
  if [ "$dev" != "tb321fu" ] && [ "$board" != "sm8650" ]; then
    fail "这台不是 TB321FU / SM8650（device=${dev} board=${board}），停止"
  fi

  say "adb：live.dts（运行中平板的设备树）"
  adb shell 'cat /sys/firmware/fdt' > "${OUT}/live.fdt"
  [ -s "${OUT}/live.fdt" ] || fail "读 /sys/firmware/fdt 失败（需要 root 或可读权限）"
  dtc -I dtb -O dts -o "${OUT}/live.dts" "${OUT}/live.fdt" 2>/dev/null \
    || fail "dtc 反编译 live.fdt 失败"
  echo "   $(wc -l < "${OUT}/live.dts") 行"

  say "adb：xbl_config_a"
  if adb shell 'test -r /dev/block/by-name/xbl_config_a' 2>/dev/null; then
    adb shell 'cat /dev/block/by-name/xbl_config_a' > "${OUT}/xbl_config_a"
    echo "   $(file_size "${OUT}/xbl_config_a") 字节"
  else
    printf '!! 读不到 /dev/block/by-name/xbl_config_a\n' >&2
    printf '   需要 root（adb root / Magisk su）。没有的话改用 --edl。\n' >&2
  fi

  say "adb：vendor_boot_a"
  if adb shell 'test -r /dev/block/by-name/vendor_boot_a' 2>/dev/null; then
    adb shell 'cat /dev/block/by-name/vendor_boot_a' > "${OUT}/vendor_boot_a.bin"
    extract_006_from_vendor_boot "${OUT}/vendor_boot_a.bin"
    verify_006 || status=1
  else
    printf '!! 读不到 /dev/block/by-name/vendor_boot_a\n' >&2
    printf '   需要 root。没有的话改用 --edl。\n' >&2
  fi
fi

# ---------------------------------------------------------------- EDL 路径
if [ "$MODE" = edl ]; then
  say "EDL：读取分区"
  command -v fh_loader >/dev/null || fail "缺少 fh_loader（bkerler/edl）"
  echo "   这条路径只读分区，不写。"
  echo "   请确认 programmer 和 rawprogram XML 来自 TB321FU 的原厂刷机包。"
  printf '   现在执行读取？[y/N] '
  read -r reply
  case "$reply" in
    y|Y) ;;
    *) fail "已取消" ;;
  esac

  for part in xbl_config_a vendor_boot_a; do
    say "EDL：读 ${part}"
    fh_loader --port=0 --read_partition="${part}" \
      --output="${OUT}/${part}.bin" 2>&1 | tail -3 \
      || printf '!! 读 %s 失败\n' "$part" >&2
  done

  if [ -s "${OUT}/vendor_boot_a.bin" ]; then
    extract_006_from_vendor_boot "${OUT}/vendor_boot_a.bin"
    verify_006 || status=1
  fi
  if [ -s "${OUT}/xbl_config_a.bin" ]; then
    mv "${OUT}/xbl_config_a.bin" "${OUT}/xbl_config_a"
  fi
  printf '\n!! EDL 模式读不到 live.dts（平板没有运行中的系统）。\n' >&2
  printf '   用 --adb 补，或从 MicroOS 启动后取。\n' >&2
fi

# ---------------------------------------------------------------- 汇总
say "结果"
for f in xbl_config_a dtb/006.dtb live.dts sm8650-lenovo-tb321fu.dtb; do
  p="${OUT}/${f}"
  if [ -s "$p" ]; then
    printf '   有    %-32s %s 字节\n' "$f" "$(file_size "$p")"
  else
    printf '   缺    %-32s\n' "$f"
  fi
done

cat <<'NOTE'

MicroOS 板级设备树 sm8650-lenovo-tb321fu.dtb 不来自平板：
  它是用 upstream.toml 的 Linux commit 编译的 MicroOS 板级设备树。
  需要在能跑 MicroOS 的环境里取，或按底仓 docs 自行构建。
  缺它时 gen-board-dts.py 无法运行。
NOTE

exit "$status"
