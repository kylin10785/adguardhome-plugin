<template>
  <div class="agh-root" :data-skin="skin">
    <!-- 顶栏 -->
    <div class="agh-hd">
      <h1>{{ model }} AdGuard Home 插件</h1>
      <span class="agh-pkg">{{ pkgName }}</span>
      <span class="agh-ver agh-verbtn" :class="{ 'is-upgrade': hasUpdateBadge }" :title="hasUpdateBadge ? '点击更新至 v' + updateLatestCached : '点击检查更新'" @click="openUpdate">v{{ pluginVersion }}<span v-if="hasUpdateBadge" class="agh-upgtag">→ {{ updateLatestCached }}</span></span>
      <span class="agh-sp"></span>
      <button type="button" class="agh-gbtn agh-hbtn-xs" @click="showChangelog = true">更新日志</button>
      <button type="button" class="agh-btn agh-hbtn-sm" @click="backToSoftCenter">← 返回软件中心</button>
    </div>


    <div v-if="dbus.adguardhome_init_password" class="agh-initpwd">
      <span>首次初始化完成：后台管理员账号 <b>admin</b>，初始密码 <b class="agh-mono">{{ dbus.adguardhome_init_password }}</b>，请登录后台后尽快修改。</span>
      <button type="button" class="agh-btn" @click="clearInitPwd">我已修改</button>
    </div>
    <!-- 状态大卡 -->
    <div class="agh-hero">
      <svg class="agh-globe" width="250" height="250" viewBox="0 0 200 200" fill="none" stroke="currentColor" stroke-width="0.7" aria-hidden="true">
        <circle cx="100" cy="100" r="88" />
        <ellipse cx="100" cy="100" rx="88" ry="34" />
        <ellipse cx="100" cy="100" rx="88" ry="64" />
        <ellipse cx="100" cy="100" rx="34" ry="88" />
        <ellipse cx="100" cy="100" rx="64" ry="88" />
        <line x1="12" y1="100" x2="188" y2="100" />
        <line x1="100" y1="12" x2="100" y2="188" />
      </svg>
      <div class="agh-eyebrow">
        <span class="agh-pill" :class="statePillClass">
          <span v-if="running" class="agh-dot"></span>{{ stateText }}
        </span>
        <span class="agh-pill agh-chip">{{ modeText }}</span>
        <span v-if="form.watchdog" class="agh-pill agh-chip">进程守护</span>
        <span class="agh-uptime">◷ {{ uptimeText }}</span>
      </div>
      <div class="agh-swcol">
        <div class="agh-bigsw" :class="{ off: !enabled, busy: busy }" role="switch" :aria-checked="enabled" @click="toggleEnable"></div>
        <div class="agh-swcap" :class="{ off: !enabled }">{{ enabled ? '已开启' : '已关闭' }}</div>
      </div>
      <div class="agh-metrics">
        <div class="agh-metric">
          <span class="agh-mk"><span class="agh-dot" :class="{ dim: !running }"></span>解析延迟</span>
          <span class="agh-mv">{{ latencyText }}</span><span class="agh-mu">ms</span>
        </div>
        <div class="agh-metric">
          <span class="agh-mk"><span class="agh-dot" :class="{ dim: !running }"></span>内存</span>
          <span class="agh-mv">{{ memText }}</span><span class="agh-mu">MB</span>
        </div>
        <div class="agh-metric">
          <span class="agh-mk"><span class="agh-dot"></span>AGH 占用</span>
          <span class="agh-mv">{{ flashText }}</span><span class="agh-mu">MB</span>
        </div>
      </div>
      <div class="agh-herobtm">
        <button type="button" class="agh-btn" @click="showDetail = !showDetail">ⓘ 详细状态</button>
        <button type="button" class="agh-btn" :disabled="!enabled || checking" @click="runSelfcheck">◎ 一键自检</button>
        <button type="button" class="agh-btn" :disabled="!enabled" @click="openPanel('')">↗ 访问后台</button>
        <span class="agh-nodepill"><span class="agh-dot" :class="{ dim: !running }"></span>当前模式 <b>{{ modeText }}</b></span>
        <span class="agh-sp"></span>
        <span class="agh-clock">{{ clock }}</span>
        <button type="button" class="agh-btn" :disabled="!enabled || busy" @click="save(2)">↻ 重启插件</button>
      </div>
      <div v-if="showDetail" class="agh-detail">
        <div class="agh-drow"><span>状态</span><b>{{ statusDisplay }}</b></div>
        <div class="agh-drow"><span>内核</span><b>AdGuard Home {{ coreVersion }}</b></div>
        <div class="agh-drow"><span>CPU 占用</span><b>{{ sys.cpu }}</b></div>
        <div class="agh-drow"><span>规则列表</span><b>{{ sys.filters }}</b></div>
        <div class="agh-drow"><span>端口</span><b>DNS {{ form.dns_port }} / 后台 {{ form.web_port }}</b></div>
      </div>
      <div v-if="checkLines.length" class="agh-check">
        <div v-for="(line, i) in checkLines" :key="i">
          <span :class="line.ok ? 'agh-ok' : 'agh-bad'">{{ line.mark }}</span> {{ line.text }}
        </div>
      </div>
    </div>

    <!-- 页签 -->
    <div class="agh-tabs">
      <div v-for="t in tabs" :key="t.key" class="agh-tab" :class="{ act: tab === t.key }" @click="switchTab(t.key)">{{ t.label }}</div>
    </div>

    <!-- 基本设置 -->
    <div v-if="tab === 'set'" class="agh-panel">
      <div class="agh-row">
        <span class="agh-rt">接管全家 DNS</span>
        <div class="agh-mini" :class="{ off: !form.takeover }" role="switch" :aria-checked="form.takeover" @click="form.takeover = !form.takeover"></div>
        <span class="agh-rd">默认开启：全家设备 DNS 自动经 AdGuard Home 过滤，不用逐台设置、不用代理插件。用 fancyss/MC 串联的用户请关闭此项，避免与代理 DNS 打架</span>
      </div>
      <div class="agh-row">
        <span class="agh-rt">进程守护</span>
        <div class="agh-mini" :class="{ off: !form.watchdog }" role="switch" :aria-checked="form.watchdog" @click="form.watchdog = !form.watchdog"></div>
        <span class="agh-rd">默认开启，进程意外退出自动拉起；串进 DNS 主链时请保持开启</span>
      </div>
      <div class="agh-row">
        <span class="agh-rt">查询日志</span>
        <div class="agh-mini" :class="{ off: !form.querylog }" role="switch" :aria-checked="form.querylog" @click="form.querylog = !form.querylog"></div>
        <span class="agh-rd">记录每条 DNS 查询，默认关闭省空间；开启后保留 24 小时（日志涨得快，小空间机型慎开）</span>
      </div>
      <div class="agh-row">
        <span class="agh-rt">使用统计</span>
        <div class="agh-mini" :class="{ off: !form.stats }" role="switch" :aria-checked="form.stats" @click="form.stats = !form.stats"></div>
        <span class="agh-rd">后台仪表盘的查询量 / 拦截量统计（保留 7 天）</span>
      </div>
      <div class="agh-row">
        <span class="agh-rt">DNS 端口</span>
        <input class="agh-input" type="text" maxlength="5" v-model="form.dns_port" @input="cleanPort('dns_port')" />
        <span class="agh-rd">默认 5335，不占用 53 端口，不影响现有 DNS 链</span>
      </div>
      <div class="agh-row">
        <span class="agh-rt">后台端口</span>
        <input class="agh-input" type="text" maxlength="5" v-model="form.web_port" @input="cleanPort('web_port')" />
        <span class="agh-rd">默认 3000，修改后点「保存 &amp; 应用」生效</span>
      </div>
      <div class="agh-row">
        <span class="agh-rt">管理员账号</span>
        <span class="agh-mono agh-curpwd">{{ sys.adminName }} / {{ showCurPassword && dbus.adguardhome_init_password ? dbus.adguardhome_init_password : '••••••••' }}</span>
        <button v-if="dbus.adguardhome_init_password" type="button" class="agh-eye agh-eye-inline" :title="showCurPassword ? '隐藏密码' : '显示密码'" @click="showCurPassword = !showCurPassword">
          <svg v-if="!showCurPassword" viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M1 12s4-8 11-8 11 8 11 8-4 8-11 8-11-8-11-8z"/><circle cx="12" cy="12" r="3"/></svg>
          <svg v-else viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M17.94 17.94A10.07 10.07 0 0 1 12 20c-7 0-11-8-11-8a18.45 18.45 0 0 1 5.06-5.94M9.9 4.24A9.12 9.12 0 0 1 12 4c7 0 11 8 11 8a18.5 18.5 0 0 1-2.16 3.19m-6.72-1.07a3 3 0 1 1-4.24-4.24"/><line x1="1" y1="1" x2="23" y2="23"/></svg>
        </button>
        <button type="button" class="agh-btn" :disabled="busy" @click="openPwdModal">修改账号</button>
        <span class="agh-rd">{{ dbus.adguardhome_init_password ? '当前为初始化随机密码，改成自己的更安全' : '账号 admin，后台本身没有改密码功能，在这里改' }}</span>
      </div>
    </div>

    <!-- 过滤规则 -->
    <div v-if="tab === 'filters'" class="agh-panel">
      <div class="agh-row">
        <span class="agh-rt">AdGuard DNS filter</span>
        <span class="agh-tag">预置启用</span>
        <span class="agh-rd">AdGuard 官方通用过滤表，初始化向导默认启用，24 小时自动更新</span>
      </div>
      <div class="agh-row">
        <span class="agh-rt">anti-AD</span>
        <span class="agh-tag">预置启用</span>
        <span class="agh-rd">国内广告域名表，插件预置加入，24 小时自动更新</span>
      </div>
      <div class="agh-row">
        <span class="agh-rt">秋风 AWAvenue</span>
        <span class="agh-tag agh-tag-dim">手动添加</span>
        <span class="agh-rd">秋风广告规则，针对国内 App 广告优化；在后台「过滤器」里添加订阅后与上面两条互补</span>
      </div>
      <div class="agh-row">
        <span class="agh-rt">上游 DNS</span>
        <span class="agh-tag">预置</span>
        <span class="agh-rd">阿里 DoH / 腾讯 DoH；Bootstrap 223.5.5.5 / 119.29.29.29 / 223.6.6.6</span>
      </div>
      <div class="agh-row">
        <span class="agh-rt">管理规则</span>
        <button type="button" class="agh-btn" :disabled="!enabled" @click="openPanel('#filters')">打开后台过滤器设置</button>
        <button type="button" class="agh-btn" :disabled="!enabled" @click="openPanel('#settings')">打开后台 DNS 设置</button>
        <span class="agh-rd">规则增删与白名单都在 AGH 后台操作；误杀正常网站时在自定义过滤规则里加 @@||域名^</span>
      </div>
    </div>

    <!-- 备份与恢复 -->
    <div v-if="tab === 'bak'" class="agh-panel">
      <div class="agh-row">
        <span class="agh-rt">备份配置</span>
        <button type="button" class="agh-btn" :disabled="!enabled" @click="backupConfig">下载当前配置</button>
        <span class="agh-rd">{{ backupTip }}</span>
      </div>
      <div class="agh-row">
        <span class="agh-rt">恢复配置</span>
        <input ref="restoreFile" class="agh-file" type="file" accept=".yaml,.yml" :disabled="!enabled" />
        <button type="button" class="agh-btn" :disabled="!enabled || busy" @click="restoreConfig">恢复并重启</button>
        <span class="agh-rd">恢复后管理员账号以备份文件为准，恢复将直接覆盖当前配置</span>
      </div>
      <div class="agh-row">
        <span class="agh-rt">重置</span>
        <div class="agh-resetbox">
          <label class="agh-checkline"><input type="checkbox" v-model="form.reset_data" :disabled="!enabled" /> 清空统计数据与查询日志</label>
          <label class="agh-checkline"><input type="checkbox" v-model="form.reset_config" :disabled="!enabled" /> 重置全部配置（恢复初始化向导，管理员账号一并清除）</label>
        </div>
        <button type="button" class="agh-btn agh-btn-danger" :disabled="!enabled || busy" @click="doReset">重置选中的项目</button>
      </div>
      <div v-if="!enabled" class="agh-row"><span class="agh-rd">插件未开启，开启后可备份 / 恢复 / 重置。</span></div>
    </div>

    <!-- 使用说明 -->
    <div v-if="tab === 'doc'" class="agh-panel">
      <div class="agh-doc">
        <p>1. 首次开启后，点状态卡上的<em>访问后台</em>完成初始化向导：⚠ 向导在端口步骤预填的是 80 / 53，<em>必须改成后台 3000、DNS 5335</em>，否则会和路由器后台与现有 DNS 冲突；再设置管理员账号密码（别用弱密码）。向导完成后回本页点一次<em>重启插件</em>，插件会按本页设置再次校正端口，并套用预置的阿里/腾讯 DoH 上游与过滤表。</p>
        <p>2. <em>接管全家 DNS</em>默认开启：向导完成后回本页点「重启插件」，全家设备自动走过滤，不用逐台改 DNS（系统 DNS 设置不带端口，单台设备指不到 5335），也不用代理插件。用 fancyss/MC 的用户请先<em>关闭该开关</em>再串联：fancyss 把「中国DNS-1」改为自定义 127.0.0.1#5335 并<em>取消勾选中国DNS-2/3</em>（留着会绕过过滤）；MC 把 dns 的 nameserver 改为 127.0.0.1:5335。接管/串联前请确认一键自检四项全 ✓；关闭插件时会自动恢复路由器原 DNS。</p>
        <p>3. 插件已禁用内核自动更新：官方原版二进制约 33MB，空间有限。插件升级点顶栏<em>版本号</em>即可在线一键更新（从 GitHub 仓库下载，覆盖升级保留配置与设置），也可以用新版离线包在软件中心覆盖安装。</p>
        <p>4. 若无必要请务必不要开启<em>外网访问后台</em>!!!</p>
        <p>5. 状态卡上的<em>一键自检</em>会真实发出 DNS 查询，验证解析与拦截是否真的在工作；重置或升级插件前，建议先在「备份与恢复」里下载一份配置。</p>
        <p>6. 查询日志默认关闭（开启后只保留 24 小时）以防撑爆存储空间，统计保留 7 天占用很小。出问题先点<em>一键自检</em>，把自检结果和「查看日志」截图发出来，方便定位。</p>
        <p>AdGuard Home 是一款全网级别的广告与追踪拦截 DNS 服务器，为全家设备过滤广告、追踪与恶意域名。<a class="agh-link" href="https://github.com/AdguardTeam/AdGuardHome" target="_blank" rel="noopener">AdGuard Home 官方项目地址</a></p>
      </div>
    </div>

    <!-- 查看日志 -->
    <div v-if="tab === 'log'" class="agh-panel">
      <div class="agh-logbar">
        <span class="agh-rd">插件操作日志（开启 / 重启 / 恢复 / 重置后自动刷新）</span>
        <span class="agh-sp"></span>
        <button type="button" class="agh-btn" @click="loadLog(false)">刷新日志</button>
      </div>
      <textarea ref="logArea" class="agh-log" readonly wrap="off" :value="logText"></textarea>
    </div>

    <!-- 底部保存 -->
    <div class="agh-foot">
      <button type="button" class="agh-btn agh-pri" :disabled="busy" @click="saveApply">保存 &amp; 应用{{ dirty ? '（有未保存修改）' : '' }}</button>
    </div>

    <!-- 页面内确认弹窗（替代浏览器原生 confirm/alert） -->
    <div v-if="confirmBox.show" class="agh-mask agh-mask-top" @click.self="resolveConfirm(false)">
      <div class="agh-modal agh-modal-sm">
        <div class="agh-modal-bd agh-confirm-bd">{{ confirmBox.text }}</div>
        <div class="agh-confirm-ft">
          <button v-if="!confirmBox.okOnly" type="button" class="agh-btn" @click="resolveConfirm(false)">取消</button>
          <button type="button" class="agh-btn agh-pri" @click="resolveConfirm(true)">确定</button>
        </div>
      </div>
    </div>

    <!-- 修改管理员密码弹窗 -->
    <div v-if="showPwdModal" class="agh-mask agh-mask-top" @click.self="showPwdModal = false">
      <div class="agh-modal agh-modal-sm">
        <div class="agh-modal-hd"><b>修改管理员账号</b><span class="agh-sp"></span><button type="button" class="agh-gbtn" @click="showPwdModal = false">✕</button></div>
        <div class="agh-modal-bd">
          <div class="agh-pwdform">
            <span>用户名</span>
            <input class="agh-input agh-input-pwd" type="text" maxlength="32" v-model="newName" placeholder="字母数字和 _.-" autocomplete="username" />
          </div>
          <div class="agh-pwdform" style="margin-top:10px">
            <span>新密码</span>
            <span class="agh-pwdwrap">
              <input class="agh-input agh-input-pwd" :type="showPassword ? 'text' : 'password'" maxlength="64" v-model="newPassword" placeholder="至少 8 位，留空不改密码" autocomplete="new-password" @keyup.enter="changeAdminPwd" />
              <button type="button" class="agh-eye" :title="showPassword ? '隐藏密码' : '显示密码'" @click="showPassword = !showPassword">
                <svg v-if="!showPassword" viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M1 12s4-8 11-8 11 8 11 8-4 8-11 8-11-8-11-8z"/><circle cx="12" cy="12" r="3"/></svg>
                <svg v-else viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M17.94 17.94A10.07 10.07 0 0 1 12 20c-7 0-11-8-11-8a18.45 18.45 0 0 1 5.06-5.94M9.9 4.24A9.12 9.12 0 0 1 12 4c7 0 11 8 11 8a18.5 18.5 0 0 1-2.16 3.19m-6.72-1.07a3 3 0 1 1-4.24-4.24"/><line x1="1" y1="1" x2="23" y2="23"/></svg>
              </button>
            </span>
          </div>
        </div>
        <div class="agh-confirm-ft">
          <button type="button" class="agh-btn" @click="showPwdModal = false">取消</button>
          <button type="button" class="agh-btn agh-pri" :disabled="busy || (!newPassword && !newName)" @click="changeAdminPwd">确定修改</button>
        </div>
      </div>
    </div>

    <!-- 更新日志弹窗 -->
    <div v-if="showChangelog" class="agh-mask" @click.self="showChangelog = false">
      <div class="agh-modal">
        <div class="agh-modal-hd"><b>更新日志</b><span class="agh-sp"></span><button type="button" class="agh-gbtn" @click="showChangelog = false">✕</button></div>
        <div class="agh-modal-bd">
          <p><b>v1.4.1</b>：管理员账号行显示当前用户名，弹窗可同时改用户名和密码。</p>
          <p><b>v1.4.0</b>：修复改密码哈希格式（$2b$ 转 $2a$）。</p>
          <p><b>v1.3.9</b>：修复 1.3.8 页面加载失败（bcrypt 库引入方式）。</p>
          <p><b>v1.3.8</b>：改管理员密码改在浏览器端算 bcrypt 哈希（探针在部分机型上运行失败），后端只写配置。</p>
          <p><b>v1.3.7</b>：探针改未压缩版（修复部分机型 UPX 探针运行失败导致改密码不生效）。</p>
          <p><b>v1.3.6</b>：管理员密码行默认显示当前密码，点「修改密码」弹窗输入新密码。</p>
          <p><b>v1.3.5</b>：隐藏 Edge 密码框自带的显示图标，只留插件自己的。</p>
          <p><b>v1.3.4</b>：改密码失败时日志显示探针诊断信息，并增加备用哈希路径。</p>
          <p><b>v1.3.3</b>：修复改密码时密码传输被特殊字符破坏的问题（改走 base64 传输）。</p>
          <p><b>v1.3.2</b>：修复改管理员密码可能不生效（先停核心再改配置并校验写入）；密码输入框加显示/隐藏图标。</p>
          <p><b>v1.3.1</b>：基本设置新增「管理员密码」修改（后台本身没有此功能），改后自动重启生效。</p>
          <p><b>v1.3.0</b>：首次安装自动完成初始化向导（端口按插件设置、随机管理员密码显示在插件页），不用再手动进向导改端口。</p>
          <p><b>v1.2.9</b>：确认/提示弹窗改为页面内样式，不再用浏览器原生弹窗。</p>
          <p><b>v1.2.8</b>：恢复配置不再自动备份当前配置，直接覆盖。</p>
          <p><b>v1.2.7</b>：更新索引优先走 api.github.com 拉取，避开 raw/jsdelivr 的 CDN 旧缓存。</p>
          <p><b>v1.2.6</b>：顶栏尺寸按 fancyss 源码对齐（标题 16px、标签 11px 等宽字体、按钮 23/26px 高）；有新版时版本号变橙色并显示目标版本。</p>
          <p><b>v1.2.5</b>：有新版时版本号红点不用点就亮（缓存上次检查结果，页面打开即显示，之后静默复查）。</p>
          <p><b>v1.2.4</b>：在线更新实测版，功能同 v1.2.3。</p>
          <p><b>v1.2.3</b>：顶栏缩小（同 fancyss 密度）；在线更新下载优先走本机 SOCKS5 代理（127.0.0.1:23456，fancyss/MC 在跑时自动用，远程解析域名），直连镜像兜底。</p>
          <p><b>v1.2.2</b>：在线更新验证版，功能同 v1.2.1。</p>
          <p><b>v1.2.1</b>：去掉检查更新按钮，点顶栏版本号检查/更新（同 fancyss）；检查失败时弹窗显示下载日志方便定位。</p>
          <p><b>v1.2.0</b>：新增在线更新：点顶栏版本号从 GitHub 仓库下载新版（多镜像回退、大小与 SHA-256 校验）一键升级；有新版时版本号上显示红点。项目仓库 github.com/kylin10785/adguardhome-plugin。</p>
          <p><b>v1.1.11</b>：jffs2 机型（博通）统计/会话定期备份回 jffs，重启不再清零；核心日志可在「查看日志」底部查看。</p>
          <p><b>v1.1.6</b>：界面细节打磨：去掉帮助按钮与重复的空间占用行，保存按钮显示未保存修改，端口填写校验。</p>
          <p><b>v1.1.0</b>：插件页界面改版（仿 fancyss 3.7.0 设计，Vue 重写）：状态大卡 + 解析延迟/内存/AGH 占用/规则更新指标、四皮肤自动切换、页签化设置。功能与后端不变，覆盖升级保留现有配置与设置。</p>
          <p><b>v1.0.9</b>：新增「接管全家 DNS」开关（仅全新安装默认开）：向导完成后全家设备免设置走过滤；用 fancyss/MC 串联的用户请关闭。覆盖升级默认关闭、不动现有串联；关闭/卸载自动恢复原 DNS。</p>
          <p><b>v1.0.8</b>：核心 AdGuard Home 更新至 v1.0.3（含两个安全修复）；另出博通 hnd 32 位/64 位包，安装时自动校验架构。</p>
          <p><b>v1.0.7</b>：一键自检探针由 Go 改为 Rust 重写，体积由 522KB 降至 160KB。</p>
          <p><b>v1.0.6</b>：进程守护默认开、查询日志默认关（保留 24 小时）、安装空间提醒、向导端口警告与串联说明补强。</p>
        </div>
      </div>
    </div>

    <!-- 检查更新弹窗 -->
    <div v-if="showUpdate" class="agh-mask" @click.self="showUpdate = false">
      <div class="agh-modal">
        <div class="agh-modal-hd"><b>检查更新</b><span class="agh-sp"></span><button type="button" class="agh-gbtn" @click="showUpdate = false">✕</button></div>
        <div class="agh-modal-bd">
          <div class="agh-drow"><span>当前版本</span><b>v{{ pluginVersion }}</b></div>
          <div class="agh-drow"><span>最新版本</span><b>{{ updateLatestText }}</b></div>
          <p v-if="updateInfo && updateInfo.changelog" class="agh-updlog">{{ updateInfo.changelog }}</p>
          <p v-if="updateError" class="agh-upderr">{{ updateError }}</p>
          <textarea v-if="updating || updateLog" ref="updLogArea" class="agh-log agh-updlogarea" readonly wrap="off" :value="updateLog"></textarea>
          <p v-if="updateDone" class="agh-upddone">更新完成，请刷新页面查看新版界面。</p>
          <div class="agh-updbtns">
            <button type="button" class="agh-btn" :disabled="updateChecking || updating" @click="checkUpdate(true)">{{ updateChecking ? '检查中...' : '重新检查' }}</button>
            <span class="agh-sp"></span>
            <button v-if="updateDone" type="button" class="agh-btn agh-pri" @click="reloadPage">刷新页面</button>
            <button v-else type="button" class="agh-btn agh-pri" :disabled="!canUpdate" @click="doUpdate">{{ updating ? '更新中...' : '立即更新' }}</button>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script>
