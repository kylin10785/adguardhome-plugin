#!/bin/sh
adguardhome_enable=$(dbus get adguardhome_enable)
source /koolshare/scripts/base.sh

if [ "$adguardhome_enable" == "1" ];then
	echo_date "先关闭AdGuard Home插件！"
	sh /koolshare/scripts/adguardhome_config.sh stop
fi

# stop perp watchdog if present
if [ -f "/koolshare/perp/adguardhome/rc.main" ]; then
	perpctl d adguardhome >/dev/null 2>&1
fi
rm -rf /koolshare/perp/adguardhome
killall AdGuardHome >/dev/null 2>&1

# 恢复 dnsmasq 原样（去掉本插件的转发块）
if [ -f "/jffs/configs/dnsmasq.conf.add" ] && grep -q "adguardhome-plugin begin" /jffs/configs/dnsmasq.conf.add; then
	sed -i '/# adguardhome-plugin begin/,/# adguardhome-plugin end/d' /jffs/configs/dnsmasq.conf.add
	[ -s /jffs/configs/dnsmasq.conf.add ] || rm -f /jffs/configs/dnsmasq.conf.add
	service restart_dnsmasq >/dev/null 2>&1
fi

find /koolshare/init.d/ -name "*adguardhome*" | xargs rm -rf
rm -rf /koolshare/bin/AdGuardHome 2>/dev/null
rm -rf /koolshare/res/icon-adguardhome.png 2>/dev/null
rm -rf /koolshare/res/app/agh-v2*.js /koolshare/res/app/agh-v2*.css 2>/dev/null
rm -rf /koolshare/scripts/adguardhome*.sh 2>/dev/null
rm -rf /koolshare/webs/Module_adguardhome.asp 2>/dev/null
rm -rf /koolshare/scripts/uninstall_adguardhome.sh 2>/dev/null
rm -rf /koolshare/configs/adguardhome 2>/dev/null
rm -rf /tmp/upload/adguardhome* 2>/dev/null
rm -rf /tmp/adguardhome.pid 2>/dev/null

dbus remove adguardhome_platform
dbus remove adguardhome_version
dbus remove adguardhome_binary
dbus remove adguardhome_enable
dbus remove adguardhome_watchdog
dbus remove adguardhome_dns_port
dbus remove adguardhome_web_port
dbus remove adguardhome_querylog
dbus remove adguardhome_stats
dbus remove adguardhome_takeover
dbus remove adguardhome_reset_data
dbus remove adguardhome_reset_config
dbus remove softcenter_module_adguardhome_name
dbus remove softcenter_module_adguardhome_install
dbus remove softcenter_module_adguardhome_version
dbus remove softcenter_module_adguardhome_title
dbus remove softcenter_module_adguardhome_description
