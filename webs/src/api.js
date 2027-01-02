// 与路由器后端的通信：机制与旧版页面完全一致
// - GET  /_api/adguardhome_            读 dbus 参数
// - POST /_api/ {method, params, fields} 调 adguardhome_config.sh 动作
// - GET  /_temp/*.txt                   自检结果 / 插件日志轮询
// 本地预览时 window.AGH_MOCK 为真，返回假数据，不发请求。

const MOCK = typeof window !== 'undefined' && !!window.AGH_MOCK

function mockDbus() {
  return {
    adguardhome_enable: '1',
    adguardhome_watchdog: '1',
    adguardhome_mode: 'takeover',
    adguardhome_dns_port: '5335',
    adguardhome_web_port: '3000',
    adguardhome_reset_data: '0',
    adguardhome_reset_config: '0',
    adguardhome_version: '1.4.19',
    adguardhome_stats_interval: '24h',
    adguardhome_update_latest: '1.4.19',
    adguardhome_binary: 'v1.0.3',
    adguardhome_platform: 'mtk'
  }
}

function mockSysinfo() {
  const d = new Date()
  d.setHours(5, 12, 0, 0)
  const epoch = Math.floor(d.getTime() / 1000)
  return '101.2 MB|2%|3天6小时|12.4 MB|3 个列表 · 最近更新 ' +
    (d.getMonth() + 1) + '-' + d.getDate() + ' 05:12|12|61.0|' + epoch
}

export async function getDbus() {
  if (MOCK) return mockDbus()
  const r = await fetch('/_api/adguardhome_', { cache: 'no-store' })
  const data = await r.json()
  return (data && data.result && data.result[0]) || {}
}

export async function postAction(params, fields) {
  if (MOCK) {
    if (params[0] === 'status') return 'AdGuard Home 进程运行正常！ (PID: 12834, DNS 5335 / API 3000)'
    if (params[0] === 'sysinfo') return mockSysinfo()
    if (params[0] === 'stats_info') return '199155|25916|13.0|8|0|0|www.baidu.com:20900,doh.pub:8500,time.cp.dyson.cn:7100,3m.example.xyz:5800,ntp.ntsc.ac.cn:4700|ios.rqd.qq.com:2000,app-analytics-services.com:1600,sg.bls.mdt.qq.com:1600,adashbc.ut.taobao.com:1300,ping.pinyin.sogou.com:1000|' + btoa('https://dns.alidns.com:443/dns-query') + ':28400,' + btoa('https://doh.pub:443/dns-query') + ':5900,' + btoa('127.0.0.1:53') + ':4300,' + btoa('223.5.5.5:53') + ':7,' + btoa('[2408:8888::8]:53') + ':5|' + btoa('223.5.5.5:53') + ':0.172,' + btoa('https://doh.pub:443/dns-query') + ':0.059,' + btoa('https://dns.alidns.com:443/dns-query') + ':0.042,' + btoa('[2408:8888::8]:53') + ':0.005,' + btoa('127.0.0.1:53') + ':0.004|3700'
    if (params[0] === 'rules_info') return btoa(JSON.stringify({ filters: [{ id: 1, enabled: true, name: 'OISD Small', url: 'https://small.oisd.nl/', rules_count: 71264, last_updated: new Date().toISOString() }, { id: 1001, enabled: true, name: 'anti-AD', url: 'https://anti-ad.net/easylist.txt', rules_count: 98765, last_updated: new Date().toISOString() }], whitelist_filters: [], user_rules: ['||example.com^'], interval: 24, enabled: true }))
    if (params[0] === 'dns_info') return btoa(JSON.stringify({ upstream_dns: ['https://dns.alidns.com/dns-query', 'https://doh.pub/dns-query', 'tls://dns.example.com'], bootstrap_dns: ['223.5.5.5', '119.29.29.29'], fallback_dns: [], cache_optimistic: true, cache_size: 4194304, dnssec_enabled: false, disable_ipv6: false, blocking_mode: 'default' }))
    if (params[0] === 'backup') return btoa('http:\n  address: 0.0.0.0:3000\ndns:\n  port: 5335\n')
    if (params[0] === 'allow_domain') return 'ok'
    if (params[0] === 'log_tail') return btoa('AdGuard Home plugin v1.4.19 (mock)\n\n===== op log (last 100 lines) =====\n[mock] started ok\n\n===== core log (last 100 lines) =====\n2026/12/31 23:30:00 [info] AdGuard Home is running\n')
    if (params[0] === 'upstream_test') return '0|ok|23;1|bad|0;2|skip|0'
    if (params[0] === 'check_update' || params[0] === 'do_update') return 'started'
    return 'ok'
  }
  const id = parseInt(Math.random() * 100000000, 10)
  const r = await fetch('/_api/', {
    method: 'POST',
    cache: 'no-store',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      id: id,
      method: 'adguardhome_config.sh',
      params: params,
      fields: fields || ''
    })
  })
  const data = await r.json()
  return data ? data.result : null
}

export async function getTempText(path) {
  if (MOCK) {
    if (path.indexOf('agh_update.json') !== -1) {
      return JSON.stringify({
        ok: true, current: '1.2.0', latest: '1.2.1', has_update: true,
        changelog: '1.2.1: 示例更新日志（本地预览假数据）。',
        file: 'adguardhome_mtk_v1.2.1.tar.gz', size: 7964384, platform: 'mtk'
      })
    }
    if (path.indexOf('agh_update_log') !== -1) {
      return '【2026年12月29日 22:30:00】: 开始在线更新，当前版本 v1.2.0，正在获取更新信息...\n' +
        '【2026年12月29日 22:30:01】: 下载源 github 成功。\n' +
        '【2026年12月29日 22:30:20】: 在线更新成功！当前版本 v1.2.1，请刷新插件页面。\nDD01N05S\n'
    }
    if (path.indexOf('agh_selfcheck') !== -1) {
      return '✓ 进程运行中（PID：12834）\n✓ DNS 5335 正在监听\n' +
        '✓ 真实 DNS 查询正常（www.baidu.com 有应答）\n' +
        '✓ 广告域名拦截生效（doubleclick.net 已被拦截）\nAGHCHECK_DONE\n'
    }
    return '【2026年12月29日 09:11:28】: 手动模式：MC/Mihomo 的 nameserver 请写 127.0.0.1:5335（冒号）。\n' +
      '【2026年12月29日 09:11:27】: AdGuard Home 启动成功，pid：12834\nDD01N05S\n'
  }
  const r = await fetch(path, { cache: 'no-store' })
  if (!r.ok) throw new Error('http ' + r.status)
  return await r.text()
}

export const isMock = MOCK
