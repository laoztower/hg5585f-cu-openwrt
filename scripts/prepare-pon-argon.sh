#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# prepare-pon-argon.sh
# 用途: 在 wuziwei/ponwrt-ZN504-HG5585F 源码树上构建「完整光通讯 + Argon 主题」纯净版
#   - 完整保留 PON feeds、DTS、an7581.mk、02_network (lan1~4=LAN, pon0=WAN)、03_pon_data
#   - 完整保留 PON 补丁 (01~03) 与 PON 诊断/备份/OOM免疫脚本
#   - 彻底去除 Vantage / Honk / Tailscale / IPTV / Footstrap / Lucky 等第三方杂项
#   - 默认 Argon 主题 (纯 HTTP)、默认 IP 192.168.6.1、默认密码 password、主机名 ImmortalWrt
# ==============================================================================

STAGE="${1:?missing stage (pre-feeds|post-feeds)}"
SRC_DIR="$(cd "${2:?missing ponwrt src dir}" && pwd)"
OVERLAY_DIR="$(cd "${3:?missing overlay repo dir}" && pwd)"

if [ "$STAGE" = "pre-feeds" ]; then
    echo "=== [pon-argon pre-feeds] Preparing clean Full-PON + Argon tree in ${SRC_DIR} ==="

    # 1. 移除 wuziwei 仓库自带的第三方代理/插件包 (保留 luci-app-airoha-npu 与 autocore)
    rm -rf \
        "$SRC_DIR/package/honk" \
        "$SRC_DIR/package/luci-app-honk" \
        "$SRC_DIR/package/luci-lib-daeuniverse" \
        "$SRC_DIR/package/lucky" \
        "$SRC_DIR/package/luci-app-lucky" \
        "$SRC_DIR/package/luci-app-momo" \
        "$SRC_DIR/package/luci-theme-footstrap"

    # 2. 净化 files/ 覆盖层: 保留 HG5585F 无线校准/亲和性 + PON 守护/调试/备份脚本，彻底删掉 Vantage/Honk/IPTV/Tailscale
    TMP_KEEP="$(mktemp -d)"
    for rel in \
        "etc/init.d/mt7916-an-eeprom" \
        "etc/hotplug.d/firmware/10-mt7916-an-eeprom" \
        "usr/libexec/mt7916-cpu-affinity.sh" \
        "etc/hotplug.d/net/99-mt7916-cpu-affinity" \
        "etc/init.d/airoha-pond" \
        "usr/libexec/airoha-pon-debug" \
        "usr/sbin/backup-fiberhome-pon.sh" \
        "usr/sbin/restore-fiberhome-pon.sh" \
        "usr/share/luci/menu.d/luci-app-pon.json" \
        "usr/share/rpcd/acl.d/luci-app-pon.json" \
        "www/luci-static/resources/view/pon/diagnostics.js"
    do
        if [ -f "$SRC_DIR/files/$rel" ]; then
            mkdir -p "$TMP_KEEP/$(dirname "$rel")"
            cp -a "$SRC_DIR/files/$rel" "$TMP_KEEP/$rel"
        else
            echo "ERROR: Expected hardware/PON file missing: files/$rel" >&2
            exit 1
        fi
    done

    rm -rf "$SRC_DIR/files"
    mkdir -p "$SRC_DIR/files"
    cp -a "$TMP_KEEP/." "$SRC_DIR/files/"
    rm -rf "$TMP_KEEP"

    # 叠加本仓库的 PON + Argon 纯净覆盖层
    cp -a "$OVERLAY_DIR/files-pon/." "$SRC_DIR/files/"
    chmod +x \
        "$SRC_DIR/files/etc/init.d/mt7916-an-eeprom" \
        "$SRC_DIR/files/etc/init.d/airoha-pond" \
        "$SRC_DIR/files/etc/hotplug.d/firmware/10-mt7916-an-eeprom" \
        "$SRC_DIR/files/etc/hotplug.d/net/99-mt7916-cpu-affinity" \
        "$SRC_DIR/files/usr/libexec/mt7916-cpu-affinity.sh" \
        "$SRC_DIR/files/usr/libexec/hg5585f-irq-tuning.sh" \
        "$SRC_DIR/files/usr/libexec/airoha-pon-debug" \
        "$SRC_DIR/files/usr/sbin/backup-fiberhome-pon.sh" \
        "$SRC_DIR/files/usr/sbin/restore-fiberhome-pon.sh" \
        "$SRC_DIR/files/etc/uci-defaults/99-hg5585f-pon-argon"

    # 3. 发行版名称统一为 ImmortalWrt (保持官方 snapshots 源)
    sed -i 's/VERSION_DIST),PonWrt)/VERSION_DIST),ImmortalWrt)/' "$SRC_DIR/include/version.mk"

    # 4. 设置默认主机名 ImmortalWrt、默认管理 IP 192.168.6.1、默认 root 密码 password (标准 9 字段)
    python3 - "$SRC_DIR/package/base-files/files/bin/config_generate" "$SRC_DIR/package/base-files/files/etc/shadow" <<'PYEOF'
