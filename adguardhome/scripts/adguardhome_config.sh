#!/bin/sh

source /koolshare/scripts/base.sh
# 只取插件用到的字段，逐个 dbus get；不再 eval dbus export 的输出，
# 避免字段值里的 shell 元字符被当成命令执行。
adguardhome_enable=$(dbus get adguardhome_enable)
adguardhome_watchdog=$(dbus get adguardhome_watchdog)
adguardhome_mode=$(dbus get adguardhome_mode)
adguardhome_filter_id=$(dbus get adguardhome_filter_id)
adguardhome_filter_enabled=$(dbus get adguardhome_filter_enabled)
adguardhome_dns_port=$(dbus get adguardhome_dns_port)
adguardhome_web_port=$(dbus get adguardhome_web_port)
adguardhome_reset_data=$(dbus get adguardhome_reset_data)
adguardhome_reset_config=$(dbus get adguardhome_reset_config)
adguardhome_chunk=$(dbus get adguardhome_chunk)
adguardhome_payload_b64=$(dbus get adguardhome_payload_b64)
alias echo_date='echo 【$(TZ=UTC-8 date -R +%Y年%m月%d日\ %X)】:'
LOG_FILE=/tmp/upload/adguardhome_log.txt
CORE_LOG=/tmp/upload/adguardhome_core.txt
LOCK_FILE=/var/lock/adguardhome-v2.lock
CONF_DIR=/koolshare/configs/adguardhome
CONF_FILE=${CONF_DIR}/AdGuardHome.yaml
BIN_NAME=AdGuardHome
BIN_PATH=/koolshare/bin/AdGuardHome
PROBE_PATH=/koolshare/bin/agh-probe
STATS_USER=agh_stats
STATS_CRED=${CONF_DIR}/.stats_cred

# 清理旧版后台循环（日志封顶/db 备份）：它们可能继承旧锁 fd 占锁不放，
# 覆盖升级后新动作全部超时。只杀 pid 文件登记的循环及其 sleep 子进程，
# 不碰核心与 perp 守护。
cleanup_stale_loops(){
	local pf pid d ppid
	for pf in /tmp/adguardhome_logcap.pid /tmp/adguardhome_dbbak.pid; do
		[ -f "${pf}" ] || continue
		pid=$(cat "${pf}" 2>/dev/null)
		case "${pid}" in ''|*[!0-9]*) continue ;; esac
		for d in /proc/[0-9]*; do
			ppid=$(awk '{print $4}' "${d}/stat" 2>/dev/null)
			[ "${ppid}" = "${pid}" ] && kill "${d#/proc/}" >/dev/null 2>&1
		done
		kill "${pid}" >/dev/null 2>&1; kill -9 "${pid}" >/dev/null 2>&1
		rm -f "${pf}"
	done
	rm -f /var/lock/adguardhome.lock
}

# busybox flock 只有 [-sxun]，没有 util-linux 的 -w 超时参数，
# flock -w 在真机直接报错退出（1.4.43/44 开启必失败的根因）。
# 等待只能用 flock -n 轮询实现。
try_lock_wait(){
	local n=0
	while [ $n -lt $1 ]; do
		flock -n 9 && return 0
		sleep 1
		n=$((n+1))
	done
	flock -n 9
}

lock_holders(){
	local d f pid out=""
	for d in /proc/[0-9]*; do
		pid=${d#/proc/}
		[ "${pid}" = "$$" ] && continue
		for f in ${d}/fd/*; do
			if [ "$(readlink ${f} 2>/dev/null)" = "${LOCK_FILE}" ]; then
				out="${out} ${pid}:$(cat ${d}/comm 2>/dev/null)"
				break
			fi
		done
	done
	echo "${out}"
}

set_lock(){
	mkdir -p /tmp/upload /var/lock
	exec 9>${LOCK_FILE}
	# 等待并发操作完成；超时先清理残留旧循环再重试一次，
	# 仍失败必须写明日志（含占锁进程），不能无声失败让前端误报
	if ! try_lock_wait 15; then
		cleanup_stale_loops
		try_lock_wait 5 || {
			{ echo_date "操作失败：上一操作仍在进行。"; echo_date "占锁进程：$(lock_holders)"; echo_date "请稍等几秒再重试。"; echo DD01N05S; } > ${LOG_FILE}
			http_response "$ACTION"
			exit 1
		}
	fi
}

unset_lock(){
	flock -u 9 2>/dev/null
	exec 9>&-
}


# 端口设置：DNS 默认 5335 / API 默认 3000，基本设置页可改，存 dbus。
# 53 是系统 dnsmasq 的，不能用；两端口也不能相同。
valid_port(){
	case $1 in
		''|*[!0-9]*) return 1 ;;
	esac
	[ "$1" -ge 1 ] && [ "$1" -le 65535 ] && [ "$1" != "53" ]
}

get_ports(){
	DNS_PORT=5335
	WEB_PORT=3000
	valid_port "${adguardhome_dns_port}" && DNS_PORT=${adguardhome_dns_port}
	valid_port "${adguardhome_web_port}" && WEB_PORT=${adguardhome_web_port}
	if [ "${DNS_PORT}" = "${WEB_PORT}" ]; then
		DNS_PORT=5335
		WEB_PORT=3000
	fi
}

# 启动/保存前校验端口设置：写了非法值就明确报错，不静默改回默认值
validate_ports(){
	if [ -n "${adguardhome_dns_port}" ] && ! valid_port "${adguardhome_dns_port}"; then
		echo_date "进程启动失败：DNS 端口设置无效。"
		echo_date "端口须为 1-65535 且不能是 53。"
		return 1
	fi
	if [ -n "${adguardhome_web_port}" ] && ! valid_port "${adguardhome_web_port}"; then
		echo_date "进程启动失败：API 端口设置无效。"
		echo_date "端口须为 1-65535 且不能是 53。"
		return 1
	fi
	get_ports
	if [ -n "${adguardhome_dns_port}" ] && [ -n "${adguardhome_web_port}" ] && [ "${adguardhome_dns_port}" = "${adguardhome_web_port}" ]; then
		echo_date "进程启动失败：两端口不能相同。"
		echo_date "请改掉其中一个再重试。"
		return 1
	fi
	dbus set adguardhome_dns_port=${DNS_PORT}
	dbus set adguardhome_web_port=${WEB_PORT}
}

# 端口是否被占用：查 /proc/net/{udp,udp6,tcp,tcp6} 本地端口（busybox 无 ss，netstat 不一定有）
# $1=udp|tcp $2=端口；被占返回 0
port_in_use(){
	local hex=$(printf '%04X' "$2")
	if [ "$1" = "tcp" ]; then
		# TCP 只算 LISTEN（状态 0A），TIME_WAIT 不算占用
		awk -v p=":${hex}" '$2 ~ p"$" && $4 == "0A" {found=1} END{exit !found}' /proc/net/tcp /proc/net/tcp6 2>/dev/null
	else
		awk -v p=":${hex}" '$2 ~ p"$" {found=1} END{exit !found}' /proc/net/udp /proc/net/udp6 2>/dev/null
	fi
}

# 启动前占用检测：等旧进程释放一小会；仍被占则明确报错并返回 1，不启动、不刷屏重试
check_ports_free(){
	get_ports
	local i=0 busy_dns=0 busy_web=0
	while [ ${i} -lt 6 ]; do
		busy_dns=0; busy_web=0
		port_in_use udp ${DNS_PORT} && busy_dns=1
		port_in_use tcp ${WEB_PORT} && busy_web=1
		[ "${busy_dns}" = "0" ] && [ "${busy_web}" = "0" ] && return 0
		i=$((i + 1))
		sleep 1
	done
	[ "${busy_dns}" = "1" ] && echo_date "进程启动失败：UDP ${DNS_PORT} 被占用。"
	[ "${busy_dns}" = "1" ] && echo_date "请停掉占用该端口的服务再重试。"
	[ "${busy_web}" = "1" ] && echo_date "进程启动失败：TCP ${WEB_PORT} 被占用。"
	[ "${busy_web}" = "1" ] && echo_date "请停掉占用该端口的服务再重试。"
	return 1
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

# ---- 工作模式：takeover 接管全家 / fancyss 串联 / manual 手动 ----
FSS_CONFIG_SH=${AGH_FSS_CONFIG_SH:-/koolshare/scripts/ss_config.sh}
# fancyss 中国 DNS 相关键（ChinaDNS-NG 与 SmartDNS 两套都管，切换引擎也不丢串联）

get_mode(){
	case "${adguardhome_mode}" in
	takeover|fancyss|manual) echo "${adguardhome_mode}" ;;
	*) echo takeover ;;
	esac
}

fancyss_ready(){
	[ -x "${FSS_CONFIG_SH}" ] && [ "$(dbus get ss_basic_enable 2>/dev/null)" == "1" ]
}

# fancyss 页面保存通道：ss_config.sh <数字> start 走 apply，
# 仅 DNS 组变更时 fancyss 自行 dns-reload 热重载（代理核心/防火墙不断）；
# 老版本不支持该通道或热重载失败时回退全量 start 保证生效。
reload_fancyss(){
	if [ "${AGH_FSS_RESTART_SYNC}" == "1" ]; then
		sh "${FSS_CONFIG_SH}" "$(date +%s)" start >/dev/null 2>&1 || sh "${FSS_CONFIG_SH}" start >/dev/null 2>&1
	else
		( sh "${FSS_CONFIG_SH}" "$(date +%s)" start >/dev/null 2>&1 || sh "${FSS_CONFIG_SH}" start >/dev/null 2>&1 ) 9>&- &
	fi
}

# 当前 fancyss 中国 DNS 是否已指向 AGH（两套引擎都查）
fancyss_pointing_agh(){
	get_ports
	local smrt=$(dbus get ss_basic_smrt_chn_dns 2>/dev/null)
	local json=""
	case "${smrt}" in
	j1:*) json=$(b64_decode "${smrt#j1:}") ;;
	esac
	case "${json}" in
	*'"addr":"127.0.0.1"'*'"port":'"${DNS_PORT}"*) ;;
	*) return 1 ;;
	esac
	[ "$(dbus get ss_basic_chng_china_dns_1_chk 2>/dev/null)" == "1" ] || return 1
	[ "$(dbus get ss_basic_chng_china_net_1_typ 2>/dev/null)" == "udp" ] || return 1
	[ "$(dbus get ss_basic_chng_china_udp_1_opt 2>/dev/null)" == "99" ] || return 1
	[ "$(dbus get ss_basic_chng_china_udp_1_usr 2>/dev/null)" == "127.0.0.1:${DNS_PORT}" ] || return 1
	[ "$(dbus get ss_basic_chng_china_dns_2_chk 2>/dev/null)" == "1" ] && return 1
	[ "$(dbus get ss_basic_chng_china_dns_3_chk 2>/dev/null)" == "1" ] && return 1
	return 0
}

apply_fancyss(){
	get_ports
	if ! fancyss_ready; then
		echo_date "fancyss 未安装或未开启，串联未生效。"
		echo_date "未改动设置，请开启 fancyss 或改选模式。"
		return 1
	fi
	if fancyss_pointing_agh; then
		echo_date "fancyss 串联已生效，无需修改。"
		return 0
	fi
	local json="{\"version\":1,\"items\":[{\"id\":\"custom_udp_127.0.0.1_${DNS_PORT}\",\"proto\":\"udp\",\"provider\":\"AdGuard Home\",\"description\":\"插件串联\",\"kind\":\"custom\",\"addr\":\"127.0.0.1\",\"port\":${DNS_PORT},\"isp\":0,\"net\":\"ipv4\"}]}"
	dbus set ss_basic_smrt_chn_dns="j1:$(b64_encode "${json}")"
	dbus set ss_basic_chng_china_dns_1_chk="1"
	dbus set ss_basic_chng_china_net_1_typ="udp"
	dbus set ss_basic_chng_china_udp_1_opt="99"
	dbus set ss_basic_chng_china_udp_1_usr="127.0.0.1:${DNS_PORT}"
	dbus set ss_basic_chng_china_dns_2_chk="0"
	dbus set ss_basic_chng_china_dns_3_chk="0"
	echo_date "fancyss 串联：中国 DNS 已改指向 AGH。"
	echo_date "中国DNS-2/3 已取消勾选。"
	echo_date "正在热重载 fancyss 生效..."
	reload_fancyss
}

# fancyss 中国 DNS 是否指向当前 AGH 端口（两套引擎任一命中）。
# 只认当前端口：用户手改指向本机其他 DNS（如 MC）时不误伤其设置。
fancyss_pointing_current(){
	get_ports
	[ "$(dbus get ss_basic_chng_china_udp_1_usr 2>/dev/null)" == "127.0.0.1:${DNS_PORT}" ] && return 0
	local smrt=$(dbus get ss_basic_smrt_chn_dns 2>/dev/null)
	local json=""
	case "${smrt}" in
	j1:*) json=$(b64_decode "${smrt#j1:}") ;;
	esac
	printf '%s' "${json}" | grep -q '"addr":"127.0.0.1"' || return 1
	printf '%s' "${json}" | grep -q "\"port\":${DNS_PORT}[,}]"
}

# 关闭/切走/卸载：不走备份，删掉 fancyss 中国 DNS 全部键，
# 让 fancyss 按自身版本默认回退（前端 getDnsSnapshot 三个 chk 键
# 都不存在才整组用默认，必须删全三槽 24 键 + SmartDNS 键）。
# 当前未指向 AGH 时不动用户自己的 fancyss 设置，只清理旧备份键。
restore_fancyss(){
	dbus remove adguardhome_fancyss_dns_bak >/dev/null 2>&1
	fancyss_pointing_current || return 0
	dbus remove ss_basic_smrt_chn_dns >/dev/null 2>&1
	local i
	for i in 1 2 3; do
		dbus remove ss_basic_chng_china_dns_${i}_chk >/dev/null 2>&1
		dbus remove ss_basic_chng_china_net_${i}_typ >/dev/null 2>&1
		dbus remove ss_basic_chng_china_udp_${i}_opt >/dev/null 2>&1
		dbus remove ss_basic_chng_china_udp_${i}_usr >/dev/null 2>&1
		dbus remove ss_basic_chng_china_tcp_${i}_opt >/dev/null 2>&1
		dbus remove ss_basic_chng_china_tcp_${i}_usr >/dev/null 2>&1
		dbus remove ss_basic_chng_china_dot_${i}_opt >/dev/null 2>&1
		dbus remove ss_basic_chng_china_dot_${i}_usr >/dev/null 2>&1
	done
	echo_date "fancyss 中国 DNS 已恢复默认。"
	if fancyss_ready; then
		echo_date "正在热重载 fancyss 生效..."
		reload_fancyss
	fi
}

# 按当前模式应用/撤销；核心未就绪（无配置/未运行）时不接管、不串联，并恢复 fancyss 防断网
apply_mode(){
	get_ports
	local mode=$(get_mode)
	if [ ! -f "${CONF_FILE}" ] || [ -z "$(get_pid)" ]; then
		apply_takeover off
		restore_fancyss
		echo_date "初始化未完成，暂不应用工作模式。"
		return 0
	fi
	case "${mode}" in
	takeover)
		restore_fancyss
		echo_date "接管全家 DNS 已开启，自动走过滤。"
		apply_takeover on
		;;
	fancyss)
		apply_takeover off
		apply_fancyss
		;;
	*)
		apply_takeover off
		restore_fancyss
		echo_date "手动模式：MC/Mihomo 的 nameserver 请写 127.0.0.1:${DNS_PORT}（冒号）。"
		echo_date "注意：127.0.0.1#${DNS_PORT}（井号）是 dnsmasq 写法，MC 照抄会静默失效。"
		;;
	esac
}

set_section_key(){
	local sec=$1 key=$2 val=$3 tmp=${CONF_FILE}.tmp
	awk -v sec="${sec}" -v key="${key}" -v val="${val}" '
		/^[a-z_]+:/ { insec = ($0 ~ "^" sec ":") }
		insec && $0 ~ "^  " key ":" { sub(/:.*/, ": " val); insec = 0 }
		{ print }
	' ${CONF_FILE} > ${tmp} && mv ${tmp} ${CONF_FILE}
}



