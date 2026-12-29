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
    adguardhome_takeover: '1',
    adguardhome_querylog: '0',
    adguardhome_stats: '1',
    adguardhome_dns_port: '5335',
    adguardhome_web_port: '3000',
    adguardhome_reset_data: '0',
    adguardhome_reset_config: '0',
    adguardhome_version: '1.4.15',
    adguardhome_update_latest: '1.4.16',
    adguardhome_binary: 'v1.0.3',
    adguardhome_platform: 'mtk'
  }
}

function mockSysinfo() {
  const d = new Date()
  d.setHours(5, 12, 0, 0)
  const epoch = Math.floor(d.getTime() / 1000)
  return '101.2 MB|2%|3天6小时|12.4 MB|3 个列表 · 最近更新 ' +
    (d.getMonth() + 1) + '-' + d.getDate() + ' 05:12|12|61|' + epoch
}

export async function getDbus() {
  if (MOCK) return mockDbus()
  const r = await fetch('/_api/adguardhome_', { cache: 'no-store' })
  const data = await r.json()
  return (data && data.result && data.result[0]) || {}
}

export async function postAction(params, fields) {
  if (MOCK) {
    if (params[0] === 'status') return 'AdGuard Home 进程运行正常！（PID：12834，DNS端口：5335，后台端口：3000）'
    if (params[0] === 'sysinfo') return mockSysinfo()
    if (params[0] === 'backup') return 'http:\n  address: 0.0.0.0:3000\ndns:\n  port: 5335\n'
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
      return '✓ 进程运行中（PID：12834）\n✓ DNS 端口 5335 正在监听\n' +
        '✓ 真实 DNS 查询正常（www.baidu.com 有应答）\n' +
        '✓ 广告域名拦截生效（doubleclick.net 已被拦截）\nAGHCHECK_DONE\n'
    }
    return '【2026年12月29日 09:11:28】: 接管全家 DNS：dnsmasq 转发至 AdGuard Home（127.0.0.1#5335），全家设备自动走过滤。\n' +
      '【2026年12月29日 09:11:27】: AdGuard Home 启动成功，pid：12834\nDD01N05S\n'
  }
  const r = await fetch(path, { cache: 'no-store' })
  if (!r.ok) throw new Error('http ' + r.status)
  return await r.text()
}

export const isMock = MOCK