import pathlib, subprocess, sys

cfg_gen = pathlib.Path(sys.argv[1])
text = cfg_gen.read_text(encoding="utf-8")
assert '"192.168.1.1"' in text, 'Default LAN IP "192.168.1.1" not found in config_generate'
text = text.replace('"192.168.1.1"', '"192.168.6.1"', 1)
text = text.replace("hostname='ponwrt'", "hostname='ImmortalWrt'", 1)
cfg_gen.write_text(text, encoding="utf-8")
print("Updated default LAN IP to 192.168.6.1 and hostname to ImmortalWrt.")

shadow_path = pathlib.Path(sys.argv[2])
pw_hash = subprocess.check_output(["openssl", "passwd", "-6", "password"], text=True).strip()
assert pw_hash.startswith("$6$"), f"Unexpected hash format: {pw_hash}"
lines = shadow_path.read_text(encoding="utf-8").splitlines()
assert lines and lines[0] == "root:::0:99999:7:::", f"Unexpected root shadow line: {lines[0] if lines else ''}"
lines[0] = f"root:{pw_hash}:20000:0:99999:7:::"
assert len(lines[0].split(":")) == 9 and lines[0].split(":")[2] == "20000"
shadow_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
print("Updated default root password to 'password' (9-field shadow entry verified).")
PYEOF

    echo "=== [pon-argon pre-feeds] Done ==="

elif [ "$STAGE" = "post-feeds" ]; then
    echo "=== [pon-argon post-feeds] Applying PON fixes, autocore temp & LuCI flash patch ==="

    # 1. 确保 luci-app-airoha-npu 存在
    if [ ! -d "$SRC_DIR/package/luci-app-airoha-npu" ]; then
        git clone --depth 1 https://github.com/rchen14b/luci-app-airoha-npu.git "$SRC_DIR/package/luci-app-airoha-npu"
    fi

    # 2. 集成 autocore Airoha SoC 温度显示至 LuCI 首页
    if [ -f "$SRC_DIR/scripts/integrate-temperature.py" ]; then
        (cd "$SRC_DIR" && python3 ./scripts/integrate-temperature.py .)
    fi

    # 3. 应用上游 3 个 PON 稳定性修复补丁 (激光冷启动防抖 / LOID 补零展示 / IPTV 桥接 MAC 修复)
    if [ -d "$SRC_DIR/feeds/pon_drivers" ] && [ -f "$SRC_DIR/patches/01-pon-drivers-epon-laser-recovery.patch" ]; then
        (cd "$SRC_DIR/feeds/pon_drivers" && git apply --check "$SRC_DIR/patches/01-pon-drivers-epon-laser-recovery.patch" 2>/dev/null && git apply "$SRC_DIR/patches/01-pon-drivers-epon-laser-recovery.patch") || true
        (cd "$SRC_DIR" && ./scripts/feeds install -p pon_drivers -f) || true
    fi
    if [ -d "$SRC_DIR/feeds/pon_userspace" ]; then
        for pf in 02-pon-userspace-loid-padding-wire-view.patch 03-pon-userspace-iptv-bridge-mac-fix.patch; do
            if [ -f "$SRC_DIR/patches/$pf" ]; then
                (cd "$SRC_DIR/feeds/pon_userspace" && git apply --check "$SRC_DIR/patches/$pf" 2>/dev/null && git apply "$SRC_DIR/patches/$pf") || true
            fi
        done
        (cd "$SRC_DIR" && ./scripts/feeds install -p pon_userspace -f) || true
    fi

    # 4. 应用 LuCI Web 刷机等待离线重连修复补丁
    if [ -d "$SRC_DIR/feeds/luci" ] && [ -f "$SRC_DIR/patches/04-luci-flash-wait-offline-before-reconnect.patch" ]; then
        if ! grep -q "waitOfflineThenReconnect" "$SRC_DIR/feeds/luci/modules/luci-mod-system/htdocs/luci-static/resources/view/system/flash.js" 2>/dev/null; then
            (cd "$SRC_DIR/feeds/luci" && git apply --check "$SRC_DIR/patches/04-luci-flash-wait-offline-before-reconnect.patch" && git apply "$SRC_DIR/patches/04-luci-flash-wait-offline-before-reconnect.patch") || true
        fi
        (cd "$SRC_DIR" && ./scripts/feeds install -p luci -f luci-mod-system)
    fi

    # 5. 规避 Airoha 架构下 feeds/packages/squeezelite 循环依赖
    rm -f "$SRC_DIR/package/feeds/packages/squeezelite"

    echo "=== [pon-argon post-feeds] Done ==="
else
    echo "Unknown stage: $STAGE" >&2
    exit 1
fi
