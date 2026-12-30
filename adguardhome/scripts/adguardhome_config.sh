#!/bin/sh

source /koolshare/scripts/base.sh
# 只取插件用到的字段，逐个 dbus get；不再 eval dbus export 的输出，
# 避免字段值里的 shell 元字符被当成命令执行。
adguardhome_enable=$(dbus get adguardhome_enable)
adguardhome_watchdog=$(dbus get adguardhome_watchdog)
adguardhome_takeover=$(dbus get adguardhome_takeover)
adguardhome_querylog=$(dbus get adguardhome_querylog)
adguardhome_stats=$(dbus get adguardhome_stats)
adguardhome_dns_port=$(dbus get adguardhome_dns_port)
adguardhome_web_port=$(dbus get adguardhome_web_port)
adguardhome_reset_data=$(dbus get adguardhome_reset_data)
adguardhome_reset_config=$(dbus get adguardhome_reset_config)
adguardhome_chunk=$(dbus get adguardhome_chunk)
adguardhome_new_hash_b64=$(dbus get adguardhome_new_hash_b64)
adguardhome_new_name_b64=$(dbus get adguardhome_new_name_b64)
alias echo_date='echo 【$(TZ=UTC-8 date -R +%Y年%m月%d日\ %X)】:'
LOG_FILE=/tmp/upload/adguardhome_log.txt
CORE_LOG=/tmp/upload/adguardhome_core.txt
LOCK_FILE=/var/lock/adguardhome.lock
CONF_DIR=/koolshare/configs/adguardhome
CONF_FILE=${CONF_DIR}/AdGuardHome.yaml
BIN_NAME=AdGuardHome
BIN_PATH=/koolshare/bin/AdGuardHome
PROBE_PATH=/koolshare/bin/agh-probe

set_lock(){
	exec 999>${LOCK_FILE}
	flock -n 999 || {
		http_response "$ACTION"
		exit 1
	}
}

unset_lock(){
	flock -u 999
	rm -rf ${LOCK_FILE}
}

number_test(){
	case $1 in
		''|*[!0-9]*)
			echo 1
			;;
		*)
			echo 0
			;;
	esac
}

get_ports(){
	DNS_PORT=${adguardhome_dns_port:-5335}
	WEB_PORT=${adguardhome_web_port:-3000}
	[ "$(number_test ${DNS_PORT})" != "0" ] && DNS_PORT=5335
	[ "$(number_test ${WEB_PORT})" != "0" ] && WEB_PORT=3000
}

get_pid(){
	pidof ${BIN_NAME} | awk '{print $1}'
}

DNSMASQ_ADD=/jffs/configs/dnsmasq.conf.add

takeover_strip(){
	# 删除 dnsmasq.conf.add 里本插件写入的转发块，有改动时输出 1
	[ -f "${DNSMASQ_ADD}" ] || return 0
	if grep -q "adguardhome-plugin begin" "${DNSMASQ_ADD}" 2>/dev/null; then
		sed -i '/# adguardhome-plugin begin/,/# adguardhome-plugin end/d' "${DNSMASQ_ADD}"
		[ -s "${DNSMASQ_ADD}" ] || rm -f "${DNSMASQ_ADD}"
		echo 1
	fi
}

apply_takeover(){
	# $1=on 时让 dnsmasq 把全家 DNS 查询转发给 AGH；$1=off 时恢复原样
	local changed=""
	if [ "$1" == "on" ]; then
		get_ports
		if [ -f "${DNSMASQ_ADD}" ] && grep -q "adguardhome-plugin begin" "${DNSMASQ_ADD}" && grep -q "^server=127.0.0.1#${DNS_PORT}$" "${DNSMASQ_ADD}"; then
			return 0
		fi
		takeover_strip >/dev/null
		mkdir -p /jffs/configs
		{
			echo "# adguardhome-plugin begin"
			echo "server=127.0.0.1#${DNS_PORT}"
			echo "no-resolv"
			echo "# adguardhome-plugin end"
		} >> "${DNSMASQ_ADD}"
		changed=1
	else
		changed=$(takeover_strip)
	fi
	if [ -n "${changed}" ]; then
		service restart_dnsmasq >/dev/null 2>&1
	fi
}

set_section_key(){
	local sec=$1 key=$2 val=$3 tmp=${CONF_FILE}.tmp
	awk -v sec="${sec}" -v key="${key}" -v val="${val}" '
		/^[a-z_]+:/ { insec = ($0 ~ "^" sec ":") }
		insec && $0 ~ "^  " key ":" { sub(/:.*/, ": " val); insec = 0 }
		{ print }
	' ${CONF_FILE} > ${tmp} && mv ${tmp} ${CONF_FILE}
}

write_default_config(){
	mkdir -p ${CONF_DIR}
	if [ -f "/koolshare/configs/adguardhome/AdGuardHome.yaml.default" ]; then
		cp -f /koolshare/configs/adguardhome/AdGuardHome.yaml.default ${CONF_FILE}
	else
		echo_date "默认配置模板缺失，无法生成配置！"
	fi
}

