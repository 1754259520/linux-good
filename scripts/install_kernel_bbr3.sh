#!/usr/bin/env bash
# 该脚本用于安装支持 BBRv3 的新内核、启用拥塞控制，并应用 TCP/UDP 优化以提升吞吐量。
#
# 目标环境为基于 Debian/Ubuntu 的发行版，优先使用提供原生 BBRv3 的 XanMod 仓库。
# 为保证系统安全与稳定，请以 root 用户运行，且在生产环境执行前先在测试环境验证。
set -euo pipefail

log() {
  echo "[+] $*"
}

if [[ $(id -u) -ne 0 ]]; then
  echo "脚本必须在 root 权限下执行" >&2
  exit 1
fi

if ! command -v apt-get >/dev/null 2>&1; then
  echo "检测到系统不支持 apt-get，仅支持 Debian/Ubuntu 系列发行版。" >&2
  exit 1
fi

if [[ -r /etc/os-release ]]; then
  . /etc/os-release
  DIST_ID=${ID:-unknown}
else
  DIST_ID="unknown"
fi

SUPPORTED_IDS=(debian ubuntu pop neon linuxmint)
if [[ ! " ${SUPPORTED_IDS[*]} " =~ " ${DIST_ID} " ]]; then
  log "检测到发行版 ID 为 ${DIST_ID}，未在验证列表内。脚本将继续执行，但可能需要手动确认兼容性。"
fi

if command -v systemd-detect-virt >/dev/null 2>&1; then
  VIRT_TYPE=$(systemd-detect-virt)
  if [[ ${VIRT_TYPE} == "wsl" ]]; then
    log "检测到 Windows Subsystem for Linux 环境，部分内核安装与引导步骤可能受限，请确认已启用 WSL 内核更新能力。"
  elif [[ ${VIRT_TYPE} == "docker" || ${VIRT_TYPE} == "container" ]]; then
    log "检测到容器环境，可能无法安装或引导新内核，请仅在具备完整系统访问权限的场景下执行。"
  elif [[ ${VIRT_TYPE} == "kvm" || ${VIRT_TYPE} == "qemu" ]]; then
    log "检测到 KVM/QEMU 虚拟化环境，请确认宿主机允许自定义内核并具备所需的重启权限。"
  elif [[ ${VIRT_TYPE} == "microsoft" || ${VIRT_TYPE} == "hyperv" ]]; then
    log "检测到基于 Hyper-V 的虚拟化环境，若由云厂商托管，请在变更前确认可自定义引导程序。"
  elif [[ ${VIRT_TYPE} == "vmware" || ${VIRT_TYPE} == "parallels" || ${VIRT_TYPE} == "oracle" ]]; then
    log "检测到第三方虚拟化平台，建议在快照后执行以便出现问题时快速回滚。"
  fi
fi

if command -v mokutil >/dev/null 2>&1; then
  if mokutil --sb-state 2>/dev/null | grep -qi "SecureBoot enabled"; then
    log "检测到已启用 Secure Boot，若内核包未签名可能无法引导，请根据发行版流程处理密钥或暂时关闭 Secure Boot。"
  fi
fi

log "更新软件索引并安装依赖组件"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends ca-certificates curl gnupg apt-transport-https software-properties-common

KEYRING="/usr/share/keyrings/xanmod.gpg"
LIST_FILE="/etc/apt/sources.list.d/xanmod.list"

if [[ ! -f ${KEYRING} ]]; then
  log "写入 XanMod 仓库的 GPG 密钥"
  curl -fsSL https://dl.xanmod.org/gpg.key | gpg --dearmor >"${KEYRING}"
fi

if [[ ! -f ${LIST_FILE} ]]; then
  log "添加 XanMod 软件仓库"
  echo "deb [signed-by=${KEYRING}] http://deb.xanmod.org releases main" >"${LIST_FILE}"
fi

log "刷新包含 XanMod 仓库的软件索引"
apt-get update

ARCH=$(dpkg --print-architecture)
if [[ ${ARCH} == "amd64" ]]; then
  KERNEL_PKG="linux-xanmod-x64v3"
  HEADER_PKG="linux-xanmod-headers-x64v3"
