#!/bin/bash

red='\033[0;31m'
green='\033[0;32m'
yellow='\033[0;33m'
plain='\033[0m'

version="v1.1.4"

# 维护脚本自更新来源（本仓库，避免被上游脚本覆盖）
SHELL_URL="https://raw.githubusercontent.com/hankepeng/xrayr-automated-install-script/master/xrayr-manager.sh"

# 限速补丁（XRAY_BUF_SPLICE=disable）
SPLICE_DROPIN_DIR="/etc/systemd/system/XrayR.service.d"
SPLICE_DROPIN="${SPLICE_DROPIN_DIR}/splice.conf"
SPLICE_ENV_NAME="XRAY_BUF_SPLICE"
SPLICE_ENV_VAL="disable"

# check root
[[ $EUID -ne 0 ]] && echo -e "${red}错误: ${plain} 必须使用root用户运行此脚本！\n" && exit 1

# check os
if [[ -f /etc/redhat-release ]]; then
    release="centos"
elif cat /etc/issue | grep -Eqi "debian"; then
    release="debian"
elif cat /etc/issue | grep -Eqi "ubuntu"; then
    release="ubuntu"
elif cat /etc/issue | grep -Eqi "centos|red hat|redhat"; then
    release="centos"
elif cat /proc/version | grep -Eqi "debian"; then
    release="debian"
elif cat /proc/version | grep -Eqi "ubuntu"; then
    release="ubuntu"
elif cat /proc/version | grep -Eqi "centos|red hat|redhat"; then
    release="centos"
else
    echo -e "${red}未检测到系统版本，请联系脚本作者！${plain}\n" && exit 1
fi

os_version=""

# os version
if [[ -f /etc/os-release ]]; then
    os_version=$(awk -F'[= ."]' '/VERSION_ID/{print $3}' /etc/os-release)
fi
if [[ -z "$os_version" && -f /etc/lsb-release ]]; then
    os_version=$(awk -F'[= ."]+' '/DISTRIB_RELEASE/{print $2}' /etc/lsb-release)
fi

if [[ x"${release}" == x"centos" ]]; then
    if [[ ${os_version} -le 6 ]]; then
        echo -e "${red}请使用 CentOS 7 或更高版本的系统！${plain}\n" && exit 1
    fi
elif [[ x"${release}" == x"ubuntu" ]]; then
    if [[ ${os_version} -lt 16 ]]; then
        echo -e "${red}请使用 Ubuntu 16 或更高版本的系统！${plain}\n" && exit 1
    fi
elif [[ x"${release}" == x"debian" ]]; then
    if [[ ${os_version} -lt 8 ]]; then
        echo -e "${red}请使用 Debian 8 或更高版本的系统！${plain}\n" && exit 1
    fi
fi

