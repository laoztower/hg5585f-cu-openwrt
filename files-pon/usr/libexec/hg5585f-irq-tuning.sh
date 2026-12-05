#!/bin/sh
# Airoha AN7581 (HG5585F CU / Full PON) 纯硬件四核中断分核与 MT7916 亲和性优化
# CPU0: mt7915e(WED1) + 2.4G NPU RX + PON
# CPU1: airoha_eth.0 + airoha_eth.4
# CPU2: 5G NPU RX 独占
# CPU3: mt76-tx 独占 (由 mt7916-cpu-affinity.sh 绑定)

pin_irq() {
	local irq_num
	irq_num=$(awk -v name="$1" '$NF == name { gsub(":", "", $1); print $1; exit }' /proc/interrupts)
	[ -n "$irq_num" ] && [ -w "/proc/irq/$irq_num/smp_affinity_list" ] && \
		echo "$2" > "/proc/irq/$irq_num/smp_affinity_list" 2>/dev/null || true
}

pin_irq "airoha_eth.0" 1
pin_irq "airoha_eth.4" 1
pin_irq "mt7915e" 0
pin_irq "1fb64000.ethernet" 0
pin_irq "airoha-xpon-phy" 0

npu_idx=0
for irq_num in $(awk '$NF == "mt7915-npu-rx" { gsub(":", "", $1); print $1 }' /proc/interrupts); do
	if [ "$npu_idx" -eq 0 ]; then
		[ -w "/proc/irq/$irq_num/smp_affinity_list" ] && echo 0 > "/proc/irq/$irq_num/smp_affinity_list" 2>/dev/null || true
	elif [ "$npu_idx" -eq 1 ]; then
		[ -w "/proc/irq/$irq_num/smp_affinity_list" ] && echo 2 > "/proc/irq/$irq_num/smp_affinity_list" 2>/dev/null || true
	fi
	npu_idx=$((npu_idx + 1))
done

[ -x /usr/libexec/mt7916-cpu-affinity.sh ] && /usr/libexec/mt7916-cpu-affinity.sh || true

exit 0
