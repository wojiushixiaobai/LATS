# AArch64 系统级翻译路线图

目标是在 LoongArch64 Linux 上运行 AArch64 客户机。先建立可复现的
TCG 执行基线，再逐步验证 LATA 翻译结果。构建方法见
[编译和运行](build-and-run.md#aarch64-最小系统模式)。

## 当前范围

`aarch64` 分支从 LATS `d92d6e67` 开始，通用执行路径参考
[QEMU 8.1.5](https://github.com/qemu/qemu/tree/v8.1.5)。
使用 ARM 前端、LoongArch TCG 后端和 SoftMMU。LATA 原生翻译、Linux
启动和 Android 兼容性均未完成验证。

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