confirm() {
    if [[ $# > 1 ]]; then
        echo && read -p "$1 [默认$2]: " temp
        if [[ x"${temp}" == x"" ]]; then
            temp=$2
        fi
    else
        read -p "$1 [y/n]: " temp
    fi
    if [[ x"${temp}" == x"y" || x"${temp}" == x"Y" ]]; then
        return 0
    else
        return 1
    fi
}

confirm_restart() {
    confirm "是否重启XrayR" "y"
    if [[ $? == 0 ]]; then
        restart
    else
        show_menu
    fi
}

before_show_menu() {
    echo && echo -n -e "${yellow}按回车返回主菜单: ${plain}" && read temp
    show_menu
}

install() {
    bash <(curl -Ls https://raw.githubusercontent.com/XrayR-project/XrayR-release/master/install.sh)
    if [[ $? == 0 ]]; then
        if [[ $# == 0 ]]; then
            start
        else
            start 0
        fi
    fi
}

update() {
    if [[ $# == 0 ]]; then
        echo && echo -n -e "输入指定版本(默认最新版): " && read version
    else
        version=$2
    fi
#    confirm "本功能会强制重装当前最新版，数据不会丢失，是否继续?" "n"
#    if [[ $? != 0 ]]; then
#        echo -e "${red}已取消${plain}"
#        if [[ $1 != 0 ]]; then
#            before_show_menu
#        fi
#        return 0
#    fi
    bash <(curl -Ls https://raw.githubusercontent.com/XrayR-project/XrayR-release/master/install.sh) $version
    if [[ $? == 0 ]]; then
        echo -e "${green}更新完成，已自动重启 XrayR，请使用 XrayR log 查看运行日志${plain}"
        exit
    fi

    if [[ $# == 0 ]]; then
        before_show_menu
    fi
}

config() {
    echo "XrayR在修改配置后会自动尝试重启"
    vi /etc/XrayR/config.yml
    sleep 2
    check_status
    case $? in
        0)
            echo -e "XrayR状态: ${green}已运行${plain}"
            ;;
        1)
            echo -e "检测到您未启动XrayR或XrayR自动重启失败，是否查看日志？[Y/n]" && echo
            read -e -p "(默认: y):" yn
            [[ -z ${yn} ]] && yn="y"
            if [[ ${yn} == [Yy] ]]; then
               show_log
            fi
            ;;
        2)
            echo -e "XrayR状态: ${red}未安装${plain}"
    esac
}

uninstall() {
    confirm "确定要卸载 XrayR 吗?" "n"
    if [[ $? != 0 ]]; then
        if [[ $# == 0 ]]; then
            show_menu
        fi
        return 0
    fi
    systemctl stop XrayR
    systemctl disable XrayR
    rm /etc/systemd/system/XrayR.service -f
    # 清理限速补丁 drop-in（若存在）
    rm -f "${SPLICE_DROPIN}" 2>/dev/null
    rmdir "${SPLICE_DROPIN_DIR}" 2>/dev/null || true
    systemctl daemon-reload
    systemctl reset-failed
    rm /etc/XrayR/ -rf
    rm /usr/local/XrayR/ -rf

    echo ""
    echo -e "卸载成功，如果你想删除此脚本，则退出脚本后运行 ${green}rm /usr/bin/XrayR -f${plain} 进行删除"
    echo ""

    if [[ $# == 0 ]]; then
        before_show_menu
    fi
}

start() {
    check_status
    if [[ $? == 0 ]]; then
        echo ""
        echo -e "${green}XrayR已运行，无需再次启动，如需重启请选择重启${plain}"
    else
        systemctl start XrayR
        sleep 2
        check_status
        if [[ $? == 0 ]]; then
            echo -e "${green}XrayR 启动成功，请使用 XrayR log 查看运行日志${plain}"
        else
            echo -e "${red}XrayR可能启动失败，请稍后使用 XrayR log 查看日志信息${plain}"
        fi
    fi

    if [[ $# == 0 ]]; then
        before_show_menu
    fi
}

stop() {
    systemctl stop XrayR
    sleep 2
    check_status
    if [[ $? == 1 ]]; then
        echo -e "${green}XrayR 停止成功${plain}"
    else
        echo -e "${red}XrayR停止失败，可能是因为停止时间超过了两秒，请稍后查看日志信息${plain}"
    fi

    if [[ $# == 0 ]]; then
        before_show_menu
    fi
}

restart() {
    systemctl restart XrayR
    sleep 2
    check_status
    if [[ $? == 0 ]]; then
        echo -e "${green}XrayR 重启成功，请使用 XrayR log 查看运行日志${plain}"
    else
        echo -e "${red}XrayR可能启动失败，请稍后使用 XrayR log 查看日志信息${plain}"
    fi
    if [[ $# == 0 ]]; then
        before_show_menu
    fi
}

status() {
    systemctl status XrayR --no-pager -l
    if [[ $# == 0 ]]; then
        before_show_menu
    fi
}

enable() {
    systemctl enable XrayR
    if [[ $? == 0 ]]; then
        echo -e "${green}XrayR 设置开机自启成功${plain}"
    else
        echo -e "${red}XrayR 设置开机自启失败${plain}"
    fi

    if [[ $# == 0 ]]; then
        before_show_menu
    fi
}

disable() {
    systemctl disable XrayR
    if [[ $? == 0 ]]; then
        echo -e "${green}XrayR 取消开机自启成功${plain}"
    else
        echo -e "${red}XrayR 取消开机自启失败${plain}"
    fi

    if [[ $# == 0 ]]; then
        before_show_menu
    fi
}

show_log() {
    journalctl -u XrayR.service -e --no-pager -f
    if [[ $# == 0 ]]; then
        before_show_menu
    fi
}

install_bbr() {
    bash <(curl -L -s https://raw.githubusercontent.com/chiakge/Linux-NetSpeed/master/tcp.sh)
    #if [[ $? == 0 ]]; then
    #    echo ""
    #    echo -e "${green}安装 bbr 成功，请重启服务器${plain}"
    #else
    #    echo ""
    #    echo -e "${red}下载 bbr 安装脚本失败，请检查本机能否连接 Github${plain}"
    #fi

    #before_show_menu
}

update_shell() {
    local tmp="/tmp/xrayr-manager.sh.new"
    local cur="/usr/bin/XrayR"
    local backup=""
    local rc=0

    rm -f "${tmp}"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --connect-timeout 15 --max-time 60 -o "${tmp}" "${SHELL_URL}" || rc=$?
    else
        wget -O "${tmp}" --no-check-certificate -T 30 "${SHELL_URL}" || rc=$?
    fi

    # 校验下载内容，避免把错误页 / 空文件写进 /usr/bin/XrayR
    if [[ ${rc} != 0 || ! -s "${tmp}" ]] || ! grep -q 'show_menu' "${tmp}" || ! grep -q '^#!/bin/bash' "${tmp}" || ! grep -q '^version="' "${tmp}"; then
        rm -f "${tmp}"
        echo ""
        echo -e "${red}下载脚本失败或内容校验不通过，请检查本机能否连接 Github${plain}"
        echo -e "${yellow}下载地址: ${SHELL_URL}${plain}"
        before_show_menu
        return 1
    fi

    local cur_ver remote_ver
    cur_ver="${version:-未知}"
    remote_ver=$(grep -m1 -E '^version="' "${tmp}" 2>/dev/null | cut -d'"' -f2)
    remote_ver="${remote_ver:-未知}"

    echo ""
    echo -e "  当前脚本版本: ${green}${cur_ver}${plain}"
    echo -e "  最新脚本版本: ${green}${remote_ver}${plain}"
    echo ""

    if [[ "${remote_ver}" == "${cur_ver}" ]]; then
        echo -e "${green}当前已是最新版本，无需升级${plain}"
        rm -f "${tmp}"
        before_show_menu
        return 0
    fi

    confirm "确认升级维护脚本 ${cur_ver} -> ${remote_ver} ?" "n"
    if [[ $? != 0 ]]; then
        rm -f "${tmp}"
        echo -e "${yellow}已取消升级${plain}"
        before_show_menu
        return 0
    fi

    if [[ -f "${cur}" ]]; then
        backup="/root/xrayr-manager-backup-$(date +%Y%m%d%H%M%S).sh"
        cp -a "${cur}" "${backup}"
    fi

    chmod +x "${tmp}"
    if ! mv -f "${tmp}" "${cur}"; then
        rm -f "${tmp}"
        echo ""
        echo -e "${red}写入 ${cur} 失败${plain}"
        if [[ -n "${backup}" && -f "${backup}" ]]; then
            cp -a "${backup}" "${cur}"
            echo -e "${yellow}已恢复原脚本: ${cur}${plain}"
        fi
        before_show_menu
        return 1
    fi

    echo -e "${green}升级脚本成功${plain}（来源: 本仓库 xrayr-manager.sh）"
    if [[ -n "${backup}" ]]; then
        echo -e "${yellow}旧脚本已备份到: ${backup}${plain}"
    fi
    echo -e "${green}请重新运行脚本${plain}" && exit 0
}

# 0: running, 1: not running, 2: not installed
check_status() {
    if [[ ! -f /etc/systemd/system/XrayR.service ]]; then
        return 2
    fi
    temp=$(systemctl status XrayR | grep Active | awk '{print $3}' | cut -d "(" -f2 | cut -d ")" -f1)
    if [[ x"${temp}" == x"running" ]]; then
        return 0
    else
        return 1
    fi
}

check_enabled() {
    temp=$(systemctl is-enabled XrayR)
    if [[ x"${temp}" == x"enabled" ]]; then
        return 0
    else
        return 1;
    fi
}

check_uninstall() {
    check_status
    if [[ $? != 2 ]]; then
        echo ""
        echo -e "${red}XrayR已安装，请不要重复安装${plain}"
        if [[ $# == 0 ]]; then
            before_show_menu
        fi
        return 1
    else
        return 0
    fi
}

check_install() {
    check_status
    if [[ $? == 2 ]]; then
        echo ""
        echo -e "${red}请先安装XrayR${plain}"
        if [[ $# == 0 ]]; then
            before_show_menu
        fi
        return 1
    else
        return 0
    fi
}

show_status() {
    check_status
    case $? in
        0)
            echo -e "XrayR状态: ${green}已运行${plain}"
            show_enable_status
            ;;
        1)
            echo -e "XrayR状态: ${yellow}未运行${plain}"
            show_enable_status
            ;;
        2)
            echo -e "XrayR状态: ${red}未安装${plain}"
    esac
}

show_enable_status() {
    check_enabled
    if [[ $? == 0 ]]; then
        echo -e "是否开机自启: ${green}是${plain}"
    else
        echo -e "是否开机自启: ${red}否${plain}"
    fi
}

get_xrayr_version() {
    if [[ -x /usr/local/XrayR/XrayR ]]; then
        /usr/local/XrayR/XrayR version 2>/dev/null | head -1 | awk '{print $2}'
    fi
}

show_XrayR_version() {
    echo -n "XrayR 版本："
    /usr/local/XrayR/XrayR version
    echo ""
    if [[ $# == 0 ]]; then
        before_show_menu
    fi
}

splice_binary_supported() {
    [[ -f /usr/local/XrayR/XrayR ]] && grep -a -q -m1 'xray\.buf\.splice' /usr/local/XrayR/XrayR
}

splice_patch_enabled() {
    [[ -f "${SPLICE_DROPIN}" ]] && grep -q "${SPLICE_ENV_NAME}=${SPLICE_ENV_VAL}" "${SPLICE_DROPIN}" 2>/dev/null
}

splice_runtime_active() {
    local pid
    pid=$(systemctl show XrayR -p MainPID --value 2>/dev/null)
    [[ -n "${pid}" && "${pid}" != "0" ]] || return 1
    [[ -r "/proc/${pid}/environ" ]] || return 1
    tr '\0' '\n' < "/proc/${pid}/environ" 2>/dev/null | grep -qx "${SPLICE_ENV_NAME}=${SPLICE_ENV_VAL}"
}

get_speedlimit_config() {
    local vals
    vals=$(grep -hE '^[[:space:]]*SpeedLimit:' /etc/XrayR/config.yml 2>/dev/null \
        | awk '{print $2}' | tr -d '"' | sort -un | tr '\n' ' ')
    vals="${vals% }"
    echo "${vals:-未配置}"
}

show_splice_intro() {
    echo -e "${green}================ 限速补丁说明 ================${plain}"
    echo -e "${yellow}【问题】${plain}"
    echo "  XrayR 0.9.4（xray-core 1.8.20）在 VLESS + xtls-rprx-vision + REALITY 节点上，"
    echo "  HTTPS 流量会走内核 splice 直通（DirectCopy），绕过 XrayR 的限速器与流量统计："
    echo "  - SpeedLimit / AutoSpeedLimit 限速不生效（测速可远超设置值）"
    echo "  - 下载流量漏计（面板 / 订阅账号流量统计偏少）"
    echo ""
    echo -e "${yellow}【补丁作用】${plain}"
    echo -e "  通过 systemd drop-in 设置环境变量 ${green}${SPLICE_ENV_NAME}=${SPLICE_ENV_VAL}${plain}，"
    echo "  关闭 freedom 出站的 splice 直通，让数据重新经过限速器与流量统计链路："
    echo "  - 按账号限速恢复生效（上下行共用一个令牌桶）"
    echo "  - 流量统计恢复完整（下载不再漏计）"
    echo "  - 不改协议 / 端口 / UUID / flow，Vision / REALITY 伪装保留"
    echo "  - 三端客户端（v2rayNG / Clash / v2rayN 等）无需升级、无需重新订阅"
    echo ""
    echo -e "${yellow}【代价与注意】${plain}"
    echo "  - 下载从内核零拷贝改为用户态拷贝，CPU 略增（限速场景下可忽略）"
    echo "  - 开启 / 卸载需要重启 XrayR，在线用户会断线 1~2 秒"
    echo "  - 短时测速（约 10 秒）因令牌桶首秒突发可能略高于 SpeedLimit 设置值，属正常现象"
    echo "  - 卸载补丁：删除 drop-in 并重启 XrayR 即可完全恢复"
    echo -e "${green}===============================================${plain}"
}

show_splice_status() {
    echo -e "${green}【当前状态】${plain}"
    if splice_patch_enabled; then
        echo -e "  补丁文件: ${green}已写入${plain} (${SPLICE_DROPIN})"
    else
        echo -e "  补丁文件: ${yellow}未写入${plain}"
    fi
    if splice_runtime_active; then
        echo -e "  运行进程: ${green}已生效${plain} (${SPLICE_ENV_NAME}=${SPLICE_ENV_VAL})"
    elif splice_patch_enabled; then
        echo -e "  运行进程: ${yellow}未生效（需重启 XrayR）${plain}"
    else
        echo -e "  运行进程: ${yellow}未启用${plain}"
    fi
    check_status
    case $? in
        0)
            echo -e "  XrayR 服务: ${green}运行中${plain}"
            ;;
        1)
            echo -e "  XrayR 服务: ${yellow}未运行${plain}"
            ;;
        2)
            echo -e "  XrayR 服务: ${red}未安装${plain}"
            ;;
    esac
    if splice_binary_supported; then
        echo -e "  二进制支持: ${green}支持 xray.buf.splice${plain}"
    else
        echo -e "  二进制支持: ${red}未检测到 xray.buf.splice（补丁可能不适用）${plain}"
    fi
    echo -e "  配置 SpeedLimit: $(get_speedlimit_config) Mbps"
}

enable_splice_patch() {
    check_install 0 || return 1

    if ! splice_binary_supported; then
        echo -e "${red}当前 /usr/local/XrayR/XrayR 不支持 xray.buf.splice 开关，无法使用此补丁${plain}"
        echo -e "${yellow}请确认使用的是 XrayR 0.9.4（xray-core 1.8.20）运行包${plain}"
        return 1
    fi

    if splice_patch_enabled && splice_runtime_active; then
        echo -e "${green}限速补丁已处于启用状态，无需重复操作${plain}"
        return 0
    fi

    local backup=""
    if [[ -f "${SPLICE_DROPIN}" ]]; then
        backup="/root/xrayr-splice-backup-$(date +%Y%m%d%H%M%S)"
        mkdir -p "${backup}" && cp -a "${SPLICE_DROPIN}" "${backup}/splice.conf"
        echo -e "${yellow}已备份原 drop-in 到 ${backup}/${plain}"
    fi

    mkdir -p "${SPLICE_DROPIN_DIR}"
    cat > "${SPLICE_DROPIN}" <<EOF
[Service]
Environment="${SPLICE_ENV_NAME}=${SPLICE_ENV_VAL}"
EOF
    if [[ $? != 0 || ! -f "${SPLICE_DROPIN}" ]]; then
        echo -e "${red}写入补丁文件失败，请检查 ${SPLICE_DROPIN_DIR} 权限${plain}"
        return 1
    fi
    systemctl daemon-reload

    if check_status; then
        echo -e "${yellow}正在重启 XrayR 使补丁生效...${plain}"
        systemctl restart XrayR
        sleep 3
        if ! check_status || ! splice_runtime_active; then
            echo -e "${red}补丁启用后校验失败，正在自动回滚...${plain}"
            if [[ -n "${backup}" && -f "${backup}/splice.conf" ]]; then
                mv -f "${backup}/splice.conf" "${SPLICE_DROPIN}"
            else
                rm -f "${SPLICE_DROPIN}"
                rmdir "${SPLICE_DROPIN_DIR}" 2>/dev/null || true
            fi
            systemctl daemon-reload
            systemctl restart XrayR
            sleep 2
            if check_status; then
                echo -e "${yellow}已回滚，XrayR 已恢复正常运行${plain}"
            else
                echo -e "${red}回滚后 XrayR 仍未正常运行，请执行 XrayR log 查看日志${plain}"
            fi
            return 1
        fi
        echo -e "${green}限速补丁已启用并生效${plain}"
        echo -e "${yellow}提示: Speedtest 下载应被限制在 SpeedLimit 附近；短测略高属令牌桶首秒突发，正常${plain}"
    else
        echo -e "${green}限速补丁已写入${plain}"
        echo -e "${yellow}XrayR 当前未运行，补丁将在下次启动时生效${plain}"
    fi
    return 0
}

disable_splice_patch() {
    check_install 0 || return 1

    if [[ ! -f "${SPLICE_DROPIN}" ]] && ! splice_runtime_active; then
        echo -e "${yellow}限速补丁未启用，无需卸载${plain}"
        return 0
    fi

    confirm "确定要卸载限速补丁吗?（会删除 drop-in 并重启 XrayR）" "n"
    if [[ $? != 0 ]]; then
        echo -e "${yellow}已取消${plain}"
        return 0
    fi

    rm -f "${SPLICE_DROPIN}"
    rmdir "${SPLICE_DROPIN_DIR}" 2>/dev/null || true
    systemctl daemon-reload

    if check_status; then
        echo -e "${yellow}正在重启 XrayR 使卸载生效...${plain}"
        systemctl restart XrayR
        sleep 3
        if ! check_status; then
            echo -e "${red}XrayR 重启失败，请执行 XrayR log 查看日志${plain}"
            return 1
        fi
        if splice_runtime_active; then
            echo -e "${yellow}补丁文件已删除，但进程环境变量仍存在（可能被其他 drop-in 设置），请检查 ${SPLICE_DROPIN_DIR}${plain}"
            return 1
        fi
        echo -e "${green}限速补丁已卸载并生效，XrayR 已重启${plain}"
    else
        echo -e "${green}限速补丁已删除，XrayR 当前未运行，下次启动即恢复原状${plain}"
    fi
    return 0
}

speedlimit_menu() {
    while true; do
        echo ""
        show_splice_intro
        echo ""
        show_splice_status
        echo ""
        echo -e "  ${green}1.${plain} 开启限速补丁"
        echo -e "  ${green}2.${plain} 卸载限速补丁"
        echo -e "  ${green}0.${plain} 返回主菜单"
        echo
        read -p "请输入选择 [0-2]: " sub
        case "${sub}" in
            1) enable_splice_patch ;;
            2) disable_splice_patch ;;
            0) show_menu; return ;;
            *) echo -e "${red}请输入正确的数字 [0-2]${plain}" ;;
        esac
        echo && echo -n -e "${yellow}按回车继续: ${plain}" && read temp
    done
}

show_usage() {
    echo "XrayR 管理脚本使用方法: "
    echo "------------------------------------------"
    echo "XrayR              - 显示管理菜单 (功能更多)"
    echo "XrayR start        - 启动 XrayR"
    echo "XrayR stop         - 停止 XrayR"
    echo "XrayR restart      - 重启 XrayR"
    echo "XrayR status       - 查看 XrayR 状态"
    echo "XrayR enable       - 设置 XrayR 开机自启"
    echo "XrayR disable      - 取消 XrayR 开机自启"
    echo "XrayR log          - 查看 XrayR 日志"
    echo "XrayR update       - 更新 XrayR"
    echo "XrayR update x.x.x - 更新 XrayR 指定版本"
    echo "XrayR install      - 安装 XrayR"
    echo "XrayR uninstall    - 卸载 XrayR"
    echo "XrayR version      - 查看 XrayR 版本"
    echo "XrayR speedlimit   - 限速补丁菜单（开启/卸载 Vision 限速修复）"
    echo "XrayR speedlimit-on     - 开启限速补丁"
    echo "XrayR speedlimit-off    - 卸载限速补丁"
    echo "XrayR speedlimit-status - 查看限速补丁状态"
    echo "------------------------------------------"
}

show_menu() {
    local xrayr_ver ver ver_w pad
    xrayr_ver=$(get_xrayr_version)
    ver="${xrayr_ver:-未安装}"
    if [[ "${ver}" == "未安装" ]]; then ver_w=6; else ver_w=${#ver}; fi
    pad=$((44 - 19 - ver_w))
    echo ""
    echo -e "  ${green}╭────────────────────────────────────────────╮${plain}"
    printf "  ${green}│${plain}  XrayR 管理脚本 · ${green}%s${plain}%*s${green}│${plain}\n" "${ver}" "${pad}" ""
    echo -e "  ${green}│${plain}  不适用于 Docker 容器                      ${green}│${plain}"
    echo -e "  ${green}│${plain}  https://github.com/hankepeng/XrayR        ${green}│${plain}"
    echo -e "  ${green}╰────────────────────────────────────────────╯${plain}"
    echo -e "
  ${green}0.${plain} 修改配置
————————————————
  ${green}1.${plain} 安装 XrayR
  ${green}2.${plain} 更新 XrayR
  ${green}3.${plain} 卸载 XrayR
————————————————
  ${green}4.${plain} 启动 XrayR
  ${green}5.${plain} 停止 XrayR
  ${green}6.${plain} 重启 XrayR
  ${green}7.${plain} 查看 XrayR 状态
  ${green}8.${plain} 查看 XrayR 日志
————————————————
  ${green}9.${plain} 设置 XrayR 开机自启
 ${green}10.${plain} 取消 XrayR 开机自启
————————————————
 ${green}11.${plain} 一键安装 bbr (最新内核)
 ${green}12.${plain} 升级维护脚本
 ${green}13.${plain} 限速补丁
 "
 #后续更新可加入上方字符串中
    show_status
    echo && read -p "请输入选择 [0-13]: " num

    case "${num}" in
        0) config
        ;;
        1) check_uninstall && install
        ;;
        2) check_install && update
        ;;
        3) check_install && uninstall
        ;;
        4) check_install && start
        ;;
        5) check_install && stop
        ;;
        6) check_install && restart
        ;;
        7) check_install && status
        ;;
        8) check_install && show_log
        ;;
        9) check_install && enable
        ;;
        10) check_install && disable
        ;;
        11) install_bbr
        ;;
        12) update_shell
        ;;
        13) check_install && speedlimit_menu
        ;;
        *) echo -e "${red}请输入正确的数字 [0-13]${plain}"
        ;;
    esac
}


if [[ $# > 0 ]]; then
    case $1 in
        "start") check_install 0 && start 0
        ;;
        "stop") check_install 0 && stop 0
        ;;
        "restart") check_install 0 && restart 0
        ;;
        "status") check_install 0 && status 0
        ;;
        "enable") check_install 0 && enable 0
        ;;
        "disable") check_install 0 && disable 0
        ;;
        "log") check_install 0 && show_log 0
        ;;
        "update") check_install 0 && update 0 $2
        ;;
        "config") config $*
        ;;
        "install") check_uninstall 0 && install 0
        ;;
        "uninstall") check_install 0 && uninstall 0
        ;;
        "version") check_install 0 && show_XrayR_version 0
        ;;
        "update_shell") update_shell
        ;;
        "speedlimit") check_install 0 && speedlimit_menu
        ;;
        "speedlimit-on") check_install 0 && enable_splice_patch
        ;;
        "speedlimit-off") check_install 0 && disable_splice_patch
        ;;
        "speedlimit-status") check_install 0 && show_splice_status
        ;;
        *) show_usage
    esac
else
    show_menu
fi
