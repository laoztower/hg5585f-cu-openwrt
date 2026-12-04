#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# strip-ponwrt.sh
# 用途: 在 wuziwei/ponwrt-ZN504-HG5585F 源码树上执行“纯净减法”
#   - stage=pre-feeds  : 裁剪 feeds、DTS、机型包列表、冗余自定义包与 files/
#   - stage=post-feeds : 集成 autocore 温度显示与 LuCI 刷机防断连小补丁
# 用法: bash strip-ponwrt.sh <pre-feeds|post-feeds> <ponwrt_src_dir> <overlay_repo_dir>
# ==============================================================================

STAGE="${1:?missing stage (pre-feeds|post-feeds)}"
SRC_DIR="$(cd "${2:?missing ponwrt src dir}" && pwd)"
OVERLAY_DIR="$(cd "${3:?missing overlay repo dir}" && pwd)"

if [ "$STAGE" = "pre-feeds" ]; then
    echo "=== [pre-feeds] Stripping PON & third-party bloat from ${SRC_DIR} ==="

    # 1. 从 feeds.conf.default 移除光通讯专用 feeds (pon_drivers / pon_userspace)
    python3 - "$SRC_DIR/feeds.conf.default" <<'PYEOF'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
lines = p.read_text(encoding="utf-8").splitlines(keepends=True)
filtered = [l for l in lines if "pon_drivers" not in l and "pon_userspace" not in l]
assert len(filtered) < len(lines), "Expected pon_drivers/pon_userspace in feeds.conf.default"
p.write_text("".join(filtered), encoding="utf-8")
print("Updated feeds.conf.default:")
print("".join(filtered))
PYEOF

    # 2. 从 HG5585F 机型定义 (an7581.mk) 中移除光通讯驱动与守护进程包
    python3 - "$SRC_DIR/target/linux/airoha/image/an7581.mk" <<'PYEOF'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
text = p.read_text(encoding="utf-8")
pattern = re.compile(
    r"(define Device/fiberhome_hg5585f-common\b.*?endef)",
    re.DOTALL,
)
m = pattern.search(text)
assert m, "Device/fiberhome_hg5585f-common not found in an7581.mk"
block = m.group(1)
pon_pkgs = [
    "kmod-airoha-paged-bosa",
    "kmod-airoha-xpon",
    "airoha-ponctl",
    "airoha-pond",
]
new_block = block
for pkg in pon_pkgs:
    new_block = re.sub(rf"\b{re.escape(pkg)}\b", "", new_block)
# 清理可能产生的空续行
new_block = re.sub(r"\n[ \t]*\\\n", "\n", new_block)
assert new_block != block, "No PON packages removed from fiberhome_hg5585f-common"
for pkg in pon_pkgs:
    assert pkg not in new_block, f"{pkg} still present in fiberhome_hg5585f-common"
text = text[:m.start()] + new_block + text[m.end():]
p.write_text(text, encoding="utf-8")
print("Updated Device/fiberhome_hg5585f-common in an7581.mk:")
print(new_block)
PYEOF

    # 3. 在 HG5585F CU 设备树 (DTS) 中彻底关闭光模块与 PON MAC/PCS/GDM2 节点
    python3 - "$SRC_DIR/target/linux/airoha/dts/an7581-fiberhome-hg5585f-cu.dts" <<'PYEOF'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
text = p.read_text(encoding="utf-8")
marker = "/* Disable optical/PON hardware on pure-OpenWrt build */"
if marker not in text:
    addition = """
/* Disable optical/PON hardware on pure-OpenWrt build */
&hg5585f_bosa {
\tstatus = "disabled";
};

&i2c0 {
\tstatus = "disabled";
};

&pon_pcs {
\tstatus = "disabled";
};

&xpon_mac {
\tstatus = "disabled";
};

&gdm2 {
\tstatus = "disabled";
};
"""
    p.write_text(text.rstrip() + "\n" + addition, encoding="utf-8")
    print("Patched an7581-fiberhome-hg5585f-cu.dts to disable PON hardware nodes.")
