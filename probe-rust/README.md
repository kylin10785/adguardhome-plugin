# agh-probe（Rust 版）

一键自检用的 DNS 查询探针，v1.0.7 起替代原 Go 版（probe-src/）。
接口与 Go 版完全一致：`agh-probe <port> <domain>`，输出
`ancount=N rcode=N addr=X.X.X.X`；无应答退出码 1，参数错误退出码 2。
体积：armv7 静态原始约 400KB，UPX 后约 160KB（Go 版 UPX 后 522KB）。

## 构建

工具链在 ~/workspace/tools/{rustup,cargo}（rustup minimal + stable）。

```sh
export RUSTUP_HOME=~/workspace/tools/rustup CARGO_HOME=~/workspace/tools/cargo
export PATH=~/workspace/tools/cargo/bin:$PATH
# 系统 ld 是 x86_64 的，链不了 ARM 对象，必须指定 rust-lld
RUSTFLAGS="-C linker=$HOME/workspace/tools/rustup/toolchains/stable-x86_64-unknown-linux-gnu/lib/rustlib/x86_64-unknown-linux-gnu/bin/rust-lld" \
  cargo build --release --target armv7-unknown-linux-musleabihf
cp target/armv7-unknown-linux-musleabihf/release/agh-probe agh-probe-armv7-upx
~/workspace/tools/upx-5.0.2-amd64_linux/upx --best --lzma agh-probe-armv7-upx
cp agh-probe-armv7-upx ../adguardhome/bin/agh-probe
```

## 验证

- `cargo test --release`：解析逻辑 4 个用例（正常/0.0.0.0 拦截/NXDOMAIN/多记录取最后一条）
- qemu-arm-static 跑 UPX 后二进制：无参数应打印 usage 且退出码 2
- 真实 UDP 往返在云电脑沙盒里测不了（禁 UDP 发包），靠真机一键自检验证

## arm64 版探针（博通 64 位包用，2026-12-28）

```sh
rustup target add aarch64-unknown-linux-musl
RUSTFLAGS="-C linker=$HOME/workspace/tools/rustup/toolchains/stable-x86_64-unknown-linux-gnu/lib/rustlib/x86_64-unknown-linux-gnu/bin/rust-lld" \
  cargo build --release --target aarch64-unknown-linux-musl
cp target/aarch64-unknown-linux-musl/release/agh-probe agh-probe-arm64-upx
~/workspace/tools/upx-5.0.2-amd64_linux/upx --best --lzma agh-probe-arm64-upx
```

UPX 后约 159KB。无 qemu-aarch64 未能运行验证，靠 ELF 架构核对 + 真机自检。

## 多平台打包（2026-12-28）

二进制两套存项目根 `binsets/arm32/`（armv7 核心+探针）与 `binsets/arm64/`（aarch64 核心+探针）。
出包：`cp -r binsets/<arch> adguardhome/bin-hnd && python3 build.py --platform hnd`，产出改名
`adguardhome_hnd_arm32.tar.gz` / `adguardhome_hnd_arm64.tar.gz`，打完删 `adguardhome/bin-hnd`
（留着会让 mtk 构建因缺 bin-mtk 报错）。mtk 包直接 `python3 build.py --platform mtk`
（bin/ 里就是 arm32 套）。install.sh 带核心试运行校验，下错 32/64 包安装时报错拦截。
qca/ipq32/ipq64 平台 Li 明确不做（2026-12-28）。