import { getDbus, postAction, getTempText } from './api.js'
import bcrypt from 'bcryptjs'

const SKINS = ['ASUSWRT', 'ROG', 'TUF', 'TS', 'TX']

export default {
  name: 'AghApp',
  data() {
    const env = (typeof window !== 'undefined' && window.AGH_ENV) || {}
    return {
      env: env,
      skin: SKINS.indexOf(env.sc_skin) !== -1 ? env.sc_skin : 'ASUSWRT',
      model: env.model || 'Router',
      dbus: {},
      form: {
        takeover: true, watchdog: true, querylog: false, stats: true,
        dns_port: '5335', web_port: '3000', reset_data: false, reset_config: false
      },
      tab: 'set',
      tabs: [
        { key: 'set', label: '基本设置' },
        { key: 'filters', label: '过滤规则' },
        { key: 'bak', label: '备份与恢复' },
        { key: 'doc', label: '使用说明' },
        { key: 'log', label: '查看日志' }
      ],
      statusText: '',
      sys: { mem: '-', cpu: '-', uptime: '-', disk: '-', filters: '-', latency: '-', flash: '-', filterEpoch: 0, adminName: 'admin' },
      showDetail: false,
      showChangelog: false,
      showUpdate: false,
      updateChecking: false,
      updateInfo: null,
      updateError: '',
      updating: false,
      updateLog: '',
      updateDone: false,
      checking: false,
      checkLines: [],
      backupTip: '包含账号、上游、过滤与自定义规则（AdGuardHome.yaml）',
      logText: '',
      busy: false,
      clock: '',
      confirmBox: { show: false, text: '', okOnly: false, resolve: null },
      newPassword: '',
      showPassword: false,
      showPwdModal: false,
      showCurPassword: false,
      newName: '',
      savedSnapshot: ''
    }
  },
  computed: {
    enabled() { return this.dbus.adguardhome_enable === '1' },
    dirty() {
      if (!this.savedSnapshot) return false
      return this.snapshot() !== this.savedSnapshot
    },
    running() { return this.enabled && this.statusText.indexOf('运行正常') !== -1 },
    statusDisplay() {
      if (!this.statusText) return '—'
      return this.statusText.replace(/[，,]\s*DNS端口[:：]\s*\d+[，,]\s*后台端口[:：]\s*\d+/, '')
    },
    stateText() {
      if (!this.enabled) return '未启用'
      return this.running ? '运行中' : '进程未运行'
    },
    statePillClass() {
      if (this.running) return 'agh-state-on'
      if (this.enabled) return 'agh-state-warn'
      return 'agh-state-off'
    },
    modeText() { return this.form.takeover ? '接管全家 DNS' : '串联模式' },
    uptimeText() {
      if (this.running && this.sys.uptime !== '-') return '已运行 ' + this.sys.uptime
      return this.enabled ? '服务未运行' : '插件未开启'
    },
    pkgName() {
      return this.dbus.adguardhome_platform ? 'adguardhome_' + this.dbus.adguardhome_platform : 'adguardhome'
    },
    pluginVersion() { return this.dbus.adguardhome_version || '1.4.1' },
    updateLatestText() {
      if (this.updateChecking) return '检查中...'
      if (!this.updateInfo) return '—'
      if (!this.updateInfo.ok) return '获取失败'
      return 'v' + this.updateInfo.latest + (this.updateInfo.has_update ? '（有新版本）' : '（已是最新）')
    },
    updateLatestCached() {
      return (this.updateInfo && this.updateInfo.latest) || this.dbus.adguardhome_update_latest || ''
    },
    hasUpdateBadge() {
      if (this.updateInfo && this.updateInfo.has_update) return true
      const latest = this.dbus.adguardhome_update_latest
      if (!latest) return false
      const a = String(latest).split('.').map(Number)
      const b = String(this.pluginVersion).split('.').map(Number)
      for (let i = 0; i < Math.max(a.length, b.length); i++) {
        if ((a[i] || 0) > (b[i] || 0)) return true
        if ((a[i] || 0) < (b[i] || 0)) return false
      }
      return false
    },
    canUpdate() {
      return !!(this.updateInfo && this.updateInfo.ok && this.updateInfo.has_update && !this.updating && !this.updateChecking)
    },
    coreVersion() { return this.dbus.adguardhome_binary || 'v1.0.3' },
    latencyText() { return this.running && this.sys.latency !== '-' ? this.sys.latency : '—' },
    memText() {
      if (!this.running || this.sys.mem === '-') return '—'
      return String(parseInt(this.sys.mem, 10))
    },
    flashText() { return this.sys.flash !== '-' ? this.sys.flash : '—' },
    filterTimeText() {
      if (!this.sys.filterEpoch) return '暂无'
      const d = new Date(this.sys.filterEpoch * 1000)
      const now = new Date()
      const hh = ('0' + d.getHours()).slice(-2)
      const mm = ('0' + d.getMinutes()).slice(-2)
      const sameDay = d.getFullYear() === now.getFullYear() && d.getMonth() === now.getMonth() && d.getDate() === now.getDate()
      if (sameDay) return '今天 ' + hh + ':' + mm
      return (d.getMonth() + 1) + '-' + d.getDate() + ' ' + hh + ':' + mm
    },
    panelBase() {
      const port = this.form.web_port || '3000'
      return 'http://' + document.domain + ':' + port + '/'
    }
  },
  mounted() {
    this.refreshDbus()
    this.checkUpdate(false)
    this.refreshStatus()
    this.refreshSysinfo()
    this.tickClock()
    this._t1 = setInterval(this.refreshStatus, 10000)
    this._t2 = setInterval(this.refreshSysinfo, 5000)
    this._t3 = setInterval(this.tickClock, 1000)
    this._t4 = setInterval(() => this.checkUpdate(false), 1800000)
  },
  beforeUnmount() {
    clearInterval(this._t1); clearInterval(this._t2); clearInterval(this._t3); clearInterval(this._t4)
  },
  methods: {
    openPwdModal() {
      this.newName = this.sys.adminName || 'admin'
      this.newPassword = ''
      this.showPwdModal = true
    },
    async changeAdminPwd() {
      const name = (this.newName || '').trim()
      if (name && !/^[A-Za-z0-9_.-]+$/.test(name)) { await this.askAlert('用户名只能含字母数字和 _.- ！'); return }
      if (this.newPassword && this.newPassword.length < 8) { await this.askAlert('新密码至少 8 位！'); return }
      if (!this.newPassword && (!name || name === this.sys.adminName)) { await this.askAlert('没有要修改的内容！'); return }
      this.showPwdModal = false
      this.busy = true
      try {
        const fields = {}
        if (this.newPassword) {
          const hash = bcrypt.hashSync(this.newPassword, 10).replace('$2b$', '$2a$')
          fields.adguardhome_new_hash_b64 = btoa(hash)
        }
        if (name && name !== this.sys.adminName) {
          fields.adguardhome_new_name_b64 = btoa(name)
        }
        await postAction(['set_admin_pwd'], fields)
        this.newPassword = ''
        this.tab = 'log'
        await this.pollLog()
      } catch (e) {
        this.logText = '请求失败，请重试'
        this.tab = 'log'
      } finally {
        this.busy = false
        this.refreshDbus(); this.refreshStatus(); this.refreshSysinfo()
      }
    },
    async clearInitPwd() {
      try { await postAction(['clear_init_pwd']) } catch (e) { /* ignore */ }
      this.refreshDbus()
    },
    askConfirm(text) {
      return new Promise((resolve) => {
        this.confirmBox = { show: true, text, okOnly: false, resolve }
      })
    },
    askAlert(text) {
      return new Promise((resolve) => {
        this.confirmBox = { show: true, text, okOnly: true, resolve }
      })
    },
    resolveConfirm(ok) {
      const r = this.confirmBox.resolve
      this.confirmBox = { show: false, text: '', okOnly: false, resolve: null }
      if (r) r(ok)
    },
    tickClock() {
      const d = new Date()
      const p = (n) => ('0' + n).slice(-2)
      this.clock = p(d.getHours()) + ':' + p(d.getMinutes()) + ':' + p(d.getSeconds())
    },
    snapshot() {
      const f = this.form
      return [f.takeover, f.watchdog, f.querylog, f.stats, f.dns_port, f.web_port].join('|')
    },
    cleanPort(key) {
      this.form[key] = String(this.form[key]).replace(/\D/g, '').slice(0, 5)
    },
    async refreshDbus() {
      try {
        const dbus = await getDbus()
        this.dbus = dbus
        const on = (k, dft) => (dbus[k] === undefined || dbus[k] === '' ? dft : dbus[k] !== '0')
        this.form.takeover = on('adguardhome_takeover', true)
        this.form.watchdog = on('adguardhome_watchdog', true)
        this.form.querylog = on('adguardhome_querylog', false)
        this.form.stats = on('adguardhome_stats', true)
        this.form.reset_data = on('adguardhome_reset_data', false)
        this.form.reset_config = on('adguardhome_reset_config', false)
        if (dbus.adguardhome_dns_port) this.form.dns_port = dbus.adguardhome_dns_port
        if (dbus.adguardhome_web_port) this.form.web_port = dbus.adguardhome_web_port
        this.savedSnapshot = this.snapshot()
      } catch (e) { /* 保持旧数据 */ }
    },
    async refreshStatus() {
      try {
        const r = await postAction(['status'])
        if (r !== null && r !== undefined) this.statusText = String(r)
      } catch (e) {
        this.statusText = '获取运行状态失败'
      }
    },
    async refreshSysinfo() {
      try {
        const r = await postAction(['sysinfo'])
        if (!r) return
        const p = String(r).split('|')
        if (p.length >= 5) {
          this.sys.mem = p[0]; this.sys.cpu = p[1]; this.sys.uptime = p[2]
          this.sys.disk = p[3]; this.sys.filters = p[4]
        }
        if (p.length >= 8) {
          this.sys.latency = p[5]; this.sys.flash = p[6]
          this.sys.filterEpoch = parseInt(p[7], 10) || 0
        }
        if (p.length >= 9 && p[8]) this.sys.adminName = p[8]
      } catch (e) { /* 下个周期重试 */ }
    },
    fieldsFor(enableFlag) {
      const b = (v) => (v ? '1' : '0')
      return {
        adguardhome_enable: String(enableFlag),
        adguardhome_watchdog: b(this.form.watchdog),
        adguardhome_takeover: b(this.form.takeover),
        adguardhome_querylog: b(this.form.querylog),
        adguardhome_stats: b(this.form.stats),
        adguardhome_reset_data: b(this.form.reset_data),
        adguardhome_reset_config: b(this.form.reset_config),
        adguardhome_dns_port: this.form.dns_port || '5335',
        adguardhome_web_port: this.form.web_port || '3000'
      }
    },
    async save(flag) {
      if (this.busy) return
      const dp = parseInt(this.form.dns_port, 10)
      const wp = parseInt(this.form.web_port, 10)
      if (!(dp >= 1 && dp <= 65535) || !(wp >= 1 && wp <= 65535)) { await this.askAlert('端口必须是 1-65535 的数字！'); return }
      if (dp === wp) { await this.askAlert('DNS 端口和后台端口不能相同！'); return }
      if ((dp === 53 || wp === 80) && !(await this.askConfirm('DNS 53 / 后台 80 会和路由器自身服务冲突，确定要用这个端口吗？'))) return
      this.busy = true
      try {
        await postAction(['web_submit'], this.fieldsFor(flag))
        this.tab = 'log'
        await this.pollLog()
      } catch (e) {
        this.logText = '请求失败，请重试'
        this.tab = 'log'
      } finally {
        this.busy = false
        this.refreshDbus(); this.refreshStatus(); this.refreshSysinfo()
      }
    },
    saveApply() {
      this.save(this.enabled ? 2 : 0)
    },
    toggleEnable() {
      if (this.busy) return
      this.save(this.enabled ? 0 : 1)
    },
    async doReset() {
      if (!this.form.reset_data && !this.form.reset_config) {
        await this.askAlert('请先勾选要重置的项目！')
        return
      }
      if (this.form.reset_config &&
        !(await this.askConfirm('确定要重置全部配置吗？管理员账号密码一并清除，恢复初始化向导。'))) return
      this.save(3)
    },
    async pollLog() {
      for (let i = 0; i < 120; i++) {
        try {
          const txt = await getTempText('/_temp/adguardhome_log.txt')
          this.logText = txt.replace(/DD01N05S/g, ' ')
          this.scrollLog()
          if (txt.indexOf('DD01N05S') !== -1) return
        } catch (e) {
          this.logText = '暂无日志信息'
          return
        }
        await new Promise((res) => setTimeout(res, 500))
      }
    },
    async loadLog() {
      let txt = ''
      try {
        txt = (await getTempText('/_temp/adguardhome_log.txt')).replace(/DD01N05S/g, ' ')
      } catch (e) { /* ignore */ }
      try {
        const core = await getTempText('/_temp/adguardhome_core.txt')
        if (core && core.trim()) txt += '\n----- AdGuard Home 核心日志 -----\n' + core
      } catch (e) { /* ignore */ }
      this.logText = txt.trim() ? txt : '暂无日志信息'
      this.scrollLog()
    },
    scrollLog() {
      this.$nextTick(() => {
        const el = this.$refs.logArea
        if (el) el.scrollTop = el.scrollHeight
      })
    },
    switchTab(key) {
      this.tab = key
      if (key === 'log') this.loadLog()
    },
    async runSelfcheck() {
      if (this.checking) return
      if (this.checkLines.length) { this.checkLines = []; return }
      this.checking = true
      this.checkLines = [{ mark: '…', text: '检测中，请稍候（约需数秒）', ok: true }]
      try {
        await postAction(['selfcheck'])
        for (let n = 0; n < 40; n++) {
          await new Promise((res) => setTimeout(res, 800))
          let txt = ''
          try { txt = await getTempText('/_temp/agh_selfcheck.txt') } catch (e) { continue }
          if (txt.indexOf('AGHCHECK_DONE') !== -1) {
            this.checkLines = txt.replace(/AGHCHECK_DONE/g, '').split('\n')
              .filter((s) => s.trim())
              .map((s) => ({
                mark: s.charAt(0),
                text: s.slice(1).trim(),
                ok: s.charAt(0) === '✓'
              }))
            return
          }
        }
        this.checkLines = [{ mark: '✗', text: '自检超时，请重试', ok: false }]
      } catch (e) {
        this.checkLines = [{ mark: '✗', text: '自检启动失败，请重试', ok: false }]
      } finally {
        this.checking = false
      }
    },
    async backupConfig() {
      try {
        const content = await postAction(['backup'])
        if (!content || String(content).indexOf('ERROR') === 0) {
          this.backupTip = content || '备份请求失败，请重试'
          return
        }
        const blob = new Blob([String(content)], { type: 'text/yaml;charset=utf-8' })
        const a = document.createElement('a')
        a.href = URL.createObjectURL(blob)
        a.download = 'AdGuardHome.yaml'
        document.body.appendChild(a)
        a.click()
        document.body.removeChild(a)
        this.backupTip = '已下载当前配置，包含账号、上游、过滤与自定义规则'
      } catch (e) {
        this.backupTip = '备份请求失败，请重试'
      }
    },
    async restoreConfig() {
      const input = this.$refs.restoreFile
      const f = input && input.files && input.files[0]
      if (!f) {
        await this.askAlert('请先选择要恢复的 AdGuardHome.yaml 文件！')
        return
      }
      if (f.size > 262144) {
        await this.askAlert('文件过大，不像 AdGuard Home 配置文件！')
        return
      }
      if (!(await this.askConfirm('确定要用所选文件恢复配置吗？将直接覆盖当前配置，恢复后重启 AdGuard Home。'))) return
      const reader = new FileReader()
      reader.onload = async () => {
        const b64 = btoa(unescape(encodeURIComponent(reader.result)))
        const chunks = []
        for (let i = 0; i < b64.length; i += 1000) chunks.push(b64.substr(i, 1000))
        this.busy = true
        try {
          this.backupTip = '正在上传配置...'
          await postAction(['restore_begin'])
          for (let i = 0; i < chunks.length; i++) {
            this.backupTip = '正在上传配置...（' + (i + 1) + '/' + chunks.length + '）'
            await postAction(['restore_chunk'], { adguardhome_chunk: chunks[i] })
          }
          await postAction(['restore_apply'])
          this.tab = 'log'
          await this.pollLog()
        } catch (e) {
          this.backupTip = '恢复请求失败，请重试'
        } finally {
          this.busy = false
          this.refreshDbus(); this.refreshStatus(); this.refreshSysinfo()
        }
      }
      reader.readAsText(f)
    },
    openUpdate() {
      this.showUpdate = true
      if (!this.updateInfo && !this.updateChecking) this.checkUpdate(true)
    },
    async checkUpdate(manual) {
      if (this.updateChecking || this.updating) return
      this.updateChecking = true
      if (manual) this.updateError = ''
      try {
        await postAction(['check_update'])
        for (let n = 0; n < 90; n++) {
          await new Promise((res) => setTimeout(res, 1000))
          let txt = ''
          try { txt = await getTempText('/_temp/agh_update.json') } catch (e) { continue }
          if (!txt || !txt.trim()) continue
          const info = JSON.parse(txt)
          this.updateInfo = info
          if (manual) {
            if (!info.ok) this.updateError = info.error || '检查更新失败，请重试'
            try { this.updateLog = await getTempText('/_temp/agh_update_log.txt') } catch (e) { /* ignore */ }
          }
          return
        }
        if (manual) this.updateError = '检查更新超时，请检查路由器网络后重试'
      } catch (e) {
        if (manual) this.updateError = '检查更新失败，请重试'
      } finally {
        this.updateChecking = false
      }
    },
    async doUpdate() {
      if (!this.canUpdate) return
      if (!(await this.askConfirm('确定要在线更新到 v' + this.updateInfo.latest + ' 吗？更新期间插件会短暂重启，配置与设置保留。'))) return
      this.updating = true
      this.updateDone = false
      this.updateError = ''
      this.updateLog = '正在启动在线更新...\n'
      try {
        await postAction(['do_update'])
        for (let n = 0; n < 600; n++) {
          await new Promise((res) => setTimeout(res, 1000))
          let txt = ''
          try { txt = await getTempText('/_temp/agh_update_log.txt') } catch (e) { continue }
          if (txt) {
            this.updateLog = txt.replace(/DD01N05S/g, '')
            this.$nextTick(() => {
              const el = this.$refs.updLogArea
              if (el) el.scrollTop = el.scrollHeight
            })
          }
          if (txt.indexOf('DD01N05S') !== -1) {
            this.updateDone = txt.indexOf('在线更新成功') !== -1
            if (!this.updateDone) this.updateError = '更新未成功，请查看上方日志'
            this.refreshDbus(); this.refreshStatus(); this.refreshSysinfo()
            return
          }
        }
        this.updateError = '更新超时，请到「查看日志」确认，或改用离线包'
      } catch (e) {
        this.updateError = '启动更新失败，请重试'
      } finally {
        this.updating = false
      }
    },
    reloadPage() {
      location.reload()
    },
    openPanel(hash) {
      window.open(this.panelBase + hash, '_blank')
    },
    backToSoftCenter() {
      location.href = '/Module_Softcenter.asp'
    }
  }
}
</script>

