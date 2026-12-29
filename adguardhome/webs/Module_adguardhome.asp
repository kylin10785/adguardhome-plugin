<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd">
<html xmlns="http://www.w3.org/1999/xhtml">
<head>
<meta http-equiv="X-UA-Compatible" content="IE=Edge" />
<meta http-equiv="Content-Type" content="text/html; charset=utf-8" />
<meta http-equiv="Pragma" content="no-cache" />
<meta http-equiv="Expires" content="-1" />
<link rel="shortcut icon" href="/res/icon-adguardhome.png" />
<link rel="icon" href="/res/icon-adguardhome.png" />
<title>软件中心 - AdGuard Home</title>
<link rel="stylesheet" type="text/css" href="index_style.css">
<link rel="stylesheet" type="text/css" href="form_style.css">
<link rel="stylesheet" type="text/css" href="css/element.css">
<link rel="stylesheet" type="text/css" href="/res/softcenter.css">
<link rel="stylesheet" type="text/css" href="/res/app/agh-v2-1411.css">
<style type="text/css">
#FormTitle {
	table-layout: fixed;
	border: 0 !important;
	border-collapse: separate;
	border-spacing: 0;
	background: transparent !important;
}
#FormTitle > tbody > tr > td,
#FormTitle > tr > td {
	background: rgba(38, 50, 56, 0.92) !important;
	border: 1px solid rgba(255, 255, 255, 0.14);
	border-radius: 8px;
	padding: 0 0 4px 0;
}
#app[skin="ROG"] { background-color: #0b070e; }
#app[skin="TUF"] { background-color: #0e0e10; }
#app[skin="TS"], #app[skin="TX"] { background-color: #060c10; }
#app[skin="ROG"] #FormTitle > tbody > tr > td,
#app[skin="ROG"] #FormTitle > tr > td {
	background: rgba(24, 24, 28, 0.94) !important;
	border: 1px solid rgba(255, 255, 255, 0.08);
	border-radius: 0;
}
#app[skin="TUF"] #FormTitle > tbody > tr > td,
#app[skin="TUF"] #FormTitle > tr > td {
	background: rgba(28, 28, 29, 0.94) !important;
	border: 1px solid rgba(255, 158, 27, 0.20);
	border-radius: 0;
}
#app[skin="TS"] #FormTitle > tbody > tr > td,
#app[skin="TS"] #FormTitle > tr > td,
#app[skin="TX"] #FormTitle > tbody > tr > td,
#app[skin="TX"] #FormTitle > tr > td {
	background: rgba(11, 17, 20, 0.91) !important;
	border: 1px solid rgba(46, 217, 195, 0.24);
	border-radius: 0;
}
#agh_app_v2 { width: 100%; min-width: 0; isolation: isolate; }
#agh_boot_loading {
	padding: 36px 16px;
	text-align: center;
	color: #9cb0bc;
	font-size: 13px;
	opacity: 0;
	animation: aghBootFade 0.16s ease 0.35s forwards;
}
@keyframes aghBootFade { to { opacity: 1; } }
</style>
<script type="text/javascript" src="/js/jquery.js"></script>
<script type="text/javascript" src="/state.js"></script>
<script type="text/javascript" src="/popup.js"></script>
<script type="text/javascript" src="/general.js"></script>
<script type="text/javascript" src="/res/softcenter.js"></script>
<script defer type="text/javascript" src="/res/app/agh-v2-1411.js"></script>
<script type="text/javascript">
var ODMPID = '<% nvram_get("odmpid"); %>';
var PRODUCTID = '<% nvram_get("productid"); %>';
window.AGH_ENV = {
	model: ODMPID || PRODUCTID || 'Router',
	odmpid: ODMPID,
	productid: PRODUCTID,
	sc_skin: '<% nvram_get("sc_skin"); %>'
};
function menu_hook(title, tab) {
	tabtitle[tabtitle.length - 1] = new Array("", "adguardhome");
	tablink[tablink.length - 1] = new Array("", "Module_adguardhome.asp");
}
var _aghInited = false;
function init() {
	if (_aghInited) return;
	_aghInited = true;
	if (typeof show_menu === 'function') show_menu(menu_hook);
}
</script>
</head>
<body id="app" skin='<% nvram_get("sc_skin"); %>' onload="init();">
	<div id="TopBanner"></div>
	<div id="Loading" class="popup_bg"></div>
	<table class="content" align="center" cellpadding="0" cellspacing="0">
		<tr>
			<td width="17">&nbsp;</td>
			<td valign="top" width="202">
				<div id="mainMenu"></div>
				<div id="subMenu"></div>
			</td>
			<td valign="top">
				<div id="tabMenu" class="submenuBlock"></div>
				<table width="98%" border="0" align="left" cellpadding="0" cellspacing="0">
					<tr>
						<td align="left" valign="top">
							<table width="760px" border="0" cellpadding="5" cellspacing="0" class="FormTitle" id="FormTitle">
								<tr>
									<td colspan="3" valign="top">
										<div id="agh_app_v2">
											<div id="agh_boot_loading">正在加载 AdGuard Home 界面…</div>
										</div>
									</td>
								</tr>
							</table>
						</td>
					</tr>
				</table>
			</td>
			<td width="10" align="center" valign="top"></td>
		</tr>
	</table>
	<div id="footer"></div>
</body>
</html>