PYEOF

    # 4. 修改默认网口配置 (02_network): 去掉 pon0，改为 lan1=WAN, lan2~lan4=LAN
    python3 - "$SRC_DIR/target/linux/airoha/an7581/base-files/etc/board.d/02_network" <<'PYEOF'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
text = p.read_text(encoding="utf-8")
old = '''\tfiberhome,hg5585f-cu)
\t\tcase "$VARIANT" in
\t\t\tusb-sfp)
\t\t\t\t# lan1 through lan4 use the integrated switch. lan5 uses gdm4 usxgmii. lan6 uses usb.
\t\t\t\tucidef_set_interfaces_lan_wan "lan1 lan2 lan3 lan4 lan5 lan6" "pon0"
\t\t\t\t;;
\t\t\t*)
\t\t\t\t# The integrated switch provides all four panel ports.
\t\t\t\tucidef_set_interfaces_lan_wan "lan1 lan2 lan3 lan4" "pon0"
\t\t\t\t;;
\t\tesac
\t\t;;'''
new = '''\tfiberhome,hg5585f-cu)
\t\t# Pure OpenWrt router layout (PON disabled): lan1=WAN, lan2~lan4=LAN.
\t\tucidef_set_interfaces_lan_wan "lan2 lan3 lan4" "lan1"
\t\t;;'''
if old in text:
    text = text.replace(old, new, 1)
else:
    # 兜底正则匹配，兼容上游注释微调
    pat = re.compile(r"\tfiberhome,hg5585f-cu\).*?\n\t\t;;", re.DOTALL)
    assert pat.search(text), "fiberhome,hg5585f-cu case not found in 02_network"
    text = pat.sub(new, text, count=1)
p.write_text(text, encoding="utf-8")
print("Updated 02_network: HG5585F CU default lan2~lan4=LAN, lan1=WAN.")
PYEOF

    # 5. 移除 PON board_data 注册脚本 (保留 Wi-Fi MAC 预初始化脚本 07_an7581_bsp_wifi_mac)
    rm -f "$SRC_DIR/target/linux/airoha/base-files/etc/board.d/03_pon_data"

    # 6. 移除 wuziwei 仓库自带的第三方代理/插件包 (保留 luci-app-airoha-npu 与 autocore)
    rm -rf \
        "$SRC_DIR/package/honk" \
        "$SRC_DIR/package/luci-app-honk" \
        "$SRC_DIR/package/luci-lib-daeuniverse" \
        "$SRC_DIR/package/lucky" \
        "$SRC_DIR/package/luci-app-lucky" \
        "$SRC_DIR/package/luci-app-momo" \
        "$SRC_DIR/package/luci-theme-footstrap"

    # 7. 彻底净化 files/ 覆盖层: 仅保留 HG5585F 无线校准提取与四核亲和性脚本，叠加纯净默认配置
    TMP_KEEP="$(mktemp -d)"
    for rel in \
        "etc/init.d/mt7916-an-eeprom" \
        "etc/hotplug.d/firmware/10-mt7916-an-eeprom" \
        "usr/libexec/mt7916-cpu-affinity.sh" \
        "etc/hotplug.d/net/99-mt7916-cpu-affinity"
    do
        if [ -f "$SRC_DIR/files/$rel" ]; then
            mkdir -p "$TMP_KEEP/$(dirname "$rel")"
            cp -a "$SRC_DIR/files/$rel" "$TMP_KEEP/$rel"
        else
            echo "ERROR: Expected hardware script missing: files/$rel" >&2
            exit 1
        fi
    done

    rm -rf "$SRC_DIR/files"
    mkdir -p "$SRC_DIR/files"
    cp -a "$TMP_KEEP/." "$SRC_DIR/files/"
    rm -rf "$TMP_KEEP"

    # 叠加本仓库的纯净默认脚本 (NPU 硬件卸载默认开启、Bootstrap 主题、纯硬件 IRQ 分核)
    cp -a "$OVERLAY_DIR/files/." "$SRC_DIR/files/"
    chmod +x \
        "$SRC_DIR/files/etc/init.d/mt7916-an-eeprom" \
        "$SRC_DIR/files/etc/hotplug.d/firmware/10-mt7916-an-eeprom" \
        "$SRC_DIR/files/etc/hotplug.d/net/99-mt7916-cpu-affinity" \
        "$SRC_DIR/files/usr/libexec/mt7916-cpu-affinity.sh" \
        "$SRC_DIR/files/usr/libexec/hg5585f-irq-tuning.sh" \
        "$SRC_DIR/files/etc/uci-defaults/99-hg5585f-clean"

    # 8. 恢复发行版名称为原生 ImmortalWrt (软件源保持官方 downloads.immortalwrt.org/snapshots)
    sed -i 's/VERSION_DIST),PonWrt)/VERSION_DIST),ImmortalWrt)/' "$SRC_DIR/include/version.mk"

    # 9. 设置默认主机名为 ImmortalWrt、默认管理 IP 为 192.168.6.1、默认 root 密码为 password
    python3 - "$SRC_DIR/package/base-files/files/bin/config_generate" "$SRC_DIR/package/base-files/files/etc/shadow" <<'PYEOF'