else
  KERNEL_PKG="linux-xanmod"
  HEADER_PKG="linux-xanmod-headers"
fi

if ! apt-cache show "${KERNEL_PKG}" >/dev/null 2>&1; then
  echo "仓库中未找到 ${KERNEL_PKG} 内核包，请确认架构或仓库配置。" >&2
  exit 1
fi

HEADER_PKG_NAME="${HEADER_PKG}"
if ! apt-cache show "${HEADER_PKG}" >/dev/null 2>&1; then
  log "未找到 ${HEADER_PKG_NAME} 对应的头文件包，将在不安装头文件的情况下继续。"
  HEADER_PKG=""
fi

CURRENT_KERNEL=$(uname -r)
log "当前内核版本：${CURRENT_KERNEL}"

KERNEL_INSTALLED=false

if dpkg -s "${KERNEL_PKG}" >/dev/null 2>&1; then
  log "检测到 ${KERNEL_PKG} 已安装，如需重装可先卸载旧版本。"
else
  if [[ -n ${HEADER_PKG} ]]; then
    log "安装 ${KERNEL_PKG} 及其头文件包 ${HEADER_PKG}"
    apt-get install -y "${KERNEL_PKG}" "${HEADER_PKG}"
  else
    log "安装 ${KERNEL_PKG}"
    apt-get install -y "${KERNEL_PKG}"
  fi
  log "内核安装完成，请在合适的维护窗口重启系统以启用新内核。"
  KERNEL_INSTALLED=true
fi

if [[ ${KERNEL_INSTALLED} == true ]]; then
  if command -v update-grub >/dev/null 2>&1; then
    log "刷新 GRUB 启动项以识别新内核"
    if ! update-grub; then
      log "update-grub 执行失败，请手动确认引导配置。"
    fi
  elif command -v grub-mkconfig >/dev/null 2>&1; then
    GRUB_CFG="/boot/grub/grub.cfg"
    if [[ -d /boot/grub2 ]]; then
      GRUB_CFG="/boot/grub2/grub.cfg"
    fi
    log "使用 grub-mkconfig 重新生成 ${GRUB_CFG}"
    if ! grub-mkconfig -o "${GRUB_CFG}"; then
      log "grub-mkconfig 执行失败，请手动确认引导配置。"
    fi
  else
    log "未找到自动刷新引导项的工具，请手动确认新内核已写入引导配置。"
  fi
fi

log "写入 BBRv3 及 IO 优化的 sysctl 配置"
SYSCTL_FILE="/etc/sysctl.d/99-bbr3-tuning.conf"
cat <<'SYSCTL' >"${SYSCTL_FILE}"
# 启用 fq 队列规则与 BBRv3 拥塞控制算法
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr3

# 调整 TCP 接收与发送缓冲区大小
net.ipv4.tcp_rmem = 4096 1048576 6291456
net.ipv4.tcp_wmem = 4096 65536 6291456

# 调整 UDP 缓冲区上限
net.core.rmem_max = 12582912
net.core.wmem_max = 12582912
net.core.rmem_default = 1048576
net.core.wmem_default = 1048576
net.ipv4.udp_rmem_min = 4096
net.ipv4.udp_wmem_min = 4096

# 提升连接队列与孤儿套接字数量上限
net.core.somaxconn = 4096
net.ipv4.tcp_max_syn_backlog = 8192
net.ipv4.tcp_max_tw_buckets = 2000000

# 同时启用客户端与服务端的 TCP Fast Open
net.ipv4.tcp_fastopen = 3

# 降低 SYN 重试次数以加快失败转移
net.ipv4.tcp_synack_retries = 2
net.ipv4.tcp_syn_retries = 2

# 允许复用 TIME_WAIT 套接字并缩短 FIN 超时时间
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_fin_timeout = 15

# 启用 BPF JIT 以提升数据包处理性能
net.core.bpf_jit_enable = 1
SYSCTL

log "尝试加载 tcp_bbr 模块"
if ! modprobe tcp_bbr 2>/dev/null; then
  log "当前未能加载 tcp_bbr 模块，若尚未重启至新内核此现象属正常范围。"
fi

log "立即应用 sysctl 配置"
sysctl --system

log "所有配置步骤完成，如已安装新内核请重启系统以生效。"
