#!/bin/bash
# =============================================================
# tcpfit 限速管理工具（菜单版）
# 功能：1. 修改默认限速值并永久生效  2. 从备份恢复原脚本
# =============================================================

set -e

# ---------- 基础检查 ----------
if [[ $EUID -ne 0 ]]; then
    echo -e "\033[31m[错误]\033[0m 请使用 root 权限运行此脚本"
    exit 1
fi

TARGET_SCRIPT="/usr/local/sbin/tcpfit-qdisc.sh"
if [[ ! -f "$TARGET_SCRIPT" ]]; then
    echo -e "\033[31m[错误]\033[0m 未找到目标脚本: $TARGET_SCRIPT"
    exit 1
fi

# ---------- 通用：获取出口网卡 ----------
get_net_if() {
    local iface
    iface=$(ip -o -4 route show default 2>/dev/null | head -1 | awk '{for(i=1;i<NF;i++) if($i=="dev"){print $(i+1); exit}}')
    [[ -z "$iface" ]] && iface="eno1"
    echo "$iface"
}

# ---------- 通用：验证当前限速规则 ----------
verify_rate() {
    local net_if
    net_if=$(get_net_if)
    echo ""
    echo -e "==================== 生效验证 ===================="
    echo -e "网卡: \033[32m$net_if\033[0m"
    echo ""
    echo -e "HTB 分类限速："
    tc class show dev "$net_if" | grep -E "rate.*ceil"
    echo ""
    echo -e "FQ 队列限速："
    tc qdisc show dev "$net_if" | grep "maxrate"
    echo -e "=================================================="
}

# ---------- 功能1：设置新限速值 ----------
set_new_rate() {
    local new_rate
    read -rp "请输入新的限速值（单位：Mbit，仅填数字，例如 100）: " new_rate

    if [[ ! "$new_rate" =~ ^[0-9]+$ ]] || [[ "$new_rate" -le 0 ]]; then
        echo -e "\033[31m[错误]\033[0m 输入无效，请输入大于 0 的整数"
        return 1
    fi

    # 自动备份
    local backup_file="${TARGET_SCRIPT}.bak.$(date +%Y%m%d_%H%M%S)"
    cp -p "$TARGET_SCRIPT" "$backup_file"
    echo -e "\033[32m[信息]\033[0m 已自动备份原脚本到: $backup_file"

    # 修改默认值
    sed -i "s/^RATE=\${1:-[0-9]\+}/RATE=\${1:-${new_rate}}/" "$TARGET_SCRIPT"

    if grep -q "^RATE=\${1:-${new_rate}}$" "$TARGET_SCRIPT"; then
        echo -e "\033[32m[信息]\033[0m 脚本默认限速已修改为: ${new_rate} Mbit"
    else
        echo -e "\033[31m[错误]\033[0m 修改失败，正在自动恢复..."
        cp -p "$backup_file" "$TARGET_SCRIPT"
        return 1
    fi

    # 立即应用
    echo -e "\033[32m[信息]\033[0m 正在应用新限速规则..."
    if bash "$TARGET_SCRIPT" "$new_rate"; then
        echo -e "\033[32m[信息]\033[0m 规则应用成功！"
    else
        echo -e "\033[31m[错误]\033[0m 规则应用失败，请检查网卡状态"
        return 1
    fi

    verify_rate
    echo -e "\033[32m✅ 限速设置完成，已永久生效（重启后保持）\033[0m"
    echo -e "\033[33m提示：\033[0m 后续重新运行 tcpfit 一键调优会覆盖此手动修改的值"
}

# ---------- 功能2：从备份恢复 ----------
restore_backup() {
    # 列出所有备份文件（按时间倒序，最新的在前）
    local backups=()
    while IFS= read -r file; do
        [[ -n "$file" ]] && backups+=("$file")
    done < <(ls -t "${TARGET_SCRIPT}".bak.* 2>/dev/null)

    if [[ ${#backups[@]} -eq 0 ]]; then
        echo -e "\033[31m[错误]\033[0m 未找到任何备份文件"
        return 1
    fi

    echo ""
    echo -e "==================== 备份列表 ===================="
    local i=0
    for file in "${backups[@]}"; do
        echo -e "  \033[32m$i)\033[0m $file"
        i=$((i + 1))
    done
    echo -e "=================================================="

    local idx
    read -rp "请输入要恢复的备份编号 (0-$((i - 1))): " idx

    if [[ ! "$idx" =~ ^[0-9]+$ ]] || [[ "$idx" -lt 0 ]] || [[ "$idx" -ge ${#backups[@]} ]]; then
        echo -e "\033[31m[错误]\033[0m 无效的编号"
        return 1
    fi

    local selected_backup="${backups[$idx]}"
    cp -p "$selected_backup" "$TARGET_SCRIPT"
    echo -e "\033[32m[信息]\033[0m 已从备份恢复: $selected_backup"

    # 应用恢复后的规则
    echo -e "\033[32m[信息]\033[0m 正在应用恢复后的限速规则..."
    bash "$TARGET_SCRIPT"

    verify_rate
    echo -e "\033[32m✅ 备份恢复完成，规则已重新应用\033[0m"
}

# ---------- 主菜单 ----------
clear
echo -e "==================== tcpfit 限速管理 ===================="
echo -e "  \033[32m1.\033[0m 设置新的限速值（永久生效并立即应用）"
echo -e "  \033[32m2.\033[0m 从备份恢复原脚本"
echo -e "========================================================"
read -rp "请输入选项 [1-2]: " main_choice

case "$main_choice" in
    1)
        set_new_rate
        ;;
    2)
        restore_backup
        ;;
    *)
        echo -e "\033[31m[错误]\033[0m 无效选项，请输入 1 或 2"
        exit 1
        ;;
esac