apply_preset_once(){
	[ -f "${CONF_DIR}/.preset_applied" ] && return
	grep -q "  - name:" ${CONF_FILE} || return
	local do_insert=1
	grep -q "anti-ad.net" ${CONF_FILE} && do_insert=0
	local tmp=${CONF_FILE}.tmp
	awk -v do_insert=${do_insert} '
		BEGIN { sec=""; subkey=""; inserted=0 }
		/^[a-z_]+:/ {
			sec=$1; subkey=""
			if (do_insert == 1 && inserted == 0 && $0 ~ /^whitelist_filters:/) {
				print "  - enabled: true"
				print "    url: https://anti-ad.net/easylist.txt"
				print "    name: anti-AD"
				print "    id: 1001"
				inserted=1
			}
		}
		{
			if (sec == "dns:") {
				if ($0 ~ /^  upstream_dns:/) {
					print
					print "    - https://dns.alidns.com/dns-query"
					print "    - https://doh.pub/dns-query"
					subkey="skip"
					next
				} else if ($0 ~ /^  bootstrap_dns:/) {
					print
					print "    - 223.5.5.5"
					print "    - 119.29.29.29"
					print "    - 223.6.6.6"
					subkey="skip"
					next
				} else if ($0 ~ /^  [a-z_]+:/) {
					subkey=""
				} else if (subkey == "skip" && $0 ~ /^    - /) {
					next
				}
			}
			if (sec == "querylog:" && $0 ~ /^  interval:/) { print "  interval: 24h"; next }
			if (sec == "statistics:" && $0 ~ /^  interval:/) { print "  interval: 7d"; next }
			print
		}
	' ${CONF_FILE} > ${tmp} && mv ${tmp} ${CONF_FILE}
	touch ${CONF_DIR}/.preset_applied
	echo_date "已套用预置优化：阿里/腾讯DoH上游、anti-AD过滤、查询日志保留24小时（默认关闭省空间）、统计保留7天。"
}

apply_config(){
	get_ports
	if [ ! -f "${CONF_FILE}" ]; then
		echo_date "未发现配置文件，将自动完成首次初始化（后台端口 ${WEB_PORT}、DNS 端口 ${DNS_PORT}，随机管理员密码显示在插件页）..."
		return
	fi
	apply_preset_once
	local cur_web=$(grep -m1 "address: 0.0.0.0:" ${CONF_FILE} | sed 's/.*://')
	local cur_dns=$(grep -m1 "^  port:" ${CONF_FILE} | awk '{print $2}')
	if [ -n "${cur_web}" ] && [ "${cur_web}" != "${WEB_PORT}" ]; then
		echo_date "已将后台端口由 ${cur_web} 校正为 ${WEB_PORT}（以插件页设置为准）。"
	fi
	if [ -n "${cur_dns}" ] && [ "${cur_dns}" != "${DNS_PORT}" ]; then
		echo_date "已将DNS端口由 ${cur_dns} 校正为 ${DNS_PORT}（以插件页设置为准）。"
	fi
	sed -i "s|address: 0.0.0.0:[0-9]*|address: 0.0.0.0:${WEB_PORT}|" ${CONF_FILE}
	sed -i "s|^  port: [0-9]*|  port: ${DNS_PORT}|" ${CONF_FILE}
	if [ "${adguardhome_querylog}" == "0" ]; then
		set_section_key querylog enabled false
		set_section_key querylog file_enabled false
	else
		set_section_key querylog enabled true
		set_section_key querylog file_enabled true
	fi
	if [ "${adguardhome_stats}" == "0" ]; then
		set_section_key statistics enabled false
	else
		set_section_key statistics enabled true
	fi
}

detect_running_status(){
	local BINNAME=$1
	local PID
	local i=40
	until [ -n "${PID}" ]; do
		usleep 250000
		i=$(($i - 1))
		PID=$(pidof ${BINNAME})
		if [ "$i" -lt 1 ]; then
			echo_date "AdGuard Home 进程启动失败，请检查配置或端口是否被占用！"
			return
		fi
	done
	echo_date "AdGuard Home 启动成功，pid：${PID}"
}

check_status(){
	local AGH_PID=$(pidof ${BIN_NAME})
	get_ports
	if [ "${adguardhome_enable}" == "1" ]; then
		if [ -n "${AGH_PID}" ]; then
			local ret="AdGuard Home 进程运行正常！（PID：${AGH_PID}，DNS端口：${DNS_PORT}，后台端口：${WEB_PORT}）"
		else
			local ret="AdGuard Home 进程未运行！"
		fi
	else
		local ret="AdGuard Home 插件未启用"
	fi
	http_response "$ret"
}

fmt_mb(){
	awk -v kb="$1" 'BEGIN{ printf "%.1f MB", kb/1024 }'
}

