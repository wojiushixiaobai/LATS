#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
export PATH=/usr/bin:/usr/sbin:/bin:/sbin
mount -t devtmpfs devtmpfs /dev
mount -t proc proc /proc
mount -t sysfs sysfs /sys

online=$(cat /sys/devices/system/cpu/online)
echo "CPU online=$online"
cat /sys/devices/system/clocksource/clocksource0/current_clocksource
read -r start idle </proc/uptime
sleep 1
read -r end idle </proc/uptime
echo "Uptime $start -> $end"
awk -v a="$start" -v b="$end" 'BEGIN { exit (b - a < 0.99) }'
awk -v online="$online" '
    /arch_timer$/ { print; ok = ($2 > 0 && (online == "0" || $3 > 0)) }
    END { exit !ok }
' /proc/interrupts

dd if=/dev/urandom of=/a bs=4096 count=256
test "$(wc -c </a)" -eq 1048576
dd if=/a of=/b bs=4096
cmp /a /b
echo "Memory OK"
poweroff -f