<style>
.agh-sp { flex: 1; }
.agh-hd { display: flex; align-items: center; gap: 8px; padding: 12px 16px 6px; flex-wrap: wrap; border-bottom: 1px solid var(--agh-border); margin: 0 2px; }
.agh-hd h1 { font-size: 16px; white-space: nowrap; font-weight: 700; color: #fff; letter-spacing: 0.2px; margin: 0; }
.agh-pkg {
  border: 1px solid var(--agh-brand-border); border-radius: var(--agh-radius-sm);
  padding: 2px 7px; color: var(--agh-text-2); font-size: 11px; font-family: var(--agh-mono); background: var(--agh-brand-soft);
}
.agh-verbtn { cursor: pointer; position: relative; }
.agh-ver {
  border: 1px solid var(--agh-brand); color: var(--agh-brand-text);
  border-radius: var(--agh-radius-pill); padding: 2px 8px; font-size: 11px; font-family: var(--agh-mono); display: inline-flex; align-items: center; gap: 4px;
  font-weight: 600; background: var(--agh-brand-soft);
}
.agh-gbtn {
  background: transparent; border: none; color: var(--agh-text-2);
  font-size: 12px; cursor: pointer; padding: 3px 4px; font-family: inherit; white-space: nowrap; flex: none;
}
.agh-gbtn:hover { color: var(--agh-brand-text); }
.agh-btn {
  background: var(--agh-btn-bg); border: 1px solid var(--agh-brand-border);
  color: var(--agh-text); border-radius: var(--agh-radius-sm);
  padding: 3px 10px; font-size: 12px; cursor: pointer; font-family: inherit;
  white-space: nowrap;
}
.agh-btn:hover:not(:disabled) { background: var(--agh-brand-soft); }
.agh-btn:disabled { opacity: 0.45; cursor: not-allowed; }
.agh-btn-danger { border-color: rgba(239, 68, 68, 0.55); color: var(--agh-block-text); }
.agh-pri {
  background: var(--agh-primary-bg); border-color: var(--agh-primary-border);
  color: #fff; font-weight: 600;
}
.agh-pri:hover:not(:disabled) { background: var(--agh-primary-hover); }

.agh-strip {
  margin: 10px 16px 12px; border: 1px solid var(--agh-border);
  border-radius: var(--agh-radius-sm); padding: 8px 12px; display: flex;
  align-items: center; gap: 8px; background: var(--agh-surface);
  font-size: 12px; color: var(--agh-text-2); flex-wrap: nowrap; white-space: nowrap; overflow: hidden;
}
.agh-strip b { color: var(--agh-text); }
.agh-strip-r { color: var(--agh-text-3); white-space: nowrap; }

.agh-hero {
  position: relative; margin: 10px 16px 0; border: 1px solid var(--agh-brand-border);
  border-radius: var(--agh-radius);
  background: linear-gradient(115deg, var(--agh-hero-tint), var(--agh-panel-bg) 62%);
  box-shadow: inset 0 2px 0 0 var(--agh-brand), 0 6px 22px rgba(0, 0, 0, 0.28);
  padding: 16px 18px 13px; overflow: hidden;
}
.agh-globe { position: absolute; right: 84px; top: -58px; opacity: 0.5; color: var(--agh-brand); pointer-events: none; }
.agh-eyebrow { display: flex; align-items: center; gap: 8px; position: relative; flex-wrap: wrap; padding-right: 92px; }
.agh-pill {
  display: inline-flex; align-items: center; gap: 6px;
  border-radius: var(--agh-radius-pill); padding: 3px 12px;
  font-size: 12px; font-weight: 600;
}
.agh-state-on { background: var(--agh-brand-soft); border: 1px solid var(--agh-brand); color: var(--agh-brand-text); }
.agh-state-warn { background: rgba(245, 158, 11, 0.15); border: 1px solid var(--agh-warn); color: var(--agh-warn-text); }
.agh-state-off { background: rgba(255, 255, 255, 0.06); border: 1px solid var(--agh-border-strong); color: var(--agh-text-3); }
.agh-chip { background: rgba(0, 0, 0, 0.35); border: 1px solid var(--agh-brand-border); color: var(--agh-text-2); }
.agh-dot {
  width: 7px; height: 7px; border-radius: 50%; background: var(--agh-brand);
  box-shadow: 0 0 8px var(--agh-brand); display: inline-block; flex: none;
}
.agh-dot.dim { background: var(--agh-text-3); box-shadow: none; }
.agh-uptime { color: var(--agh-text-3); font-size: 12.5px; }
.agh-swcol { position: absolute; right: 18px; top: 16px; text-align: center; z-index: 1; }
.agh-bigsw {
  width: 64px; height: 32px; border-radius: 999px; cursor: pointer; position: relative;
  background: rgba(var(--agh-brand-rgb), 0.28); border: 1.5px solid var(--agh-brand);
  transition: background 0.2s;
}
.agh-bigsw::after {
  content: ""; position: absolute; top: 3px; left: 36px; width: 23px; height: 23px;
  border-radius: 50%; background: var(--agh-brand);
  box-shadow: 0 0 12px rgba(var(--agh-brand-rgb), 0.8); transition: left 0.2s;
}
.agh-bigsw.off { background: rgba(255, 255, 255, 0.08); border-color: var(--agh-text-3); }
.agh-bigsw.off::after { left: 4px; background: #8fa0ab; box-shadow: none; }
.agh-bigsw.busy { opacity: 0.55; pointer-events: none; }
.agh-swcap { margin-top: 5px; font-size: 12px; color: var(--agh-brand-text); }
.agh-swcap.off { color: var(--agh-text-3); }

.agh-metrics { display: flex; gap: 30px; margin-top: 18px; position: relative; align-items: baseline; flex-wrap: wrap; }
.agh-metric { display: flex; align-items: baseline; gap: 7px; }
.agh-mk { color: var(--agh-text-2); font-size: 12.5px; display: flex; align-items: center; gap: 6px; }
.agh-mv { font-size: 27px; font-weight: 700; color: #fff; line-height: 1.15; }
.agh-mv-sm { font-size: 19px; }
.agh-mu { font-size: 12px; color: var(--agh-text-3); }

.agh-herobtm { display: flex; align-items: center; gap: 9px; margin-top: 18px; position: relative; flex-wrap: wrap; }
.agh-nodepill {
  display: inline-flex; align-items: center; gap: 7px; border: 1px solid var(--agh-border);
  border-radius: var(--agh-radius-pill); padding: 4px 13px; background: rgba(0, 0, 0, 0.35);
  color: var(--agh-text-2); font-size: 12.5px;
}
.agh-nodepill b { color: var(--agh-text); }
.agh-clock { color: var(--agh-text-3); font-size: 12px; font-family: var(--agh-mono); }

.agh-detail, .agh-check {
  position: relative; margin-top: 12px; border: 1px solid var(--agh-border);
  border-radius: var(--agh-radius-sm); background: rgba(0, 0, 0, 0.38); padding: 9px 14px;
}
.agh-drow { display: flex; gap: 14px; padding: 3px 0; font-size: 12.5px; }
.agh-drow span { width: 72px; flex: none; color: var(--agh-text-3); }
.agh-drow b { color: var(--agh-text); font-weight: 500; }
.agh-check { line-height: 2; font-size: 12.5px; }
.agh-boxclose { position: absolute; top: 6px; right: 8px; background: transparent; border: none; color: var(--agh-text-3); font-size: 13px; cursor: pointer; padding: 2px 6px; line-height: 1; }
.agh-boxclose:hover { color: var(--agh-text); }
.agh-ok { color: var(--agh-ok-text); font-weight: 700; }
.agh-bad { color: var(--agh-block-text); font-weight: 700; }

.agh-tabs { display: flex; gap: 36px; margin: 16px 16px 0; border-bottom: 1px solid var(--agh-border); padding: 0 4px; flex-wrap: wrap; }
.agh-tab { padding: 8px 2px; color: var(--agh-text-2); cursor: pointer; font-size: 14.5px; position: relative; }
.agh-tab:hover { color: var(--agh-text); }
.agh-tab.act { color: var(--agh-brand-text); font-weight: 700; }
.agh-tab.act::after {
  content: ""; position: absolute; left: 0; right: 0; bottom: -1px; height: 2px;
  background: var(--agh-brand); box-shadow: 0 0 10px rgba(var(--agh-brand-rgb), 0.9);
}

.agh-panel {
  margin: 14px 16px; border: 1px solid var(--agh-border);
  border-radius: var(--agh-radius-sm); background: var(--agh-panel-bg); overflow: hidden;
}
.agh-row {
  display: flex; align-items: center; gap: 14px; padding: 11px 16px;
  border-bottom: 1px solid var(--agh-kv-hline); flex-wrap: wrap;
}
.agh-row:last-child { border-bottom: none; }
.agh-rt {
  width: 118px; color: var(--agh-text); flex: none; background: var(--agh-kv-left-bg);
  margin: -11px 0 -11px -16px; padding: 11px 6px 11px 16px; align-self: stretch;
  display: flex; align-items: center; font-size: 13px;
}
.agh-rd { color: var(--agh-text-3); font-size: 12px; flex: 1; min-width: 180px; }
.agh-tag {
  border: 1px solid var(--agh-brand-border); color: var(--agh-brand-text);
  background: var(--agh-brand-soft); border-radius: var(--agh-radius-pill);
  padding: 2px 10px; font-size: 11.5px; white-space: nowrap;
}
.agh-tag-dim { border-color: var(--agh-border-strong); color: var(--agh-text-3); background: transparent; }
.agh-mini {
  width: 48px; height: 24px; border-radius: 999px; cursor: pointer; position: relative; flex: none;
  background: rgba(var(--agh-brand-rgb), 0.28); border: 1.5px solid var(--agh-brand);
  transition: background 0.2s;
}
.agh-mini::after {
  content: ""; position: absolute; top: 2.5px; left: 27px; width: 16px; height: 16px;
  border-radius: 50%; background: var(--agh-brand); transition: left 0.2s;
}
.agh-mini.off { background: rgba(255, 255, 255, 0.07); border-color: rgba(255, 255, 255, 0.28); }
.agh-mini.off::after { left: 3px; background: #8fa0ab; }
.agh-input {
  background: var(--agh-input-bg); border: 1px solid var(--agh-input-border);
  color: var(--agh-text); border-radius: var(--agh-radius-sm); padding: 5px 9px;
  width: 86px; font-size: 13px; font-family: inherit;
}
.agh-input:focus { outline: none; border-color: var(--agh-brand); box-shadow: 0 0 0 2px var(--agh-brand-soft); }
.agh-file { color: var(--agh-text-2); font-size: 12.5px; max-width: 230px; }
.agh-resetbox { display: flex; flex-direction: column; gap: 7px; flex: 1; min-width: 260px; }
.agh-checkline { color: var(--agh-gold); font-size: 12.5px; display: inline-flex; align-items: center; gap: 5px; cursor: pointer; }

.agh-doc { padding: 12px 18px; line-height: 1.9; color: var(--agh-text-2); font-size: 12.5px; }
.agh-doc p { margin: 0 0 8px; }
.agh-doc em { color: var(--agh-brand-text); font-style: normal; }
.agh-link { color: var(--agh-brand-text); }

.agh-logbar { display: flex; align-items: center; gap: 10px; padding: 10px 16px; border-bottom: 1px solid var(--agh-kv-hline); }
.agh-log {
  width: 100%; height: 340px; border: none; resize: vertical; display: block;
  background: rgba(0, 0, 0, 0.45); color: var(--agh-text-2);
  font-family: var(--agh-mono); font-size: 11.5px; line-height: 1.7; padding: 10px 14px;
}
.agh-log:focus { outline: none; }

.agh-foot { display: flex; margin: 0 16px 18px; }
.agh-foot .agh-pri { flex: 1; padding: 10px; font-size: 14px; text-align: center; }

.agh-mask {
  position: fixed; inset: 0; background: rgba(5, 10, 14, 0.72); z-index: 300;
  display: flex; align-items: center; justify-content: center;
}
.agh-modal {
  width: 560px; max-width: 92vw; max-height: 80vh; overflow: auto;
  background: var(--agh-panel-bg); border: 1px solid var(--agh-brand-border);
  border-radius: var(--agh-radius); box-shadow: 0 18px 48px rgba(0, 0, 0, 0.55);
}
.agh-modal-hd { display: flex; align-items: center; padding: 12px 16px; border-bottom: 1px solid var(--agh-border); }
.agh-modal-bd { padding: 12px 16px; line-height: 1.85; color: var(--agh-text-2); font-size: 12.5px; }
.agh-modal-bd p { margin: 0 0 8px; }
.agh-modal-bd b { color: var(--agh-brand-text); }
.agh-mask-top { z-index: 400; }
.agh-modal-sm { width: 380px; }
.agh-confirm-bd { padding: 18px 18px 6px; font-size: 13.5px; color: var(--agh-text); line-height: 1.7; }
.agh-initpwd {
  display: flex; align-items: center; gap: 10px; flex-wrap: wrap;
  margin: 10px 16px 0; padding: 10px 14px; font-size: 12.5px; line-height: 1.7;
  color: var(--agh-warn-text); background: rgba(245, 158, 11, 0.10);
  border: 1px solid rgba(245, 158, 11, 0.45); border-radius: var(--agh-radius);
}
.agh-initpwd .agh-mono { font-family: var(--agh-mono); font-size: 14px; }
.agh-pwdwrap { position: relative; display: inline-flex; align-items: center; }
.agh-input-pwd { width: 200px; padding-right: 30px; }
.agh-eye {
  position: absolute; right: 4px; display: inline-flex; align-items: center; justify-content: center;
  width: 24px; height: 24px; padding: 0; border: none; background: transparent;
  color: var(--agh-text-2); cursor: pointer;
}
.agh-eye:hover { color: var(--agh-brand-text); }
.agh-input-pwd::-ms-reveal, .agh-input-pwd::-ms-clear { display: none; }
.agh-eye-inline { position: static; }
.agh-curpwd { font-family: var(--agh-mono); font-size: 13px; color: var(--agh-text); min-width: 110px; }
.agh-pwdform { display: flex; align-items: center; gap: 10px; }
.agh-confirm-ft { display: flex; justify-content: flex-end; gap: 8px; padding: 12px 16px 16px; }
.agh-updbtn { position: relative; }
.agh-ver.is-upgrade {
  border-color: rgba(245, 158, 11, 0.55); background: rgba(245, 158, 11, 0.14);
  color: var(--agh-warn-text); font-weight: 600;
}
.agh-upgtag { color: var(--agh-warn-text); }
.agh-hbtn-xs { height: 23px; padding: 0 7px; font-size: 11px; }
.agh-hbtn-sm { height: 26px; padding: 0 9px; font-size: 11.5px; }
.agh-updlog { margin-top: 8px; }
.agh-upderr { color: var(--agh-block-text); margin-top: 8px; }
.agh-upddone { color: var(--agh-ok-text); margin-top: 8px; }
.agh-updlogarea { height: 180px; margin-top: 10px; border: 1px solid var(--agh-border); border-radius: var(--agh-radius-sm); box-sizing: border-box; }
.agh-updbtns { display: flex; align-items: center; gap: 9px; margin-top: 14px; }
</style>