sys_info(){
	local AGH_PID=$(get_pid)
	local disk_kb=$(du -sk ${CONF_DIR} 2>/dev/null | awk '{print $1}')
	[ -z "${disk_kb}" ] && disk_kb=0
	local bin_kb=0
	[ -f "${BIN_PATH}" ] && bin_kb=$(( $(ls -l ${BIN_PATH} | awk '{print $5}') / 1024 ))
	local disk_str=$(fmt_mb $((disk_kb + bin_kb)))
	local filter_str="暂无（规则未下载）"
	if [ -d "${CONF_DIR}/data/filters" ]; then
		local fcount=$(ls ${CONF_DIR}/data/filters/*.txt 2>/dev/null | wc -l | tr -d ' ')
		[ -z "${fcount}" ] && fcount=0
		if [ "${fcount}" -gt 0 ]; then
			local newest=$(ls -t ${CONF_DIR}/data/filters/*.txt 2>/dev/null | head -n1)
			local ftime=$(date -r "${newest}" "+%m-%d %H:%M" 2>/dev/null)
			if [ -n "${ftime}" ]; then
				filter_str="${fcount} 个列表 · 最近更新 ${ftime}"
			else
				filter_str="${fcount} 个列表"
			fi
		fi
	fi
	local flash_mb=$(du -sk ${CONF_DIR} /koolshare/bin/AdGuardHome /koolshare/bin/agh-probe 2>/dev/null | awk '{s+=$1} END {if (s>0) printf "%d", s/1024}')
	[ -z "${flash_mb}" ] && flash_mb="-"
	local filter_epoch=0
	if [ -n "${newest}" ]; then
		filter_epoch=$(date -r "${newest}" "+%s" 2>/dev/null)
		[ -z "${filter_epoch}" ] && filter_epoch=0
	fi
	local admin_name=$(awk '/^users:/{u=1} u && /- name:/{sub(/.*- name:[[:space:]]*/,""); print; exit}' ${CONF_FILE} 2>/dev/null)
	[ -z "${admin_name}" ] && admin_name="admin"
	if [ -z "${AGH_PID}" ]; then
		http_response "-|-|-|${disk_str}|${filter_str}|-|${flash_mb}|${filter_epoch}|${admin_name}"
		return
	fi
	local mem_kb=$(awk '/VmRSS/{print $2}' /proc/${AGH_PID}/status 2>/dev/null)
	[ -z "${mem_kb}" ] && mem_kb=0
	local mem_str=$(fmt_mb ${mem_kb})
	local j1=$(awk '{print $14+$15}' /proc/${AGH_PID}/stat 2>/dev/null)
	sleep 1
	local j2=$(awk '{print $14+$15}' /proc/${AGH_PID}/stat 2>/dev/null)
	local cpu_str="0%"
	if [ -n "${j1}" ] && [ -n "${j2}" ]; then
		cpu_str=$(awk -v a="${j1}" -v b="${j2}" 'BEGIN{ d=b-a; if (d<0) d=0; printf "%d%%", d }')
	fi
	local up_str="-"
	local up_sec=$(awk '{print int($1)}' /proc/uptime)
	local start_j=$(awk '{print $22}' /proc/${AGH_PID}/stat 2>/dev/null)
	if [ -n "${up_sec}" ] && [ -n "${start_j}" ]; then
		up_str=$(awk -v u="${up_sec}" -v s="${start_j}" 'BEGIN{
			sec = u - int(s/100); if (sec < 0) sec = 0
			d = int(sec/86400); h = int((sec%86400)/3600); m = int((sec%3600)/60)
			if (d > 0) printf "%d天%d小时", d, h
			else if (h > 0) printf "%d小时%d分", h, m
			else printf "%d分", m
		}')
	fi
	local latency="-"
	get_ports
	if [ -x "${PROBE_PATH}" ]; then
		local probe_cmd="${PROBE_PATH} ${DNS_PORT} www.baidu.com"
		command -v timeout >/dev/null 2>&1 && probe_cmd="timeout 2 ${probe_cmd}"
		local t1=$(awk '{print $1}' /proc/uptime)
		if ${probe_cmd} >/dev/null 2>&1; then
			local t2=$(awk '{print $1}' /proc/uptime)
			latency=$(awk -v a="${t1}" -v b="${t2}" 'BEGIN{ ms=int((b-a)*1000); if (ms<1) ms=1; print ms }')
		fi
	fi
	http_response "${mem_str}|${cpu_str}|${up_str}|${disk_str}|${filter_str}|${latency}|${flash_mb}|${filter_epoch}|${admin_name}"
}

dns_probe(){
	local out=/tmp/agh_probe_out.bin
	rm -f ${out}
	{ printf "$1"; sleep 1; } | nc -u -w 2 127.0.0.1 ${DNS_PORT} > ${out} 2>/dev/null
	[ -s ${out} ] && od -An -tx1 ${out} 2>/dev/null | tr -d ' \n'
	rm -f ${out}
}

self_check(){
	true > /tmp/upload/agh_selfcheck.txt
	sh /koolshare/scripts/adguardhome_config.sh __selfcheck_run >>/tmp/upload/agh_selfcheck.txt 2>&1 </dev/null &
	http_response "started"
}

self_check_run(){
	get_ports
	local AGH_PID=$(get_pid)
	if [ -n "${AGH_PID}" ]; then
		echo "✓ 进程运行中（PID：${AGH_PID}）"
	else
		echo "✗ 进程未运行"
	fi
	local hexport=$(printf '%04X' ${DNS_PORT})
	if grep -q ":${hexport} " /proc/net/udp 2>/dev/null || grep -q ":${hexport} " /proc/net/udp6 2>/dev/null; then
		echo "✓ DNS 端口 ${DNS_PORT} 正在监听"
	else
		echo "✗ DNS 端口 ${DNS_PORT} 未监听"
	fi
	if [ -n "${AGH_PID}" ]; then
		if [ -x "${PROBE_PATH}" ]; then
			local p1=$(${PROBE_PATH} ${DNS_PORT} www.baidu.com 2>/dev/null)
			local a1=$(printf '%s' "${p1}" | tr ' ' '\n' | grep '^ancount=' | cut -d= -f2)
			if [ -n "${p1}" ] && [ -n "${a1}" ] && [ "${a1}" != "0" ]; then
				echo "✓ 真实 DNS 查询正常（www.baidu.com 有应答）"
			else
				echo "✗ 真实 DNS 查询无应答（上游可能不通）"
			fi
			local p2=$(${PROBE_PATH} ${DNS_PORT} doubleclick.net 2>/dev/null)
			local a2=$(printf '%s' "${p2}" | tr ' ' '\n' | grep '^ancount=' | cut -d= -f2)
			local r2=$(printf '%s' "${p2}" | tr ' ' '\n' | grep '^rcode=' | cut -d= -f2)
			local ip2=$(printf '%s' "${p2}" | tr ' ' '\n' | grep '^addr=' | cut -d= -f2)
			if [ -n "${p2}" ] && [ "${r2}" == "3" ]; then
				echo "✓ 广告域名拦截生效（doubleclick.net 返回 NXDOMAIN）"
			elif [ -n "${p2}" ] && [ -n "${a2}" ] && [ "${a2}" != "0" ] && [ "${ip2}" == "0.0.0.0" ]; then
				echo "✓ 广告域名拦截生效（doubleclick.net 已被拦截）"
			elif [ -z "${p2}" ]; then
				echo "✗ 广告域名测试无应答"
			else
				echo "✗ 广告域名未被拦截（doubleclick.net 返回了真实地址）"
			fi
		elif command -v nc >/dev/null 2>&1; then
			local resp=$(dns_probe '\x00\x01\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00\x03www\x05baidu\x03com\x00\x00\x01\x00\x01')
			local anc=$(printf '%s' "${resp}" | cut -c13-16)
			if [ -n "${resp}" ] && [ "${anc}" != "0000" ]; then
				echo "✓ 真实 DNS 查询正常（www.baidu.com 有应答）"
			else
				echo "✗ 真实 DNS 查询无应答（上游可能不通）"
			fi
			local resp2=$(dns_probe '\x00\x02\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00\x0bdoubleclick\x03net\x00\x00\x01\x00\x01')
			local anc2=$(printf '%s' "${resp2}" | cut -c13-16)
			local rcode2=$(printf '%s' "${resp2}" | cut -c8)
			local last8=$(printf '%s' "${resp2}" | sed 's/.*\(........\)$/\1/')
			if [ -n "${resp2}" ] && [ "${rcode2}" == "3" ]; then
				echo "✓ 广告域名拦截生效（doubleclick.net 返回 NXDOMAIN）"
			elif [ -n "${resp2}" ] && [ "${anc2}" != "0000" ] && [ "${last8}" == "00000000" ]; then
				echo "✓ 广告域名拦截生效（doubleclick.net 已被拦截）"
			elif [ -z "${resp2}" ]; then
				echo "✗ 广告域名测试无应答"
			else
				echo "✗ 广告域名未被拦截（doubleclick.net 返回了真实地址）"
			fi
		else
			echo "✗ 缺少查询工具（探针与 nc 均不可用），无法做真实查询实测"
		fi
	fi
	echo "AGHCHECK_DONE"
}

