# TB321FU 7p/7s 事实页

更新：2026-12-16。只记录已经发生、已经上机或代码里已有的事实。
原理见工作区 `docs/PRINCIPLES.md`。

本工作树已同步上游 `seilent/UniXNU-tb321fu` 的 `y700-unixnu-step5@0016bd8`
（7q/7r/7s）：触摸接入 NT36523N（GPI DMA on SE4/GPII 2），7r-first 上机时触摸
到达 DriverKit `AppleUserHIDEventDriver` 但指针未动，7s-first 尚未上机；
上游下一步是启动 7s-first 验证触摸绑定与指针。本地 7p-grant 仍保留首启
Language Chooser 真机证据；本地改动尚未提交/推送。

## 现在是什么

- 本仓库是 `wzfh001/unixnu-y700-gen3`，工作树同步
  `seilent/UniXNU-tb321fu` 的 `y700-unixnu-step5@1af1790`（stage 7p）。
- `HEAD` 仍是 `3a12df8`；step5 改动未提交。
- 6 GiB 窗口自 7l-first 起已上机（7l/7m/7n）；7o/7p 没有启动记录。

## 已上机

- launchd 越过 `mount-phase-1/2`、`init_exclavekit`、KeyStore 和
  `os_lockdown_mode_enabled`；7c-first `cc9d977d` 起 WindowServer 能跑。
- 7f/7g 显示注册；7g-first `46730694` WindowServer 打开显示后 abort 于
  `No suitable Metal devices present after 30 seconds`。
- 7l-first 第 10 级发布 `AGXAccelerator` / `NativeAdrenoGpu`；
  MenuBarAgent / Language Chooser 打开过设备，但 200 s 内没有 allocate/submit；
  屏幕只显示 busy cursor。
- 7m-first 做半浮点行比较；7n-first 做 held copies。
- 47 位补丁在链里，7l/7m/7n 的用户态能跑；但没有单独的
  `machdep.virtual_address_size` 记录。

## 代码里已有，没有启动记录

- 7o-first / 7p：八核 `smp=1 armcpu-spi-ipi=1 armcpu-self-ipi=1`。
- 7p：GPU 性能级 8（680 MHz）、`fb-half-rate=20`、`caffeinate -d -i` awake job。

## 没有日志记录

- 7o-first / 7p 的真机启动。
- 完整 6 GiB 的 pmap / `vm_page_bootstrap` 页数；
  `machdep.virtual_address_size = 47` 的显式记录。
- WindowServer 是否真正用上第 10 级发布的 Metal 设备（不只是打开）。
- 7p 的性能级 8、`fb-half-rate=20` 和 awake job。
- 1600×2560 竖屏的 EDID/时序。

## 红线

- `routine` 之前只 `fastboot boot`，不写 `boot_a`。
- 不改 AVB rollback floor `1777939200`。
- 不替换 `tb321fu-gpu` 占位符。
- 不复制 `limingerf/UniXNU-tb710fu` 或
  `5aaee9/tb322fc-unixnu-macos` 的代码。
- 根目录没有整体 LICENSE 的同类仓库只读行为，不复制代码。
