# XanMod 内核与 BBRv3 自动化部署指南

本文档介绍 `scripts/install_kernel_bbr3.sh` 的功能、兼容性注意事项以及使用步骤。

## 功能概述
- 自动添加并验证 XanMod 软件仓库，安装支持 BBRv3 的内核及可选的头文件包。
- 应用 BBRv3、TCP/UDP 缓冲区优化、连接队列调整、TCP Fast Open 等网络性能调优。
- 尝试即时加载 `tcp_bbr` 模块并通过 `sysctl --system` 生效调优参数。

## 兼容性说明
- **官方验证发行版**：Debian、Ubuntu、Pop!_OS、KDE neon、Linux Mint。其他基于 Debian/Ubuntu 的发行版可能同样可用，但脚本会提示进行手动确认。
- **架构支持**：自动识别 `amd64` 优先使用 `linux-xanmod-x64v3`，其他架构回退到 `linux-xanmod` 系列。请确认 XanMod 仓库确实提供对应架构的内核包。
- **虚拟化环境**：检测到 WSL、Docker/容器、KVM/QEMU、Hyper-V、VMware/Parallels/Oracle 等虚拟化平台时会给出差异化提示。此类环境常见限制包括无法直接安装/引导自定义内核或受宿主机管理，建议在拥有快照与重启权限的情况下执行。
- **权限要求**：必须以 `root` 运行，脚本执行过程中会修改系统级配置并安装软件包。
- **网络需求**：需要访问 `deb.xanmod.org` 与其 GPG 公钥。若处于离线或代理网络，请预先配置好网络访问。
- **Secure Boot**：若系统启用了 Secure Boot 且内核包未签名，可能无法正常启动。脚本会在检测到 `mokutil` 时提醒，请根据发行版流程处理签名或暂时关闭 Secure Boot。

## 使用方法
1. **审阅脚本**：在生产环境执行前，请先阅读脚本逻辑并在测试环境验证。
2. **运行脚本**：
   ```bash
   sudo bash scripts/install_kernel_bbr3.sh
   ```
3. **重启系统**：若脚本安装了新内核，请在维护窗口执行重启，以便新内核与 BBRv3 设置生效。
4. **引导刷新**：当脚本安装了新内核且检测到 `update-grub` 或 `grub-mkconfig` 时，会尝试刷新 GRUB 配置；若工具缺失，请手动确认引导项。
5. **验证状态**：
   ```bash
   uname -r
   sysctl net.ipv4.tcp_congestion_control
   ```
   若输出分别显示 XanMod 内核版本以及 `bbr3`，则配置成功。

## 故障排查
- **仓库不可达**：检查网络连通性或临时禁用网络过滤策略。
- **缺少内核包**：可能是所用架构/发行版尚未提供对应包，可在 XanMod 官方文档中确认版本或考虑回退至标准内核。
- **无法加载 `tcp_bbr`**：若尚未重启至新内核，此现象属正常；重启后再次执行 `modprobe tcp_bbr` 检查。
- **调优参数无效**：确认 `/etc/sysctl.d/99-bbr3-tuning.conf` 是否存在并重新执行 `sudo sysctl --system`。

## 安全建议
- 调整网络参数可能影响现有业务流量，请与运维或网络团队协同操作。
- 建议在变更前创建快照或备份，以便快速回滚。