# 统计专用账号：插件页读 /control/stats 用。随机密码只存本机文件（600），
# 不进 adguardhome_ 前缀的 dbus（那个前缀会整包发给浏览器），不影响管理员账号。
# $1=force 时即使账号/凭据都在也轮换密码（stats 接口 401 自愈用）
ensure_stats_account(){
	[ -f "${CONF_FILE}" ] || return 0
	# 还没有管理员账号（未初始化）时不插手，免得干扰自动初始化
	awk -v n="${STATS_USER}" '/^users:/{u=1;next} u && /^[^ ]/{u=0} u && /- name:/ && $0 !~ ("- name: " n "$") {found=1} END{exit !found}' ${CONF_FILE} || return 0
	local has_user=0
	awk -v n="${STATS_USER}" '/^users:/{u=1;next} u && /^[^ ]/{u=0} u && $0 ~ ("- name: " n "$") {found=1} END{exit !found}' ${CONF_FILE} && has_user=1
	if [ "${has_user}" == "1" ] && [ -s "${STATS_CRED}" ] && [ "$1" != "force" ]; then
		chmod 600 "${STATS_CRED}" 2>/dev/null
		return 0
	fi
	[ -x "${PROBE_PATH}" ] || { echo_date "统计账号创建失败：探针缺失。"; return 0; }
	local pwd=$(tr -dc 'A-Za-z0-9' </dev/urandom 2>/dev/null | head -c 32)
	[ ${#pwd} -eq 32 ] || { echo_date "统计账号创建失败：随机密码失败。"; return 0; }
	local hash=$(printf '%s' "${pwd}" | ${PROBE_PATH} hashpw 2>/dev/null)
	case "${hash}" in
	'$2a$10$'*) ;;
	*) echo_date "统计账号创建失败：密码哈希失败。"; return 0 ;;
	esac
	local tmp=${CONF_FILE}.tmp
	if [ "${has_user}" == "1" ]; then
		# 账号在、凭据丢了（恢复配置等）：轮换密码
		awk -v n="${STATS_USER}" -v h="${hash}" '
			/^users:/{u=1; print; next}
			u && /^[^ ]/{u=0}
			u && $0 ~ ("- name: " n "$") {target=1; print; next}
			target && /password:/{sub(/password: .*/, "password: " h); target=0; print; next}
			{print}' ${CONF_FILE} > ${tmp} || { rm -f ${tmp}; return 0; }
	else
		grep -q "^auth_attempts:" ${CONF_FILE} || { echo_date "统计账号创建失败：配置结构异常。"; return 0; }
		awk -v n="${STATS_USER}" -v h="${hash}" '
			/^users:/{u=1}
			u && indent == "" && match($0, /^[ ]*- name:/) {indent=substr($0, 1, RLENGTH-7)}
			!done && /^auth_attempts:/{
				if (indent == "") indent="  "
				print indent "- name: " n
				print indent "  password: " h
				done=1
			}
			{print}' ${CONF_FILE} > ${tmp} || { rm -f ${tmp}; return 0; }
	fi
	mv ${tmp} ${CONF_FILE}
	printf '%s' "${pwd}" > ${STATS_CRED}.tmp && chmod 600 ${STATS_CRED}.tmp && mv ${STATS_CRED}.tmp ${STATS_CRED}
	echo_date "统计专用账号已就绪。"
}

b64_encode(){
	if which base64 >/dev/null 2>&1; then
		printf '%s' "$1" | base64 2>/dev/null | tr -d '\n'
	elif which openssl >/dev/null 2>&1; then
		printf '%s' "$1" | openssl enc -base64 -A 2>/dev/null
	elif [ -x "${PROBE_PATH}" ]; then
		printf '%s' "$1" | ${PROBE_PATH} b64 2>/dev/null | tr -d '\n'
	fi
}

# stdin 原文 -> 单行 base64（备份/日志等大文本用）
b64_encode_stream(){
	if which base64 >/dev/null 2>&1; then
		base64 2>/dev/null | tr -d '\n'
	elif which openssl >/dev/null 2>&1; then
		openssl enc -base64 -A 2>/dev/null
	elif [ -x "${PROBE_PATH}" ]; then
		${PROBE_PATH} b64 2>/dev/null | tr -d '\n'
	fi
}