backup_config(){
	if [ -f "${CONF_FILE}" ]; then
		http_response "$(cat ${CONF_FILE})"
	else
		http_response "ERROR: 尚无配置文件，请先完成初始化向导"
	fi
}

restore_begin(){
	rm -f /tmp/agh_restore.b64 /tmp/agh_restore.yaml
	: > /tmp/agh_restore.b64
	http_response "ok"
}

restore_chunk(){
	if [ -n "${adguardhome_chunk}" ]; then
		printf '%s' "${adguardhome_chunk}" >> /tmp/agh_restore.b64
	fi
	http_response "ok"
}

restore_apply(){
	set_lock
	true > ${LOG_FILE}
	http_response "$ACTION"
	local bak=""
	{
		echo_date "开始恢复 AdGuard Home 配置..."
		if [ ! -s /tmp/agh_restore.b64 ]; then
			echo_date "恢复失败：没有收到上传内容！"
		else
			if command -v base64 >/dev/null 2>&1; then
				base64 -d /tmp/agh_restore.b64 > /tmp/agh_restore.yaml 2>/dev/null
			else
				openssl enc -base64 -d -A -in /tmp/agh_restore.b64 -out /tmp/agh_restore.yaml 2>/dev/null
			fi
			if [ -s /tmp/agh_restore.yaml ] && grep -q "^dns:" /tmp/agh_restore.yaml && grep -q "^http:" /tmp/agh_restore.yaml; then
				mkdir -p ${CONF_DIR}
				mv /tmp/agh_restore.yaml ${CONF_FILE}
				echo_date "配置已恢复，正在重启 AdGuard Home..."
				dbus set adguardhome_enable=1
				start_agh
			else
				echo_date "恢复失败：文件解码失败或内容不像 AdGuard Home 配置，已取消。"
			fi
		fi
		rm -f /tmp/agh_restore.b64 /tmp/agh_restore.yaml
		echo DD01N05S
	} | tee -a ${LOG_FILE}
	unset_lock
}

read_version(){
	local ver=$(${BIN_PATH} --version 2>/dev/null | head -n1 | sed 's/.*version //')
	if [ -n "${ver}" ]; then
		echo_date "AdGuard Home 内核版本号为：${ver}"
		dbus set adguardhome_binary="${ver}"
	else
		echo_date "获取 AdGuard Home 内核版本号失败，请稍后重试。"
	fi
}

close_agh_process(){
	local agh_process=$(pidof ${BIN_NAME})
	if [ -n "${agh_process}" ]; then
		echo_date "关闭 AdGuard Home 进程..."
		if [ -f "/koolshare/perp/adguardhome/rc.main" ]; then
			perpctl d adguardhome >/dev/null 2>&1
		fi
		rm -rf /koolshare/perp/adguardhome
		killall ${BIN_NAME} >/dev/null 2>&1
		sleep 1
		kill -9 ${agh_process} >/dev/null 2>&1
	fi
	[ -f /tmp/adguardhome_dbbak.pid ] && kill $(cat /tmp/adguardhome_dbbak.pid) >/dev/null 2>&1
	rm -f /tmp/adguardhome_dbbak.pid
	backup_dbs force
}

# jffs2 机型 db 在 tmpfs：定期/停机时备份回 jffs，启动时恢复，统计不因重启清零
backup_dbs(){
	[ -d /tmp/adguardhome-data ] || return
	local dbf mt now
	now=$(date +%s)
	for dbf in sessions.db stats.db; do
		[ -f /tmp/adguardhome-data/${dbf} ] || continue
		mt=$(date -r /tmp/adguardhome-data/${dbf} +%s 2>/dev/null)
		# 近 2 分钟写过的文件可能正在落盘，跳过本轮，避免拷到不一致快照
		[ "${1}" != "force" ] && [ -n "${mt}" ] && [ $((now-mt)) -lt 120 ] && continue
		cp -f /tmp/adguardhome-data/${dbf} ${CONF_DIR}/data/${dbf}.bak.tmp 2>/dev/null && mv -f ${CONF_DIR}/data/${dbf}.bak.tmp ${CONF_DIR}/data/${dbf}.bak 2>/dev/null
	done
}

