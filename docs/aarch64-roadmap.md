# AArch64 系统级翻译路线图

目标是在 LoongArch64 Linux 上运行 AArch64 客户机。先建立可复现的
TCG 执行基线，再逐步验证 LATA 翻译结果。构建方法见
[编译和运行](build-and-run.md#aarch64-最小系统模式)。

## 当前范围

`aarch64` 分支从 LATS `d92d6e67` 开始，通用执行路径参考
[QEMU 8.1.5](https://github.com/qemu/qemu/tree/v8.1.5)。
使用 ARM 前端、LoongArch TCG 后端和 SoftMMU。已验证 Debian arm64
安装镜像的 initramfs 用户态启动。整数块可选用 LATA IR2 汇编器，尚未验证 Android。

- `configure` 按明确的单目标选择生成配置宏：单独配置
  `aarch64-softmmu` 时启用 `CONFIG_LATS_AARCH64`，单独配置
  `x86_64-softmmu` 或 `x86_64-linux-user` 时启用
  `CONFIG_LATS_X86_64`，其他单目标两者都不启用并走通用 TCG
  路径，混合目标因共享布局无法正确隔离而在 `configure` 明确报错。
  共享编译单元看不到 `TARGET_*` 宏，故保留双宏正向选择；
  LATX 链接脚本与 `--enable-latx-*` 优化开关只在 x86_64 选择下
  生效。代码缓存和 TCG 上下文由整个构建目录共享，因此 x86 和
  AArch64 使用独立目录。
- `tcg/` 和 `accel/tcg/` 使用通用翻译块、代码缓存与 vCPU 执行循环。
  AArch64 保留 16 个 MMU 模式和 victim TLB，跳过 x86 PCID、HAMT、
  LATX 信号处理及专用链接脚本。
- Meson 测试在 `virt` 上执行裸机程序，检查半主机输出及退出码。
  安装 Clang 和 LLD 后，另在单线程和多线程 TCG 下检查跨页读写、循环和独占访存。
  EL1 开启一级地址转换后，检查翻译故障的 ELR、FAR、ESR、保存的 NZCV，
  补上映射并通过 ERET 重试加载，核对结果、标志与进位。
  双核配置下运行启动核代码不能证明两个核都已上线。

## 里程碑与验收

| 阶段 | 交付与验收 | 跟踪 |
| --- | --- | --- |
| 1. 固化内存回归 | 保存可审查的客户机源码与生成方法。在单线程和多线程 TCG 下检查跨页访存、循环、LDXR/STXR。错误和超时必须令测试失败。 | [Issue #6](https://github.com/wojiushixiaobai/LATS/issues/6) |
| 2. 启动 Linux | 固定内核、initramfs、校验值与命令行。串口到达用户态后核对在线 CPU 数、时钟与内存，完成关机。保留单核和双核日志。 | [Issue #7](https://github.com/wojiushixiaobai/LATS/issues/7) |
| 3. 试接 LATA | 增加可选整数基本块翻译，验证状态同步和整块回退。同一输入分别运行纯 TCG 和候选后端，比较可见状态。 | [Issue #8](https://github.com/wojiushixiaobai/LATS/issues/8) |
| 4. 扩展整数块 | 混合逻辑和算术指令，核对 W/X 数据依赖、标志和整块回退，复测双核改码及 Linux 启动。 | [Issue #11](https://github.com/wojiushixiaobai/LATS/issues/11) |
| 5. 算术标志 | 按宿主能力启用 W/X 硬件标志计算，立即同步软件状态。 | [Issue #12](https://github.com/wojiushixiaobai/LATS/issues/12) |
| 6. 条件分支 | 比较相邻 CMP 操作数，保留两个出口的 NZCV。 | [Issue #13](https://github.com/wojiushixiaobai/LATS/issues/13) |
| 7. 逻辑标志 | 扩展整数块到 ANDS、BICS 和 B.cond。 | [Issue #14](https://github.com/wojiushixiaobai/LATS/issues/14) |

阶段 1 和 2 可独立推进。阶段 3 先以裸机用例验证翻译边界，再复用
阶段 2 的 Linux 镜像排查系统行为差异。Android 启动与应用兼容性另行评估。

## Linux 启动基线

使用 [Debian 官方 DVD 镜像](https://cdimage.debian.org/debian-cd/) 中的
`debian-13.8.0-arm64-DVD-1.iso`（20261121-09:47）。使用发行版预编译的
`6.12.117+deb13-arm64` 内核和安装器 initramfs。完整配置取自同盘
`pool/main/l/linux-signed-arm64/linux-image-6.12.117+deb13-arm64_6.12.117-1_arm64.deb`
中的 `boot/config-6.12.117+deb13-arm64`，启用 SMP、4 KiB 页及 ARM 架构定时器。

以下为 SHA-256 校验值。脚本校验内核与原始 initramfs，并打印追加测试程序后的哈希。

```text
3a58d90491353ab3f9a84b7b37a6bd8a0dab7ae096f910f5cd9a3cc9f9a6ece0  debian-13.8.0-arm64-DVD-1.iso
0c57da85c644612106cba32d3528151c73b752ad72eb0f20b898f677406e5e65  install.a64/vmlinuz
25043bd5f0cc587aa7d55ba2f2e2a26df72bcbd82accb8905c0435439a9e501b  install.a64/initrd.gz
9262ff03af4f202d43819e3b322d64cc0b268937001cb6fb0821bf4c30177a13  boot/config-6.12.117+deb13-arm64
```

从仓库根目录执行，需 Bash、bsdtar、GNU cpio、gzip 和 GNU coreutils。
将 `ISO` 设为本地镜像路径。此项单独运行，不加入默认 Meson 测试。

```bash
ISO=/path/to/debian-13.8.0-arm64-DVD-1.iso
tests/latx/test-aarch64-linux.sh build-aarch64/lats-aarch64 "$ISO" >linux.log 2>&1
```

[启动脚本](../tests/latx/test-aarch64-linux.sh) 依次配置 1、2 个 vCPU，
每次限时 180 秒。[用户态探针](../tests/latx/aarch64-linux-init.sh)
作为 PID 1 执行。串口应显示在线 CPU 为 `0` 和 `0-1`，休眠一秒后
uptime 增长，每个 CPU 都收到 `arch_timer` 中断。复制并逐字节比较
1 MiB 随机数据后输出 `Memory OK`，最后打印 `reboot: Power down`，
模拟器退出码为 0。未挂载磁盘根文件系统，未执行安装程序。

## LATA 接入边界

LoongArch64 上的 `lats-aarch64` 默认使用纯 TCG。进程启动前设置
`LATS_AARCH64_LATA=1` 启用整数块 IR2 发码。参考
[LATA 的 trans_ADD_i](https://github.com/lat-opensource/lata/blob/a916b7af70240589ae8ab68f1f68d51f3a34ebc2/target/arm/lata/translator/translate-a64.c#L5129)。
[系统模式 IR2 汇编器](../tcg/loongarch64/lata-ir2.h) 使用 LATA 的指令格式和
操作数字段表。TCG 分配寄存器并管理代码缓存，
不依赖 LATA 的固定寄存器映射。两条路径可生成相同机器码。

- **入口与回退**　只接受连续一条或多条 32 位或 64 位
  `ADD/SUB`、`AND/ORR/EOR/BIC/ORN/ANDS/BICS`、64/32 位可变移位
  （`LSLV/LSRV/ASRV`，64 位 `RORV`）、32/64 位 `MUL`、64 位 `CLZ`、
  64 位 `REV` 后接 `B`、`B.cond`、`CBZ/CBNZ`、`TBZ/TBNZ`、`BR`、
  `BL`、`BLR` 或 `RET` 的 TB。
  寄存器型逻辑指令允许 `Rn=XZR`（如 `MVN`），不含 `mov_i64` 快路。
  调用和返回沿用 ARM 前端的 PC、LR 与 BTYPE 处理，`BLR X30` 在
  写入返回地址前保存旧 X30 作为跳转目标。比较零和位测试沿用原有的寄存器
  宽度、位掩码和分支出口，不读取或改变 NZCV。
  加减立即数的带符号增量限于 -2048 至 2047。AND、ANDS、ORR、EOR
  支持解码后不超过 0xfff 的掩码。若前端已将 AND #255 折叠为零扩展，
  保留整块原始 IR。寄存器形式要求
  移位量为零且不扩展。仅 ANDS（含 TST）和 BICS 的目标允许编号 31，
  其结果用于生成标志，不写 SP。源编号 31、单步或非零 BTYPE 走原路径。
  [ARM 前端](../target/arm/tcg/translate-a64.c) 在当前 TB 的 TCG 内存池
  中记录连续符合条件的操作与立即数。仅当分支前每条指令都符合条件时，
  才原位改为对应的 `lata_*` 操作，保持执行顺序。
  中途截断、异常、访存或其他指令均保留整个 TB 的原始 IR，
  例如遇到 EON 或带非零移位量的 EOR 时，前后操作均不改写。
- **状态与出口**　[LoongArch 后端](../tcg/loongarch64/tcg-target.c.inc)
  发出 `ADDI.D`、`ADD.D`、`SUB.D`、`AND`、`OR`、`XOR`、`ANDN`、
  `ORN`、`ANDI`、`ORI` 或 `XORI`。
  使用 TCG 的 `cpu_X` 全局量读写 `CPUARMState.xregs`。
  每次写 W 寄存器后保留原有的 32 位零扩展，后续指令可直接读取 X 寄存器。
  ANDS、TST 和 BICS 沿用 `gen_logic_CC` 更新 N/Z 并清零 C/V，其他候选不改标志。
  保留每条指令的 `insn_start`、TB 入口中断检查
  和 `gen_goto_tb`。PC 相对模式在链接前更新 PC，其他模式在未链接出口
  更新 PC。未进入 TB 时由 `arm_cpu_synchronize_from_tb` 同步。
- **异常与返回**　同步异常沿用 [ARM 状态恢复](../target/arm/cpu.c)
  的 `arm_restore_state_to_opc`，按指令元数据恢复 PC 和 syndrome。
  异常入口与 `ERET` 由原 ARM 路径保存、恢复 ELR 和 PSTATE。
- **失效**　候选操作仅在当前翻译上下文中保存。没有额外代码缓存或跳转边。
  [do_tb_phys_invalidate](../accel/tcg/tb-maint.c) 沿用现有内存锁，在
  `jmp_lock` 下标记 `CF_INVALID`，移除哈希项，失效各 vCPU 的跳转缓存
  并解除链接。重新翻译时重新选择指令。

安装支持 AArch64 的 Clang 与 LLD 后，从仓库根目录运行以下命令。

```bash
meson test -C build-aarch64 test-aarch64-lata --print-errorlogs
LATS_AARCH64_LATA=1 tests/latx/test-aarch64-linux.sh build-aarch64/lats-aarch64 "$ISO"
```

[差分测试](../tests/latx/test-aarch64-lata.py) 对同一份
[裸机程序](../tests/latx/lata-a64.S) 分别关闭和开启候选路径。
用 `-d op_opt,cpu,nochain` 检查优化后的操作和每个 TB 入口的 PC、X0–X30、
SP、PSTATE。客户机检查内存回读、NZCV、SVC 的 ELR 和异常类别、ERET 返回，
并在同址改写指令后再次执行。
[双核程序](../tests/latx/lata-smp-a64.S) 经 PSCI 启动 CPU 1。CPU 0 在同一地址
逐轮更新指令，完成缓存维护后用释放存储发布。CPU 1 获取更新后执行
`ISB`，运行 ADD、立即数 AND、ANDS 和条件分支并回报结果。
两种线程模式各对照默认与 IR2 路径，逐轮检查
64 个结果及候选指令序列。该协议验证跨核失效，不覆盖无同步的并发写入。

## 可选 LBT 算术标志

在 LoongArch64 上单独设置 `LATS_AARCH64_LBT=1`，可对寄存器或立即数
ADDS/SUBS（含 CMN/CMP）启用硬件标志计算。操作数沿用原前端的
LSL、LSR、ASR、符号扩展和零扩展处理。立即数支持原值和左移 12 位。
默认关闭，与
`LATS_AARCH64_LATA` 的整块选择独立。启动时读取宿主 HWCAP，W 需要
LBT_ARM，X 还需要 LBT_X86。能力不足时对应宽度继续使用原 TCG。

发码参考 [Berberis 的算法](https://github.com/factfinding/platform_frameworks_libs_binary_translation/blob/7dda1ee54512b9937368210734464902f5942b4b/lite_translator/arm64_to_loongarch64/lite_translate_region.cc#L3622-L3650)
和[编码测试](https://github.com/factfinding/platform_frameworks_libs_binary_translation/blob/7dda1ee54512b9937368210734464902f5942b4b/assembler/loongarch64_test.cc#L338-L365)。
单个 TCG 操作连续发出 ARMADD.W/ARMSUB.W（AL）或 X86ADD.D/X86SUB.D
以及 ARMMFFLAG（掩码 0x39）。前端按 [CPUARMState](../target/arm/cpu.h)
的字段约定立即更新软件状态。NF 和 VF 只使用符号位，分别取快照低
32 位及其左移 3 位的结果。ZF 取 bit 30 的反值，CF 取 bit 29，
减法将借位取反得到架构 C。数值和 W 零扩展沿用 TCG。
不跨指令复用宿主标志。

LoongArch64 Linux 上的 `test-lbt-signal` 逐一写入 16 种 NZCV，
在 SIGUSR1 处理函数中写入并读回相反值，返回后检查原值。缺少
LBT_ARM 时跳过。该测试验证当前宿主的信号恢复行为。

同一开关也适用于 ADCS 和 SBCS。同一 TB 内连续且宿主支持的进位指令
仅首条使用 LBT，后续指令用 TCG 算术计算结果及标志，减少反复导入和
导出硬件标志。间隔指令、宽度不受支持或 TB 结束会中断连续序列。
使用 LBT 时从软件 CF 读取旧进位，在单个
TCG 操作内连续发出 ARMMTFLAG、ARMADC.W 或 X86ADC.D、ARMMFFLAG。
数值计算用完旧进位后才更新软件 NZCV。SBCS 沿用
[补码加法](https://github.com/lat-opensource/lata/blob/a916b7af70240589ae8ab68f1f68d51f3a34ebc2/target/arm/lata/translator/translate-a64.c#L6820-L6835)
的 `lhs + ~rhs + C` 语义，导出的 C 已表示无借位。不改标志的 ADC、SBC
沿用原 TCG。

运行 `meson test -C build-aarch64 test-aarch64-lata --print-errorlogs`
普通 TB 和单指令 TB 均覆盖四个开关的 16 种组合，逐块与纯 TCG 对照，
包括同步异常返回。双核改码保持 LATA、LBT 和 CMPBR 的八种组合，
单线程和多线程模式下每种组合各验证 64 次改码。
性能需按负载单独测量。

[算术检查程序](../tests/latx/lata-nzcv-a64.S) 逐项核对 Python 整数模型
生成的 W/X ADDS、SUBS、ADCS、SBCS 结果与 NZCV，并用 ADC 检查进位。
测试包含 21 个边界值的笛卡尔积和固定种子的 1024 对输入。覆盖无移位、
三种最大移位量、8/16/32 位源的符号扩展和零扩展，以及零、1、4095、
4095 左移 12 位四种立即数。ADCS、SBCS 各检查两种进位输入。
逻辑测试预置 C 和 V，检查 W/X ANDS、BICS、TST 的 N/Z 及 C/V 清零，
覆盖写入 ZR、立即数掩码、最大 ROR 和 ASR。核对 LATA 的 AND、ANDC、
ANDI 发码以及移位回退。LATA、LBT 和结果分支开关的八种组合各核对
117200 项单条操作及 5860 条进位链。每条链连续执行 ADCS、SBCS、ADCS，
按 W/X/W 或 X/W/X 交替传递结果和 C。逐项检查两个中间值、最终结果、
NZCV 和 ADC。W 写回检查整个 X 寄存器。遇到首个差异时打印从 0 开始的
输入编号和两个十六进制操作数。

在 Linux ARM64 上可直接执行相同的整数向量。下面的命令依赖 Clang 和
LLD，生成静态 ELF。交叉编译时只运行第一行，再在 ARM64 主机上执行文件。

```sh
python3 tests/latx/test-aarch64-lata.py --linux-elf ./nzcv
./nzcv
```

[原生测试](../.github/workflows/aarch64-nzcv.yml) 检查宿主架构、
退出状态和 `NZCV OK`。它和裸机测试共用指令主体及预期值，仅报告结果
时改用 Linux 系统调用。原生测试不检查 LATS 发码和翻译块状态。

[IR2 编码测试](../tests/latx/test-lata-encoding.c) 用 LLVM 19 独立生成的
16 个指令字核对寄存器、条件和掩码字段，不执行这些宿主指令。
[客体回归](../tests/latx/lata-nzcv-a64.S) 另用 MSR 写入每种 NZCV，
核对 16 个条件的分支、条件选择及 CCMP/CCMN 合并结果。
AL/NV 均为真，仅对其余 14 个条件测试需要反转谓词的别名。
测试范围参考 [Berberis 7dda1ee](https://github.com/factfinding/platform_frameworks_libs_binary_translation/blob/7dda1ee54512b9937368210734464902f5942b4b/assembler/loongarch64_test.cc#L295-L368)，
预期值由本地 LLVM 和 Python 模型分别给出。

## CMP 和条件指令

LoongArch64 宿主可独立设置 `LATS_AARCH64_CMPBR=1`。同一 TB 内移位
寄存器、扩展寄存器或立即数形式的 CMP 紧接 B.cond 时，EQ/NE、CS/CC、
HI/LS、GE/LT、GT/LE 直接比较处理后的操作数。立即数支持 12 位原值和
左移 12 位。立即数和扩展寄存器形式的 Rn 为 31 时表示 SP/WSP。
W 分支复用软件 NZCV 计算时截取的两个低 32 位操作数，不修改原值。
无移位的 W 寄存器 CMP 保存符号扩展快照，条件选择可复用同一扩展。
两侧同样扩展保持有符号和无符号顺序，W 标志计算只使用低 32 位。
CMP 仍提交 NZCV，两个分支出口沿用原路径。

同一开关也适用于 CMP 紧接 CSEL、CSINC、CSINV、CSNEG 及其别名，
以及 CCMP 和 CCMN。条件取决于 CMP 的宽度，选择结果按目标宽度写回。
条件比较仍按原路径计算新标志，条件为假时使用指令中的四位 NZCV。

CMP 与上述条件指令之间允许连续的 ADD/SUB 立即数指令（不置标志）。
寄存器形式的 CMP 使用比较时的操作数快照。立即数 CMP 直接引用 Rn，
若中间指令写入该寄存器（包括 W/X 别名及 WSP/SP），则回退到 NZCV。
其他间隔指令、MI/PL、VS/VC、AL/NV、调试单步及跨 TB 保持原行为。
默认关闭，可与 LBT 标志计算和 LATA 整数块选择组合使用。

## 实验性结果分支

LoongArch64 宿主可单独设置 `LATS_AARCH64_RESULT_BRANCH=1`。
仅当同一个 TB 中带写回的 X 宽 SUBS 立即数指令紧接 B.EQ 或 B.NE 时，
分支直接测试写回的 64 位结果。仍生成完整软件 NZCV，保留原有两个出口。
W 操作、CMP、其他条件、间隔指令、单步和跨 TB 均沿用原路径。
该实验不依赖 LBT，不跨指令保留宿主标志，不改变 CMPBR 条件选择。
默认关闭。检查 `-d op_opt,cpu,nochain` 中对应 TB 的 `brcond_i64`
是否使用目的寄存器和零，另行核对软件 NZCV 和异常返回。
直接分支没有消除 ZF 的计算，不能据此推断性能收益。

使用支持 AArch64 的 GDB 单独检查断点和单步。脚本在 SUBS 和 B.NE
之间停下，先改写目的寄存器，再单步执行溢出减法并改写 Z，检查两次分支落点。
在仓库根目录运行以下命令。去掉两个环境变量即可对照默认路径。

```sh
clang --target=aarch64-none-elf -nostdlib -fuse-ld=lld -Wl,-Ttext=0x40080000 \
    tests/latx/lata-a64.S -o build-aarch64/result.elf
LATS_AARCH64_RESULT_BRANCH=1 LATS_AARCH64_LBT=1 \
    gdb-multiarch -nx -batch build-aarch64/result.elf \
    -ex 'target remote | build-aarch64/lats-aarch64 -M virt -cpu cortex-a57 -nodefaults -display none -S -gdb stdio -semihosting-config enable=on,target=native -kernel build-aarch64/result.elf' \
    -x tests/latx/aarch64-result-branch.gdb
```

[Debian 客体实测](https://github.com/wojiushixiaobai/LATS/issues/40)
在 C locale 下调用一次 `wcsftime`，将 2026-12-14 按
`%^A %^B %^a %^b` 格式化为 `MONDAY DECEMBER MON DEC`。
安装器 libc 中四处索引写入紧接 `SUBS X28, X28, #1` 和 `B.NE`。
用 `-d exec,nochain` 分别观察到 6、8、3、3 次执行。
结果分支开关前后次数相同，优化后 IR 的分支输入由 ZF 变为 X28。
跟踪与计时分开运行，尚未确认相对 CMPBR 有稳定收益。

[负载复测](https://github.com/wojiushixiaobai/LATS/issues/44)
将四个已启动的客体固定到同一宿主逻辑 CPU，轮流执行相同 ELF。
在串口输出之间采集 vCPU 线程的 `schedstat` 和同核线程的
`/proc/stat` 差值。窗口包含预热和串口开销，耗时以客体计时为准。
同核线程空闲和全忙的窗口中，四种模式各自的中位耗时分别在
3.66–3.76 和 5.36–5.51 微秒之间。调度等待比例无法反映全部干扰，
复测需同时记录同核占用，保留每轮原始值。

[#38 的发码实验](https://github.com/wojiushixiaobai/LATS/issues/38)
利用非负立即数把 V 简化为 `lhs & ~result` 的最高位，减 1 时用
`lhs != 0` 计算 C。LoongArch64 上的 `SUBS X0, X0, #1; B.NE`
循环 TB 从 160 缩至 148 字节。两个固定核各交错测量 20 轮，
相对现有结果分支的配对耗时中位数分别增加 1.95% 和 1.61%。
宿主有并行编译，第二个核的同核线程负载波动明显。
此结果仅用于筛选该循环的发码方案，未合入这项改动。

## 提交与回归

按代码缓存、翻译块、内存、vCPU、构建、测试和文档划分提交。先审查
通用路径与 x86 优化的边界，再审查构建开关。后续优化单独提交，并在对应
Issue 中记录宿主环境、提交号、完整命令、预期结果和实际日志。

从仓库根目录执行以下命令。构建脚本会重建指定目录，已有构建可直接用
`ninja -C <目录>` 增量编译。

```bash
./latxbuild/build.sh -c aarch64 -j"$(nproc)"
meson test -C build-aarch64 --print-errorlogs
./latxbuild/build.sh -c def -d build-check-x86 -j"$(nproc)"
meson test -C build-check-x86 --print-errorlogs
```
