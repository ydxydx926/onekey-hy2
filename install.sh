#!/bin/bash
# Hysteria 2 官方核心 + 交互式一键安装脚本
# 仅支持单端口，无端口跳跃
# 基于官方安装脚本：https://get.hy2.sh/
# 适用于 Debian/Ubuntu/Rocky/CentOS Stream/Fedora 等 systemd 系统

set -euo pipefail

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# 全局变量
CONFIG_FILE="/etc/hysteria/config.yaml"
SERVICE_NAME="hysteria-server.service"
HY2_PORT=""
HY2_PASSWORD=""
CERT_TYPE=""
DOMAIN=""
EMAIL=""
MASQUERADE_URL="https://www.bing.com"
SERVER_IP=""

# 打印带颜色的信息
info()    { echo -e "${BLUE}[信息]${NC} $1"; }
success() { echo -e "${GREEN}[成功]${NC} $1"; }
warn()    { echo -e "${YELLOW}[警告]${NC} $1"; }
error()   { echo -e "${RED}[错误]${NC} $1"; exit 1; }

# 检查 root
check_root() {
    if [[ $EUID -ne 0 ]]; then
        error "请使用 root 用户运行此脚本（sudo -i 后再执行）"
    fi
}

# 检查系统
check_system() {
    if ! command -v systemctl >/dev/null 2>&1; then
        error "当前系统不支持 systemd，无法继续"
    fi
    if ! command -v curl >/dev/null 2>&1; then
        info "正在安装 curl..."
        if command -v apt >/dev/null 2>&1; then
            apt update -y && apt install -y curl
        elif command -v dnf >/dev/null 2>&1; then
            dnf install -y curl
        elif command -v yum >/dev/null 2>&1; then
            yum install -y curl
        else
            error "请先手动安装 curl"
        fi
    fi
}