start_agh_process(){
	get_ports
	mkdir -p /tmp/upload
	true > ${CORE_LOG}
	# jffs2 不支持 mmap，AGH 的 sessions.db/stats.db（bbolt）放上面会 fatal 退出（博通机型实测）；
	# 这类机型把两个 db 软链到 tmpfs，重启后会话/统计清零，其余配置与规则仍在 jffs 持久保存。
	if grep -qs " /jffs jffs2 " /proc/mounts; then
		mkdir -p ${CONF_DIR}/data /tmp/adguardhome-data
		for dbf in sessions.db stats.db; do
			if [ ! -L ${CONF_DIR}/data/${dbf} ]; then
				rm -f ${CONF_DIR}/data/${dbf}
				ln -s /tmp/adguardhome-data/${dbf} ${CONF_DIR}/data/${dbf}
			fi
			if [ ! -f /tmp/adguardhome-data/${dbf} ] && [ -f ${CONF_DIR}/data/${dbf}.bak ]; then
				cp -f ${CONF_DIR}/data/${dbf}.bak /tmp/adguardhome-data/${dbf}
			fi
		done
		[ -f /tmp/adguardhome_dbbak.pid ] && kill $(cat /tmp/adguardhome_dbbak.pid) >/dev/null 2>&1
		( while sleep 1800; do [ -n "$(pidof ${BIN_NAME})" ] || break; backup_dbs; done ) >/dev/null 2>&1 &
		echo $! > /tmp/adguardhome_dbbak.pid
	fi
	local WEB_ADDR_ARG=""
	if [ ! -f "${CONF_FILE}" ]; then
		WEB_ADDR_ARG="--web-addr 0.0.0.0:${WEB_PORT}"
	fi
	if [ "${adguardhome_watchdog}" == "1" ]; then
		echo_date "启动 AdGuard Home 进程，开启进程实时守护..."
		mkdir -p /koolshare/perp/adguardhome
		cat >/koolshare/perp/adguardhome/rc.main <<-EOF
			#!/bin/sh
			if test \${1} = 'start' ; then
				exec ${BIN_PATH} -c ${CONF_FILE} -w ${CONF_DIR} --no-check-update ${WEB_ADDR_ARG} >>${CORE_LOG} 2>&1
			fi
			exit 0
		EOF
		chmod +x /koolshare/perp/adguardhome/rc.main
		chmod +t /koolshare/perp/adguardhome/
		sync
		perpctl A adguardhome >/dev/null 2>&1
		perpctl u adguardhome >/dev/null 2>&1
		detect_running_status ${BIN_NAME}
	else
		echo_date "启动 AdGuard Home 进程..."
		rm -rf /tmp/adguardhome.pid
		start-stop-daemon -S -q -b -m -p /tmp/adguardhome.pid -x ${BIN_PATH} -- -c ${CONF_FILE} -w ${CONF_DIR} --no-check-update ${WEB_ADDR_ARG} >>${CORE_LOG} 2>&1
		sleep 2
		detect_running_status ${BIN_NAME}
	fi
}

reset_param(){
	close_agh_process
	if [ "${adguardhome_reset_data}" == "1" ]; then
		echo_date "清空统计数据与查询日志..."
		rm -rf ${CONF_DIR}/data/stats.db ${CONF_DIR}/data/querylog.json ${CONF_DIR}/data/querylog.json.1
	fi
	if [ "${adguardhome_reset_config}" == "1" ]; then
		echo_date "重置全部配置（恢复初始化向导，管理员账号一并清除）..."
		rm -rf ${CONF_DIR}/data ${CONF_FILE} ${CONF_DIR}/.preset_applied
	fi
	dbus set adguardhome_reset_data="0"
	dbus set adguardhome_reset_config="0"
	echo_date "AdGuard Home 重置成功。"
}

close_agh(){
	apply_takeover off
	close_agh_process
}

start_agh(){
	close_agh_process
	apply_config
	read_version
	start_agh_process
	if [ ! -f "${CONF_FILE}" ]; then
		# 首次初始化：Rust 探针自动走完向导（端口按插件设置，随机管理员密码）
		get_ports
		echo_date "首次初始化：自动完成向导（后台端口 ${WEB_PORT}、DNS 端口 ${DNS_PORT}）..."
		local init_pwd=$(${PROBE_PATH} wizard ${WEB_PORT} ${DNS_PORT} 2>/dev/null)
		if [ -n "${init_pwd}" ] && [ -f "${CONF_FILE}" ]; then
			dbus set adguardhome_init_password="${init_pwd}"
			echo_date "初始化完成：管理员账号 admin，初始密码已显示在插件页，请登录后台后尽快修改。"
			# 重启套用预置优化与插件设置
			close_agh_process
			apply_config
			start_agh_process
		else
			echo_date "自动初始化失败，请打开后台向导手动完成：端口步骤将后台端口设为 ${WEB_PORT}、DNS 端口设为 ${DNS_PORT}。"
		fi
	fi
	if [ "${adguardhome_takeover}" == "1" ]; then
		if [ -f "${CONF_FILE}" ] && [ -n "$(get_pid)" ]; then
			echo_date "接管全家 DNS：dnsmasq 转发至 AdGuard Home（127.0.0.1#${DNS_PORT}），全家设备自动走过滤。"
			apply_takeover on
		else
			apply_takeover off
			echo_date "初始化未完成，暂不接管全家 DNS；完成后回插件页点「重启插件」生效。"
		fi
	else
		apply_takeover off
	fi
}


# ---- 在线更新：GitHub 仓库 packages/release-index.json + 多镜像回退 ----
# 机制仿 fancyss（索引文件 + 镜像下载 + 大小/SHA-256 校验 + 解压跑 install.sh），代码自写。
UPDATE_INDEX_URL="https://raw.githubusercontent.com/kylin10785/adguardhome-plugin/main/packages/release-index.json"
UPDATE_PKG_BASE="https://raw.githubusercontent.com/kylin10785/adguardhome-plugin/main/packages"
UPDATE_JSON=/tmp/upload/agh_update.json
UPDATE_LOG=/tmp/upload/agh_update_log.txt
UPDATE_INDEX_TMP=/tmp/agh_release_index.json
UPDATE_PKG_TMP=/tmp/agh_update_pkg.tar.gz

update_platform_key(){
	local plat=$(dbus get adguardhome_platform)
	case "${plat}" in
	mtk) echo "mtk" ;;
	hnd_arm64|hnd_arm32) echo "${plat}" ;;
	*)
		if [ "$(uname -m)" = "aarch64" ]; then echo "hnd_arm64"; else echo "hnd_arm32"; fi
		;;
	esac
}