b64_decode(){
	if [ -n "$1" ]; then
		local out=""
		if which base64 >/dev/null 2>&1; then
			out=$(printf '%s' "$1" | base64 -d 2>/dev/null)
		fi
		if [ -z "${out}" ] && which openssl >/dev/null 2>&1; then
			out=$(printf '%s' "$1" | openssl enc -base64 -d -A 2>/dev/null)
		fi
		if [ -z "${out}" ] && [ -x "${PROBE_PATH}" ]; then
			out=$(printf '%s' "$1" | ${PROBE_PATH} b64d 2>/dev/null)
		fi
		printf '%s' "${out}"
	fi
}

# 本机 API 请求：优先探针 agh-probe http（博通梅林固件无 curl 也能用），
# 探针缺失时回落 curl。凭据走 stdin，不进进程列表。
# $1=GET/POST $2=路径 $3=JSON(POST) $4=超时秒
# stdout: 第一行 HTTP 状态码，其余响应体；拿到响应返回 0，网络失败返回 1
agh_http(){
	get_ports
	[ -s "${STATS_CRED}" ] || return 1
	local timeout="${4:-10}"
	if [ -x "${PROBE_PATH}" ]; then
		{ printf '%s:%s\n' "${STATS_USER}" "$(cat ${STATS_CRED})"; printf '%s' "$3"; } | \
			${PROBE_PATH} http ${WEB_PORT} "$1" "$2" "${timeout}" 2>/dev/null
		return $?
	fi
	local dl=""
	if which curl >/dev/null 2>&1; then dl="curl"
	elif [ -x /koolshare/bin/curl-fancyss ]; then dl="/koolshare/bin/curl-fancyss"
	else return 1; fi
	local auth=$(b64_encode "${STATS_USER}:$(cat ${STATS_CRED})")
	[ -n "${auth}" ] || return 1
	local resp=""
	if [ "$1" == "POST" ]; then
		resp=$(printf 'header = "Authorization: Basic %s"\n' "${auth}" | ${dl} -sS --max-time "${timeout}" -K - \
			-H "Content-Type: application/json" --data "$3" -w '\n%{http_code}' "http://127.0.0.1:${WEB_PORT}$2" 2>/dev/null)
	else
		resp=$(printf 'header = "Authorization: Basic %s"\n' "${auth}" | ${dl} -sS --max-time "${timeout}" -K - \
			-w '\n%{http_code}' "http://127.0.0.1:${WEB_PORT}$2" 2>/dev/null)
	fi
	[ -z "${resp}" ] && return 1
	printf '%s\n' "$(printf '%s' "${resp}" | tail -n1)"
	printf '%s' "${resp}" | sed '$d'
}

# 同 curl -f 语义：2xx/3xx 输出响应体并返回 0，其余返回 1 不输出
agh_api(){
	local timeout="$4"
	if [ -z "${timeout}" ]; then
		if [ "$1" == "POST" ]; then timeout=10; else timeout=5; fi
	fi
	local resp
	resp=$(agh_http "$1" "$2" "$3" "${timeout}") || return 1
	[ -z "${resp}" ] && return 1
	local code=$(printf '%s' "${resp}" | head -n1)
	case "${code}" in
	2*|3*) printf '%s' "${resp}" | sed '1d' ;;
	*) return 1 ;;
	esac
}

# 同 agh_api，但不吞 HTTP 错误：正文输出到 stdout，状态码写 /tmp/agh_http_code
agh_api2(){
	local timeout="$4"
	if [ -z "${timeout}" ]; then
		if [ "$1" == "POST" ]; then timeout=30; else timeout=10; fi
	fi
	: > /tmp/agh_http_code 2>/dev/null
	local resp
	resp=$(agh_http "$1" "$2" "$3" "${timeout}") || return 1
	[ -z "${resp}" ] && return 1
	printf '%s' "$(printf '%s' "${resp}" | head -n1)" > /tmp/agh_http_code
	printf '%s' "${resp}" | sed '1d'
}

# 从 stats JSON 里抽 top 数组前 5 条，输出 key<TAB>value（key 已反转义 \" 与 \\）
# $1=JSON $2=字段名。数组元素形如 {"domain":123}，上游地址可含 ] 与转义字符，
# 故逐字符扫描跟踪字符串状态与括号深度，不能简单找第一个 ]
top_parse(){
	printf '%s' "$1" | awk -v key="\"$2\":[" '
	{
		json = json $0
	}
	END {
		i = index(json, key)
		if (i == 0) exit
		rest = substr(json, i + length(key))
		depth = 1; instr = 0; esc = 0; out = ""
		for (j = 1; j <= length(rest); j++) {
			c = substr(rest, j, 1)
			if (esc) { esc = 0; out = out c; continue }
			if (c == "\\" && instr) { esc = 1; out = out c; continue }
			if (c == "\"") instr = !instr
			if (!instr) {
				if (c == "[") depth++
				if (c == "]") { depth--; if (depth == 0) break }
			}
			out = out c
		}
		n = 0
		while (n < 5 && match(out, /"([^"]+)":[0-9.]+/)) {
			seg = substr(out, RSTART, RLENGTH)
			colon = index(seg, "\":")
			k = substr(seg, 2, colon - 2)
			v = substr(seg, colon + 2)
			gsub(/\\"/, "\"", k)
			gsub(/\\\\/, "\\", k)
			gsub(/\\\//, "/", k)
			printf "%s\t%s\n", k, v
			out = substr(out, RSTART + RLENGTH)
			n++
		}
	}'
}

# top 域名榜拼串：domain:count,domain:count（域名只允许字母数字 . - _）
top_domains_str(){
	local out="" line d c
	while IFS="$(printf '\t')" read -r d c; do
		[ -z "${d}" ] && continue
		[ -n "$(printf '%s' "${d}" | tr -d 'A-Za-z0-9._-')" ] && continue
		case "${c}" in ''|*[!0-9.]*) continue ;; esac
		[ -n "${out}" ] && out="${out},"
		out="${out}${d}:${c}"
	done <<EOF_TOP
$(top_parse "$1" "$2")
EOF_TOP
	printf '%s' "${out}"
}

# top 上游榜拼串：b64(address):value,...（地址含 : / [ ] 等字符）
top_upstreams_str(){
	local out="" d c
	while IFS="$(printf '\t')" read -r d c; do
		[ -z "${d}" ] && continue
		case "${c}" in ''|*[!0-9.]*) continue ;; esac
		[ -n "${out}" ] && out="${out},"
		out="${out}$(b64_encode "${d}"):${c}"
	done <<EOF_TOP
$(top_parse "$1" "$2")
EOF_TOP
	printf '%s' "${out}"
}

# 通用：前端把 JSON 用 base64 放 adguardhome_payload_b64，后端解码后 POST 到 $1
payload_post(){
	local body=$(b64_decode "${adguardhome_payload_b64}")
	dbus remove adguardhome_payload_b64 >/dev/null 2>&1
	case "${body}" in
	'{'*) ;;
	*) http_response "ERROR: 请求数据异常，请刷新页面重试"; return ;;
	esac
	local resp=$(agh_api2 POST "$1" "${body}" "${2:-30}")
	local code=$(cat /tmp/agh_http_code 2>/dev/null)
	if [ "${code}" == "200" ]; then
		http_response "ok"
		return 0
	elif [ -n "${resp}" ]; then
		http_response "ERROR: $(printf '%s' "${resp}" | head -c 300)"
	else
		http_response "ERROR: 操作失败，AdGuard Home 可能未运行"
	fi
	return 1
}

# 通用：GET $1 的 JSON 整体 base64 单行返回前端解析（避开多行/特殊字符传输问题）
json_b64_get(){
	local resp=$(agh_api2 GET "$1" "" 10)
	local code=$(cat /tmp/agh_http_code 2>/dev/null)
	if [ "${code}" == "200" ] && [ -n "${resp}" ]; then
		http_response "$(b64_encode "${resp}")"
	else
		http_response "ERROR: 读取失败，AdGuard Home 可能未运行"
	fi
}

json_num(){
	printf '%s' "$2" | sed -n "s/.*\"$1\":\\([0-9.]*\\).*/\\1/p" | head -n1
}

stats_info(){
	if [ -z "$(get_pid)" ]; then
		http_response "ERROR: AdGuard Home 未运行，暂无统计"
		return
	fi
	local json=$(agh_api2 GET /control/stats "" 5)
	case "$(cat /tmp/agh_http_code 2>/dev/null)" in
	401|403)
		# 统计账号密码对不上（恢复/手改配置）：重建账号，重启核心使新密码生效后重试一次
		ensure_stats_account force
		close_agh_process
		start_agh_process >/dev/null 2>&1
		json=$(agh_api2 GET /control/stats "" 5)
		;;
	esac
	if [ -z "${json}" ] || [ "$(cat /tmp/agh_http_code 2>/dev/null)" != "200" ]; then
		http_response "ERROR: 统计读取失败，请重启插件后再看"
		return
	fi
	local q=$(json_num num_dns_queries "${json}"); [ -z "${q}" ] && q=0
	local b=$(json_num num_blocked_filtering "${json}"); [ -z "${b}" ] && b=0
	local safe=$(json_num num_replaced_safebrowsing "${json}"); [ -z "${safe}" ] && safe=0
	local parent=$(json_num num_replaced_parental "${json}"); [ -z "${parent}" ] && parent=0
	local avg=$(json_num avg_processing_time "${json}"); [ -z "${avg}" ] && avg=0
	local rate=$(awk -v q="${q}" -v b="${b}" 'BEGIN{ if (q>0) printf "%.1f", b*100/q; else printf "0.0" }')
	local avg_ms=$(awk -v a="${avg}" 'BEGIN{ printf "%d", a*1000+0.5 }')
	local tq=$(top_domains_str "${json}" top_queried_domains)
	local tb=$(top_domains_str "${json}" top_blocked_domains)
	local tu=$(top_upstreams_str "${json}" top_upstreams_responses)
	local ta=$(top_upstreams_str "${json}" top_upstreams_avg_time)
	# 今日拦截：blocked_filtering 按小时分桶，取近 24 桶求和（天粒度取最后 1 桶）
	local today=$(printf '%s' "${json}" | awk '
		{ s=s $0 }
		END{
			if (!match(s, /"blocked_filtering":\[[0-9,]*\]/)) exit
			arr=substr(s,RSTART,RLENGTH)
			sub(/"blocked_filtering":\[/,"",arr); sub(/\]$/,"",arr)
			if (arr=="") { print 0; exit }
			n=split(arr,a,",")
			units=(s ~ /"time_units":"days"/) ? 1 : 24
			sum=0; for(i=n-units+1;i<=n;i++) if(i>=1) sum+=a[i]
			print sum
		}')
	http_response "${q}|${b}|${rate}|${avg_ms}|${safe}|${parent}|${tq}|${tb}|${tu}|${ta}|${today}"
}

