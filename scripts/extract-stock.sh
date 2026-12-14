#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
#
# 从 TB321FU 提取底仓需要的原厂文件到 device/.cache/firmware/。
#
#   xbl_config_a              分区镜像        gen-board-dts.py, check-tb321fu-memory-map.py
#   dtb/006.dtb               stock dtb 分区的第 7 个设备树   build-tb321fu-bootimg.py
#   live.dts                  运行中平板的 /sys/firmware/fdt 反编译   gen-board-dts.py
#   sm8650-lenovo-tb321fu.dtb MicroOS 板级设备树   gen-board-dts.py
#
# 用法：
#   tools/extract-stock.sh --adb      平板已开机、USB 调试已开、已授权
#   tools/extract-stock.sh --edl      平板在 9008（EDL）模式
#
# 只读。不写平板的任何分区。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEVICE="${ROOT}/device"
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

for tool in adb python3 dtc; do
  command -v "$tool" >/dev/null || fail "缺少 $tool"
done
[ -d "$DEVICE" ] || fail "找不到 ${DEVICE}（先准备 device 仓库）"

mkdir -p "${OUT}/dtb"
say "输出目录 ${OUT}"

# ---------------------------------------------------------------- 006.dtb
# stock dtb 分区是一个 dt_table 容器，006.dtb 是其中第 7 个（从 0 数第 6 个）。
extract_006_from_dt_table() {
  local src="$1"
  python3 - "$src" "${OUT}/dtb/006.dtb" <<'PY'
import struct, sys, hashlib
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
MAGIC = 0xd7b7ab1e
if struct.unpack_from('>I', data, 0)[0] != MAGIC:
    raise SystemExit(f'{src}: 不是 dt_table（magic 不对）')
num = struct.unpack_from('>I', data, 40)[0]
print(f'  dt_table 有 {num} 个设备树')
if num < 7:
    raise SystemExit(f'{src}: 只有 {num} 个设备树，取不到第 7 个')
# dt_table_header = fdt_header(40) + num_entries(4) = 44 字节，entries 紧随其后。
# 每个 entry 32 字节：dt_size(4) dt_offset(4) id(4) rev(4) custom[4](16)
HEADER = 44
e = HEADER + 6 * 32
size, offset = struct.unpack_from('>II', data, e)
blob = data[offset:offset + size]
if struct.unpack_from('>I', blob, 0)[0] != 0xd00dfeed:
    raise SystemExit('第 7 个设备树不是合法 FDT（magic 不对）')
open(dst, 'wb').write(blob)
print(f'  写出 {dst}  {len(blob)} 字节  sha256 {hashlib.sha256(blob).hexdigest()[:16]}...')
PY
}

verify_006() {
  local got
  got="$(sha256sum "${OUT}/dtb/006.dtb" | cut -d' ' -f1)"
  if [ "$got" = "$DTB_SHA256" ]; then
    printf '   006.dtb sha256 与 board.toml 的 pin 一致\n'
  else
    printf '!! 006.dtb sha256 不匹配\n   实际 %s\n   期望 %s\n' "$got" "$DTB_SHA256" >&2
    printf '   这台平板的 dtb 分区可能与底仓不同，build-tb321fu-bootimg.py 会拒绝。\n' >&2
    printf '   先确认机型确实是 TB321FU，再人工核对。\n' >&2
    return 1
  fi
}

# ---------------------------------------------------------------- adb 路径
if [ "$MODE" = adb ]; then
  say "adb：检查设备"
  # 不无限等待：没接平板时直接停下，而不是挂住。
  if ! timeout 60 adb wait-for-device; then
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
    echo "   $(stat -c%s "${OUT}/xbl_config_a") 字节"
  else
    printf '!! 读不到 /dev/block/by-name/xbl_config_a\n' >&2
    printf '   需要 root（adb root / Magisk su）。没有的话改用 --edl。\n' >&2
  fi

  say "adb：dtb 分区"
  if adb shell 'test -r /dev/block/by-name/dtb' 2>/dev/null; then
    adb shell 'cat /dev/block/by-name/dtb' > "${OUT}/dtb_partition.bin"
    extract_006_from_dt_table "${OUT}/dtb_partition.bin"
    verify_006 || true
  else
    printf '!! 读不到 /dev/block/by-name/dtb\n' >&2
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

  for part in xbl_config_a dtb; do
    say "EDL：读 ${part}"
    fh_loader --port=0 --read_partition="${part}" \
      --output="${OUT}/${part}.bin" 2>&1 | tail -3 \
      || printf '!! 读 %s 失败\n' "$part" >&2
  done

  if [ -s "${OUT}/dtb.bin" ]; then
    mv "${OUT}/dtb.bin" "${OUT}/dtb_partition.bin"
    extract_006_from_dt_table "${OUT}/dtb_partition.bin"
    verify_006 || true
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
    printf '   有    %-32s %s 字节\n' "$f" "$(stat -c%s "$p")"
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
