# AdGuard Home 插件（koolshare 软件中心）

把 [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome) 做成华硕官改/梅林改固件软件中心插件：全家设备 DNS 去广告，不用逐台改 DNS、不用 SSH。核心为官方 AdGuard Home v1.0.3（UPX 压缩，约 7.8MB），插件页为 Vue 3 重写界面，四皮肤（ASUSWRT/ROG/TUF/天选 TS）按 `sc_skin` 自动切换。

## 下载安装

在 [packages/](packages/) 里按机型选一个包，软件中心 → 离线安装：

| 包 | 适用机型 |
| --- | --- |
| `adguardhome_mtk_v1.2.0.tar.gz` | 联发科：天选 TX-AX6000、TUF-AX4200/AX6000、RT-AX59U 等 |
| `adguardhome_hnd_arm64_v1.2.0.tar.gz` | 博通 64 位：RT-AX86U、GT-AX6000、RT-AX86U Pro、RT-AX88U、RT-AC86U、GT-AX11000、RT-BE88U 等 |
| `adguardhome_hnd_arm32_v1.2.0.tar.gz` | 博通 32 位：RT-AX82U、RT-AX56U、RT-AX58U、TUF-AX3000/AX5400、GS-AX5400 等 |

下错包安装时会自动拦截（核心试运行不过就不装），换另一个包重装即可。安装需剩余空间 ≥12MB，建议 ≥30MB。

MD5（v1.2.0）：

- `adguardhome_mtk_v1.2.0.tar.gz`: `8848a0ad65592f55653435e95717ac56`
- `adguardhome_hnd_arm64_v1.2.0.tar.gz`: `c1fad40857043e1e5d2f176d41937b1b`
- `adguardhome_hnd_arm32_v1.2.0.tar.gz`: `67dab7f7c6f7efa207c96cd92f376f36`

## 首次使用

1. 打开插件页，打开右上角大开关，点「访问后台」走初始化向导。
2. ⚠ 向导端口步骤预填 80/53，**必须改成后台 3000、DNS 5335**，再设管理员账号密码（别用弱密码）。
3. 向导完成后回插件页点一次「重启插件」——自动套用预置（阿里/腾讯 DoH 上游、AdGuard 官方过滤表 + anti-AD 国内表，24 小时自动更新）。
4. 点「一键自检」，四项全 ✓ 就是全家生效了。

## 全家生效方式（二选一）

- **接管全家 DNS（全新安装默认开）**：向导完成后回插件页点「重启插件」，全家设备自动走过滤，不用代理插件。关闭插件时自动恢复路由器原 DNS。
- **与 fancyss/MC 串联**：先在插件页把「接管全家 DNS」关掉（点「保存 & 应用」生效），再串联——fancyss 把「中国DNS-1」改自定义 `127.0.0.1#5335` 并取消勾选中国DNS-2/3（留着会绕过过滤）；MC 把 dns 的 nameserver 改为 `127.0.0.1:5335`。覆盖升级时接管开关保持原样，不动已有串联。

## 在线更新

插件页顶栏「检查更新」：有新版时按钮显示红点，点开看更新日志并一键更新。更新信息来自本仓库 [packages/release-index.json](packages/release-index.json)，下载依次尝试 GitHub Raw、jsDelivr（fastly/gcore）、ghfast.top、gh-proxy.com 多镜像回退，校验文件大小与 SHA-256 后覆盖安装，保留配置与设置。也可以用新版离线包在软件中心覆盖安装。

## 默认设置与注意事项

- 进程守护开（挂了自动拉起）；查询日志关（防撑爆空间，开启后只保留 24 小时）；统计开（保留 7 天）。
- DNS 端口 5335 不接管 53，装上不影响现有上网；3000 后台别映射到外网。
- 博通 jffs2 机型（如 AX86U）不支持 mmap：会话/统计数据库在内存盘运行，插件每 30 分钟及停机时备份回闪存、启动时自动恢复，正常重启不丢统计，突然断电最多丢最近 30 分钟；配置与规则始终在闪存。
- 某些 App 广告拦不掉是正常的（广告与正文同域名、或提前缓存），DNS 层只能拦独立广告域名。误杀正常网站时，在 AGH 后台「过滤器 → 自定义过滤规则」加白名单 `@@||域名^`。
- 出问题先点一键自检，把自检结果 + 插件日志（「查看日志」页签底部有核心日志）截图发出来。

## 从源码构建

```sh
cd webs && npm install && npm run build   # 前端产物输出到 adguardhome/res/app/
cd ..
python3 build.py --platform mtk           # 联发科包（adguardhome/bin 为 arm32 核心集）
cp -r binsets/arm64 adguardhome/bin-hnd && python3 build.py --platform hnd && rm -rf adguardhome/bin-hnd   # 博通 64
cp -r binsets/arm32 adguardhome/bin-hnd && python3 build.py --platform hnd && rm -rf adguardhome/bin-hnd   # 博通 32
```

`binsets/` 是两个架构的核心+探针二进制集（探针为 Rust 重写，源码在 `probe-rust/`）。发布新版时把三包放进 `packages/` 并更新 `packages/release-index.json`（版本号、更新日志、各包文件名/大小/SHA-256），在线更新即生效。

## 许可

GPL-3.0，见 [LICENSE](LICENSE)。AdGuard Home 核心为 AdGuard 官方发布二进制，其许可见上游项目。
