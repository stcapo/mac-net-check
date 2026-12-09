# mac-net-check

基于 macOS `zsh` 的一键综合网络状态检测脚本，适合快速排查出口 IP、纯净度、流媒体解锁与真实直连带宽。

## 检测项目

- **本机网络与代理环境**：默认网卡、网关、DNS、Shell 代理变量及 macOS 系统全局代理。
- **出口 IP 信息**：直连 IPv4 / 代理 IPv4、IPv6、地理位置、ASN、运营商与时区。
- **IP 纯净度与欺诈值**：结合 `ip-api.com`、`ipapi.is` 与 `Scamalytics` 评估住宅/机房属性、欺诈分及 VPN/代理/Tor/滥用标记。
- **流媒体与 AI 服务解锁**：Netflix（完整解锁/仅自制剧及区域）、YouTube Premium、Disney+、TikTok、ChatGPT、Claude、Google Gemini。
- **延迟、抖动与丢包**：对 Cloudflare、Google、Quad9、阿里 DNS、腾讯 DNS 进行 ICMP 探测。
- **直连互联网网速**：通过 `curl --noproxy '*'` 直连 Cloudflare 测试上下行速率，并调用 macOS 原生 `networkQuality` 测试吞吐量与响应度（RPM）。

## 使用方法

```zsh
chmod +x network_check.zsh
./network_check.zsh
