# SPDX-License-Identifier: GPL-2.0-only
# Run against lata-a64.S with the CPU stopped at reset.
set confirm off
set $start = (unsigned long)&result_branch
break *($start + 4)
continue
if $pc != $start + 4 || $x23 != 0x100000000 || ($cpsr >> 28 & 15) != 2
    echo Bad SUBS state at breakpoint\n
    quit 1
end
delete breakpoints

# The saved Z flag controls B.NE even if the debugger changes Rd.
set $x23 = 0
stepi
if $pc != $start + 12 || $x23 != 0 || ($cpsr >> 28 & 15) != 2
    echo B.NE ignored saved NZCV\n
    quit 1
end

# Single-step INT64_MIN - 1, then change only Z before resuming.
set $pc = $start
set $x23 = 0x8000000000000000
stepi
if $pc != $start + 4 || $x23 != 0x7fffffffffffffff || ($cpsr >> 28 & 15) != 3
    echo Bad SUBS overflow state after step\n
    quit 1
end
set $cpsr = $cpsr | 0x40000000
stepi
if $pc != $start + 8 || $x23 != 0x7fffffffffffffff || ($cpsr >> 28 & 15) != 7
    echo B.NE ignored debugger Z update\n
    quit 1
end
kill
echo NZCV debugger checks passed\n