fetch_url(){
	# $1=raw.githubusercontent 地址 $2=保存路径 $3=单源最长秒数 $4=github（仅 GitHub 源，不用第三方镜像）
	# 依次试镜像，首个成功即停
	local raw="$1" out="$2" maxt="${3:-30}" only_github="$4"
	local rest owner repo branch path name url
	rest=${raw#https://raw.githubusercontent.com/}
	owner=$(echo "${rest}" | cut -d/ -f1)
	repo=$(echo "${rest}" | cut -d/ -f2)
	branch=$(echo "${rest}" | cut -d/ -f3)
	path=$(echo "${rest}" | cut -d/ -f4-)
	local dl=""
	if command -v curl >/dev/null 2>&1; then dl="curl"
	elif [ -x /koolshare/bin/curl-fancyss ]; then dl="/koolshare/bin/curl-fancyss"
	elif command -v wget >/dev/null 2>&1; then dl="wget"
	else
		echo_date "系统里没有 curl 也没有 wget，无法在线下载，请改用离线包更新。"
		return 1
	fi
	echo_date "下载工具：${dl}"
	# 优先走本机 SOCKS5 代理（fancyss/MC 的 23456，socks5h 远程解析域名，
	# 路由器自身 DNS 解析不了镜像域名时这是唯一通路，同 fancyss 更新做法），直连镜像兜底
	# 索引文件加时间戳防 CDN 缓存（raw 带 query 可绕过边缘缓存，实测不带会拿到旧版索引）
	case "${path}" in
	*release-index.json) raw="${raw}?t=$(date +%s)" ;;
	esac
	local plan="fastly:direct gcore:direct ghfast:direct ghproxy:direct github:direct"
	[ "${dl}" != "wget" ] && plan="github:proxy ${plan}"
	if [ "${only_github}" = "github" ]; then
		# 索引是安装包哈希的信任根，只能从 GitHub 取；第三方镜像可能同时替换索引和安装包
		plan="github:direct"
		[ "${dl}" != "wget" ] && plan="github:proxy github:direct"
	fi
	local entry via
	for entry in ${plan}; do
		name=${entry%%:*}
		via=${entry#*:}
		case "${name}" in
		github) url="${raw}" ;;
		fastly) url="https://fastly.jsdelivr.net/gh/${owner}/${repo}@${branch}/${path}" ;;
		gcore) url="https://gcore.jsdelivr.net/gh/${owner}/${repo}@${branch}/${path}" ;;
		ghfast) url="https://ghfast.top/${raw}" ;;
		ghproxy) url="https://gh-proxy.com/${raw}" ;;
		esac
		rm -f "${out}"
		local rc=0
		if [ "${dl}" = "wget" ]; then
			# 必须校验证书；不再用 --no-check-certificate，证书异常就失败
			wget -T "${maxt}" -O "${out}" "${url}" >/dev/null 2>/tmp/agh_dl_err.txt || rc=$?
		elif [ "${via}" = "proxy" ]; then
			${dl} -fsSL --connect-timeout 8 --max-time "${maxt}" -x socks5h://127.0.0.1:23456 -o "${out}" "${url}" >/dev/null 2>/tmp/agh_dl_err.txt || rc=$?
		else
			${dl} -fsSL --connect-timeout 8 --max-time "${maxt}" -o "${out}" "${url}" >/dev/null 2>/tmp/agh_dl_err.txt || rc=$?
		fi
		# 必须 rc=0 且文件非空才算成功：证书/连接失败时不能拿半截文件继续
		if [ "${rc}" = "0" ] && [ -s "${out}" ]; then
			echo_date "下载源 ${name}（${via}）成功。"
			return 0
		fi
		echo_date "下载源 ${name}（${via}）失败（rc=${rc}：$(tail -n 1 /tmp/agh_dl_err.txt 2>/dev/null)），尝试下一个..."
	done
	return 1
}

ver_cmp(){
	# 输出 1（$1>$2）/ 0（相等）/ -1（$1<$2），按点分数字逐段比较
	awk -v a="$1" -v b="$2" 'BEGIN{n=split(a,x,".");m=split(b,y,".");for(i=1;i<=n||i<=m;i++){if(x[i]+0>y[i]+0){print 1;exit}if(x[i]+0<y[i]+0){print -1;exit}}print 0}'
}

json_escape(){
	printf '%s' "$1" | sed 's/\\/\\\\/g;s/"/\\"/g'
}

index_str_field(){
	# 索引里 "key": "value" 的 value（首个匹配行）
	grep -m1 "\"$1\"" "${UPDATE_INDEX_TMP}" | sed 's/.*: *"//;s/".*//'
}

fetch_index(){
	# 索引优先走 api.github.com（无 CDN 缓存，实测 raw/jsdelivr 边缘缓存会给旧索引），
	# 失败只回落到 GitHub raw（代理/直连），绝不走第三方镜像
	local dl=""
	if command -v curl >/dev/null 2>&1; then dl="curl"
	elif [ -x /koolshare/bin/curl-fancyss ]; then dl="/koolshare/bin/curl-fancyss"
	fi
	if [ -n "${dl}" ]; then
		rm -f "${UPDATE_INDEX_TMP}"
		${dl} -fsSL --connect-timeout 8 --max-time 30 -x socks5h://127.0.0.1:23456 -H "Accept: application/vnd.github.raw+json" -o "${UPDATE_INDEX_TMP}" "https://api.github.com/repos/kylin10785/adguardhome-plugin/contents/packages/release-index.json" >/dev/null 2>/tmp/agh_dl_err.txt
		if [ -s "${UPDATE_INDEX_TMP}" ] && grep -q '"version"' "${UPDATE_INDEX_TMP}"; then
			echo_date "下载源 githubapi（proxy）成功。"
			return 0
		fi
		echo_date "下载源 githubapi（proxy）失败（$(tail -n 1 /tmp/agh_dl_err.txt 2>/dev/null)），尝试 GitHub raw..."
	fi
	fetch_url "${UPDATE_INDEX_URL}" "${UPDATE_INDEX_TMP}" 30 github
}

