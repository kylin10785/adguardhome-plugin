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


    <!-- 状态大卡 -->
    <div class="agh-hero">
      <svg class="agh-globe" width="250" height="250" viewBox="0 0 200 200" fill="none" stroke="currentColor" stroke-width="0.7" aria-hidden="true">
        <circle cx="100" cy="100" r="88" />
        <ellipse cx="100" cy="100" rx="88" ry="34" />
        <ellipse cx="100" cy="100" rx="88" ry="64" />
        <ellipse class="agh-meridian" cx="100" cy="100" rx="88" ry="88" />
        <ellipse class="agh-meridian m2" cx="100" cy="100" rx="88" ry="88" />
        <ellipse class="agh-meridian m3" cx="100" cy="100" rx="88" ry="88" />
        <ellipse class="agh-meridian m4" cx="100" cy="100" rx="88" ry="88" />
        <line x1="12" y1="100" x2="188" y2="100" />
        <line x1="100" y1="12" x2="100" y2="188" />
        <path class="agh-globe-arc" d="M38 128 Q100 38 164 84" />
        <path class="agh-globe-arc a2" d="M52 66 Q118 128 158 140" />
        <circle class="agh-globe-dot" r="2.6" fill="currentColor" stroke="none">
          <animateMotion dur="7s" repeatCount="indefinite" path="M38 128 Q100 38 164 84" />
          <animate attributeName="opacity" values="0;1;1;0" keyTimes="0;0.12;0.85;1" dur="7s" repeatCount="indefinite" />
        </circle>
        <circle class="agh-globe-dot" r="2.2" fill="currentColor" stroke="none">
          <animateMotion dur="9s" begin="-4s" repeatCount="indefinite" path="M52 66 Q118 128 158 140" />
          <animate attributeName="opacity" values="0;1;1;0" keyTimes="0;0.12;0.85;1" dur="9s" begin="-4s" repeatCount="indefinite" />
        </circle>
        <circle class="agh-globe-pulse" cx="164" cy="84" r="3">
          <animate attributeName="r" values="3;13" dur="3.6s" repeatCount="indefinite" />
          <animate attributeName="opacity" values="0.55;0" dur="3.6s" repeatCount="indefinite" />
        </circle>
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
          <span class="agh-mk"><span class="agh-dot"></span>闪存</span>
          <span class="agh-mv">{{ flashText }}</span><span class="agh-mu">MB</span>
        </div>
      </div>
      <div class="agh-herobtm">
        <button type="button" class="agh-btn" @click="showDetail = !showDetail">ⓘ 详细状态</button>
        <button type="button" class="agh-btn" :disabled="!enabled || checking" @click="runSelfcheck">◎ 一键自检</button>
        <button type="button" class="agh-btn" @click="openLog">≣ 查看日志</button>
        <span class="agh-sp"></span>
        <span v-if="stats.todayBlocked !== null" class="agh-todayblock">今日拦截 <b>{{ fmtK(stats.todayBlocked) }}</b></span>
        <button type="button" class="agh-btn" :disabled="!enabled || busy" @click="save(2, 'restart')">↻ 重启插件</button>
      </div>
      <div v-if="showDetail" class="agh-detail">
        <div class="agh-drow"><span>状态</span><b>{{ statusDisplay }}</b></div>
        <div class="agh-drow"><span>内核</span><b>AdGuard Home {{ coreVersion }}</b></div>
        <div class="agh-drow"><span>运行时间</span><b>{{ running && sys.uptime !== '-' ? sys.uptime : '—' }}</b></div>
        <div class="agh-drow"><span>工作模式</span><b>{{ modeText }}</b></div>
      </div>
      <div v-if="checkLines.length" class="agh-check">
        <div v-for="(line, i) in checkLines" :key="i" class="agh-checkitem">
          <span :class="line.cls">{{ line.mark }}</span> {{ line.text }}
        </div>
      </div>
    </div>

    <!-- 页签 -->
    <div class="agh-tabs">
      <div v-for="t in tabs" :key="t.key" class="agh-tab" :class="{ act: tab === t.key }" @click="switchTab(t.key)">{{ t.label }}</div>
    </div>

    <!-- 仪表盘 -->
    <div v-if="tab === 'dash'" class="agh-panel">
      <div class="agh-band">
        <span class="agh-band-title">统计概览</span>
        <span class="agh-band-right"><span class="agh-band-pill">{{ statsBandText }} · 不记录每条查询</span>
        <button type="button" class="agh-btn" :disabled="statsLoading" @click="loadStats">{{ statsLoading ? '刷新中...' : '刷新' }}</button></span>
      </div>
      <div v-if="!running" class="agh-emptyrow"><span class="agh-rd">插件未运行，启动后可用。先到「基本设置」选好工作模式与端口，再打开右上角开关。</span></div>
      <div v-else-if="statsError" class="agh-emptyrow"><span class="agh-rd">{{ statsError }}</span></div>
      <template v-else>
        <div class="agh-statgrid">
          <div class="agh-stat"><span class="agh-stat-k">DNS 查询</span><b>{{ fmtNum(stats.queries) }}</b></div>
          <div class="agh-stat"><span class="agh-stat-k">已拦截</span><b>{{ fmtNum(stats.blocked) }}</b></div>
          <div class="agh-stat"><span class="agh-stat-k">拦截率</span><b>{{ stats.rate }}%</b></div>
          <div class="agh-stat"><span class="agh-stat-k">平均处理</span><b>{{ stats.avgMs }}<small> ms</small></b></div>
        </div>
        <div class="agh-dashgrid">
          <div class="agh-card">
            <div class="agh-card-hd">请求域名排行</div>
            <div v-if="!topQueried.length" class="agh-rd">暂无数据</div>
            <div v-for="t in topQueried" :key="t.name" class="agh-toprow">
              <span class="agh-topname">{{ t.name }}</span>
              <div class="agh-bar"><i :style="{ width: barW(t.count, topQueried) + '%' }"></i></div>
              <span class="agh-topval"><span class="agh-topcnt">{{ fmtK(t.count) }}</span><span class="agh-toppct">({{ pct(t.count, stats.queries) }}%)</span></span>
              <span class="agh-allowsp"></span>
            </div>
          </div>
          <div class="agh-card">
            <div class="agh-card-hd">被拦截域名排行</div>
            <div v-if="!topBlocked.length" class="agh-rd">暂无数据</div>
            <div v-for="t in topBlocked" :key="t.name" class="agh-toprow">
              <span class="agh-topname">{{ t.name }}</span>
              <div class="agh-bar agh-bar-block"><i :style="{ width: barW(t.count, topBlocked) + '%' }"></i></div>
              <span class="agh-topval"><span class="agh-topcnt">{{ fmtK(t.count) }}</span><span class="agh-toppct">({{ pct(t.count, stats.blocked) }}%)</span></span>
              <button type="button" class="agh-allowbtn" :disabled="allowing === t.name" @click="allowDomain(t.name)">{{ allowing === t.name ? '放行中' : '放行' }}</button>
            </div>
          </div>
          <div class="agh-card">
            <div class="agh-card-hd">经常请求的上游服务器</div>
            <div v-if="!topUpstreams.length" class="agh-rd">暂无数据</div>
            <div v-for="t in topUpstreams" :key="t.name" class="agh-toprow">
              <span class="agh-topname">{{ t.name }}</span>
              <div class="agh-bar"><i :style="{ width: barW(t.count, topUpstreams) + '%' }"></i></div>
              <span class="agh-topval"><span class="agh-topcnt">{{ fmtK(t.count) }}</span><span class="agh-toppct">({{ pct(t.count, upstreamTotal) }}%)</span></span>
              <span class="agh-allowsp"></span>
            </div>
          </div>
          <div class="agh-card">
            <div class="agh-card-hd">上游服务器的平均响应时间</div>
            <div v-if="!topUpAvg.length" class="agh-rd">暂无数据</div>
            <div v-for="t in topUpAvg" :key="t.name" class="agh-toprow">
              <span class="agh-topname">{{ t.name }}</span>
              <div class="agh-bar agh-bar-avg"><i :style="{ width: barW(t.ms, topUpAvg, 'ms') + '%' }"></i></div>
              <span class="agh-topval"><span class="agh-topcnt">{{ t.ms }}</span><span class="agh-toppct">ms</span></span>
              <span class="agh-allowsp"></span>
            </div>
          </div>
        </div>
      </template>
    </div>

    <!-- 基本设置 -->
    <div v-if="tab === 'set'" class="agh-panel">
      <div class="agh-band">
        <span class="agh-band-title">运行与模式</span>
        <span class="agh-band-pill">当前模式 · {{ modeText }}</span>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">工作模式<span class="agh-help" :title="modeDesc" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <select class="agh-input agh-select agh-mode-select" v-model="form.mode">
            <option value="takeover">接管全家</option>
            <option value="fancyss">fancyss 串联</option>
            <option value="manual">手动</option>
          </select>
        </div></div>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">进程守护<span class="agh-help" title="默认开启，进程意外退出自动拉起；串进 DNS 主链时请保持开启" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <label class="agh-cbox"><input type="checkbox" v-model="form.watchdog" /><span>开启</span></label>
          <span class="agh-rd agh-rd-inline">进程意外退出自动拉起（推荐）</span>
        </div></div>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">DNS 端口<span class="agh-help" title="默认 5335。不能是 53（系统 dnsmasq 在用），也不能与 API 端口相同；运行中改动保存后重启生效" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <input class="agh-input agh-port" type="text" inputmode="numeric" maxlength="5" v-model="form.dnsPort" />
          <span class="agh-rd agh-rd-inline">默认 5335，不能填 53</span>
        </div></div>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">API 端口<span class="agh-help" title="默认 3000。插件页读统计/规则走这个端口，不要暴露到外网" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <input class="agh-input agh-port" type="text" inputmode="numeric" maxlength="5" v-model="form.webPort" />
          <span class="agh-rd agh-rd-inline">默认 3000，不要暴露到外网</span>
        </div></div>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">统计时长<span class="agh-help" title="仪表盘统计保留时长，默认 24 小时。时长越长统计库占闪存越多，保存后重启生效" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <select class="agh-input agh-select" v-model="form.statsInterval">
            <option value="24h">24 小时</option>
            <option value="7d">7 天</option>
            <option value="30d">30 天</option>
          </select>
          <span class="agh-rd agh-rd-inline">默认 24 小时，越长越占闪存</span>
        </div></div>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">规则更新间隔<span class="agh-help" title="过滤规则自动更新间隔，默认 24 小时。间隔越短规则越新、下载越频繁，保存后重启生效" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <select class="agh-input agh-select" v-model="form.filterInterval">
            <option value="6">6 小时</option>
            <option value="12">12 小时</option>
            <option value="24">24 小时</option>
            <option value="72">3 天</option>
          </select>
          <span class="agh-rd agh-rd-inline">默认 24 小时</span>
        </div></div>
      </div>
      <div class="agh-band">
        <span class="agh-band-title">DNS 设置</span>
        <span class="agh-band-pill">{{ running ? cacheBandText : '启动后可用' }}</span>
      </div>
      <div :class="{ 'agh-disabled-sec': !running }">
      <div class="agh-kv">
        <div class="agh-kv-key">上游 DNS<span class="agh-help" title="每行一个，支持 https://（DoH）、tls://（DoT）、纯 IP；可用 [/域名/]服务器 写法指定域名走特定上游" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val">
          <div class="agh-ctrl agh-ctrl-top">
            <textarea class="agh-textarea" rows="3" v-model="dns.upstream" placeholder="每行一个，如 https://dns.alidns.com/dns-query"></textarea>
            <button type="button" class="agh-btn" :disabled="upstreamTesting" @click="testUpstream">{{ upstreamTesting ? '测试中...' : '测试上游' }}</button>
          </div>
          <div v-if="upstreamShow && upstreamResults.length" class="agh-uptest">
            <div class="agh-uptest-hd"><span>测速结果</span><span class="agh-sp"></span><button type="button" class="agh-gbtn agh-uptest-x" @click="upstreamShow = false">✕</button></div>
            <div v-for="(r, i) in upstreamResults" :key="i" class="agh-uptest-row">
              <span class="agh-updot" :class="'is-' + r.state"></span>
              <span class="agh-upaddr" :title="r.addr">{{ r.addr }}</span>
              <span class="agh-upmeta" :class="'is-' + r.state">{{ r.meta }}</span>
            </div>
          </div>
        </div>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">Bootstrap DNS<span class="agh-help" title="解析上游 DoH/DoT 域名本身用的纯 IP 服务器" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <textarea class="agh-textarea" rows="3" v-model="dns.bootstrap" placeholder="每行一个纯 IP，如 223.5.5.5"></textarea>
        </div></div>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">Fallback DNS<span class="agh-help" title="上游全部无响应时才用的备用服务器，可留空" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <textarea class="agh-textarea" rows="2" v-model="dns.fallback" placeholder="可留空，每行一个"></textarea>
        </div></div>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">乐观缓存<span class="agh-help" title="缓存过期也先答旧结果、后台刷新，打开网页更快" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <label class="agh-cbox"><input type="checkbox" v-model="dns.cacheOptimistic" /><span>开启</span></label>
          <span class="agh-rd agh-rd-inline">过期先答旧结果、后台刷新（推荐）</span>
        </div></div>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">DNS 缓存大小<span class="agh-help" title="查过的域名结果存内存，下次直接答；默认 4 MB" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <select class="agh-input agh-select" v-model="dns.cacheSizeMb">
            <option value="0">关闭</option>
            <option value="1">1 MB</option>
            <option value="2">2 MB</option>
            <option value="4">4 MB</option>
            <option value="8">8 MB</option>
            <option v-if="dns.cacheCustomBytes" value="custom">当前 {{ cacheCustomMb }} MB</option>
          </select>
        </div></div>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">DNSSEC<span class="agh-help" title="校验 DNSSEC 签名，防伪造应答（国内上游支持有限）" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <label class="agh-cbox"><input type="checkbox" v-model="dns.dnssec" /><span>开启</span></label>
        </div></div>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">禁用 IPv6 解析<span class="agh-help" title="开启后 AAAA 查询直接返回空，家里没有 IPv6 时可开" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <label class="agh-cbox"><input type="checkbox" v-model="dns.disableIpv6" /><span>开启</span></label>
          <span class="agh-rd agh-rd-inline">AAAA 查询直接返回空</span>
        </div></div>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">拦截模式<span class="agh-help" title="被拦截域名返回什么应答" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <select class="agh-input agh-select" v-model="dns.blockingMode">
            <option value="default">默认（0.0.0.0 / ::）</option>
            <option value="refused">REFUSED</option>
            <option value="nxdomain">NXDOMAIN</option>
            <option value="null_ip">空 IP</option>
          </select>
        </div></div>
      </div>
      <div v-if="dnsMsg" class="agh-kv">
        <div class="agh-kv-key"></div>
        <div class="agh-kv-val"><span class="agh-rd">{{ dnsMsg }}</span></div>
      </div>
      </div>
      <div class="agh-savebar">
        <span class="agh-savehint">{{ running ? '修改后点右侧按钮保存并应用，DNS 选项与模式/端口一起生效。' : '未运行：先保存模式与端口，再打开右上角开关，DNS 选项启动后可改。' }}</span>
        <button type="button" class="agh-btn agh-pri agh-savebtn" :disabled="busy" @click="saveApply">保存 &amp; 应用{{ dirty ? '（有未保存修改）' : '' }}</button>
      </div>
    </div>

    <!-- 过滤规则 -->
    <div v-if="tab === 'stats'" class="agh-panel">
      <div class="agh-band">
        <span class="agh-band-title">过滤规则订阅</span>
        <span class="agh-band-right"><span class="agh-band-pill">{{ rules.length }} 个订阅 · 共 {{ fmtNum(rulesTotalCount) }} 条 · 自动更新</span>
        <button type="button" class="agh-btn" :disabled="rulesRefreshing || !running" @click="refreshRules">{{ rulesRefreshing ? '更新中...' : '立即更新规则' }}</button></span>
      </div>
      <div v-if="!running" class="agh-emptyrow"><span class="agh-rd">插件未运行，启动后可用。</span></div>
      <div v-else-if="!rules.length" class="agh-emptyrow"><span class="agh-rd">暂无规则列表，开启插件后自动下载。</span></div>
      <div v-for="r in rules" :key="r.id" class="agh-rulerow" :class="{ 'is-off': !r.enabled }">
        <span class="agh-dot" :class="{ dim: !r.enabled }"></span>
        <div class="agh-ruleinfo">
          <div class="agh-rulename"><b>{{ r.name || ('规则 ' + r.id) }}</b>
            <span class="agh-band-pill agh-rulechip">{{ fmtNum(r.count) }} 条</span>
            <span class="agh-band-pill agh-rulechip agh-chip-dim">更新于 {{ ruleTime(r.updated) }}</span>
          </div>
          <span class="agh-ruleurl" :title="r.url">{{ r.url }}</span>
        </div>
        <label class="agh-cbox agh-rulecheck"><input type="checkbox" :checked="r.enabled" @change="toggleRule(r)" /><span>启用</span></label>
        <button type="button" class="agh-btn agh-btn-danger" :disabled="busy" @click="removeRule(r)">删除</button>
      </div>
      <div class="agh-band">
        <span class="agh-band-title">添加规则订阅</span>
        <span class="agh-band-pill">支持 AdGuard / hosts 格式</span>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">新订阅<span class="agh-help" title="填名称与规则文件 URL，添加后自动下载；下载慢时可能要等一会" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <input class="agh-input agh-addname" type="text" maxlength="60" v-model="newRuleName" placeholder="名称，如 秋风广告规则" />
          <input class="agh-input agh-addurl" type="text" v-model="newRuleUrl" placeholder="规则文件 URL，https://..." />
          <button type="button" class="agh-btn agh-pri" :disabled="addingRule || !running" @click="addRule">{{ addingRule ? '添加中...' : '添加' }}</button>
        </div></div>
      </div>
      <div class="agh-band">
        <span class="agh-band-title">自定义过滤规则</span>
        <span class="agh-band-pill">||域名^ 拦截 · @@||域名^ 放行 · # 注释</span>
      </div>
      <div class="agh-kv-block">
        <textarea class="agh-textarea agh-userules" rows="6" v-model="userRules" placeholder="||example.com^"></textarea>
      </div>
      <div class="agh-savebar">
        <span class="agh-savehint">{{ rulesMsg || '每行一条，保存后立即生效。' }}</span>
        <button type="button" class="agh-btn agh-pri agh-savebtn" :disabled="savingUserRules || !running" @click="saveUserRules">{{ savingUserRules ? '保存中...' : '保存自定义规则' }}</button>
      </div>
    </div>

    <!-- 备份与恢复 -->
    <div v-if="tab === 'bak'" class="agh-panel">
      <div class="agh-band">
        <span class="agh-band-title">配置备份与恢复</span>
        <span class="agh-band-pill">AdGuardHome.yaml</span>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">备份配置<span class="agh-help" title="包含账号、上游、过滤与自定义规则，升级插件前建议先下载一份" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <button type="button" class="agh-btn" :disabled="!enabled" @click="backupConfig">下载当前配置</button>
          <span class="agh-rd agh-rd-inline">{{ backupTip }}</span>
        </div></div>
      </div>
      <div class="agh-kv">
        <div class="agh-kv-key">恢复配置<span class="agh-help" title="恢复后管理员账号以备份文件为准，恢复将直接覆盖当前配置并重启" tabindex="0">ⓘ</span></div>
        <div class="agh-kv-val"><div class="agh-ctrl">
          <label class="agh-btn agh-filebtn" :class="{ 'agh-btn-dis': !enabled }">选择文件<input ref="restoreFile" class="agh-file" type="file" accept=".yaml,.yml" :disabled="!enabled" @change="restoreFileName = $event.target.files[0] ? $event.target.files[0].name : ''" /></label>
          <span class="agh-rd agh-rd-inline">{{ restoreFileName || '未选择文件' }}</span>
          <button type="button" class="agh-btn" :disabled="!enabled || busy" @click="restoreConfig">恢复并重启</button>
        </div></div>
      </div>
      <div class="agh-emptyrow"><span class="agh-rd">备份文件含账号密码哈希，请勿外传。</span></div>
      <div v-if="!enabled" class="agh-emptyrow"><span class="agh-rd">插件未开启，开启后可备份 / 恢复。</span></div>
    </div>

    <!-- 使用说明 -->
    <div v-if="tab === 'doc'" class="agh-panel">
      <div class="agh-band"><span class="agh-band-title">使用说明</span><span class="agh-band-pill">核心无网页后台 · 设置都在本页</span></div>
      <div class="agh-doc">
        <p>1. 首次安装<em>不自动启动</em>：装完先到「基本设置」确认工作模式与端口（默认 DNS 5335、API 3000，可改），保存后再打开右上角开关。首次开启核心<em>自动生成默认配置</em>，不用走向导、不用记任何密码。核心已裁掉网页后台，所有设置都在本插件页：统计看「仪表盘」，规则在「过滤规则」，上游等 DNS 选项在「基本设置」。</p>
        <p>2. 工作模式首装自动检测：装了 fancyss 且已开启，默认<em>fancyss 串联</em>（自动把 fancyss 中国 DNS 改指向本插件，热重载生效不断代理；切走/关闭/卸载自动恢复 fancyss 默认）；没装 fancyss 默认<em>接管全家</em>（全家设备自动走过滤，免逐台改 DNS）。也可以在基本设置改成<em>手动</em>，自己把 DNS 指向本插件：MC/Mihomo 的 nameserver 写 <em>127.0.0.1:5335</em>（冒号，端口按你的 DNS 端口设置；写成 127.0.0.1#5335 井号是 dnsmasq 写法，MC 照抄会静默失效、拦截不涨）。三种模式只能选一种。</p>
        <p>3. 预置三条过滤规则：<em>OISD Small + anti-AD + 秋风 AWAvenue</em>，首次开启后自动下载，下载完自动生效（刚开启时规则页可能显示 0 条，等一会刷新）。「过滤规则」页可添加/删除订阅、改自定义规则；仪表盘被拦截榜单每行有<em>放行</em>按钮，误杀的域名点一下就加白名单。</p>
        <p>4. 统计默认保留<em>24 小时</em>，基本设置可选 7 天/30 天（越长越占闪存）。仪表盘看查询量、拦截率与域名/上游排行；状态卡上的<em>一键自检</em>会真实发出 DNS 查询，验证解析与拦截，并诊断流量路径（模式是否有效、dnsmasq/fancyss/MC 是否真的把查询送到本插件、MC nameserver 冒号格式、劫持计数）；出现 ✗ 按提示改，截图发出来也能定位。</p>
        <p>5. 上游 DNS 默认阿里 + 腾讯 DoH，基本设置里可改，<em>测试上游</em>按钮可一键测速（未保存也能测）。端口改动保存后重启核心生效，端口不能是 53、两个不能相同。</p>
        <p>6. 「备份与恢复」可下载/恢复配置文件（AdGuardHome.yaml，含上游、规则与账号哈希，<em>请勿外传</em>）；恢复直接覆盖当前配置并重启。升级插件前建议先备份一份。插件升级点顶栏<em>版本号</em>在线一键更新（从 GitHub 下载并校验，覆盖升级保留配置与设置），或用新版离线包在软件中心覆盖安装。</p>
        <p>7. 本插件<em>不记录查询日志</em>，不会越用越占空间。若无必要请勿把 API 端口暴露到外网。出问题先点<em>一键自检</em>，或点状态卡<em>查看日志</em>把日志复制发出来，方便定位。</p>
        <p>AdGuard Home 是一款全网级别的广告与追踪拦截 DNS 服务器，为全家设备过滤广告、追踪与恶意域名。<a class="agh-link" href="https://github.com/AdguardTeam/AdGuardHome" target="_blank" rel="noopener">AdGuard Home 官方项目地址</a></p>
      </div>
    </div>

    <!-- 操作日志弹窗 -->
    <div v-if="opText && !opClosed" class="agh-mask" @click.self="closeOpLog">
      <div class="agh-modal" @mouseenter="opHover = true" @mouseleave="opHover = false">
        <div class="agh-modal-hd"><span class="agh-op-ico">&gt;_</span><b>操作日志</b><span v-if="opRunning" class="agh-op-run"><span class="agh-spin"></span>运行中</span><span class="agh-sp"></span><button type="button" class="agh-gbtn" @click="closeOpLog">✕</button></div>
        <div class="agh-modal-bd agh-op-log"><pre ref="opPre">{{ opText }}</pre></div>
        <div class="agh-confirm-ft agh-op-ft">
          <span class="agh-op-status">{{ opStatusText }}</span><span class="agh-sp"></span>
          <button type="button" class="agh-btn agh-pri" :disabled="opRunning" @click="closeOpLog">{{ opBtnLabel }}</button>
        </div>
      </div>
    </div>

    <!-- 查看日志弹窗：插件操作日志 + 核心日志尾部，方便反馈问题不用 SSH -->
    <div v-if="showLog" class="agh-mask">
      <div class="agh-modal agh-log-modal">
        <div class="agh-modal-hd"><span class="agh-op-ico">&gt;_</span><b>查看日志</b><span class="agh-sp"></span><button type="button" class="agh-gbtn" @click="showLog = false">✕</button></div>
        <div class="agh-modal-bd agh-op-log agh-viewlog"><pre ref="logPre">{{ logText }}</pre></div>
        <div class="agh-confirm-ft agh-op-ft">
          <span class="agh-op-status">操作日志与核心日志各最后 100 行</span><span class="agh-sp"></span>
          <button type="button" class="agh-btn" :disabled="logLoading" @click="loadLog">{{ logLoading ? '刷新中...' : '刷新' }}</button>
          <button type="button" class="agh-btn" :disabled="!logText" @click="copyLog">{{ logCopied ? '已复制' : '复制全部' }}</button>
          <button type="button" class="agh-btn agh-pri" @click="showLog = false">关闭</button>
        </div>
      </div>
    </div>

    <!-- 页面内确认弹窗（替代浏览器原生 confirm/alert） -->
    <div v-if="confirmBox.show" class="agh-mask agh-mask-top">
      <div class="agh-modal agh-modal-sm">
        <div class="agh-modal-bd agh-confirm-bd">{{ confirmBox.text }}</div>
        <div class="agh-confirm-ft">
          <button v-if="!confirmBox.okOnly" type="button" class="agh-btn" @click="resolveConfirm(false)">取消</button>
          <button type="button" class="agh-btn agh-pri" @click="resolveConfirm(true)">确定</button>
        </div>
      </div>
    </div>

    <!-- 更新日志弹窗 -->
    <div v-if="showChangelog" class="agh-mask">
      <div class="agh-modal">
        <div class="agh-modal-hd"><b>更新日志</b><span class="agh-sp"></span><button type="button" class="agh-gbtn" @click="showChangelog = false">✕</button></div>
        <div class="agh-modal-bd">
          <p><b>v1.4.19</b>：修复新固件（如魔盒 Air GS7 Air、RT-BE88U）无 curl 时仪表盘不显示、DNS 设置空白、保存/重启失败（面板 API 改探针直连核心）；修复状态偶发误判未运行（软件中心 -403 不再采信，进程+DNS 监听双确认，统计接口 401/403 自愈）；手动模式提示分清 MC 冒号与 dnsmasq 井号写法；一键自检升级只读路径诊断（模式一致性、dnsmasq/fancyss 指向、MC 配置格式与劫持计数、经 MC DNS 对比、servers-file 上游）；新增查看日志弹窗。覆盖升级保留配置与设置。</p>
          <p><b>v1.4.18-test3</b>：修复手动模式提示误导：MC/Mihomo 的 nameserver 必须写冒号 127.0.0.1:端口，井号是 dnsmasq 写法、MC 照抄会静默查 dnsmasq 导致拦截不涨（提示/说明/日志已分开写清）。一键自检升级为路径诊断：模式与环境一致性（选 fancyss 串联但无 fancyss 直接标红）、dnsmasq 转发/fancyss 指向、MC 配置井号格式检查、经 MC DNS 与直查 AGH 对比、MC 劫持计数与 DNAT 截胡提示、dnsmasq 上游指向；全部只读，读不到显示未检测到不误报。其余同 v1.4.18-test2。</p>
          <p><b>v1.4.18-test2</b>：修复状态偶发误判「进程未运行」（软件中心接口偶发 -403 被前端采信）：无效状态自动重试并保留上次有效状态，详细状态不再显示裸错误码；后端状态判定改为进程+DNS 端口监听双确认；统计接口 401/403 自动重建统计账号自愈。其余同 v1.4.18-test。</p>
          <p><b>v1.4.18-test</b>：修复博通梅林固件（如 RT-BE88U）无 curl 时统计读取失败、DNS 设置空白、保存/重启应用失败：面板 API 改由内置探针直连本机核心，不再依赖系统 curl（有 curl 时探针优先、curl 兜底）；base64 缺失时探针兜底；DoH 上游测速无 curl 时明确提示测不了，不再误报不通；在线更新仍需 curl，无 curl 时明确提示改用离线包。新增「查看日志」：状态卡按钮打开弹窗，显示插件操作日志与核心日志各最后 100 行，支持刷新/一键复制，反馈问题不用 SSH。其余同 v1.4.18。</p>
          <p><b>v1.4.18</b>：面板替代网页后台：核心裁掉前端/DHCP/查询日志/自动更新/QUIC/gonum 等，核心 7.77MB 降至约 3.4MB，闪存占用大幅下降；新增仪表盘（统计概览+域名/上游排行、被拦截一键放行）；工作模式三档（fancyss 串联自动设置热重载/接管全家/手动，首装自动检测）；首装不自动启动、取消向导自动生成默认配置，预置 OISD Small+anti-AD+秋风三规则；基本设置含上游测速、统计时长、规则更新间隔、端口设置；API 只绑 127.0.0.1；备份含插件设置兼容旧备份；修复开启/重启偶发失败、恢复卡住、删订阅残留文件等问题。注意：不支持 quic://、sdns:// 上游（改用 https:// DoH）；升级后旧统计清零重新计数。覆盖升级保留配置与设置。</p>
          <p><b>v1.4.17</b>：在线更新强制校验证书与 SHA-256，校验信息缺失直接中止；安装清理不再误删数据目录；去掉 dbus eval 注入风险。</p>
          <p><b>v1.4.16</b>：状态卡指标改名内存/闪存。</p>
          <p><b>v1.4.15</b>：状态卡指标改名内存占用/闪存占用。</p>
          <p><b>v1.4.14</b>：去掉重置行与跳后台过滤器/DNS 设置按钮。</p>
          <p><b>v1.4.13</b>：删掉过滤规则页签，跳后台按钮挪到基本设置。</p>
          <p><b>v1.4.12</b>：保存&应用按钮只在基本设置页显示。</p>
          <p><b>v1.4.11</b>：弹窗点外部不再关闭，只能点按钮关。</p>
          <p><b>v1.4.10</b>：修复改账号 local 变量在 case 里不生效导致必失败。</p>
          <p><b>v1.4.9</b>：改账号诊断日志 v2。</p>
          <p><b>v1.4.8</b>：修复改账号时残留旧字段导致误判失败。</p>
          <p><b>v1.4.7</b>：用户名校验改 tr 实现（兼容 busybox）。</p>
          <p><b>v1.4.6</b>：修复改用户名被误判非法字符（busybox case 字符类问题）。</p>
          <p><b>v1.4.5</b>：改账号失败诊断日志。</p>
          <p><b>v1.4.4</b>：管理员账号区重新设计（带标签的用户名/新密码字段）。</p>
          <p><b>v1.4.3</b>：管理员账号改回行内直接输入修改，去掉弹窗。</p>
          <p><b>v1.4.2</b>：修复 1.4.1 脚本语法错误；密码行去掉当前密码显示图标，弹窗眼睛图标方向修正。</p>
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
          <p><b>v1.1.0</b>：插件页界面改版（仿 fancyss 3.7.0 设计，Vue 重写）：状态大卡 + 解析延迟/内存/闪存占用/规则更新指标、四皮肤自动切换、页签化设置。功能与后端不变，覆盖升级保留现有配置与设置。</p>
          <p><b>v1.0.9</b>：新增全家 DNS 接管开关（仅全新安装默认开）：向导完成后全家设备免设置走过滤；用 fancyss/MC 串联的用户请关闭。覆盖升级默认关闭、不动现有串联；关闭/卸载自动恢复原 DNS。</p>
          <p><b>v1.0.8</b>：核心 AdGuard Home 更新至 v1.0.3（含两个安全修复）；另出博通 hnd 32 位/64 位包，安装时自动校验架构。</p>
          <p><b>v1.0.7</b>：一键自检探针由 Go 改为 Rust 重写，体积由 522KB 降至 160KB。</p>
          <p><b>v1.0.6</b>：进程守护默认开、查询日志默认关（保留 24 小时）、安装空间提醒、向导端口警告与串联说明补强。</p>
        </div>
      </div>
    </div>

    <!-- 检查更新弹窗 -->
    <div v-if="showUpdate" class="agh-mask">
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
        mode: 'takeover', watchdog: true, dnsPort: '5335', webPort: '3000', statsInterval: '24h',
        filterInterval: '24',
        reset_data: false, reset_config: false
      },
      tab: 'dash',
      tabs: [
        { key: 'dash', label: '仪表盘' },
        { key: 'set', label: '基本设置' },
        { key: 'stats', label: '过滤规则' },
        { key: 'bak', label: '备份与恢复' },
        { key: 'doc', label: '使用说明' }
      ],
      statusText: '',
      sys: { mem: '-', cpu: '-', uptime: '-', disk: '-', filters: '-', latency: '-', flash: '-', filterEpoch: 0 },
      showDetail: false,
      showChangelog: false,
      showLog: false,
      logText: '',
      logLoading: false,
      logCopied: false,
      showUpdate: false,
      updateChecking: false,
      updateInfo: null,
      updateError: '',
      updating: false,
      updateLog: '',
      updateDone: false,
      checking: false,
      checkLines: [],
      restoreFileName: '',
      backupTip: '包含账号、上游、规则与插件设置（模式/端口等）',
      opText: '',
      opClosed: false,
      opRunning: false,
      opCountdown: 0,
      opHover: false,
      opFailed: false,
      opUnchanged: false,
      opInit: '',
      stats: { queries: 0, blocked: 0, rate: '0.0', avgMs: 0, todayBlocked: null },
      statsError: '',
      statsLoading: false,
      rules: [],
      rulesMsg: '',
      rulesRefreshing: false,
      topQueried: [],
      topBlocked: [],
      topUpstreams: [],
      topUpAvg: [],
      newRuleName: '',
      newRuleUrl: '',
      addingRule: false,
      userRules: '',
      savingUserRules: false,
      dns: { upstream: '', bootstrap: '', fallback: '', cacheOptimistic: false, cacheSizeMb: '4', cacheCustomBytes: 0, dnssec: false, disableIpv6: false, blockingMode: 'default' },
      dnsLoaded: false,
      dnsMsg: '',
      allowing: '',
      upstreamTesting: false,
      upstreamResults: [],
      upstreamShow: false,
      busy: false,
      confirmBox: { show: false, text: '', okOnly: false, resolve: null },
      savedSnapshot: '',
      savedDnsSnapshot: ''
    }
  },
  watch: {
    opText() {
      this.$nextTick(() => {
        const el = this.$refs.opPre
        if (el) el.scrollTop = el.scrollHeight
      })
    }
  },
  computed: {
    enabled() { return this.dbus.adguardhome_enable === '1' },
    dirty() {
      if (this.savedSnapshot && this.snapshot() !== this.savedSnapshot) return true
      if (this.dnsLoaded && this.savedDnsSnapshot && this.dnsSnapshot() !== this.savedDnsSnapshot) return true
      return false
    },
    cacheCustomMb() {
      const mb = this.dns.cacheCustomBytes / 1048576
      return String(Math.round(mb * 100) / 100)
    },
    running() { return this.enabled && this.statusText.indexOf('运行正常') !== -1 },
    statusDisplay() {
      if (!this.statusText) return '—'
      if (/^-?\d+$/.test(this.statusText.trim())) return '状态读取异常，稍后自动重试'
      return this.statusText.replace(/[，,]\s*DNS端口[:：]\s*\d+[，,]\s*后台端口[:：]\s*\d+/, '').replace(/[，,]\s*DNS\s*\d+(?:\s*\/\s*API\s*\d+|[，,]\s*API\s*\d+)/, '')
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
    opBtnLabel() {
      if (this.opRunning) return '运行中…'
      if (this.opUnchanged) return '取消'
      if (this.opCountdown > 0) return '关闭（' + this.opCountdown + 's）'
      return '关闭'
    },
    opStatusText() {
      if (this.opRunning) return '正在执行，请稍候…'
      if (this.opFailed) return '应用失败，请检查上方日志'
      if (this.opUnchanged) return '配置无变更，未做任何修改'
      if (this.opCountdown > 0) return this.opHover ? '已暂停自动关闭' : this.opCountdown + ' 秒后自动关闭'
      return '已完成'
    },
    modeText() {
      const m = this.dbus.adguardhome_mode || this.form.mode
      return m === 'fancyss' ? 'fancyss 串联' : m === 'manual' ? '手动模式' : '接管全家'
    },
    modeDesc() {
      if (this.form.mode === 'fancyss') return '自动把 fancyss 中国 DNS 改指向 AdGuard Home，热重载生效；切走/关闭/卸载时恢复 fancyss 默认。需 fancyss 已开启'
      if (this.form.mode === 'manual') return '什么都不动，自己把 DNS 指向 AGH：MC/Mihomo 的 nameserver 写 127.0.0.1:' + this.form.dnsPort + '（冒号；井号 127.0.0.1#' + this.form.dnsPort + ' 是 dnsmasq 写法，MC 照抄静默失效）'
      return '开启后全家设备 DNS 自动经 AdGuard Home 过滤，不用逐台设置；用 fancyss/MC 串联的请改选串联或手动，避免打架'
    },
    upstreamTotal() { return this.topUpstreams.reduce((a, t) => a + t.count, 0) },
    rulesTotalCount() { return this.rules.reduce((a, r) => a + (r.count || 0), 0) },
    statsBandText() { return { '24h': '近 24 小时', '7d': '近 7 天', '30d': '近 30 天' }[this.form.statsInterval] || '近 24 小时' },
    cacheBandText() {
      const c = this.dns.cacheSizeMb === '0' ? '缓存关闭'
        : '缓存 ' + (this.dns.cacheSizeMb === 'custom' ? this.cacheCustomMb : this.dns.cacheSizeMb) + ' MB'
      return c + ' · 乐观缓存' + (this.dns.cacheOptimistic ? '开' : '关')
    },
    uptimeText() {
      if (this.running && this.sys.uptime !== '-') return '已运行 ' + this.sys.uptime
      return this.enabled ? '服务未运行' : '插件未开启'
    },
    pkgName() {
      return this.dbus.adguardhome_platform ? 'adguardhome_' + this.dbus.adguardhome_platform : 'adguardhome'
    },
    pluginVersion() { return this.dbus.adguardhome_version || '1.4.19' },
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
      const pa = String(latest).split('.').map((x) => parseInt(x, 10) || 0)
      const pb = String(this.pluginVersion).split('.').map((x) => parseInt(x, 10) || 0)
      for (let i = 0; i < Math.max(pa.length, pb.length); i++) {
        if ((pa[i] || 0) > (pb[i] || 0)) return true
        if ((pa[i] || 0) < (pb[i] || 0)) return false
      }
      // 数字相同：正式版比 -test 新
      return String(this.pluginVersion).indexOf('-test') !== -1 && String(latest).indexOf('-test') === -1
    },
    canUpdate() {
      return !!(this.updateInfo && this.updateInfo.ok && this.updateInfo.has_update && !this.updating && !this.updateChecking)
    },
    coreVersion() { return this.dbus.adguardhome_binary || 'v1.0.3' },
    latencyText() { return this.running && this.sys.latency !== '-' ? this.sys.latency : '—' },
    memText() {
      if (!this.running || this.sys.mem === '-') return '—'
      const v = parseFloat(this.sys.mem); return isNaN(v) ? '—' : v.toFixed(1)
    },
    flashText() { const v = parseFloat(this.sys.flash); return isNaN(v) ? '—' : v.toFixed(1) },
    filterTimeText() {
      if (!this.sys.filterEpoch) return '暂无'
      const d = new Date(this.sys.filterEpoch * 1000)
      const now = new Date()
      const hh = ('0' + d.getHours()).slice(-2)
      const mm = ('0' + d.getMinutes()).slice(-2)
      const sameDay = d.getFullYear() === now.getFullYear() && d.getMonth() === now.getMonth() && d.getDate() === now.getDate()
      if (sameDay) return '今天 ' + hh + ':' + mm
      return (d.getMonth() + 1) + '-' + d.getDate() + ' ' + hh + ':' + mm
    }
  },
  mounted() {
    this.refreshDbus()
    this.checkUpdate(false)
    this.refreshStatus()
    this.refreshSysinfo()
    this.loadStats()
    this._t1 = setInterval(this.refreshStatus, 10000)
    this._t2 = setInterval(this.refreshSysinfo, 5000)
    this._t4 = setInterval(() => this.checkUpdate(false), 1800000)
  },
  beforeUnmount() {
    clearInterval(this._t1); clearInterval(this._t2); clearInterval(this._t4)
  },
  methods: {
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
    snapshot() {
      const f = this.form
      return [f.mode, f.watchdog, f.dnsPort, f.webPort, f.statsInterval, f.filterInterval].join('|')
    },
    dnsLines(t) { return String(t || '').split('\n').map((x) => x.trim()).filter(Boolean) },
    cacheBytes() {
      if (this.dns.cacheSizeMb === 'custom') return this.dns.cacheCustomBytes
      return (parseInt(this.dns.cacheSizeMb, 10) || 0) * 1048576
    },
    dnsSnapshot() {
      const d = this.dns
      return [this.dnsLines(d.upstream).join(','), this.dnsLines(d.bootstrap).join(','),
        this.dnsLines(d.fallback).join(','), d.cacheOptimistic, this.cacheBytes(),
        d.dnssec, d.disableIpv6, d.blockingMode].join('|')
    },
    async refreshDbus() {
      try {
        const dbus = await getDbus()
        this.dbus = dbus
        const on = (k, dft) => (dbus[k] === undefined || dbus[k] === '' ? dft : dbus[k] !== '0')
        this.form.mode = ['takeover', 'fancyss', 'manual'].indexOf(dbus.adguardhome_mode) !== -1
          ? dbus.adguardhome_mode : 'takeover'
        this.form.watchdog = on('adguardhome_watchdog', true)
        this.form.dnsPort = dbus.adguardhome_dns_port || '5335'
        this.form.webPort = dbus.adguardhome_web_port || '3000'
        this.form.statsInterval = ['24h', '7d', '30d'].indexOf(dbus.adguardhome_stats_interval) !== -1 ? dbus.adguardhome_stats_interval : '24h'
        this.form.filterInterval = ['6', '12', '24', '72'].indexOf(String(dbus.adguardhome_filter_interval)) !== -1 ? String(dbus.adguardhome_filter_interval) : '24'
        if (!this._tabInit) {
          this._tabInit = true
          if (dbus.adguardhome_enable !== '1') this.tab = 'set'
        }
        this.form.reset_data = on('adguardhome_reset_data', false)
        this.form.reset_config = on('adguardhome_reset_config', false)
        this.savedSnapshot = this.snapshot()
      } catch (e) { /* 保持旧数据 */ }
    },
    async refreshStatus() {
      // 软件中心 /_api/ 偶发返回 -403 等无效结果：重试一次，仍无效保留上次有效状态，不误判未运行
      for (let i = 0; i < 2; i++) {
        try {
          const r = await postAction(['status'])
          const s = r === null || r === undefined ? '' : String(r)
          if (s.indexOf('AdGuard Home') !== -1) { this.statusText = s; return }
        } catch (e) { /* 重试 */ }
        if (i === 0) await new Promise((res) => setTimeout(res, 800))
      }
      if (!this.statusText) this.statusText = '获取运行状态失败，稍后自动重试'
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
      } catch (e) { /* 下个周期重试 */ }
    },
    fieldsFor(enableFlag) {
      const b = (v) => (v ? '1' : '0')
      return {
        adguardhome_enable: String(enableFlag),
        adguardhome_watchdog: b(this.form.watchdog),
        adguardhome_mode: this.form.mode,
        adguardhome_dns_port: String(this.form.dnsPort).trim(),
        adguardhome_web_port: String(this.form.webPort).trim(),
        adguardhome_stats_interval: this.form.statsInterval,
        adguardhome_filter_interval: this.form.filterInterval,
        adguardhome_reset_data: b(this.form.reset_data),
        adguardhome_reset_config: b(this.form.reset_config)
      }
    },
    validatePorts() {
      const d = String(this.form.dnsPort).trim()
      const w = String(this.form.webPort).trim()
      const ok = (v) => /^\d+$/.test(v) && parseInt(v, 10) >= 1 && parseInt(v, 10) <= 65535
      if (!ok(d)) return 'DNS 端口须为 1-65535 的数字！'
      if (!ok(w)) return 'API 端口须为 1-65535 的数字！'
      if (d === '53' || w === '53') return '端口不能是 53，系统 dnsmasq 在用！'
      if (d === w) return 'DNS 端口与 API 端口不能相同！'
      return ''
    },
    async save(flag, kind) {
      if (this.busy) return
      const portErr = this.validatePorts()
      if (portErr) { await this.askAlert(portErr); return }
      this.busy = true
      const initMap = {
        restart: '正在通知路由器重启 AdGuard Home，连接实时日志流…',
        enable: '正在通知路由器开启 AdGuard Home，连接实时日志流…',
        disable: '正在通知路由器关闭 AdGuard Home，连接实时日志流…',
        reset: '正在通知路由器重置 AdGuard Home，连接实时日志流…',
        save: '正在保存设置并应用，连接实时日志流…'
      }
      this.openOpLog(initMap[kind] || initMap.save)
      const dnsDirty = kind === 'save' && this.dnsLoaded && !!this.savedDnsSnapshot &&
        this.dnsSnapshot() !== this.savedDnsSnapshot
      try {
        await postAction(['web_submit'], this.fieldsFor(flag))
        const done = await this.pollOp()
        let ok = done && !this.opLogFailed()
        if (ok && dnsDirty) {
          if (flag === 0) {
            this.opText += '\nDNS 设置未保存：插件未开启，开启后再点保存 & 应用。'
            ok = false
          } else {
            this.opText += '\n正在提交 DNS 设置…'
            const err = await this.submitDns()
            if (err) {
              this.opText += '\nDNS 设置保存失败：' + err
              ok = false
            } else {
              this.opText += '\nDNS 设置已保存并生效。'
              await this.loadDns()
            }
          }
        }
        this.finishOpLog(ok)
      } catch (e) {
        this.opText += '\n请求失败，请重试'
        this.finishOpLog(false)
      } finally {
        this.busy = false
        this.refreshDbus(); this.refreshStatus(); this.refreshSysinfo()
      }
    },
    async saveApply() {
      if (this.dnsLoaded && !this.dnsLines(this.dns.upstream).length) {
        await this.askAlert('上游 DNS 不能为空！')
        return
      }
      if (!this.dirty) {
        this.openOpLog('正在检查配置变更…')
        this.opRunning = false
        this.opUnchanged = true
        this.opText += '\n配置无变更，未做任何修改。'
        return
      }
      this.save(this.enabled ? 2 : 0, 'save')
    },
    toggleEnable() {
      if (this.busy) return
      this.save(this.enabled ? 0 : 1, this.enabled ? 'disable' : 'enable')
    },
    async doReset() {
      if (!this.form.reset_data && !this.form.reset_config) {
        await this.askAlert('请先勾选要重置的项目！')
        return
      }
      if (this.form.reset_config &&
        !(await this.askConfirm('确定要重置全部配置吗？管理员账号一并清除，插件将自动重新初始化。'))) return
      this.save(3, 'reset')
    },
    openOpLog(initText) {
      this.stopOpCountdown()
      this.opInit = initText || ''
      this.opText = this.opInit
      this.opClosed = false
      this.opRunning = true
      this.opCountdown = 0
      this.opHover = false
      this.opFailed = false
      this.opUnchanged = false
    },
    finishOpLog(ok) {
      this.opRunning = false
      if (ok) {
        this.startOpCountdown()
      } else {
        this.opFailed = true
        this.opText += '\n应用失败，请检查上方日志。'
      }
    },
    startOpCountdown() {
      this.stopOpCountdown()
      this.opCountdown = 5
      this._opTimer = setInterval(() => {
        if (this.opClosed) { this.stopOpCountdown(); return }
        if (this.opHover) return
        this.opCountdown -= 1
        if (this.opCountdown <= 0) this.closeOpLog()
      }, 1000)
    },
    stopOpCountdown() {
      if (this._opTimer) { clearInterval(this._opTimer); this._opTimer = null }
    },
    closeOpLog() {
      this.stopOpCountdown()
      this.opCountdown = 0
      this.opClosed = true
    },
    opLogFailed() {
      return /进程启动失败|自动初始化失败|恢复失败|操作失败/.test(this.opText)
    },
    async pollOp() {
      for (let i = 0; i < 120; i++) {
        try {
          const txt = await getTempText('/_temp/adguardhome_log.txt')
          const clean = txt.replace(/DD01N05S/g, '').trim()
          if (clean) this.opText = (this.opInit ? this.opInit + '\n' : '') + clean.split('\n').slice(-30).join('\n')
          if (txt.indexOf('DD01N05S') !== -1) return true
        } catch (e) {
          return false
        }
        await new Promise((res) => setTimeout(res, 500))
      }
      return false
    },
    fmtNum(n) {
      return String(parseInt(n, 10) || 0).replace(/\B(?=(\d{3})+(?!\d))/g, ',')
    },
    ruleTime(updated) {
      if (!updated) return '尚未下载'
      const d = new Date(updated)
      if (isNaN(d.getTime())) return '尚未下载'
      const p = (x) => ('0' + x).slice(-2)
      return (d.getMonth() + 1) + '-' + d.getDate() + ' ' + p(d.getHours()) + ':' + p(d.getMinutes())
    },
    fmtK(n) {
      n = parseInt(n, 10) || 0
      if (n >= 1000000) return (n / 1000000).toFixed(1).replace(/\.0$/, '') + 'M'
      if (n >= 1000) return (n / 1000).toFixed(1).replace(/\.0$/, '') + 'K'
      return String(n)
    },
    pct(n, total) {
      if (!total) return '0.0'
      return (n * 100 / total).toFixed(1)
    },
    barW(v, list, key) {
      const max = Math.max.apply(null, list.map((t) => t[key || 'count'] || 0).concat([0]))
      if (!max) return 0
      return Math.max(2, Math.round(v * 100 / max))
    },
    b64encodeUtf8(str) {
      return btoa(unescape(encodeURIComponent(str)))
    },
    b64decodeUtf8(b64) {
      return decodeURIComponent(escape(atob(b64)))
    },
    parseTopDomains(str) {
      if (!str) return []
      return str.split(',').filter(Boolean).map((x) => {
        const i = x.lastIndexOf(':')
        return { name: x.slice(0, i), count: parseInt(x.slice(i + 1), 10) || 0 }
      })
    },
    parseTopUpstreams(str, isAvg) {
      if (!str) return []
      return str.split(',').filter(Boolean).map((x) => {
        const i = x.lastIndexOf(':')
        let name = x.slice(0, i)
        try { name = this.b64decodeUtf8(name) } catch (e) { /* keep raw */ }
        const v = parseFloat(x.slice(i + 1)) || 0
        return isAvg ? { name, ms: Math.round(v * 1000) } : { name, count: parseInt(v, 10) || 0 }
      })
    },
    async loadStats() {
      this.statsLoading = true
      try {
        const r = await postAction(['stats_info'])
        const txt = String(r || '')
        if (txt.indexOf('ERROR') === 0) {
          this.statsError = txt.replace(/^ERROR:\s*/, '')
          this.stats.todayBlocked = null
        } else {
          const p = txt.split('|')
          this.stats = {
            queries: parseInt(p[0], 10) || 0,
            blocked: parseInt(p[1], 10) || 0,
            rate: p[2] || '0.0',
            avgMs: parseInt(p[3], 10) || 0,
            todayBlocked: p[10] === undefined || p[10] === '' ? null : (parseInt(p[10], 10) || 0)
          }
          this.topQueried = this.parseTopDomains(p[6])
          this.topBlocked = this.parseTopDomains(p[7])
          this.topUpstreams = this.parseTopUpstreams(p[8], false)
          this.topUpAvg = this.parseTopUpstreams(p[9], true)
          this.statsError = ''
        }
      } catch (e) {
        this.statsError = '统计读取失败，请重试'
      }
      this.statsLoading = false
    },
    async loadRules() {
      try {
        const r = await postAction(['rules_info'])
        const txt = String(r || '')
        if (txt.indexOf('ERROR') === 0) {
          this.rulesMsg = txt.replace(/^ERROR:\s*/, '')
          return
        }
        const data = JSON.parse(this.b64decodeUtf8(txt.trim()))
        this.rules = (data.filters || []).map((f) => ({
          id: f.id, enabled: !!f.enabled, name: f.name || '',
          url: f.url || '', count: f.rules_count || 0, updated: f.last_updated || ''
        }))
        this.userRules = (data.user_rules || []).join('\n')
      } catch (e) {
        this.rulesMsg = '规则列表读取失败，请重试'
      }
    },
    async addRule() {
      const name = (this.newRuleName || '').trim()
      const url = (this.newRuleUrl || '').trim()
      if (!name) { await this.askAlert('请填规则名称！'); return }
      if (!/^https?:\/\//.test(url)) { await this.askAlert('规则 URL 必须以 http:// 或 https:// 开头！'); return }
      this.addingRule = true
      this.rulesMsg = '正在添加并下载规则，可能需要一两分钟...'
      try {
        const payload = this.b64encodeUtf8(JSON.stringify({ name, url, whitelist: false }))
        const r = await postAction(['filter_add'], { adguardhome_payload_b64: payload })
        if (String(r || '').indexOf('ERROR') === 0) {
          this.rulesMsg = String(r).replace(/^ERROR:\s*/, '')
        } else {
          this.rulesMsg = '规则已添加。'
          this.newRuleName = ''
          this.newRuleUrl = ''
          await this.loadRules()
        }
      } catch (e) {
        this.rulesMsg = '添加失败，请检查 URL 与网络后重试'
      } finally {
        this.addingRule = false
      }
    },
    async removeRule(rule) {
      if (!(await this.askConfirm('确定要删除规则订阅「' + (rule.name || rule.url) + '」吗？'))) return
      this.busy = true
      try {
        const payload = this.b64encodeUtf8(JSON.stringify({ url: rule.url, whitelist: false }))
        const r = await postAction(['filter_remove'], { adguardhome_payload_b64: payload })
        if (String(r || '').indexOf('ERROR') === 0) {
          this.rulesMsg = String(r).replace(/^ERROR:\s*/, '')
        } else {
          this.rulesMsg = '规则已删除。'
          await this.loadRules()
        }
      } catch (e) {
        this.rulesMsg = '删除失败，请重试'
      } finally {
        this.busy = false
      }
    },
    async allowDomain(name) {
      if (!(await this.askConfirm('将把 @@||' + name + '^ 加入自定义规则，放行该域名。确定吗？'))) return
      this.allowing = name
      try {
        const payload = this.b64encodeUtf8(JSON.stringify({ domain: name }))
        const r = String(await postAction(['allow_domain'], { adguardhome_payload_b64: payload }) || '')
        if (r === 'ok') await this.askAlert('已放行 ' + name + '，自定义规则已更新并生效。')
        else if (r === 'exists') await this.askAlert(name + ' 已在自定义规则里，无需重复添加。')
        else await this.askAlert(r.replace(/^ERROR:\s*/, '') || '放行失败，请重试')
      } catch (e) {
        await this.askAlert('放行失败，请重试')
      } finally {
        this.allowing = ''
      }
    },
    openLog() {
      this.showLog = true
      this.loadLog()
    },
    async loadLog() {
      this.logLoading = true
      this.logCopied = false
      try {
        const r = String(await postAction(['log_tail']) || '')
        if (r.indexOf('ERROR') === 0) {
          this.logText = r.replace(/^ERROR:\s*/, '')
        } else {
          try { this.logText = this.b64decodeUtf8(r.trim()) } catch (e) { this.logText = atob(r.trim()) }
        }
      } catch (e) {
        this.logText = '日志读取失败，请重试'
      } finally {
        this.logLoading = false
        this.$nextTick(() => {
          const el = this.$refs.logPre
          if (el) el.scrollTop = el.scrollHeight
        })
      }
    },
    async copyLog() {
      const text = this.logText
      let ok = false
      try {
        if (navigator.clipboard && window.isSecureContext) {
          await navigator.clipboard.writeText(text)
          ok = true
        }
      } catch (e) { /* 走兜底 */ }
      if (!ok) {
        // 局域网 http 页面没有 clipboard API：临时 textarea + execCommand 兜底
        const ta = document.createElement('textarea')
        ta.value = text
        ta.style.position = 'fixed'
        ta.style.opacity = '0'
        document.body.appendChild(ta)
        ta.select()
        try { ok = document.execCommand('copy') } catch (e) { ok = false }
        document.body.removeChild(ta)
      }
      this.logCopied = ok
      if (!ok) await this.askAlert('复制失败，请长按/全选日志文本手动复制')
    },
    async testUpstream() {
      const lines = this.dnsLines(this.dns.upstream)
      this.upstreamShow = true
      if (!lines.length) {
        this.upstreamResults = [{ state: 'bad', addr: '上游为空', meta: '先填写再测试' }]
        return
      }
      this.upstreamTesting = true
      this.upstreamResults = []
      try {
        const payload = this.b64encodeUtf8(lines.join('\n'))
        const r = String(await postAction(['upstream_test'], { adguardhome_payload_b64: payload }) || '')
        if (r.indexOf('ERROR') === 0) throw new Error(r)
        const rows = r.trim().split(';')
        this.upstreamResults = lines.map((line, i) => {
          const p = (rows[i] || '').split('|')
          if (p[1] === 'ok') return { state: 'ok', addr: line, meta: (p[2] || '?') + ' ms' }
          if (p[1] === 'skip') return { state: 'skip', addr: line, meta: '不支持测试' }
          if (p[1] === 'nocurl') return { state: 'skip', addr: line, meta: '本机无 curl，测不了 DoH' }
          return { state: 'bad', addr: line, meta: '不通' }
        })
      } catch (e) {
        this.upstreamResults = [{ state: 'bad', addr: '测试失败', meta: '请重试' }]
      } finally {
        this.upstreamTesting = false
      }
    },
    async saveUserRules() {
      const rules = this.userRules.split('\n').map((x) => x.trim()).filter(Boolean)
      this.savingUserRules = true
      try {
        const payload = this.b64encodeUtf8(JSON.stringify({ rules }))
        const r = await postAction(['user_rules_save'], { adguardhome_payload_b64: payload })
        if (String(r || '').indexOf('ERROR') === 0) {
          this.rulesMsg = String(r).replace(/^ERROR:\s*/, '')
        } else {
          this.rulesMsg = '自定义规则已保存并生效。'
        }
      } catch (e) {
        this.rulesMsg = '保存失败，请重试'
      } finally {
        this.savingUserRules = false
      }
    },
    async loadDns() {
      try {
        const r = await postAction(['dns_info'])
        const txt = String(r || '')
        if (txt.indexOf('ERROR') === 0) {
          this.dnsMsg = txt.replace(/^ERROR:\s*/, '')
          return
        }
        const d = JSON.parse(this.b64decodeUtf8(txt.trim()))
        this.dns.upstream = (d.upstream_dns || []).join('\n')
        this.dns.bootstrap = (d.bootstrap_dns || []).join('\n')
        this.dns.fallback = (d.fallback_dns || []).join('\n')
        this.dns.cacheOptimistic = !!d.cache_optimistic
        const cacheBytes = d.cache_size != null ? d.cache_size : 4194304
        const tier = [0, 1048576, 2097152, 4194304, 8388608].indexOf(cacheBytes)
        if (tier !== -1) {
          this.dns.cacheSizeMb = String(cacheBytes / 1048576)
          this.dns.cacheCustomBytes = 0
        } else {
          this.dns.cacheSizeMb = 'custom'
          this.dns.cacheCustomBytes = cacheBytes
        }
        this.dns.dnssec = !!d.dnssec_enabled
        this.dns.disableIpv6 = !!d.disable_ipv6
        this.dns.blockingMode = d.blocking_mode || 'default'
        this.dnsLoaded = true
        this.savedDnsSnapshot = this.dnsSnapshot()
        this.dnsMsg = ''
      } catch (e) {
        this.dnsMsg = 'DNS 设置读取失败，插件开启后重试'
      }
    },
    async submitDns() {
      const body = {
        upstream_dns: this.dnsLines(this.dns.upstream),
        bootstrap_dns: this.dnsLines(this.dns.bootstrap),
        fallback_dns: this.dnsLines(this.dns.fallback),
        cache_optimistic: this.dns.cacheOptimistic,
        cache_size: this.cacheBytes(),
        dnssec_enabled: this.dns.dnssec,
        disable_ipv6: this.dns.disableIpv6,
        blocking_mode: this.dns.blockingMode
      }
      const payload = this.b64encodeUtf8(JSON.stringify(body))
      let lastErr = '请求失败，请重试'
      for (let i = 0; i < 3; i++) {
        try {
          const r = await postAction(['dns_save'], { adguardhome_payload_b64: payload })
          if (String(r || '').indexOf('ERROR') !== 0) return ''
          lastErr = String(r).replace(/^ERROR:\s*/, '')
        } catch (e) { /* 核心刚重启时接口可能还没就绪，重试 */ }
        await new Promise((res) => setTimeout(res, 800))
      }
      return lastErr
    },
    async toggleRule(rule) {
      const target = !rule.enabled
      this.rulesMsg = ''
      try {
        const r = await postAction(['filter_toggle'], {
          adguardhome_filter_id: String(rule.id),
          adguardhome_filter_enabled: target ? '1' : '0'
        })
        if (String(r || '').indexOf('ERROR') === 0) {
          this.rulesMsg = String(r).replace(/^ERROR:\s*/, '')
        } else {
          rule.enabled = target
        }
      } catch (e) {
        this.rulesMsg = '规则开关失败，请重试'
      }
    },
    async refreshRules() {
      this.rulesRefreshing = true
      this.rulesMsg = '正在更新规则...'
      try {
        const r = await postAction(['filter_refresh'])
        if (String(r || '').indexOf('ERROR') === 0) {
          this.rulesMsg = String(r).replace(/^ERROR:\s*/, '')
        } else if (String(r || '') === 'ok') {
          this.rulesMsg = '规则已更新。'
          await this.loadRules()
        } else {
          // 后台下载可能要几分钟，轮询结果
          let done = false
          for (let n = 0; n < 240 && !done; n++) {
            await new Promise((res) => setTimeout(res, 2000))
            let txt = ''
            try { txt = await getTempText('/_temp/agh_filter_refresh.txt') } catch (e) { continue }
            if (txt.indexOf('AGHREFRESH_DONE') !== -1) {
              done = true
              if (txt.indexOf('ERROR') !== -1) {
                this.rulesMsg = txt.replace('AGHREFRESH_DONE', '').trim().replace(/^ERROR:\s*/, '')
              } else {
                this.rulesMsg = '规则已更新。'
                await this.loadRules()
              }
            }
          }
          if (!done) this.rulesMsg = '规则更新超时，后台可能还在下载，稍后刷新本页看更新时间。'
        }
      } catch (e) {
        this.rulesMsg = '规则更新失败，请检查网络后重试'
      } finally {
        this.rulesRefreshing = false
      }
    },
    switchTab(key) {
      this.tab = key
      if (key === 'dash') this.loadStats()
      if (key === 'stats') this.loadRules()
      if (key === 'set' && !this.dnsLoaded) this.loadDns()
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
                cls: s.charAt(0) === '✓' ? 'agh-ok' : (s.charAt(0) === '✗' ? 'agh-bad' : 'agh-warn')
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
        const bin = atob(String(content).replace(/\s/g, ''))
        const bytes = new Uint8Array(bin.length)
        for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i)
        const blob = new Blob([bytes], { type: 'text/yaml;charset=utf-8' })
        const a = document.createElement('a')
        a.href = URL.createObjectURL(blob)
        a.download = 'AdGuardHome.yaml'
        document.body.appendChild(a)
        a.click()
        document.body.removeChild(a)
        this.backupTip = '已下载当前配置，包含账号、上游、规则与插件设置'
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
        this.openOpLog('正在恢复配置，连接实时日志流…')
        try {
          this.backupTip = '正在上传配置...'
          const postTimeout = (params, fields) => Promise.race([
            postAction(params, fields),
            new Promise((_, reject) => setTimeout(() => reject(new Error('timeout')), 20000))
          ])
          await postTimeout(['restore_begin'])
          for (let i = 0; i < chunks.length; i++) {
            this.backupTip = '正在上传配置...（' + (i + 1) + '/' + chunks.length + '）'
            await postTimeout(['restore_chunk'], { adguardhome_chunk: chunks[i] })
          }
          this.backupTip = '上传完成，正在恢复并重启...'
          await postTimeout(['restore_apply'])
          const done = await this.pollOp()
          this.finishOpLog(done && !this.opLogFailed())
        } catch (e) {
          this.backupTip = '恢复请求失败，请重试'
          this.opText += '\n恢复请求失败，请重试'
          this.finishOpLog(false)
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
        this.updateError = '更新超时，请刷新页面确认版本，或改用离线包'
      } catch (e) {
        this.updateError = '启动更新失败，请重试'
      } finally {
        this.updating = false
      }
    },
    reloadPage() {
      location.reload()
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

.agh-hero {
  position: relative; margin: 10px 16px 0; border: 1px solid var(--agh-brand-border);
  border-radius: var(--agh-radius);
  background: linear-gradient(115deg, var(--agh-hero-tint), var(--agh-panel-bg) 62%);
  box-shadow: inset 0 2px 0 0 var(--agh-brand), 0 6px 22px rgba(0, 0, 0, 0.28);
  padding: 16px 18px 13px; overflow: hidden;
}
.agh-globe { position: absolute; right: 84px; top: -58px; opacity: 0.5; color: var(--agh-brand); pointer-events: none; }
/* 地球动画（仿 fancyss 旋转线框球：0.13rad/s≈48s/圈 + 弧线光点 + 脉冲环），纯 CSS/SVG */
.agh-meridian { transform-box: fill-box; transform-origin: center; animation: agh-meridian-spin 48s linear infinite; }
.agh-meridian.m2 { animation-delay: -6s; }
.agh-meridian.m3 { animation-delay: -12s; }
.agh-meridian.m4 { animation-delay: -18s; }
@keyframes agh-meridian-spin {
  0% { transform: scaleX(1); animation-timing-function: ease-in; }
  25% { transform: scaleX(0); animation-timing-function: ease-out; }
  50% { transform: scaleX(-1); animation-timing-function: ease-in; }
  75% { transform: scaleX(0); animation-timing-function: ease-out; }
  100% { transform: scaleX(1); }
}
.agh-globe-arc { stroke-dasharray: 5 9; animation: agh-arc-flow 3.6s linear infinite; }
.agh-globe-arc.a2 { animation-delay: -1.8s; opacity: 0.7; }
@keyframes agh-arc-flow { from { stroke-dashoffset: 140; } to { stroke-dashoffset: 0; } }
@media (prefers-reduced-motion: reduce) {
  .agh-meridian, .agh-globe-arc { animation: none; }
  .agh-globe-dot, .agh-globe-pulse { display: none; }
}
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
.agh-mu { font-size: 12px; color: var(--agh-text-3); }

.agh-herobtm { display: flex; align-items: center; gap: 9px; margin-top: 18px; position: relative; flex-wrap: wrap; }
.agh-todayblock { color: var(--agh-text-3); font-size: 12px; white-space: nowrap; }
.agh-todayblock b { color: var(--agh-text); font-family: var(--agh-mono); font-size: 12.5px; }

.agh-detail, .agh-check {
  position: relative; margin-top: 12px; border: 1px solid var(--agh-border);
  border-radius: var(--agh-radius-sm); background: rgba(0, 0, 0, 0.38); padding: 9px 14px;
  max-height: 180px; overflow-y: auto; scrollbar-width: thin;
  scrollbar-color: var(--agh-border-strong) transparent;
}
.agh-drow { display: flex; gap: 14px; padding: 3px 0; font-size: 12.5px; }
.agh-drow span { width: 72px; flex: none; color: var(--agh-text-3); }
.agh-drow b { color: var(--agh-text); font-weight: 500; }
.agh-check { line-height: 2; font-size: 12.5px; }
.agh-ok { color: var(--agh-ok-text); font-weight: 700; }
.agh-bad { color: var(--agh-block-text); font-weight: 700; }
.agh-warn { color: var(--agh-warn-text, #f59e0b); font-weight: 700; }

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
.agh-rd { color: var(--agh-text-3); font-size: 12px; flex: 1; min-width: 180px; }
.agh-input {
  background: var(--agh-input-bg); border: 1px solid var(--agh-input-border);
  color: var(--agh-text); border-radius: var(--agh-radius-sm); padding: 5px 9px;
  width: 86px; font-size: 13px; font-family: inherit;
}
.agh-input:focus { outline: none; border-color: var(--agh-brand); box-shadow: 0 0 0 2px var(--agh-brand-soft); }
.agh-file { color: var(--agh-text-2); font-size: 12.5px; max-width: 230px; }

.agh-doc { padding: 12px 18px; line-height: 1.9; color: var(--agh-text-2); font-size: 12.5px; }
.agh-doc p { margin: 0 0 8px; }
.agh-doc em { color: var(--agh-brand-text); font-style: normal; }
.agh-link { color: var(--agh-brand-text); }

.agh-op-ico {
  font-family: var(--agh-mono); font-size: 11px; font-weight: 700; color: var(--agh-brand-text);
  border: 1px solid var(--agh-border-strong); border-radius: 4px; padding: 1px 5px; margin-right: 8px;
}
.agh-op-run { display: inline-flex; align-items: center; gap: 6px; margin-left: 10px; font-size: 12px; color: var(--agh-text-3); }
.agh-spin {
  width: 12px; height: 12px; border-radius: 50%; flex: none;
  border: 2px solid var(--agh-border-strong); border-top-color: var(--agh-brand);
  animation: agh-spin 0.8s linear infinite;
}
@keyframes agh-spin { to { transform: rotate(360deg); } }
.agh-op-ft { align-items: center; }
.agh-op-status { font-size: 12px; color: var(--agh-text-3); }
.agh-op-log pre {
  margin: 0; white-space: pre-wrap; word-break: break-all;
  color: var(--agh-text-2); font-family: inherit; font-size: 12px; line-height: 1.7;
  height: calc(1.7em * 8); overflow-y: auto; scrollbar-width: thin;
  scrollbar-color: var(--agh-border-strong) transparent;
}
.agh-op-log pre::-webkit-scrollbar, .agh-detail::-webkit-scrollbar, .agh-textarea::-webkit-scrollbar,
.agh-check::-webkit-scrollbar, .agh-log::-webkit-scrollbar { width: 6px; }
.agh-op-log pre::-webkit-scrollbar-thumb, .agh-detail::-webkit-scrollbar-thumb, .agh-textarea::-webkit-scrollbar-thumb,
.agh-check::-webkit-scrollbar-thumb, .agh-log::-webkit-scrollbar-thumb {
  background: var(--agh-border-strong); border-radius: 3px;
}
.agh-op-log pre::-webkit-scrollbar-track, .agh-detail::-webkit-scrollbar-track, .agh-textarea::-webkit-scrollbar-track,
.agh-check::-webkit-scrollbar-track, .agh-log::-webkit-scrollbar-track { background: transparent; }
.agh-statgrid { display: flex; gap: 14px; padding: 16px; flex-wrap: wrap; border-bottom: 1px solid var(--agh-kv-hline); }
.agh-stat { flex: 1; min-width: 110px; display: flex; flex-direction: column; gap: 4px; }
.agh-stat-k { color: var(--agh-text-3); font-size: 12px; }
.agh-stat b { color: var(--agh-text); font-size: 24px; line-height: 1.2; }
.agh-stat b small { font-size: 12px; color: var(--agh-text-3); font-weight: 400; }
.agh-rulerow { align-items: flex-start; }
.agh-ruleinfo { display: flex; flex-direction: column; gap: 2px; flex: 1; min-width: 200px; }
.agh-ruleinfo b { color: var(--agh-text); font-size: 13px; }
.agh-ruleurl { color: var(--agh-text-3); font-size: 11px; font-family: var(--agh-mono); word-break: break-all; }
.agh-log {
  width: 100%; height: 340px; border: none; resize: vertical; display: block;
  background: rgba(0, 0, 0, 0.45); color: var(--agh-text-2);
  font-family: var(--agh-mono); font-size: 11.5px; line-height: 1.7; padding: 10px 14px;
}
.agh-log { scrollbar-width: thin; scrollbar-color: var(--agh-border-strong) transparent; }
.agh-log:focus { outline: none; }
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
.agh-log-modal { width: 760px; }
.agh-viewlog pre {
  height: 46vh; font-family: var(--agh-mono); font-size: 11px; line-height: 1.6;
}
.agh-confirm-bd { padding: 18px 18px 6px; font-size: 13.5px; color: var(--agh-text); line-height: 1.7; }
.agh-confirm-ft { display: flex; justify-content: flex-end; gap: 8px; padding: 12px 16px 16px; }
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
.agh-dashgrid { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; padding: 16px; }
@media (max-width: 720px) { .agh-dashgrid { grid-template-columns: 1fr; } }
.agh-card { border: 1px solid var(--agh-border); border-radius: var(--agh-radius-sm); padding: 12px 14px; background: rgba(0, 0, 0, 0.25); }
.agh-card-hd { color: var(--agh-text); font-size: 13.5px; font-weight: 600; margin-bottom: 10px; }
.agh-toprow { margin-bottom: 9px; }
.agh-toprow:last-child { margin-bottom: 0; }
.agh-topname { color: var(--agh-text-2); word-break: break-all; flex: 1; min-width: 0; }
.agh-allowbtn {
  background: transparent; border: 1px solid var(--agh-brand-border); color: var(--agh-brand-text);
  border-radius: var(--agh-radius-pill); padding: 0 8px; font-size: 11px; line-height: 18px;
  cursor: pointer; font-family: inherit; white-space: nowrap; flex: none;
}
.agh-allowbtn:hover:not(:disabled) { background: var(--agh-brand-soft); }
.agh-allowbtn:disabled { opacity: 0.45; cursor: not-allowed; }
.agh-uptest {
  flex-basis: 320px; margin-left: 132px; max-width: 100%; box-sizing: border-box;
  border: 1px solid var(--agh-border); border-radius: var(--agh-radius-sm);
  background: rgba(0, 0, 0, 0.25); padding: 4px 12px 6px; font-size: 12px;
}
.agh-uptest-hd { display: flex; align-items: center; color: var(--agh-text-3); padding: 5px 0 3px; }
.agh-uptest-x { padding: 0 2px; font-size: 12px; line-height: 1; }
.agh-uptest-row {
  display: flex; align-items: center; gap: 8px; padding: 5px 0;
  border-top: 1px solid var(--agh-kv-hline);
}
.agh-updot { width: 7px; height: 7px; border-radius: 50%; flex: none; background: var(--agh-text-3); }
.agh-updot.is-ok { background: var(--agh-ok-text); }
.agh-updot.is-bad { background: var(--agh-block-text); }
.agh-upaddr {
  flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap;
  font-family: var(--agh-mono); color: var(--agh-text-2);
}
.agh-upmeta { flex: none; font-family: var(--agh-mono); color: var(--agh-text-3); }
.agh-upmeta.is-ok { color: var(--agh-ok-text); }
.agh-upmeta.is-bad { color: var(--agh-block-text); }
.agh-port { width: 90px; font-family: var(--agh-mono); }
.agh-disabled-sec { opacity: 0.45; pointer-events: none; }
.agh-topval { color: var(--agh-text); white-space: nowrap; font-family: var(--agh-mono); font-size: 12px; }
.agh-bar { height: 5px; border-radius: 3px; background: rgba(255, 255, 255, 0.08); overflow: hidden; }
.agh-bar i { display: block; height: 100%; border-radius: 3px; background: var(--agh-brand); }
.agh-bar-block i { background: var(--agh-block-text, #ef4444); }
.agh-bar-avg i { background: var(--agh-warn, #f59e0b); }
.agh-textarea {
  background: var(--agh-input-bg); border: 1px solid var(--agh-input-border);
  color: var(--agh-text); border-radius: var(--agh-radius-sm); padding: 7px 9px;
  width: 320px; max-width: 100%; font-size: 12.5px; font-family: var(--agh-mono);
  line-height: 1.55; resize: vertical; box-sizing: border-box;
  scrollbar-width: thin; scrollbar-color: var(--agh-border-strong) transparent;
}
.agh-textarea:focus { outline: none; border-color: var(--agh-brand); box-shadow: 0 0 0 2px var(--agh-brand-soft); }
.agh-userules { width: 100%; }
.agh-mode-select { width: 150px; flex: none; }
.agh-select { width: 200px; }
.agh-addname { width: 180px; }
.agh-addurl { width: 320px; flex: 1; min-width: 200px; }

/* ===== 1.4.32 重设计：对齐 fancyss 3.7.4 kv-band / kv-row ===== */
.agh-band {
  display: flex; align-items: center; justify-content: space-between; gap: 8px; flex-wrap: wrap;
  padding: 7px 14px; font-size: 11.5px; font-weight: 700; letter-spacing: .25px;
  color: var(--agh-brand-text); background: rgba(var(--agh-brand-rgb), 0.13);
  border-top: 1px solid var(--agh-border); border-bottom: 1px solid var(--agh-border);
}
.agh-panel > .agh-band:first-child { border-top: none; }
.agh-band-title { display: inline-flex; align-items: center; gap: 7px; font-size: 12.5px; }
.agh-band-right { display: inline-flex; align-items: center; gap: 8px; flex-wrap: wrap; }
.agh-band-pill {
  display: inline-flex; align-items: center; padding: 2px 9px; font-size: 11px; font-weight: 500;
  color: var(--agh-text-2); background: rgba(0, 0, 0, 0.28);
  border: 1px solid var(--agh-border-strong); border-radius: var(--agh-radius-pill); white-space: nowrap;
}
.agh-kv {
  display: grid; grid-template-columns: 196px minmax(0, 1fr); align-items: center;
  border-bottom: 1px solid var(--agh-kv-hline); transition: background .12s ease;
}
.agh-kv:hover { background: var(--agh-surface-hover); }
.agh-kv-key {
  align-self: stretch; display: flex; align-items: center; gap: 5px;
  padding: 8px 14px; font-size: 12.5px; font-weight: 500; color: var(--agh-text-2);
  background: var(--agh-kv-left-bg); border-right: 1px solid var(--agh-kv-vline);
  line-height: 1.38; min-width: 0;
}
.agh-kv-val { padding: 7px 16px; display: flex; flex-direction: column; align-items: flex-start; gap: 6px; min-width: 0; }
.agh-ctrl { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; width: 100%; min-width: 0; }
.agh-ctrl-top { align-items: flex-start; }
.agh-help { color: var(--agh-text-3); font-size: 11px; cursor: help; flex: none; line-height: 1; }
.agh-help:hover, .agh-help:focus { color: var(--agh-brand-text); outline: none; }
.agh-rd-inline { flex: none; min-width: 0; }
.agh-cbox { display: inline-flex; align-items: center; gap: 6px; cursor: pointer; font-size: 12.5px; color: var(--agh-text); user-select: none; }
.agh-cbox input {
  appearance: none; -webkit-appearance: none; width: 15px; height: 15px; margin: 0; flex: none;
  border: 1px solid var(--agh-input-border); border-radius: 3px; background: var(--agh-input-bg);
  cursor: pointer; position: relative; transition: background .12s ease, border-color .12s ease;
}
.agh-cbox input:checked { background: var(--agh-brand); border-color: var(--agh-brand); }
.agh-cbox input:checked::after {
  content: "✓"; position: absolute; inset: 0; display: flex; align-items: center; justify-content: center;
  color: #06231f; font-size: 11px; font-weight: 800; line-height: 1;
}
.agh-cbox input:focus-visible { outline: 2px solid var(--agh-brand-soft); outline-offset: 1px; }
.agh-savebar {
  display: flex; align-items: center; justify-content: space-between; gap: 12px; flex-wrap: wrap;
  padding: 10px 14px; border-top: 1px solid var(--agh-kv-hline);
}
.agh-savehint { color: var(--agh-text-3); font-size: 12px; flex: 1; min-width: 200px; }
.agh-savebtn { padding: 6px 18px; font-size: 13px; flex: none; }
.agh-emptyrow { padding: 12px 16px; border-bottom: 1px solid var(--agh-kv-hline); }
.agh-kv-block { padding: 10px 14px 12px; display: flex; flex-direction: column; gap: 8px; }
.agh-rulerow {
  display: flex; align-items: center; gap: 12px; padding: 9px 16px;
  border-bottom: 1px solid var(--agh-kv-hline); transition: background .12s ease;
}
.agh-rulerow:hover { background: var(--agh-surface-hover); }
.agh-rulerow.is-off .agh-ruleinfo b { color: var(--agh-text-3); }
.agh-rulename { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
.agh-rulechip { font-family: var(--agh-mono); font-size: 10.5px; padding: 1px 8px; }
.agh-chip-dim { color: var(--agh-text-3); }
.agh-ruleurl { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; max-width: 100%; }
.agh-rulecheck { flex: none; }
.agh-uptest { margin-left: 0; flex-basis: auto; width: 320px; }
.agh-textarea { width: 340px; }
.agh-userules { width: 100%; }
/* 状态卡指标：fancyss 式分隔线 + 小字单位 */
.agh-metrics { gap: 0; margin-top: 16px; }
.agh-metric { padding-right: 18px; min-height: 26px; }
.agh-metric + .agh-metric { padding-left: 18px; border-left: 1px solid var(--agh-border); }
.agh-mk { font-size: 11.5px; color: var(--agh-text-3); }
.agh-mv { font-size: 23px; font-family: var(--agh-mono); font-variant-numeric: tabular-nums; }
.agh-mu { font-size: 11px; font-weight: 500; opacity: .8; margin-left: -4px; }
.agh-herobtm { gap: 8px; margin-top: 16px; }
.agh-herobtm .agh-btn { height: 28px; padding: 0 11px; display: inline-flex; align-items: center; }
/* 仪表盘卡片标题条感 */
.agh-card { padding: 0; overflow: hidden; }
.agh-card-hd {
  padding: 7px 14px; font-size: 12px; font-weight: 700; letter-spacing: .25px;
  color: var(--agh-brand-text); background: rgba(var(--agh-brand-rgb), 0.10);
  border-bottom: 1px solid var(--agh-border); margin-bottom: 0;
}
.agh-card .agh-toprow { margin: 0 14px 9px; }
.agh-card .agh-toprow:first-of-type { margin-top: 11px; }
.agh-card .agh-rd { display: block; padding: 11px 14px; }
@media (max-width: 720px) {
  .agh-kv { grid-template-columns: 128px minmax(0, 1fr); }
  .agh-kv-key { padding: 8px 10px; }
  .agh-kv-val { padding: 7px 10px; }
  .agh-textarea, .agh-uptest { width: 100%; }
  .agh-metric { padding-right: 12px; }
  .agh-metric + .agh-metric { padding-left: 12px; }
}

/* ===== 1.4.33 仪表盘四卡对齐：等宽等高长方块，名称整行完整显示 ===== */
.agh-statgrid { display: grid; grid-template-columns: repeat(4, 1fr); gap: 0; padding: 14px 16px; }
.agh-stat { min-width: 0; padding-right: 16px; }
.agh-stat + .agh-stat { padding-left: 16px; border-left: 1px solid var(--agh-border); }
.agh-stat b { font-variant-numeric: tabular-nums; line-height: 1.15; }
.agh-stat b small { vertical-align: baseline; }
.agh-dashgrid { grid-template-columns: 1fr 1fr; align-items: stretch; }
.agh-card { display: flex; flex-direction: column; height: 100%; box-sizing: border-box; }
.agh-card .agh-toprow { margin: 0 14px; padding: 7px 0 8px; border-bottom: 1px solid var(--agh-kv-hline); }
.agh-card .agh-toprow:first-of-type { margin-top: 4px; }
.agh-card .agh-toprow:last-child { border-bottom: none; margin-bottom: 6px; }
.agh-topname { flex: 1; min-width: 0; white-space: nowrap; word-break: normal; font-size: 12.5px; line-height: 20px; }
.agh-allowbtn { width: 44px; text-align: center; padding: 0; line-height: 19px; align-self: center; }
.agh-barline .agh-bar { flex: 1; min-width: 0; }
.agh-topval { flex: none; width: 118px; display: flex; justify-content: flex-end; align-items: baseline; font-variant-numeric: tabular-nums; }
.agh-topcnt { width: 54px; text-align: right; }
.agh-toppct { width: 60px; text-align: right; color: var(--agh-text-3); }
@media (max-width: 720px) {
  .agh-dashgrid { grid-template-columns: 1fr; }
  .agh-statgrid { grid-template-columns: 1fr 1fr; row-gap: 12px; }
  .agh-stat:nth-child(3) { padding-left: 0; border-left: none; }
  .agh-topname { font-size: 11.5px; }
}

/* ===== 1.4.34 仪表盘四榜单整宽长方形堆叠 + 状态卡展开框不透底 ===== */
.agh-dashgrid { grid-template-columns: 1fr; gap: 14px; }
.agh-card { height: auto; }
.agh-card .agh-toprow {
  display: flex; align-items: center; gap: 14px;
  margin: 0 14px; padding: 8px 0; min-height: 37px; box-sizing: border-box;
}
.agh-card .agh-toprow:first-of-type { margin-top: 4px; }
.agh-topname { flex: 0 0 300px; min-width: 0; white-space: normal; word-break: break-all; }
.agh-toprow .agh-bar { flex: 1; min-width: 60px; }
.agh-allowbtn { flex: none; }
.agh-allowsp { flex: none; width: 44px; }
.agh-detail, .agh-check {
  background: var(--agh-solid-bg, #0d1518);
  position: relative; z-index: 2;
}
.agh-drow span { width: 56px; }
.agh-drow b { flex: 1; min-width: 0; }
.agh-check {
  display: grid; grid-template-columns: 1fr 1fr; gap: 7px 20px;
  line-height: 1.5; font-size: 12.5px; padding: 11px 14px;
}
.agh-checkitem { white-space: nowrap; color: var(--agh-text-2); }
@media (max-width: 720px) {
  .agh-card .agh-toprow { flex-wrap: wrap; row-gap: 5px; }
  .agh-topname { flex: 1 1 calc(100% - 58px); font-size: 11.5px; }
  .agh-toprow .agh-bar { order: 3; flex: 1 1 auto; }
  .agh-topval { order: 4; }
  .agh-allowsp { display: none; }
  .agh-check { grid-template-columns: 1fr; }
  .agh-checkitem { white-space: normal; }
}

/* ===== 1.4.36 仪表盘紧凑化：一屏看全统计+四榜 ===== */
.agh-statgrid { padding: 10px 16px; }
.agh-stat { gap: 2px; }
.agh-stat b { font-size: 22px; }
.agh-dashgrid { gap: 10px; padding: 10px 16px 12px; }
.agh-card-hd { padding: 5px 12px; }
.agh-card .agh-toprow { margin: 0 12px; padding: 4px 0; min-height: 28px; gap: 12px; }
.agh-card .agh-toprow:first-of-type { margin-top: 2px; }
.agh-card .agh-toprow:last-child { margin-bottom: 3px; }
.agh-topname { flex-basis: 280px; font-size: 13px; line-height: 18px; }
.agh-topval { font-size: 13px; }
.agh-toprow .agh-bar { height: 4px; }
.agh-allowbtn { line-height: 17px; font-size: 12px; }
.agh-card .agh-rd { padding: 8px 12px; }
@media (max-width: 720px) {
  .agh-dashgrid { padding: 10px 12px 12px; }
  .agh-card .agh-toprow { min-height: 0; row-gap: 3px; }
  .agh-topname { font-size: 11.5px; }
}

/* 1.4.37 恢复文件选择自定义按钮 */
.agh-filebtn{position:relative;cursor:pointer;display:inline-flex;align-items:center}
.agh-filebtn .agh-file{position:absolute;inset:0;opacity:0;cursor:pointer;width:100%}
.agh-btn-dis{opacity:.45;pointer-events:none}
/* 1.4.51 仪表盘再紧凑：整宽榜单行高压缩，尽量一屏 */
.agh-statgrid { padding: 8px 16px; }
.agh-stat b { font-size: 20px; }
.agh-dashgrid { gap: 8px; padding: 8px 16px 10px; }
.agh-card-hd { padding: 4px 12px; font-size: 12px; }
.agh-card .agh-toprow { padding: 3px 0; min-height: 24px; gap: 12px; }
.agh-topname { font-size: 12.5px; line-height: 16px; }
.agh-topval { font-size: 12.5px; }
</style>