# 获取服务器公网 IP
get_server_ip() {
    SERVER_IP=$(curl -s4 --max-time 5 https://api.ipify.org 2>/dev/null || \
                curl -s4 --max-time 5 https://ifconfig.me 2>/dev/null || \
                curl -s4 --max-time 5 https://ipinfo.io/ip 2>/dev/null || echo "")
    if [[ -z "$SERVER_IP" ]]; then
        SERVER_IP=$(curl -s6 --max-time 5 https://api64.ipify.org 2>/dev/null || echo "你的服务器IP")
    fi
}

# 生成随机密码
generate_password() {
    openssl rand -base64 18 | tr -d '/+=' | head -c 16
}

# 检查端口是否被占用
check_port() {
    local port=$1
    if ss -ulnp | grep -q ":$port "; then
        return 1
    fi
    return 0
}

# 安装官方 Hysteria2
install_official() {
    info "正在使用官方脚本安装/更新 Hysteria2..."
    bash <(curl -fsSL https://get.hy2.sh/) || error "官方安装脚本执行失败"
    success "Hysteria2 核心安装完成"
}

# 生成自签证书
generate_self_signed_cert() {
    local cn=${1:-bing.com}
    mkdir -p /etc/hysteria
    openssl req -x509 -nodes -newkey ec:<(openssl ecparam -name prime256v1) \
        -keyout /etc/hysteria/server.key \
        -out /etc/hysteria/server.crt \
        -subj "/CN=$cn" -days 36500 2>/dev/null
    chmod 600 /etc/hysteria/server.key
    chmod 644 /etc/hysteria/server.crt
    # 兼容官方可能创建的 hysteria 用户
    if id hysteria &>/dev/null; then
        chown hysteria:hysteria /etc/hysteria/server.key /etc/hysteria/server.crt 2>/dev/null || true
    fi
    success "自签证书已生成（CN=$cn）"
}

# 生成配置文件
generate_config() {
    mkdir -p /etc/hysteria

    if [[ "$CERT_TYPE" == "1" ]]; then
        # 自签
        cat > "$CONFIG_FILE" << EOF
listen: :${HY2_PORT}

tls:
  cert: /etc/hysteria/server.crt
  key: /etc/hysteria/server.key

auth:
  type: password
  password: ${HY2_PASSWORD}

masquerade:
  type: proxy
  proxy:
    url: ${MASQUERADE_URL}
    rewriteHost: true
EOF
    else
        # ACME
        cat > "$CONFIG_FILE" << EOF
listen: :${HY2_PORT}

acme:
  domains:
    - ${DOMAIN}
  email: ${EMAIL}

auth:
  type: password
  password: ${HY2_PASSWORD}

masquerade:
  type: proxy
  proxy:
    url: ${MASQUERADE_URL}
    rewriteHost: true
EOF
    fi

    chmod 644 "$CONFIG_FILE"
    success "配置文件已生成：$CONFIG_FILE"
}

# 启动服务
start_service() {
    systemctl daemon-reload
    systemctl enable --now "$SERVICE_NAME"
    sleep 2
    if systemctl is-active --quiet "$SERVICE_NAME"; then
        success "Hysteria2 服务已成功启动并设置开机自启"
    else
        warn "服务启动可能失败，请查看日志：journalctl -u $SERVICE_NAME -e --no-pager"
        systemctl status "$SERVICE_NAME" --no-pager || true
    fi
}

# 显示客户端信息
show_client_info() {
    get_server_ip
    local sni_or_insecure=""
    local server_addr=""

    if [[ "$CERT_TYPE" == "1" ]]; then
        server_addr="${SERVER_IP}"
        sni_or_insecure="insecure=1"
        # 自签时也可以用域名，但默认用IP更直观
    else
        server_addr="${DOMAIN}"
        sni_or_insecure="sni=${DOMAIN}&insecure=0"
    fi

    echo
    echo -e "${CYAN}==================== 客户端连接信息 ====================${NC}"
    echo -e "服务器地址 : ${GREEN}${server_addr}${NC}"
    echo -e "端口       : ${GREEN}${HY2_PORT}${NC}"
    echo -e "密码       : ${GREEN}${HY2_PASSWORD}${NC}"
    echo -e "协议       : ${GREEN}hysteria2${NC}"
    echo
    echo -e "URI 链接（可直接导入支持的客户端）："
    echo -e "${YELLOW}hysteria2://${HY2_PASSWORD}@${server_addr}:${HY2_PORT}/?${sni_or_insecure}#Hysteria2${NC}"
    echo
    echo -e "配置文件位置 : ${CONFIG_FILE}"
    echo -e "查看日志命令 : journalctl -u ${SERVICE_NAME} -f"
    echo -e "${CYAN}=======================================================${NC}"
    echo
}

# 交互式获取参数
interactive_input() {
    echo
    info "开始交互式配置（直接回车使用默认值）"
    echo

    # 端口
    while true; do
        read -rp "请输入监听端口 [默认 8443]: " input_port
        HY2_PORT=${input_port:-8443}
        if [[ "$HY2_PORT" =~ ^[0-9]+$ ]] && (( HY2_PORT >= 1 && HY2_PORT <= 65535 )); then
            if check_port "$HY2_PORT"; then
                break
            else
                warn "端口 $HY2_PORT 已被占用，请换一个"
            fi
        else
            warn "请输入 1-65535 之间的数字"
        fi
    done

    # 密码
    local default_pass=$(generate_password)
    read -rp "请输入连接密码 [默认随机: $default_pass]: " input_pass
    HY2_PASSWORD=${input_pass:-$default_pass}

    # 证书类型
    echo
    echo "请选择证书类型："
    echo "  1) 自签证书（无需域名，推荐大多数用户）"
    echo "  2) ACME / Let's Encrypt（需要域名已解析到本服务器）"
    while true; do
        read -rp "请输入选项 [1/2，默认 1]: " cert_choice
        CERT_TYPE=${cert_choice:-1}
        if [[ "$CERT_TYPE" == "1" || "$CERT_TYPE" == "2" ]]; then
            break
        fi
        warn "请输入 1 或 2"
    done

    if [[ "$CERT_TYPE" == "2" ]]; then
        while true; do
            read -rp "请输入域名（例如 hy2.example.com）: " DOMAIN
            [[ -n "$DOMAIN" ]] && break
            warn "域名不能为空"
        done
        read -rp "请输入邮箱（用于申请证书）: " EMAIL
        EMAIL=${EMAIL:-admin@${DOMAIN}}
    else
        read -rp "自签证书 CN（伪装域名，默认 bing.com）: " cn_input
        local self_cn=${cn_input:-bing.com}
        generate_self_signed_cert "$self_cn"
    fi

    # 伪装网站
    read -rp "伪装网站 URL [默认 $MASQUERADE_URL]: " masq_input
    MASQUERADE_URL=${masq_input:-$MASQUERADE_URL}

    # 确认
    echo
    echo -e "${YELLOW}========== 请确认配置 ==========${NC}"
    echo "端口          : $HY2_PORT"
    echo "密码          : $HY2_PASSWORD"
    if [[ "$CERT_TYPE" == "1" ]]; then
        echo "证书类型      : 自签证书"
    else
        echo "证书类型      : ACME"
        echo "域名          : $DOMAIN"
        echo "邮箱          : $EMAIL"
    fi
    echo "伪装 URL      : $MASQUERADE_URL"
    echo -e "${YELLOW}===============================${NC}"
    read -rp "确认无误并开始安装？[Y/n]: " confirm
    if [[ "${confirm:-Y}" =~ ^[nN] ]]; then
        error "已取消安装"
    fi
}

# 主安装流程
install_hysteria() {
    check_root
    check_system
    interactive_input
    install_official
    generate_config
    start_service
    show_client_info
    success "安装完成！"
}

# 卸载
uninstall_hysteria() {
    check_root
    warn "即将卸载 Hysteria2 并删除配置文件"
    read -rp "确认卸载？[y/N]: " confirm
    if [[ "${confirm}" =~ ^[yY] ]]; then
        systemctl disable --now "$SERVICE_NAME" 2>/dev/null || true
        bash <(curl -fsSL https://get.hy2.sh/) --remove || true
        rm -rf /etc/hysteria
        success "卸载完成"
    else
        info "已取消"
    fi
}

# 显示菜单
show_menu() {
    clear
    echo -e "${CYAN}"
    echo "=========================================="
    echo "   Hysteria 2 交互式一键安装脚本"
    echo "   仅单端口 | 基于官方核心"
    echo "=========================================="
    echo -e "${NC}"
    echo "1. 安装 / 重新安装"
    echo "2. 启动服务"
    echo "3. 停止服务"
    echo "4. 重启服务"
    echo "5. 查看服务状态"
    echo "6. 查看实时日志"
    echo "7. 显示当前配置与客户端信息"
    echo "8. 卸载"
    echo "0. 退出"
    echo
    read -rp "请输入选项: " choice

    case $choice in
        1) install_hysteria ;;
        2) systemctl start "$SERVICE_NAME" && success "已启动" ;;
        3) systemctl stop "$SERVICE_NAME" && success "已停止" ;;
        4) systemctl restart "$SERVICE_NAME" && success "已重启" ;;
        5) systemctl status "$SERVICE_NAME" --no-pager ;;
        6) journalctl -u "$SERVICE_NAME" -f ;;
        7)
            if [[ -f "$CONFIG_FILE" ]]; then
                echo
                cat "$CONFIG_FILE"
                echo
                # 简单提取信息
                HY2_PORT=$(grep -E "^listen:" "$CONFIG_FILE" | grep -oE '[0-9]+' | head -1)
                HY2_PASSWORD=$(grep -A2 "auth:" "$CONFIG_FILE" | grep "password:" | awk '{print $2}')
                if grep -q "acme:" "$CONFIG_FILE"; then
                    CERT_TYPE=2
                    DOMAIN=$(grep -A5 "acme:" "$CONFIG_FILE" | grep -E "^\s+- " | head -1 | awk '{print $2}')
                else
                    CERT_TYPE=1
                fi
                show_client_info
            else
                warn "未找到配置文件，请先安装"
            fi
            ;;
        8) uninstall_hysteria ;;
        0) exit 0 ;;
        *) warn "无效选项" ;;
    esac
}

# 入口
main() {
    if [[ $# -gt 0 && "$1" == "install" ]]; then
        install_hysteria
    else
        while true; do
            show_menu
            echo
            read -rp "按回车键返回菜单..."
        done
    fi
}

main "$@"