check_update_run(){
	mkdir -p /tmp/upload
	local cur=$(dbus get adguardhome_version)
	[ -z "${cur}" ] && cur="0.0.0"
	if ! fetch_index; then
		printf '{"ok":false,"current":"%s","latest":"","has_update":false,"changelog":"","file":"","size":0,"error":"无法获取更新信息，请检查路由器网络后重试"}\n' "${cur}" > ${UPDATE_JSON}
		return 1
	fi
	local latest=$(index_str_field version)
	local changelog=$(index_str_field changelog)
	local key=$(update_platform_key)
	local line=$(grep -m1 "\"${key}\"" "${UPDATE_INDEX_TMP}")
	local file=$(echo "${line}" | sed 's/.*"file": *"//;s/".*//')
	local size=$(echo "${line}" | sed 's/.*"size": *//;s/[^0-9].*//')
	[ -z "${size}" ] && size=0
	local has=false
	if [ -n "${latest}" ] && [ "$(ver_cmp "${latest}" "${cur}")" = "1" ]; then
		has=true
	fi
	# 缓存最新版本号，页面打开先按缓存亮红点（同 fancyss），再静默复查
	[ -n "${latest}" ] && dbus set adguardhome_update_latest="${latest}" >/dev/null 2>&1
	printf '{"ok":true,"current":"%s","latest":"%s","has_update":%s,"changelog":"%s","file":"%s","size":%s,"platform":"%s"}\n' \
		"${cur}" "${latest}" "${has}" "$(json_escape "${changelog}")" "${file}" "${size}" "${key}" > ${UPDATE_JSON}
}

check_update(){
	mkdir -p /tmp/upload
	rm -f ${UPDATE_JSON}
	true > ${UPDATE_LOG}
	sh /koolshare/scripts/adguardhome_config.sh __check_update_run >>${UPDATE_LOG} 2>&1 </dev/null &
	http_response "started"
}

update_fail(){
	echo_date "更新失败：$1"
	echo DD01N05S
	exit 1
}

