# FiberHome HG5585F CU (联通版) 纯净版 ImmortalWrt / OpenWrt

基于 `wuziwei/ponwrt-ZN504-HG5585F`（Airoha AN7581 / Linux 6.18）通过 GitHub Actions 自动裁剪编译，**彻底移除光通讯（PON）与所有第三方魔改插件**，将 HG5585F 联通版作为一台纯净、满血的高性能 Wi-Fi 6 + NPU 硬件加速 OpenWrt 路由器使用。

## 特性概览

- **彻底去除光通讯**：移除 `pon_drivers` / `pon_userspace` feeds、PON 内核模块、用户态守护进程与 `luci-app-pon`，并在 `an7581-fiberhome-hg5585f-cu.dts` 中禁用 `hg5585f_bosa`、`i2c0`、`pon_pcs`、`xpon_mac`、`gdm2`，降低发热与功耗。
- **保留核心硬件与加速**：
  - MT7916D Wi-Fi 6 驱动 + 自动从 `factory` 分区提取无线 EEPROM 校准与原机 MAC + 四核中断亲和性优化。
  - Airoha AN7581 NPU / PPE 硬件流卸载（默认在 Firewall4 开启）+ `luci-app-airoha-npu` 监控界面。
  - `autocore` SoC 信息与温度显示。
- **原生 ImmortalWrt 体验**：
  - 默认通用 `Bootstrap` 主题，简体中文，**纯 HTTP 访问**（已去除 LuCI HTTPS 与所有第三方主题）。
  - 默认网口分配：`lan1` 为 WAN，`lan2 / lan3 / lan4` 为 LAN。
- **后续软件包安装友好**：
  - 保留官方 ImmortalWrt snapshots `apk` 源、`apk-openssl`、`ca-bundle`、`luci-app-package-manager` 与 `dnsmasq-full`。
  - 预编译常用网络/代理/VPN/SQM/USB/文件系统 `kmod-*` 内核模块（无常驻后台进程），避免后续通过软件包安装插件时遇到内核版本不匹配报错；同时在 Release 中附带 `kmods-airoha-an7581-hg5585f-cu.tar.gz`。

## 云编译方法

1. 进入仓库 **Actions** -> **Build Pure ImmortalWrt (HG5585F CU)** -> 点击 **Run workflow**。
2. 编译完成后在 **Releases** 或当次运行的 **Artifacts** 中下载：
   - `*-fiberhome_hg5585f-cu-squashfs-sysupgrade.itb`：在现有 PonWrt / OpenWrt 后台直接升级。
   - `*-fiberhome_hg5585f-cu-initramfs-recovery.itb`：U-Boot Web 恢复用救砖镜像。
   - `kmods-airoha-an7581-hg5585f-cu.tar.gz`：本次编译的配套内核模块包。

## 刷机注意

- 从带有光通讯/第三方主题的 PonWrt 首次切换到本纯净版时，请在「系统 -> 备份与升级」中**取消勾选“保留配置”**，刷完后用网线连接 `lan2/lan3/lan4` 访问 `http://192.168.6.1`（默认账号 `root`，默认密码 `password`）。
