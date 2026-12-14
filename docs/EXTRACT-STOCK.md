# 提取原厂文件

底仓 `build-tb321fu-bootimg.py` 和 `gen-board-dts.py` 需要四个原厂输入，仓库不含，也不该含。

## 需要的文件

| 文件 | 来源 | 用途 | 校验 |
| --- | --- | --- | --- |
| `xbl_config_a` | 平板的 `xbl_config_a` 分区 | 内存映射、设备树 | — |
| `dtb/006.dtb` | stock `dtb` 分区的**第 7 个**设备树 | boot 镜像的 DTB 段 | sha256 `069b18f2f34da7b81ca95a3459add999d6f6a22e670b0ba2380fdcd27cf9869b` |
| `live.dts` | 运行中平板的 `/sys/firmware/fdt` 反编译 | 设备树生成 | — |
| `sm8650-lenovo-tb321fu.dtb` | MicroOS 板级设备树 | 设备树生成 | — |

全部放在 `device/.cache/firmware/`，这个目录已在 `.gitignore` 里。

## 用法

```sh
tools/extract-stock.sh --adb    # 平板开机、USB 调试已开、已授权
tools/extract-stock.sh --edl    # 平板在 9008（EDL）模式
```

脚本**只读**，不写平板任何分区。没接设备时 60 秒后退出，返回码 1。

## 两条路径的差别

| | `--adb` | `--edl` |
| --- | --- | --- |
| `live.dts` | 能取 | **取不到**（平板没在运行系统） |
| `xbl_config_a`、`dtb` | 需要 root | 不需要 |
| 前提 | USB 调试已授权 | `fh_loader` + 原厂 programmer |

`--adb` 读 `/dev/block/by-name/` 需要 root。普通状态下的 Android 读不到这两个块设备，这时用 `--edl`。

**`live.dts` 只能在 `--adb` 下取**。如果只能用 EDL，要另外从 MicroOS 或原厂 Android 启动一次再取。

## 006.dtb 的取法

stock `dtb` 分区是一个 dt_table 容器，不是一个裸 FDT：

- `dt_table_header` = `fdt_header`(40 字节) + `num_entries`(4 字节) = **44 字节**
- 之后每个 entry 32 字节：`dt_size`(4) `dt_offset`(4) `id`(4) `rev`(4) `custom[4]`(16)
- 第 7 个设备树 = `entries[6]`（从 0 数）

脚本会校验取出的 blob 是合法 FDT（magic `0xd00dfeed`），再比对 `board.toml` 的 `dtb_sha256`。

**如果 sha256 不匹配**：`build-tb321fu-bootimg.py` 会直接拒绝。先确认机型确实是 TB321FU，再人工核对——不同批次的 dtb 分区可能不同。

## MicroOS 板级设备树

`sm8650-lenovo-tb321fu.dtb` 不来自平板，是用 `upstream.toml` 的 Linux commit（`7475ea8b`）编译的 MicroOS 板级设备树。要在能跑 MicroOS 的环境里取，或按底仓文档自行构建。

**缺它时 `gen-board-dts.py` 无法运行**，因为它三个输入都是必需的（`--board-dtb`、`--live-dts`、`--xbl-config`）。

## 取完之后

1. 核对四个文件都在 `device/.cache/firmware/`
2. `006.dtb` 的 sha256 必须匹配
3. 跑 `build-tb321fu-firmware.py` 和 `build-tb321fu-bootimg.py`

前两个文件齐了就能打包 boot 镜像；`live.dts` 和 MicroOS dtb 是 `gen-board-dts.py` 用的，缺了不影响固件构建。

## 安全

脚本不写平板。但 `--edl` 用的是 EDL 读写工具，**programmer 和 rawprogram XML 必须来自 TB321FU 的原厂刷机包**，用错机型可能写坏分区。脚本在读取前会要求确认。

备份见 `docs/BACKUP.md`，9008 刷机前必须先做。