rules_info(){
	# 走 API 拿过滤状态（含规则列表与自定义规则），JSON 整体 base64 返回前端解析；
	# 旧版解析 yaml 文本在真机上列表为空（疑似多行响应传输被截断），不再用。
	json_b64_get /control/filtering/status
}

filter_add(){
	# 添加订阅要下载规则文件，可能要一两分钟
	payload_post /control/filtering/add_url 180
}

cleanup_orphan_filters(){
	# AGH 删订阅只把规则文件改名 <id>.txt.old 不真删，残留一直占闪存。
	# 按 yaml 中 filters/whitelist_filters 的 id 清理孤儿文件；
	# 解析对不上（条目数与 id 数不一致/无 filters 段）时一个都不删。
	local fdir="${CONF_DIR}/data/filters"
	[ -f "${CONF_FILE}" ] && [ -d "${fdir}" ] || return 0
	# 注意：local 与赋值必须分开写，合写会吞掉 awk 的失败状态
	local ids
	ids=$(awk '
		/^filters:/{sec=1; seen=1; next}
		/^whitelist_filters:/{sec=1; next}
		sec && /^[^ ]/{sec=0}
		sec && /^  - enabled:/{entries++}
		sec && /^    id: [0-9]+[ ]*$/{ids=ids" "$2; got++}
		END{
			if (!seen) exit 1
			if (entries != got) exit 1
			print ids
		}' "${CONF_FILE}") || return 0
	local removed=0 f base fid
	for f in "${fdir}"/*.txt "${fdir}"/*.txt.old; do
		[ -f "${f}" ] || continue
		base=${f##*/}
		fid=${base%%.*}
		case "${fid}" in ''|*[!0-9]*) continue ;; esac
		case " ${ids} " in
			*" ${fid} "*) ;;
			*) rm -f "${f}" && removed=$((removed+1)) ;;
		esac
	done
	[ "${removed}" -gt 0 ] && echo_date "已清理残留规则文件 ${removed} 个。"
	return 0
}

filter_remove(){
	if payload_post /control/filtering/remove_url 30; then
		# 等核心把配置写完再扫，避免误删
		sleep 1
		cleanup_orphan_filters >>${LOG_FILE} 2>&1
	fi
}

user_rules_save(){
	payload_post /control/filtering/set_rules 30
}

dns_info(){
	json_b64_get /control/dns_info
}

dns_save(){
	payload_post /control/dns_config 60
}

allow_domain(){
	# 仪表盘被拦截榜单「放行」：把 @@||域名^ 追加进自定义规则（去重）
	local body=$(b64_decode "${adguardhome_payload_b64}")
	dbus remove adguardhome_payload_b64 >/dev/null 2>&1
	local domain=$(printf '%s' "${body}" | sed -n 's/.*"domain"[ ]*:[ ]*"\([^"]*\)".*/\1/p' | head -n1)
	case "${domain}" in ''|.*|*..*|*[!A-Za-z0-9._-]*) http_response "ERROR: 域名异常"; return ;; esac
	local rule="@@||${domain}^"
	local rules=""
	[ -f "${CONF_FILE}" ] && rules=$(awk '
		BEGIN{q=sprintf("%c",39)}
		/^user_rules:/{sec=1; next}
		sec && /^[^ ]/{sec=0}
		sec && /^  - /{
			line=$0; sub(/^  - /,"",line)
			if (substr(line,1,1)==q && substr(line,length(line),1)==q) { line=substr(line,2,length(line)-2); gsub(q q,q,line) }
			else if (line ~ /^".*"$/) { line=substr(line,2,length(line)-2) }
			print line
		}' "${CONF_FILE}")
	if printf '%s\n' "${rules}" | grep -Fxq "${rule}"; then
		http_response "exists"
		return
	fi
	local json='{"rules":[' first=1 r
	local oldifs=${IFS}
	set -f
	IFS='
'
	for r in ${rules}; do
		IFS=${oldifs}
		[ -z "${r}" ] && { IFS='
'; continue; }
		[ ${first} -eq 0 ] && json="${json},"
		json="${json}\"$(json_escape "${r}")\""
		first=0
		IFS='
'
	done
	IFS=${oldifs}
	set +f
	[ ${first} -eq 0 ] && json="${json},"
	json="${json}\"$(json_escape "${rule}")\"]}"
	local resp=$(agh_api2 POST /control/filtering/set_rules "${json}" 30)
	local code=$(cat /tmp/agh_http_code 2>/dev/null)
	if [ "${code}" == "200" ]; then
		http_response "ok"
	elif [ -n "${resp}" ]; then
		http_response "ERROR: $(printf '%s' "${resp}" | head -c 300)"
	else
		http_response "ERROR: 放行失败，AdGuard Home 可能未运行"
	fi
}

upstream_test(){
	# 测试上游文本框当前值（未保存也可测）：DoH 发真实 DNS 查询测延迟，
	# 纯 IP/udp:// 用探针 UDP 查询，tls/quic/tcp/sdns 不支持测试。
	# 返回单行：序号|ok/fail/skip|毫秒;序号|...（最多 8 条，单条 5 秒封顶）
	local text=$(b64_decode "${adguardhome_payload_b64}")
	dbus remove adguardhome_payload_b64 >/dev/null 2>&1
	local dl=""
	if which curl >/dev/null 2>&1; then dl="curl"
	elif [ -x /koolshare/bin/curl-fancyss ]; then dl="/koolshare/bin/curl-fancyss"; fi
	local ca=""
	if [ -f /etc/ssl/certs/ca-certificates.crt ]; then ca="--cacert /etc/ssl/certs/ca-certificates.crt"
	elif [ -f ${CONF_DIR}/ca-certificates.crt ]; then ca="--cacert ${CONF_DIR}/ca-certificates.crt"; fi
	local out="" idx=0 line srv res ms host port probe_out sep cr code tt
	local oldifs=${IFS}
	set -f
	IFS='
'
	for line in ${text}; do
		IFS=${oldifs}
		line=$(printf '%s' "${line}" | tr -d '\r' | sed 's/^[ ]*//;s/[ ]*$//')
		[ -z "${line}" ] && { IFS='
'; continue; }
		[ ${idx} -ge 8 ] && break
		srv="${line}"
		case "${srv}" in '[/'*']'*) srv=${srv#*]} ;; esac
		res="fail"; ms=0
		case "${srv}" in
		https://*)
			if [ -z "${dl}" ]; then
				# 本机无 curl 测不了 DoH（探针无 TLS），明确标注而非误报不通
				res="nocurl"
			elif [ -n "${dl}" ]; then
				sep='?'
				case "${srv}" in *'?'*) sep='&' ;; esac
				cr=$(${dl} -s -o /dev/null --max-time 5 --connect-timeout 5 ${ca} -H 'accept: application/dns-message' -w '%{http_code} %{time_total}' "${srv}${sep}dns=AAABAAABAAAAAAAAA3d3dwViYWlkdQNjb20AAAEAAQ" 2>/dev/null)
				code=${cr%% *}; tt=${cr##* }
				if [ "${code}" == "200" ]; then
					res="ok"
					ms=$(awk -v t="${tt}" 'BEGIN{m=int(t*1000); if(m<1)m=1; print m}')
				fi
			fi
			;;
		tls://*|quic://*|tcp://*|sdns://*)
			res="skip"
			;;
		*)
			host="${srv#udp://}"
			port=53
			case "${host}" in
			'['*']'*)
				port=${host##*:}; host=${host#\[}; host=${host%%\]*}
				case "${port}" in ''|*[!0-9]*) port=53 ;; esac
				;;
			*:*)
				port=${host##*:}
				case "${port}" in ''|*[!0-9]*) port=53 ;; *) host=${host%:*} ;; esac
				;;
			esac
			case "${host}" in
			''|*[!A-Za-z0-9._:-]*) res="fail" ;;
			*)
				if [ -x "${PROBE_PATH}" ]; then
					probe_out=$(${PROBE_PATH} query "${host}" "${port}" www.baidu.com 2>/dev/null)
					if [ $? -eq 0 ] && [ -n "${probe_out}" ]; then
						res="ok"
						ms=$(printf '%s' "${probe_out}" | sed -n 's/.*ms=\([0-9]*\).*/\1/p')
						[ -z "${ms}" ] && ms=1
					fi
				fi
				;;
			esac
			;;
		esac
		[ -n "${out}" ] && out="${out};"
		out="${out}${idx}|${res}|${ms}"
		idx=$((idx+1))
		IFS='
'
	done
	IFS=${oldifs}
	set +f
	if [ ${idx} -eq 0 ]; then
		http_response "ERROR: 上游为空"
	else
		http_response "${out}"
	fi
}

filter_lookup(){
	# $1=id；输出 enabled|name|url
	awk -v want="$1" '
		function emit(){ if (id == want) printf "%s|%s|%s", enabled, name, url }
		/^filters:/{sec=1; next}
		sec && /^[^ ]/{emit(); sec=0; id=""; next}
		sec && /- enabled:/{emit(); enabled=$3; url=""; name=""; id=""; next}
		sec && /^    url:/{sub(/^    url:[ ]*/, ""); url=$0; next}
		sec && /^    name:/{sub(/^    name:[ ]*/, ""); name=$0; next}
		sec && /^    id:/{sub(/^    id:[ ]*/, ""); id=$0; next}
		END{ if (sec) emit() }
	' ${CONF_FILE}
}