do_update_run(){
	mkdir -p /tmp/upload
	local cur=$(dbus get adguardhome_version)
	[ -z "${cur}" ] && cur="0.0.0"
	echo_date "开始在线更新，当前版本 v${cur}，正在获取更新信息..."
	fetch_index || update_fail "无法获取更新信息，请检查路由器网络后重试。"
	local latest=$(index_str_field version)
	local key=$(update_platform_key)
	local line=$(grep -m1 "\"${key}\"" "${UPDATE_INDEX_TMP}")
	local file=$(echo "${line}" | sed 's/.*"file": *"//;s/".*//')
	local size=$(echo "${line}" | sed 's/.*"size": *//;s/[^0-9].*//')
	local sha=$(echo "${line}" | sed 's/.*"sha256": *"//;s/".*//')
	if [ -z "${latest}" ] || [ -z "${file}" ]; then
		update_fail "更新索引解析失败，请稍后重试或改用离线包。"
	fi
	case "${file}" in
	*/*|*..*)
		update_fail "更新索引里的文件名异常，已中止。"
		;;
	esac
	if [ "$(ver_cmp "${latest}" "${cur}")" != "1" ]; then
		update_fail "当前已是最新版本 v${cur}，无需更新。"
	fi
	# 先校验索引字段完整性再下载，缺任一校验值直接中止（fail-closed）
	if [ -z "${size}" ] || [ "${size}" = "0" ]; then
		update_fail "更新索引缺少安装包大小，无法校验完整性，已中止。"
	fi
	case "${size}" in
	*[!0-9]*)
		update_fail "更新索引里的安装包大小格式异常，已中止。"
		;;
	esac
	if [ -z "${sha}" ]; then
		update_fail "更新索引缺少 SHA-256，无法校验安装包完整性，已中止。"
	fi
	case "${sha}" in
	*[!0-9a-fA-F]*)
		update_fail "更新索引里的 SHA-256 格式异常，已中止。"
		;;
	esac
	if [ ${#sha} -ne 64 ]; then
		update_fail "更新索引里的 SHA-256 长度异常，已中止。"
	fi
	sha=$(echo "${sha}" | tr 'A-F' 'a-f')
	echo_date "发现新版本 v${latest}（${key} 包 ${file}），开始下载..."
	fetch_url "${UPDATE_PKG_BASE}/${file}" "${UPDATE_PKG_TMP}" 300 || update_fail "安装包下载失败，请检查网络后重试。"
	local actual_size=$(wc -c < ${UPDATE_PKG_TMP} | tr -d ' ')
	if [ "${actual_size}" != "${size}" ]; then
		update_fail "安装包大小校验失败（应为 ${size} 字节，实际 ${actual_size} 字节），已中止。"
	fi
	local actual_sha=""
	if command -v sha256sum >/dev/null 2>&1; then
		actual_sha=$(sha256sum ${UPDATE_PKG_TMP} | awk '{print $1}')
	elif command -v openssl >/dev/null 2>&1; then
		actual_sha=$(openssl dgst -sha256 ${UPDATE_PKG_TMP} | awk '{print $NF}')
	fi
	if [ -z "${actual_sha}" ]; then
		update_fail "本机没有 SHA-256 校验工具（sha256sum / openssl），无法校验安装包，已中止。"
	fi
	if [ "${actual_sha}" != "${sha}" ]; then
		update_fail "安装包 SHA-256 校验失败，已中止。"
	fi
	echo_date "安装包大小与 SHA-256 校验通过。"
	echo_date "正在解压安装包..."
	rm -rf /tmp/adguardhome
	tar -xzf ${UPDATE_PKG_TMP} -C /tmp || update_fail "安装包解压失败。"
	if [ ! -f /tmp/adguardhome/install.sh ]; then
		update_fail "安装包内容异常（缺少 install.sh），已中止。"
	fi
	echo_date "开始安装 v${latest}（覆盖升级，保留现有配置与设置）..."
	sh /tmp/adguardhome/install.sh
	local newver=$(dbus get adguardhome_version)
	if [ "${newver}" = "${latest}" ]; then
		echo_date "在线更新成功！当前版本 v${newver}，请刷新插件页面。"
	else
		update_fail "安装后版本仍为 v${newver}，更新未生效，请查看上方日志或改用离线包。"
	fi
	echo DD01N05S
}

do_update(){
	mkdir -p /tmp/upload
	true > ${UPDATE_LOG}
	sh /koolshare/scripts/adguardhome_config.sh __do_update_run >>${UPDATE_LOG} 2>&1 </dev/null &
	http_response "started"
}

case $1 in
__selfcheck_run)
	self_check_run
	;;
__check_update_run)
	check_update_run
	;;
__do_update_run)
	do_update_run
	;;
start)
	if [ "${adguardhome_enable}" == "1" ]; then
		logger "[软件中心-开机自启]: AdGuard Home 开始自动启动！"
		start_agh
	else
		logger "[软件中心-开机自启]: AdGuard Home 未开启，不自动启动！"
	fi
	;;
boot_up)
	if [ "${adguardhome_enable}" == "1" ]; then
		start_agh | tee -a ${LOG_FILE}
	fi
	;;
start_nat)
	;;
stop)
	close_agh
	;;
esac

case $2 in
web_submit)
	set_lock
	true > ${LOG_FILE}
	http_response "$ACTION"
	if [ "${adguardhome_enable}" == "1" ]; then
		echo_date "开启 AdGuard Home！" | tee -a ${LOG_FILE}
		start_agh | tee -a ${LOG_FILE}
	elif [ "${adguardhome_enable}" == "2" ]; then
		echo_date "重启 AdGuard Home！" | tee -a ${LOG_FILE}
		dbus set adguardhome_enable=1
		start_agh | tee -a ${LOG_FILE}
	elif [ "${adguardhome_enable}" == "3" ]; then
		echo_date "开始重置 AdGuard Home 设置！" | tee -a ${LOG_FILE}
		reset_param | tee -a ${LOG_FILE}
		dbus set adguardhome_enable=1
		start_agh | tee -a ${LOG_FILE}
	else
		echo_date "停止 AdGuard Home！" | tee -a ${LOG_FILE}
		close_agh | tee -a ${LOG_FILE}
	fi
	echo DD01N05S | tee -a ${LOG_FILE}
	unset_lock
	;;
status)
	check_status
	;;
sysinfo)
	sys_info
	;;
selfcheck)
	self_check
	;;
backup)
	backup_config
	;;
restore_begin)
	restore_begin
	;;
restore_chunk)
	restore_chunk
	;;
restore_apply)
	restore_apply
	;;
check_update)
	check_update
	;;
do_update)
	do_update
	;;
clear_init_pwd)
	dbus remove adguardhome_init_password >/dev/null 2>&1
	http_response "$ACTION"
	;;
set_admin_pwd)
	set_lock
	true > ${LOG_FILE}
	http_response "$ACTION"
	{
		if [ ! -f "${CONF_FILE}" ]; then
			echo_date "尚未初始化，无法修改管理员账号。"
		else
			new_hash=""
			new_name=""
			if [ -n "${adguardhome_new_hash_b64}" ]; then
				new_hash=$(printf '%s' "${adguardhome_new_hash_b64}" | base64 -d 2>/dev/null)
				[ -z "${new_hash}" ] && new_hash=$(printf '%s' "${adguardhome_new_hash_b64}" | openssl enc -base64 -d -A 2>/dev/null)
				new_hash=$(printf '%s' "${new_hash}" | sed 's|^\$2b\$|$2a$|')
			fi
			if [ -n "${adguardhome_new_name_b64}" ]; then
				new_name=$(printf '%s' "${adguardhome_new_name_b64}" | base64 -d 2>/dev/null)
				[ -z "${new_name}" ] && new_name=$(printf '%s' "${adguardhome_new_name_b64}" | openssl enc -base64 -d -A 2>/dev/null)
			fi
			ok=1
			if [ -n "${new_hash}" ]; then
				case "${new_hash}" in
				'$2a$10$'*) ;;
				*) ok=0 ;;
				esac
			fi
			if [ -n "${new_name}" ]; then
				[ -n "$(printf '%s' "${new_name}" | tr -d 'A-Za-z0-9_.-')" ] && ok=0
			fi
			if [ -z "${new_hash}" ] && [ -z "${new_name}" ]; then
				ok=0
			fi
			if [ "${ok}" == "1" ]; then
				# 先停核心再改配置，防止核心退出时把内存里的旧配置写回覆盖
				close_agh_process
				awk -v h="${new_hash}" -v n="${new_name}" '
					BEGIN{d1=0; d2=0; u=0}
					/^users:/{u=1}
					u && !d2 && n != "" && /- name:/{sub(/- name: .*/, "- name: " n); d2=1}
					!d1 && h != "" && /^[[:space:]]*password: /{sub(/password: .*/, "password: " h); d1=1}
					{print}' ${CONF_FILE} > ${CONF_FILE}.tmp && mv ${CONF_FILE}.tmp ${CONF_FILE}
				dbus remove adguardhome_init_password >/dev/null 2>&1
				echo_date "管理员账号已修改，正在重启 AdGuard Home 生效..."
				if [ "${adguardhome_enable}" == "1" ]; then
					start_agh
				fi
				echo_date "完成，请用新账号密码登录后台。"
			else
				echo_date "修改失败：用户名只能含字母数字和 _.-，密码至少 8 位，未做改动。"
			fi
		fi
		echo DD01N05S
	} | tee -a ${LOG_FILE}
	dbus remove adguardhome_new_hash_b64 >/dev/null 2>&1
	dbus remove adguardhome_new_name_b64 >/dev/null 2>&1
	unset_lock
	;;
esac
