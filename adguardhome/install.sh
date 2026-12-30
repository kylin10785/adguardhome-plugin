#!/bin/sh
source /koolshare/scripts/base.sh
alias echo_date='echo 【$(TZ=UTC-8 date -R +%Y年%m月%d日\ %X)】:'
MODEL=
FW_TYPE_CODE=
FW_TYPE_NAME=
DIR=$(cd $(dirname $0); pwd)
module=${DIR##*/}

get_model(){
	local ODMPID=$(nvram get odmpid)
	local PRODUCTID=$(nvram get productid)
	if [ -n "${ODMPID}" ];then
		MODEL="${ODMPID}"
	else
		MODEL="${PRODUCTID}"
	fi
}

get_fw_type() {
	local KS_TAG=$(nvram get extendno|grep -Eo "kool.+")
	if [ -d "/koolshare" ];then
		if [ -n "${KS_TAG}" ];then
			FW_TYPE_CODE="2"
			FW_TYPE_NAME="${KS_TAG}官改固件"
		else
			FW_TYPE_CODE="4"
			FW_TYPE_NAME="koolshare梅林改版固件"
		fi
	else
		if [ "$(uname -o|grep Merlin)" ];then
			FW_TYPE_CODE="3"
			FW_TYPE_NAME="梅林原版固件"
		else
			FW_TYPE_CODE="1"
			FW_TYPE_NAME="华硕官方固件"
		fi
	fi
}

platform_test(){
	local LINUX_VER=$(uname -r|awk -F"." '{print $1$2}')
	if [ -d "/koolshare" -a -f "/usr/bin/skipd" -a "${LINUX_VER}" -ge "41" ];then
		echo_date 机型："${MODEL} ${FW_TYPE_NAME} 符合安装要求，开始安装插件！"
	else
		exit_install 1
	fi
	local AVAIL_KB=$(df /koolshare | tail -n1 | awk '{print $4}')
	if [ -n "${AVAIL_KB}" ]; then
		echo_date "安装空间检查：/koolshare 剩余约 $((AVAIL_KB / 1024)) MB"
		if [ "${AVAIL_KB}" -lt "12288" ]; then
			echo_date "剩余空间不足 12MB，无法安装 AdGuard Home 插件！请先清理空间后重试。"
			exit_install 1
		fi
		if [ "${AVAIL_KB}" -lt "30720" ]; then
			echo_date "提醒：剩余空间不足 30MB，规则与统计数据还会占用几 MB，建议清理空间后再长期使用。"
		fi
	fi
	chmod +x "${DIR}/bin/AdGuardHome" "${DIR}/bin/agh-probe" 2>/dev/null
	if ! "${DIR}/bin/AdGuardHome" --version >/dev/null 2>&1; then
		echo_date "核心程序无法在本机运行，可能下错了安装包（博通机型分 32 位/64 位两个包，请按机型重选；联发科机型请用 mtk 包）。"
		exit_install 1
	fi
}

set_skin(){
	local UI_TYPE=ASUSWRT
	local SC_SKIN=$(nvram get sc_skin)
	local ROG_FLAG=$(grep -o "680516" /www/form_style.css|head -n1)
	local TUF_FLAG=$(grep -o "D0982C" /www/form_style.css|head -n1)
	if [ -n "${ROG_FLAG}" ];then
		UI_TYPE="ROG"
	fi
	if [ -n "${TUF_FLAG}" ];then
		UI_TYPE="TUF"
	fi
	case "${MODEL}" in
		TX-*) UI_TYPE="TS" ;;
	esac
	case "${SC_SKIN}" in
		ROG|TUF|TS|TX)
			echo_date "保留现有${SC_SKIN}皮肤！"
			return
			;;
	esac
	if [ -z "${SC_SKIN}" -o "${SC_SKIN}" != "${UI_TYPE}" ];then
		echo_date "安装${UI_TYPE}皮肤！"
		nvram set sc_skin="${UI_TYPE}"
		nvram commit
	fi
}

exit_install(){
	local state=$1
	case $state in
		1)
			echo_date "本插件适用于【koolshare 梅林改/官改 mtk】固件平台！"
			echo_date "你的固件平台不能安装！！!"
			echo_date "退出安装！"
			# 只删解压根目录，绝不能用通配符误删 /tmp/adguardhome-data*、PID 文件等运行数据
			rm -rf "/tmp/${module}" >/dev/null 2>&1
			exit 1
			;;
		0|*)
			rm -rf "/tmp/${module}" >/dev/null 2>&1
			exit 0
			;;
	esac
}