filter_toggle(){
	local fid="${adguardhome_filter_id}" fen="${adguardhome_filter_enabled}"
	case "${fid}" in ''|*[!0-9]*) http_response "ERROR: 规则编号异常"; return ;; esac
	case "${fen}" in 0|1) ;; *) http_response "ERROR: 开关值异常"; return ;; esac
	local info=$(filter_lookup "${fid}")
	if [ -z "${info}" ]; then
		http_response "ERROR: 没找到这条规则，请刷新页面"
		return
	fi
	local rname=$(printf '%s' "${info}" | cut -d'|' -f2)
	local rurl=$(printf '%s' "${info}" | cut -d'|' -f3-)
	local en_json=false; [ "${fen}" == "1" ] && en_json=true
	local body="{\"url\":\"$(json_escape "${rurl}")\",\"data\":{\"name\":\"$(json_escape "${rname}")\",\"url\":\"$(json_escape "${rurl}")\",\"enabled\":${en_json}}}"
	if agh_api POST /control/filtering/set_url "${body}" 15 >/dev/null; then
		http_response "ok"
	else
		http_response "ERROR: 规则开关失败，AdGuard Home 可能未运行"
	fi
}

filter_refresh_run(){
	# 规则下载在路由器上可能要几分钟，后台跑，前端轮询结果文件
	if agh_api POST /control/filtering/refresh '{"whitelist":false}' 600 >/dev/null; then
		cleanup_orphan_filters >>${LOG_FILE} 2>&1
		echo "ok" > /tmp/upload/agh_filter_refresh.txt
	else
		echo "ERROR: 规则更新失败，请检查网络后重试" > /tmp/upload/agh_filter_refresh.txt
	fi
	echo "AGHREFRESH_DONE" >> /tmp/upload/agh_filter_refresh.txt
}

filter_refresh(){
	mkdir -p /tmp/upload
	true > /tmp/upload/agh_filter_refresh.txt
	sh /koolshare/scripts/adguardhome_config.sh __filter_refresh_run >/dev/null 2>&1 </dev/null 9>&- &
	http_response "started"
}

apply_config(){
	get_ports
	if [ ! -f "${CONF_FILE}" ]; then
		echo_date "首次启动：核心将自动生成默认配置。"
		return
	fi
	local line=$(awk -v k="\""${key}"\"" 'index($0,k){f=1} f{print} f && /}/{exit}' "${UPDATE_INDEX_TMP}" | tr -d "
")
	local cur_dns=$(grep -m1 "^  port:" ${CONF_FILE} | awk '{print $2}')
	if [ -n "${cur_web}" ] && [ "${cur_web}" != "${WEB_PORT}" ]; then
		echo_date "已将 API 端口由 ${cur_web} 校正为 ${WEB_PORT}。"
	fi
	if [ -n "${cur_dns}" ] && [ "${cur_dns}" != "${DNS_PORT}" ]; then
		echo_date "已将 DNS 端口由 ${cur_dns} 校正为 ${DNS_PORT}。"
	fi
	# API 只绑本机：面板走本机 API，局域网不暴露；老配置 0.0.0.0 升级自动修正
	sed -i "s|address: [0-9.]*:[0-9]*|address: 127.0.0.1:${WEB_PORT}|" ${CONF_FILE}
	sed -i "s|^  port: [0-9]*|  port: ${DNS_PORT}|" ${CONF_FILE}
	# 查询日志不要了：强制关闭并清掉旧日志文件，免得一直涨占空间
	set_section_key querylog enabled false
	set_section_key querylog file_enabled false
	rm -f ${CONF_DIR}/data/querylog.json ${CONF_DIR}/data/querylog.json.1
	# 统计写死开启（仪表盘靠它），老用户关过的升级后自动打开；时长按设置，默认 24h
	local stats_ivl=$(dbus get adguardhome_stats_interval)
	case "${stats_ivl}" in 24h|7d|30d) ;; *) stats_ivl=24h ;; esac
	set_section_key statistics enabled true
	set_section_key statistics interval ${stats_ivl}
	# 规则自动更新间隔（小时），基本设置可选，默认 24
	local filt_ivl=$(dbus get adguardhome_filter_interval)
	case "${filt_ivl}" in 6|12|24|72) ;; *) filt_ivl=24 ;; esac
	set_section_key filtering filters_update_interval ${filt_ivl}
	ensure_stats_account
}

detect_running_status(){
	local BINNAME=$1
	local PID=""
	local i=60
	get_ports
	# 进程出现不算成功：还要 DNS 端口真正监听，配置损坏时进程起又退不能误报
	while [ $i -gt 0 ]; do
		PID=$(pidof ${BINNAME} | awk '{print $1}')
		if [ -n "${PID}" ] && port_in_use udp ${DNS_PORT}; then
			echo_date "AdGuard Home 启动成功，pid：${PID}"
			return 0
		fi
		usleep 250000
		i=$((i - 1))
	done
	if [ -n "${PID}" ]; then
		echo_date "进程启动失败：DNS 端口 ${DNS_PORT} 未监听。"
	else
		echo_date "进程启动失败：核心进程未运行。"
	fi
	echo_date "请查看核心日志排查配置或端口占用。"
	return 1
}

check_status(){
	local AGH_PID=$(pidof ${BIN_NAME} | awk '{print $1}')
	get_ports
	if [ "${adguardhome_enable}" == "1" ]; then
		if [ -n "${AGH_PID}" ] && port_in_use udp ${DNS_PORT}; then
			local ret="AdGuard Home 进程运行正常！（PID：${AGH_PID}，DNS ${DNS_PORT} / API ${WEB_PORT}）"
		elif [ -n "${AGH_PID}" ]; then
			local ret="AdGuard Home 进程运行中，但 DNS 端口 ${DNS_PORT} 未监听！"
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
	cap_core_log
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
	local flash_mb=$(du -sk ${CONF_DIR} /koolshare/bin/AdGuardHome /koolshare/bin/agh-probe 2>/dev/null | awk '{s+=$1} END {if (s>0) printf "%.1f", s/1024}')
	[ -z "${flash_mb}" ] && flash_mb="-"
	local filter_epoch=0
	if [ -n "${newest}" ]; then
		filter_epoch=$(date -r "${newest}" "+%s" 2>/dev/null)
		[ -z "${filter_epoch}" ] && filter_epoch=0
	fi
	if [ -z "${AGH_PID}" ]; then
		http_response "-|-|-|${disk_str}|${filter_str}|-|${flash_mb}|${filter_epoch}"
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
		local t1=$(awk '{print $1}' /proc/uptime)
		if ${probe_cmd} >/dev/null 2>&1; then
			local t2=$(awk '{print $1}' /proc/uptime)
			latency=$(awk -v a="${t1}" -v b="${t2}" 'BEGIN{ ms=int((b-a)*1000); if (ms<1) ms=1; print ms }')
		fi
	fi
	http_response "${mem_str}|${cpu_str}|${up_str}|${disk_str}|${filter_str}|${latency}|${flash_mb}|${filter_epoch}"
}

dns_probe(){
	local out=/tmp/agh_probe_out.bin
	rm -f ${out}
	{ printf "$1"; sleep 1; } | nc -u -w 2 127.0.0.1 ${DNS_PORT} > ${out} 2>/dev/null
	[ -s ${out} ] && od -An -tx1 ${out} 2>/dev/null | tr -d ' \n'
	rm -f ${out}
}

