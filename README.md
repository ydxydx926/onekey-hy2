# Hysteria 2 交互式一键安装脚本（仅单端口）

基于官方核心的 Hysteria 2（hy2）交互式安装脚本，**仅使用单个端口**，不支持也不包含端口跳跃功能。

调用官方安装脚本 `https://get.hy2.sh/`，自动完成二进制安装、配置生成、证书处理、systemd 服务管理，并输出客户端连接信息。

## 特性

- 使用官方 Hysteria 2 核心（安全、更新及时）
- 交互式安装，提示输入端口、密码、证书类型等
- **严格单端口**，无端口跳跃、无 iptables/nftables 端口范围转发
- 支持两种证书方式：
  - 自签证书（无需域名，推荐大多数用户）
  - ACME / Let’s Encrypt（需要域名已正确解析）
- 自动生成配置文件并启动服务
- 安装完成后直接显示 URI 链接，方便导入客户端
- 提供完整管理菜单（启动 / 停止 / 重启 / 日志 / 卸载等）
- 支持 Debian / Ubuntu / Rocky Linux / CentOS Stream / Fedora 等主流 systemd 系统

## 一键安装

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/ydxydx926/onekey-hy2/main/install.sh)