dbus_nset(){
	local ret=$(dbus get $1)
	if [ -z "${ret}" ];then
		dbus set $1=$2
	fi
}

install_now() {
	local TITLE="AdGuard Home"
	local DESCR="全网广告与追踪拦截DNS服务器"
	local PLVER=$(cat ${DIR}/version)

	local ENABLE=$(dbus get ${module}_enable)
	local AGH_PROCESS=$(pidof AdGuardHome)
	if [ "${ENABLE}" == "1" -o -n "${AGH_PROCESS}" ];then
		echo_date "安装前先关闭${TITLE}插件，以保证更新成功！"
		sh /koolshare/scripts/adguardhome_config.sh stop >/dev/null 2>&1
	fi

	mkdir -p /koolshare/configs/adguardhome

	find /koolshare/init.d/ -name "*adguardhome*" | xargs rm -rf >/dev/null 2>&1
	rm -rf /koolshare/bin/AdGuardHome 2>/dev/null
	rm -rf /koolshare/scripts/adguardhome*.sh 2>/dev/null

	echo_date "安装插件相关文件..."
	cp -rf /tmp/${module}/bin/* /koolshare/bin/
	cp -rf /tmp/${module}/configs/* /koolshare/configs/adguardhome/
	rm -f /koolshare/res/app/agh-v2*.js /koolshare/res/app/agh-v2*.css 2>/dev/null
	cp -rf /tmp/${module}/res/* /koolshare/res/
	cp -rf /tmp/${module}/scripts/* /koolshare/scripts/
	cp -rf /tmp/${module}/webs/* /koolshare/webs/
	cp -rf /tmp/${module}/uninstall.sh /koolshare/scripts/uninstall_${module}.sh

	chmod 755 /koolshare/bin/AdGuardHome >/dev/null 2>&1
	chmod 755 /koolshare/bin/agh-probe >/dev/null 2>&1
	chmod 755 /koolshare/scripts/${module}_*.sh >/dev/null 2>&1
	chmod 755 /koolshare/scripts/uninstall_${module}.sh >/dev/null 2>&1

	[ ! -L "/koolshare/init.d/S115${module}.sh" ] && ln -sf /koolshare/scripts/${module}_config.sh /koolshare/init.d/S115${module}.sh
	[ ! -L "/koolshare/init.d/N115${module}.sh" ] && ln -sf /koolshare/scripts/${module}_config.sh /koolshare/init.d/N115${module}.sh

	echo_date "设置插件默认参数..."
	local PLATFORM=$(cat ${DIR}/.valid 2>/dev/null)
	if [ "${PLATFORM}" == "hnd" ]; then
		if [ "$(uname -m)" == "aarch64" ]; then
			PLATFORM="hnd_arm64"
		else
			PLATFORM="hnd_arm32"
		fi
	fi
	[ -n "${PLATFORM}" ] && dbus set ${module}_platform="${PLATFORM}"
	dbus set ${module}_version="${PLVER}"
	dbus set ${module}_binary="v1.0.3"
	dbus set softcenter_module_${module}_version="${PLVER}"
	dbus set softcenter_module_${module}_install="1"
	dbus set softcenter_module_${module}_name="${module}"
	dbus set softcenter_module_${module}_title="${TITLE}"
	dbus set softcenter_module_${module}_description="${DESCR}"

	dbus_nset ${module}_enable "0"
	dbus_nset ${module}_watchdog "1"
	dbus_nset ${module}_dns_port "5335"
	dbus_nset ${module}_web_port "3000"
	dbus_nset ${module}_querylog "0"
	dbus_nset ${module}_stats "1"
	# 接管全家 DNS：仅全新安装默认开启；覆盖升级默认关闭，不动已有串联
	if [ -z "${ENABLE}" ]; then
		dbus_nset ${module}_takeover "1"
	else
		dbus_nset ${module}_takeover "0"
	fi
	dbus_nset ${module}_reset_data "0"
	dbus_nset ${module}_reset_config "0"

	if [ "${ENABLE}" == "1" ];then
		echo_date "安装完毕，重新启用${TITLE}插件！"
		sh /koolshare/scripts/${module}_config.sh boot_up
	fi

	echo_date "${TITLE}插件安装完毕！"
	exit_install
}

install() {
	get_model
	get_fw_type
	platform_test
	set_skin
	install_now
}

install