# ---- 一键诊断（只读）：流量路径哪环断了 ----
# 全部只读：不改配置、不重启服务。读不到的信息显示未检测到，不误报。
diag_path() {
	get_ports
	local mode=$(get_mode)
	# 模式与环境一致性
	case "${mode}" in
	fancyss)
		if [ ! -x "${FSS_CONFIG_SH}" ]; then
			echo "✗ 模式无效：选了 fancyss 串联，但系统未检测到 fancyss，串联不会生效（请改接管全家或手动）"
		elif [ "$(dbus get ss_basic_enable 2>/dev/null)" != "1" ]; then
			echo "⚠ 模式为 fancyss 串联，但 fancyss 未开启，串联暂未生效"
		elif fancyss_pointing_agh; then
			echo "✓ fancyss 中国 DNS 已指向 AGH（127.0.0.1:${DNS_PORT}）"
		else
			echo "✗ fancyss 中国 DNS 未指向 AGH（应为 127.0.0.1:${DNS_PORT}，中国DNS-2/3 需取消勾选）"
		fi
		;;
	takeover)
		if [ -f "${DNSMASQ_ADD}" ] && grep -q "^server=127.0.0.1#${DNS_PORT}$" "${DNSMASQ_ADD}" 2>/dev/null; then
			echo "✓ dnsmasq 已转发至 AGH（server=127.0.0.1#${DNS_PORT}）"
		else
			echo "✗ 接管未生效：dnsmasq 转发配置缺失（应有 server=127.0.0.1#${DNS_PORT}）"
		fi
		;;
	manual)
		echo "ℹ️ 手动模式：插件不改 DNS，需自行指向 AGH（MC nameserver 写 127.0.0.1:${DNS_PORT} 冒号）"
		;;
	esac
	# dnsmasq servers-file 上游指向（接管时应被 no-resolv 覆盖，仅作参考）
	local sf=""
	if [ -f /tmp/resolv.dnsmasq ]; then
		sf=$(grep '^server=' /tmp/resolv.dnsmasq 2>/dev/null | head -n 3 | sed 's/^server=//' | tr '\n' ' ')
		[ -z "${sf}" ] && sf=$(grep '^nameserver' /tmp/resolv.dnsmasq 2>/dev/null | head -n 3 | awk '{print $2}' | tr '\n' ' ')
	fi
	if [ -n "${sf}" ]; then
		echo "ℹ️ dnsmasq 上游（servers-file）：${sf}"
	fi
	# MC3/Mihomo 配置格式检查：nameserver 写井号会静默查 dnsmasq
	local mc_found="" mc_bad="" mc_good="" d f
	for f in /koolshare/mc3/yaml_dns/*.yaml /koolshare/mc3/yaml_use/*.yaml /koolshare/mc3/yaml_basic/*.yaml; do
		[ -f "${f}" ] || continue
		mc_found=1
		grep -q "127\.0\.0\.1#${DNS_PORT}" "${f}" 2>/dev/null && mc_bad="${f}"
		grep -q "127\.0\.0\.1:${DNS_PORT}" "${f}" 2>/dev/null && mc_good="${f}"
	done
	for d in /koolshare/merlinclash /koolshare/clash /jffs/merlinclash /koolshare/configs/merlinclash; do
		[ -d "${d}" ] || continue
		for f in $(find "${d}" -maxdepth 3 -type f -name '*.yaml' 2>/dev/null | head -n 40) $(find "${d}" -maxdepth 3 -type f -name '*.yml' 2>/dev/null | head -n 40) $(find "${d}" -maxdepth 3 -type f -name '*.conf' 2>/dev/null | head -n 40); do
			mc_found=1
			grep -q "127\.0\.0\.1#${DNS_PORT}" "${f}" 2>/dev/null && mc_bad="${f}"
			grep -q "127\.0\.0\.1:${DNS_PORT}" "${f}" 2>/dev/null && mc_good="${f}"
		done
	done
	if [ -n "${mc_bad}" ]; then
		echo "✗ MC 配置写了 127.0.0.1#${DNS_PORT}（井号）：Mihomo 不认此格式会静默查 dnsmasq，请改冒号 127.0.0.1:${DNS_PORT}"
	elif [ -n "${mc_good}" ]; then
		echo "✓ MC 配置已指向 AGH（127.0.0.1:${DNS_PORT} 冒号格式正确）"
	elif [ -n "${mc_found}" ]; then
		echo "⚠ 检测到 MC 配置，但未找到指向 AGH 的 nameserver（应为 127.0.0.1:${DNS_PORT}）"
	else
		echo "ℹ️ 未检测到 MC3/Mihomo 配置（跳过格式检查）"
	fi
	# 经 MC3 DNS(23453) 与直查 AGH 对比：直查先确认被拦，再比
	if [ "${AGH_DIRECT_BLOCKED}" = "1" ] && [ -x "${PROBE_PATH}" ]; then
		local hex23453=$(printf '%04X' 23453)
		if grep -q ":${hex23453} " /proc/net/udp 2>/dev/null || grep -q ":${hex23453} " /proc/net/udp6 2>/dev/null; then
			local pd=$(${PROBE_PATH} ${DNS_PORT} zzsync90210.hm.baidu.com 2>/dev/null)
			local rd=$(printf '%s' "${pd}" | tr ' ' '\n' | grep '^rcode=' | cut -d= -f2)
			local ipd=$(printf '%s' "${pd}" | tr ' ' '\n' | grep '^addr=' | cut -d= -f2)
			if [ "${rd}" != "3" ] && [ "${ipd}" != "0.0.0.0" ]; then
				echo "ℹ️ 对比域名直查 AGH 未被拦截，跳过 MC 对比"
			else
				local pm=$(${PROBE_PATH} 23453 zzsync90210.hm.baidu.com 2>/dev/null)
				local rm=$(printf '%s' "${pm}" | tr ' ' '\n' | grep '^rcode=' | cut -d= -f2)
				local ipm=$(printf '%s' "${pm}" | tr ' ' '\n' | grep '^addr=' | cut -d= -f2)
				case "${ipm}" in
				198.18.*|198.19.*)
					echo "ℹ️ 经 MC DNS 返回 Fake-IP（${ipm}），该域名未走真实 DNS，无法对比（不代表没送到 AGH）"
					;;
				*)
					if [ -z "${pm}" ]; then
						echo "⚠ 经 MC DNS(23453) 查询无应答，无法对比"
					elif [ "${rm}" = "3" ] || [ "${ipm}" = "0.0.0.0" ]; then
						echo "✓ 经 MC DNS 查询广告域名已被拦截，MC 路径已送到 AGH"
					else
						echo "✗ 直查 AGH 被拦、经 MC DNS(23453) 返回真实地址：MC 查询没送到 AGH（查 nameserver 冒号格式/劫持）"
					fi
					;;
				esac
			fi
		else
			echo "ℹ️ MC DNS 端口 23453 未监听（MC 未运行或端口不同，跳过对比）"
		fi
	fi
	# MC 劫持计数器：链入口有包但 REDIRECT 为 0 = 劫持未命中
	if which iptables >/dev/null 2>&1; then
		local nat=$(iptables -t nat -L PREROUTING -n -v -x 2>/dev/null)
		if printf '%s' "${nat}" | grep -q 'mc3_DNS'; then
			local entry=$(printf '%s' "${nat}" | awk '$3=="mc3_DNS"{s+=$1} END{print s+0}')
			local redir=$(iptables -t nat -L mc3_DNS -n -v -x 2>/dev/null | awk '$3=="REDIRECT"{s+=$1} END{print s+0}')
			local dnat_first=$(printf '%s' "${nat}" | awk 'NR>2 && $3!=""{print $3; exit}')
			if [ "${redir}" -gt 0 ] 2>/dev/null; then
				echo "✓ MC DNS 劫持已命中（REDIRECT 计数 ${redir}）"
			elif [ "${entry}" -gt 0 ] 2>/dev/null; then
				if [ "${dnat_first}" = "mc3_ipsec_dns" ]; then
					echo "✗ MC 劫持未命中：PREROUTING 首条 mc3_ipsec_dns 先 DNAT 截胡，mc3_DNS REDIRECT 计数为 0"
				else
					echo "⚠ MC 劫持未命中：mc3_DNS 入口有包（${entry}）但 REDIRECT 计数为 0（刚重启计数清零属正常，用一会再测）"
				fi
			else
				echo "ℹ️ MC 劫持计数为 0（刚启动或暂无设备查询，用一会再测）"
			fi
		fi
	fi
}

self_check(){
	true > /tmp/upload/agh_selfcheck.txt
	sh /koolshare/scripts/adguardhome_config.sh __selfcheck_run >>/tmp/upload/agh_selfcheck.txt 2>&1 </dev/null 9>&- &
	http_response "started"
}

self_check_run(){
	get_ports
	AGH_DIRECT_BLOCKED=0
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
				AGH_DIRECT_BLOCKED=1
				echo "✓ 广告域名拦截生效（doubleclick.net 返回 NXDOMAIN）"
			elif [ -n "${p2}" ] && [ -n "${a2}" ] && [ "${a2}" != "0" ] && [ "${ip2}" == "0.0.0.0" ]; then
				AGH_DIRECT_BLOCKED=1
				echo "✓ 广告域名拦截生效（doubleclick.net 已被拦截）"
			elif [ -z "${p2}" ]; then
				echo "✗ 广告域名测试无应答"
			else
				echo "✗ 广告域名未被拦截（doubleclick.net 返回了真实地址）"
			fi
		elif which nc >/dev/null 2>&1; then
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
				AGH_DIRECT_BLOCKED=1
				echo "✓ 广告域名拦截生效（doubleclick.net 返回 NXDOMAIN）"
			elif [ -n "${resp2}" ] && [ "${anc2}" != "0000" ] && [ "${last8}" == "00000000" ]; then
				AGH_DIRECT_BLOCKED=1
				echo "✓ 广告域名拦截生效（doubleclick.net 已被拦截）"
			elif [ -z "${resp2}" ]; then
				echo "✗ 广告域名测试无应答"
			else
				echo "✗ 广告域名未被拦截（doubleclick.net 返回了真实地址）"
			fi
		else
			echo "✗ 缺少查询工具，无法实测"
		fi
	fi
	diag_path
	echo "AGHCHECK_DONE"
}

# 查看日志：插件操作日志 + 核心日志各最后 100 行，base64 单行返回前端弹窗
# （群友反馈问题不用 SSH；核心日志在 /tmp/upload/adguardhome_core.txt）
log_tail(){
	local out=$({
		echo "AdGuard Home 插件 v$(dbus get adguardhome_version 2>/dev/null)（平台 $(dbus get adguardhome_platform 2>/dev/null)）"
		echo
		echo "===== 插件操作日志（最后 100 行）====="
		if [ -s "${LOG_FILE}" ]; then
			tail -n 100 "${LOG_FILE}" | grep -v '^DD01N05S$'
		else
			echo "（暂无操作日志）"
		fi
		echo
		echo "===== AdGuard Home 核心日志（最后 100 行）====="
		if [ -s "${CORE_LOG}" ]; then
			tail -n 100 "${CORE_LOG}"
		else
			echo "（暂无核心日志，核心可能还没启动过）"
		fi
	} | head -c 60000 | b64_encode_stream)
	if [ -n "${out}" ]; then
		http_response "${out}"
	else
		http_response "ERROR: 日志读取失败"
	fi
}

backup_config(){
	if [ -f "${CONF_FILE}" ]; then
		# yaml 原文多行带引号，经 http_response 包 JSON 会坏；base64 单行传，前端解码
		# 末尾附一行注释存插件设置（模式/守护/端口/统计/规则间隔），恢复时解析；
		# 注释行对 yaml 无害，旧版恢复也会忽略
		local _m=$(dbus get adguardhome_mode) _w=$(dbus get adguardhome_watchdog)
		local _dp=$(dbus get adguardhome_dns_port) _wp=$(dbus get adguardhome_web_port)
		local _si=$(dbus get adguardhome_stats_interval) _fi=$(dbus get adguardhome_filter_interval)
		http_response "$({ cat ${CONF_FILE}; echo "# agh-plugin-settings: mode=${_m} watchdog=${_w} dns_port=${_dp} web_port=${_wp} stats_interval=${_si} filter_interval=${_fi}"; } | b64_encode_stream)"
	else
		http_response "ERROR: 尚无配置文件，请先开启插件完成自动初始化"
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
	# 后台执行恢复+重启：同步跑会堵住 httpd 请求，前端卡在最后一块不动
	( restore_apply_run ) >/dev/null 2>&1 &
}

restore_apply_run(){
	{
		echo_date "开始恢复 AdGuard Home 配置..."
		if [ ! -s /tmp/agh_restore.b64 ]; then
			echo_date "恢复失败：没有收到上传内容！"
		else
			if which base64 >/dev/null 2>&1; then
				base64 -d /tmp/agh_restore.b64 > /tmp/agh_restore.yaml 2>/dev/null
			else
				openssl enc -base64 -d -A -in /tmp/agh_restore.b64 -out /tmp/agh_restore.yaml 2>/dev/null
			fi
			if [ -s /tmp/agh_restore.yaml ] && grep -q "^dns:" /tmp/agh_restore.yaml && grep -q "^http:" /tmp/agh_restore.yaml; then
				mkdir -p ${CONF_DIR}
				# 备份含插件设置行则解析还原（旧纯 yaml 备份无此行，保持当前设置）
				local _set=$(grep -m1 "^# agh-plugin-settings:" /tmp/agh_restore.yaml)
				if [ -n "${_set}" ]; then
					sed -i "/^# agh-plugin-settings:/d" /tmp/agh_restore.yaml
					local _kv _k _v
					for _kv in ${_set#*:}; do
						_k=${_kv%%=*}; _v=${_kv#*=}
						case "${_k}" in
							mode) case "${_v}" in takeover|fancyss|manual) dbus set adguardhome_mode=${_v} ;; esac ;;
							watchdog) case "${_v}" in 0|1) dbus set adguardhome_watchdog=${_v} ;; esac ;;
							dns_port) valid_port "${_v}" && dbus set adguardhome_dns_port=${_v} ;;
							web_port) valid_port "${_v}" && dbus set adguardhome_web_port=${_v} ;;
							stats_interval) case "${_v}" in 24h|7d|30d) dbus set adguardhome_stats_interval=${_v} ;; esac ;;
							filter_interval) case "${_v}" in 6|12|24|72) dbus set adguardhome_filter_interval=${_v} ;; esac ;;
						esac
					done
					echo_date "已还原备份中的插件设置（模式/端口等）。"
				fi
				# 先停核心再换配置，防止旧进程退出时把内存里的旧配置写回覆盖
				close_agh_process
				rm -f ${STATS_CRED}
				mv /tmp/agh_restore.yaml ${CONF_FILE}
				echo_date "配置已恢复，正在重启 AdGuard Home..."
				dbus set adguardhome_enable=1
				start_agh
			else
				echo_date "恢复失败：文件内容不像 AGH 配置。"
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

# 核心日志只留尾巴排障：超 1MB 截到最后 256KB（原地截断，核心的 fd 不失效）
cap_core_log(){
	[ -f "${CORE_LOG}" ] || return 0
	local size=$(wc -c < "${CORE_LOG}" 2>/dev/null | tr -d ' ')
	[ -n "${size}" ] && [ "${size}" -gt 1048576 ] || return 0
	tail -c 262144 "${CORE_LOG}" > /tmp/agh_core_tail.tmp 2>/dev/null && cat /tmp/agh_core_tail.tmp > "${CORE_LOG}"
	rm -f /tmp/agh_core_tail.tmp
}

start_log_cap_loop(){
	[ -f /tmp/adguardhome_logcap.pid ] && kill $(cat /tmp/adguardhome_logcap.pid) >/dev/null 2>&1
	( while [ "$(dbus get adguardhome_enable)" == "1" ]; do sleep 300; cap_core_log; done ) >/dev/null 2>&1 9>&- &
	echo $! > /tmp/adguardhome_logcap.pid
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
	[ -f /tmp/adguardhome_logcap.pid ] && kill $(cat /tmp/adguardhome_logcap.pid) >/dev/null 2>&1
	rm -f /tmp/adguardhome_logcap.pid
	cap_core_log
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
	check_ports_free || return 1
	mkdir -p /tmp/upload
	true > ${CORE_LOG}
	start_log_cap_loop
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
		( while sleep 1800; do [ -n "$(pidof ${BIN_NAME})" ] || break; backup_dbs; done ) >/dev/null 2>&1 9>&- &
		echo $! > /tmp/adguardhome_dbbak.pid
	fi
	# 首次启动无配置：生成随机管理员密码，哈希与端口经环境变量传给核心，
	# 核心自动生成默认配置直接正常启动，不再走向导。
	local INIT_ENV=""
	if [ ! -f "${CONF_FILE}" ]; then
		local init_pwd=$(tr -dc 'A-Za-z0-9' </dev/urandom 2>/dev/null | head -c 12)
		local init_hash=""
		[ ${#init_pwd} -eq 12 ] && [ -x "${PROBE_PATH}" ] && init_hash=$(printf '%s' "${init_pwd}" | ${PROBE_PATH} hashpw 2>/dev/null)
		case "${init_hash}" in
		'$2a$10$'*) ;;
		*)
			echo_date "自动初始化失败。"
			echo_date "请点「重启插件」重试。"
			return 1
			;;
		esac
		: > /tmp/agh_init_pending
		INIT_ENV="AGH_PLUGIN_ADMIN_HASH='${init_hash}' AGH_PLUGIN_DNS_PORT=${DNS_PORT} AGH_PLUGIN_WEB_PORT=${WEB_PORT}"
		echo_date "首次初始化：自动生成默认配置..."
	fi
	if [ "${adguardhome_watchdog}" == "1" ]; then
		echo_date "启动 AdGuard Home 进程，开启进程实时守护..."
		mkdir -p /koolshare/perp/adguardhome
		cat >/koolshare/perp/adguardhome/rc.main <<-EOF
			#!/bin/sh
			if test \${1} = 'start' ; then
				exec env ${INIT_ENV} ${BIN_PATH} -c ${CONF_FILE} -w ${CONF_DIR} --no-check-update >>${CORE_LOG} 2>&1
			fi
			exit 0
		EOF
		chmod +x /koolshare/perp/adguardhome/rc.main
		chmod +t /koolshare/perp/adguardhome/
		sync
		perpctl A adguardhome >/dev/null 2>&1 9>&-
		perpctl u adguardhome >/dev/null 2>&1 9>&-
		detect_running_status ${BIN_NAME} || return 1
	else
		echo_date "启动 AdGuard Home 进程..."
		rm -rf /tmp/adguardhome.pid
		eval "AGH_PLUGIN_ADMIN_HASH= AGH_PLUGIN_DNS_PORT= AGH_PLUGIN_WEB_PORT= ${INIT_ENV} start-stop-daemon -S -q -b -m -p /tmp/adguardhome.pid -x ${BIN_PATH} -- -c ${CONF_FILE} -w ${CONF_DIR} --no-check-update >>${CORE_LOG} 2>&1 9>&-"
		sleep 1
		detect_running_status ${BIN_NAME} || return 1
	fi
}

reset_param(){
	close_agh_process
	if [ "${adguardhome_reset_data}" == "1" ]; then
		echo_date "清空统计数据..."
		rm -rf ${CONF_DIR}/data/stats.db ${CONF_DIR}/data/querylog.json ${CONF_DIR}/data/querylog.json.1
	fi
	if [ "${adguardhome_reset_config}" == "1" ]; then
		echo_date "重置全部配置，将自动重新初始化..."
		rm -rf ${CONF_DIR}/data ${CONF_FILE} ${CONF_DIR}/.preset_applied ${STATS_CRED}
		dbus remove adguardhome_init_password >/dev/null 2>&1
	fi
	dbus set adguardhome_reset_data="0"
	dbus set adguardhome_reset_config="0"
	echo_date "AdGuard Home 重置成功。"
}

close_agh(){
	apply_takeover off
	restore_fancyss
	close_agh_process
}

start_agh(){
	validate_ports || return
	close_agh_process
	cleanup_orphan_filters
	apply_config
	read_version
	start_agh_process || return
	if [ -f /tmp/agh_init_pending ]; then
		# 核心进程出现不等于配置已生成：首装要写配置、下载规则，轮询等待最长 90 秒再判定
		local init_wait=0
		while [ ${init_wait} -lt 90 ]; do
			[ -f "${CONF_FILE}" ] && [ -n "$(get_pid)" ] && break
			[ -z "$(get_pid)" ] && break
			sleep 1
			init_wait=$((init_wait + 1))
		done
		if [ -f "${CONF_FILE}" ] && [ -n "$(get_pid)" ]; then
			dbus remove adguardhome_init_password >/dev/null 2>&1
			rm -f /tmp/agh_init_pending
			touch ${CONF_DIR}/.preset_applied
			echo_date "初始化完成。"
			# 重启一次：建统计专用账号并套用插件设置
			close_agh_process
			apply_config
			start_agh_process || return
		else
			rm -f /tmp/agh_init_pending
			if [ -z "$(get_pid)" ]; then
				echo_date "自动初始化失败：核心进程已退出。"
			else
				echo_date "自动初始化失败：配置未生成。"
			fi
			echo_date "请点「重启插件」重试，仍失败截图自检。"
			return
		fi
	fi
	apply_mode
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
	# $5=最大字节数（下载时就封顶，防恶意源把 tmpfs 塞满）；依次试镜像，首个成功即停
	local raw="$1" out="$2" maxt="${3:-30}" only_github="$4" maxb="$5"
	local rest owner repo branch path name url
	rest=${raw#https://raw.githubusercontent.com/}
	owner=$(echo "${rest}" | cut -d/ -f1)
	repo=$(echo "${rest}" | cut -d/ -f2)
	branch=$(echo "${rest}" | cut -d/ -f3)
	path=$(echo "${rest}" | cut -d/ -f4-)
	local dl=""
	if which curl >/dev/null 2>&1; then dl="curl"
	elif [ -x /koolshare/bin/curl-fancyss ]; then dl="/koolshare/bin/curl-fancyss"
	else
		# busybox wget 证书校验不可靠，索引是信任根：无 curl 直接提示离线包，不走 wget
		echo_date "本机固件无 curl，在线更新不可用，请用离线包在软件中心覆盖安装。"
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
	plan="github:proxy ${plan}"
	if [ "${only_github}" = "github" ]; then
		# 索引是安装包哈希的信任根，只能从 GitHub 取；第三方镜像可能同时替换索引和安装包
		plan="github:direct"
		plan="github:proxy github:direct"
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
		local curl_opts="-fsSL --connect-timeout 8 --max-time ${maxt}"
		# CA：系统优先，自带兜底；都没有就靠 curl 默认路径，验不过就失败（fail-closed）
		if [ -f /etc/ssl/certs/ca-certificates.crt ]; then
			curl_opts="${curl_opts} --cacert /etc/ssl/certs/ca-certificates.crt"
		elif [ -f ${CONF_DIR}/ca-certificates.crt ]; then
			curl_opts="${curl_opts} --cacert ${CONF_DIR}/ca-certificates.crt"
		fi
		if ${dl} --help all 2>/dev/null | grep -q -- '--proto-redir'; then
			curl_opts="${curl_opts} --proto =https --proto-redir =https"
		fi
		[ -n "${maxb}" ] && curl_opts="${curl_opts} --max-filesize ${maxb}"
		if [ "${via}" = "proxy" ]; then
			${dl} ${curl_opts} -x socks5h://127.0.0.1:23456 -o "${out}" "${url}" >/dev/null 2>/tmp/agh_dl_err.txt || rc=$?
		else
			${dl} ${curl_opts} -o "${out}" "${url}" >/dev/null 2>/tmp/agh_dl_err.txt || rc=$?
		fi
		# 必须 rc=0 且文件非空才算成功：证书/连接失败时不能拿半截文件继续
		if [ "${rc}" = "0" ] && [ -s "${out}" ]; then
			echo_date "下载源 ${name}（${via}）成功。"
			return 0
		fi
		echo_date "下载源 ${name} 失败，尝试下一个..."
	done
	return 1
}

ver_cmp(){
	# 输出 1（$1>$2）/ 0（相等）/ -1（$1<$2），按点分数字逐段比较；-test 后缀排在正式版之前
	awk -v a="$1" -v b="$2" 'BEGIN{
		ta=(a ~ /-test/); tb=(b ~ /-test/)
		sub(/-.*/, "", a); sub(/-.*/, "", b)
		n=split(a,x,"."); m=split(b,y,".")
		for(i=1;i<=n||i<=m;i++){if(x[i]+0>y[i]+0){print 1;exit}if(x[i]+0<y[i]+0){print -1;exit}}
		if (ta && !tb) print -1; else if (!ta && tb) print 1; else print 0
	}'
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
	if which curl >/dev/null 2>&1; then dl="curl"
	elif [ -x /koolshare/bin/curl-fancyss ]; then dl="/koolshare/bin/curl-fancyss"
	fi
	if [ -n "${dl}" ]; then
		rm -f "${UPDATE_INDEX_TMP}"
		local idx_opts="-fsSL --connect-timeout 8 --max-time 30 --max-filesize 65536"
		if [ -f /etc/ssl/certs/ca-certificates.crt ]; then
			idx_opts="${idx_opts} --cacert /etc/ssl/certs/ca-certificates.crt"
		elif [ -f ${CONF_DIR}/ca-certificates.crt ]; then
			idx_opts="${idx_opts} --cacert ${CONF_DIR}/ca-certificates.crt"
		fi
		if ${dl} --help all 2>/dev/null | grep -q -- '--proto-redir'; then
			idx_opts="${idx_opts} --proto =https --proto-redir =https"
		fi
		${dl} ${idx_opts} -x socks5h://127.0.0.1:23456 -H "Accept: application/vnd.github.raw+json" -o "${UPDATE_INDEX_TMP}" "https://api.github.com/repos/kylin10785/adguardhome-plugin/contents/packages/release-index.json" >/dev/null 2>/tmp/agh_dl_err.txt
		if [ -s "${UPDATE_INDEX_TMP}" ] && grep -q '"version"' "${UPDATE_INDEX_TMP}"; then
			echo_date "下载源 githubapi（proxy）成功。"
			return 0
		fi
		echo_date "下载源 githubapi 失败，尝试 raw..."
	fi
	fetch_url "${UPDATE_INDEX_URL}" "${UPDATE_INDEX_TMP}" 30 github 65536
}