import pathlib, subprocess, sys

cfg_gen = pathlib.Path(sys.argv[1])
text = cfg_gen.read_text(encoding="utf-8")
assert '"192.168.1.1"' in text, 'Default LAN IP "192.168.1.1" not found in config_generate'
text = text.replace('"192.168.1.1"', '"192.168.6.1"', 1)
text = text.replace("hostname='ponwrt'", "hostname='ImmortalWrt'", 1)
cfg_gen.write_text(text, encoding="utf-8")
print("Updated default LAN IP to 192.168.6.1 and hostname to ImmortalWrt in config_generate.")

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

    echo "=== [pre-feeds] Done ==="

elif [ "$STAGE" = "post-feeds" ]; then
    echo "=== [post-feeds] Integrating autocore temperature & LuCI flash patch ==="

    # 1. 确保 luci-app-airoha-npu 存在
    if [ ! -d "$SRC_DIR/package/luci-app-airoha-npu" ]; then
        git clone --depth 1 https://github.com/rchen14b/luci-app-airoha-npu.git "$SRC_DIR/package/luci-app-airoha-npu"
    fi

    # 2. 集成 autocore Airoha SoC 温度显示至 LuCI 首页
    if [ -f "$SRC_DIR/scripts/integrate-temperature.py" ]; then
        (cd "$SRC_DIR" && python3 ./scripts/integrate-temperature.py .)
    fi

    # 3. 保留 LuCI Web 刷机等待离线重连修复补丁 (防止大配置保存时网页过早刷新)
    if [ -d "$SRC_DIR/feeds/luci" ] && [ -f "$SRC_DIR/patches/04-luci-flash-wait-offline-before-reconnect.patch" ]; then
        if ! grep -q "waitOfflineThenReconnect" "$SRC_DIR/feeds/luci/modules/luci-mod-system/htdocs/luci-static/resources/view/system/flash.js" 2>/dev/null; then
            (cd "$SRC_DIR/feeds/luci" && git apply --check "$SRC_DIR/patches/04-luci-flash-wait-offline-before-reconnect.patch" && git apply "$SRC_DIR/patches/04-luci-flash-wait-offline-before-reconnect.patch") || true
        fi
        (cd "$SRC_DIR" && ./scripts/feeds install -p luci -f luci-mod-system)
    fi

    # 4. 规避 Airoha 架构下 feeds/packages/squeezelite 循环依赖
    rm -f "$SRC_DIR/package/feeds/packages/squeezelite"

    echo "=== [post-feeds] Done ==="
else
    echo "Unknown stage: $STAGE" >&2
    exit 1
fi
