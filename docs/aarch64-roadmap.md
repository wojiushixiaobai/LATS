# AArch64 系统级翻译路线图

目标是在 LoongArch64 Linux 上运行 AArch64 客户机。先建立可复现的
TCG 执行基线，再逐步验证 LATA 翻译结果。构建方法见
[编译和运行](build-and-run.md#aarch64-最小系统模式)。

## 当前范围

`aarch64` 分支从 LATS `d92d6e67` 开始，通用执行路径参考
[QEMU 8.1.5](https://github.com/qemu/qemu/tree/v8.1.5)。
使用 ARM 前端、LoongArch TCG 后端和 SoftMMU。已验证 Debian arm64
安装镜像的 initramfs 用户态启动。LATA 原生翻译和 Android 兼容性尚未验证。

- `configure` 只在单独配置 `aarch64-softmmu` 时启用
  `CONFIG_LATS_AARCH64`。代码缓存和 TCG 上下文由整个构建目录共享，
  因此 x86 和 AArch64 使用独立目录。
- `tcg/` 和 `accel/tcg/` 使用通用翻译块、代码缓存与 vCPU 执行循环。
  AArch64 保留 16 个 MMU 模式和 victim TLB，跳过 x86 PCID、HAMT、
  LATX 信号处理及专用链接脚本。
- Meson 测试在 `virt` 上执行裸机程序，检查半主机输出及退出码。
  安装 Clang 和 LLD 后，另在单线程和多线程 TCG 下检查跨页读写、循环和独占访存。
  双核配置下运行启动核代码不能证明两个核都已上线。

## 里程碑与验收

| 阶段 | 交付与验收 | 跟踪 |
| --- | --- | --- |
| 1. 固化内存回归 | 保存可审查的客户机源码与生成方法。在单线程和多线程 TCG 下检查跨页访存、循环、LDXR/STXR。错误和超时必须令测试失败。 | [Issue #6](https://github.com/wojiushixiaobai/LATS/issues/6) |
| 2. 启动 Linux | 固定内核、initramfs、校验值与命令行。串口到达用户态后核对在线 CPU 数、时钟与内存，完成关机。保留单核和双核日志。 | [Issue #7](https://github.com/wojiushixiaobai/LATS/issues/7) |
| 3. 试接 LATA | 增加可选整数基本块翻译，验证状态同步和整块回退。同一输入分别运行纯 TCG 和候选后端，比较可见状态。 | [Issue #8](https://github.com/wojiushixiaobai/LATS/issues/8) |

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

1. 首批仅接受无访存、无特权操作且可完整翻译的整数块。识别到未支持的
   指令时，在执行任何客户机指令前把整块交回 TCG，避免重复产生副作用。
2. 以 ARM CPU 状态为准，明确块入口、正常退出、中断和异常时的 PC、
   通用寄存器及 NZCV。比较首个分歧点，记录起始状态和指令序列。
3. 沿用现有 TB 生命周期和失效机制。扩展访存前验证页表权限、跨页异常、
   MMIO、原子操作与自修改代码。保留纯 TCG 配置作为回归对照。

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