check_update_run(){
	mkdir -p /tmp/upload
	local cur=$(dbus get adguardhome_version)
	[ -z "${cur}" ] && cur="0.0.0"
	if ! which curl >/dev/null 2>&1 && [ ! -x /koolshare/bin/curl-fancyss ]; then
		printf '{"ok":false,"current":"%s","latest":"","has_update":false,"changelog":"","file":"","size":0,"error":"本机固件无 curl，在线更新不可用，请用离线包在软件中心覆盖安装"}\n' "${cur}" > ${UPDATE_JSON}
		echo_date "本机固件无 curl，在线更新不可用，请用离线包在软件中心覆盖安装。"
		return 1
	fi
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
	sh /koolshare/scripts/adguardhome_config.sh __check_update_run >>${UPDATE_LOG} 2>&1 </dev/null 9>&- &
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
	echo_date "开始在线更新，当前 v${cur}..."
	fetch_index || update_fail "无法获取更新信息，请检查路由器网络后重试。"
	local latest=$(index_str_field version)
	local key=$(update_platform_key)
	local line=$(grep -m1 "\"${key}\"" "${UPDATE_INDEX_TMP}")
	local file=$(echo "${line}" | sed 's/.*"file": *"//;s/".*//')
	local size=$(echo "${line}" | sed 's/.*"size": *//;s/[^0-9].*//')
	local sha=""
	echo "${line}" | grep -q '"sha256"' && sha=$(echo "${line}" | sed 's/.*"sha256": *"//;s/".*//')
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
	# 先校验索引字段再下载：大小必填（fail-closed），SHA-256 可选
	if [ -z "${size}" ] || [ "${size}" = "0" ]; then
		update_fail "更新索引缺少安装包大小，无法校验完整性，已中止。"
	fi
	case "${size}" in
	*[!0-9]*)
		update_fail "更新索引里的安装包大小格式异常，已中止。"
		;;
	esac
	# SHA-256 为可选校验：索引没给或本机没工具都不中止（见下方），给了就必须格式正确
	if [ -n "${sha}" ]; then
		case "${sha}" in
		*[!0-9a-fA-F]*)
			update_fail "更新索引里的 SHA-256 格式异常，已中止。"
			;;
		esac
		if [ ${#sha} -ne 64 ]; then
			update_fail "更新索引里的 SHA-256 长度异常，已中止。"
		fi
		sha=$(echo "${sha}" | tr 'A-F' 'a-f')
	fi
	if [ "${size}" -gt 67108864 ]; then
		update_fail "更新索引里的安装包大小异常（${size} 字节），已中止。"
	fi
	echo_date "发现新版本 v${latest}，开始下载..."
	fetch_url "${UPDATE_PKG_BASE}/${file}" "${UPDATE_PKG_TMP}" 300 "" "${size}" || update_fail "安装包下载失败，请检查网络后重试。"
	local actual_size=$(wc -c < ${UPDATE_PKG_TMP} | tr -d ' ')
	if [ "${actual_size}" != "${size}" ]; then
		update_fail "安装包大小校验失败（应为 ${size} 字节，实际 ${actual_size} 字节），已中止。"
	fi
	local actual_sha=""
	if which sha256sum >/dev/null 2>&1; then
		actual_sha=$(sha256sum ${UPDATE_PKG_TMP} | awk '{print $1}')
	elif which openssl >/dev/null 2>&1; then
		actual_sha=$(openssl dgst -sha256 ${UPDATE_PKG_TMP} | awk '{print $NF}')
	fi
	if [ -z "${sha}" ]; then
		echo_date "更新索引未提供 SHA-256，跳过校验，继续安装（已校验大小）。"
	elif [ -z "${actual_sha}" ]; then
		echo_date "本机没有 SHA-256 校验工具（sha256sum / openssl），跳过 SHA-256 校验，继续安装（已校验大小）。"
	elif [ "${actual_sha}" != "${sha}" ]; then
		update_fail "安装包 SHA-256 校验失败，已中止。"
	else
		echo_date "安装包大小与 SHA-256 校验通过。"
	fi
	echo_date "正在解压安装包..."
	rm -rf /tmp/adguardhome
	tar -xzf ${UPDATE_PKG_TMP} -C /tmp || update_fail "安装包解压失败。"
	if [ ! -f /tmp/adguardhome/install.sh ]; then
		update_fail "安装包内容异常（缺少 install.sh），已中止。"
	fi
	echo_date "开始安装 v${latest}，保留配置..."
	sh /tmp/adguardhome/install.sh
	local newver=$(dbus get adguardhome_version)
	if [ "${newver}" = "${latest}" ]; then
		echo_date "在线更新成功！当前 v${newver}。"
	else
		update_fail "安装后版本仍为 v${newver}，更新未生效，请查看上方日志或改用离线包。"
	fi
	echo DD01N05S
}

do_update(){
	mkdir -p /tmp/upload
	true > ${UPDATE_LOG}
	sh /koolshare/scripts/adguardhome_config.sh __do_update_run >>${UPDATE_LOG} 2>&1 </dev/null 9>&- &
	http_response "started"
}

case $1 in
__restore_mode)
	apply_takeover off
	restore_fancyss
	;;
__selfcheck_run)
	self_check_run
	;;
__check_update_run)
	check_update_run
	;;
__do_update_run)
	do_update_run
	;;
__filter_refresh_run)
	filter_refresh_run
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
		if [ -n "$(get_pid)" ]; then
			echo_date "停止 AdGuard Home！" | tee -a ${LOG_FILE}
			close_agh | tee -a ${LOG_FILE}
		else
			# 未运行只保存设置（首装先设置后启动），不启动核心
			{ validate_ports && echo_date "设置已保存，开启插件后生效。"; } | tee -a ${LOG_FILE}
		fi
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
stats_info)
	stats_info
	;;
rules_info)
	rules_info
	;;
filter_toggle)
	filter_toggle
	;;
filter_refresh)
	filter_refresh
	;;
filter_add)
	filter_add
	;;
filter_remove)
	filter_remove
	;;
user_rules_save)
	user_rules_save
	;;
dns_info)
	dns_info
	;;
dns_save)
	dns_save
	;;
allow_domain)
	allow_domain
	;;
upstream_test)
	upstream_test
	;;
selfcheck)
	self_check
	;;
backup)
	backup_config
	;;
log_tail)
	log_tail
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
esac
