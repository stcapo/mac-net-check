#!/bin/zsh
# macOS 综合网络状态检测脚本

setopt NO_NOMATCH

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m'

print_header() {
  echo ""
  echo "${BOLD}${CYAN}══════════════════════════════════════════════════════════════════════${NC}"
  echo "${BOLD}${CYAN}  $1${NC}"
  echo "${BOLD}${CYAN}══════════════════════════════════════════════════════════════════════${NC}"
}

pad_label() {
  python3 -c '
import sys, unicodedata
s = sys.argv[1]
target = int(sys.argv[2])
w = sum(2 if unicodedata.east_asian_width(c) in ("F", "W") else 1 for c in s)
print(s + " " * max(0, target - w), end="")
' "$1" "$2"
}

print_kv() {
  local label_padded
  label_padded=$(pad_label "$1" 20)
  printf "  ${BOLD}%s${NC} : %b\n" "$label_padded" "$2"
}

echo "${BOLD}${BLUE}正在启动本机综合网络状态检测... ($(date '+%Y-%m-%d %H:%M:%S'))${NC}"

# 1. 本机网络与代理环境
print_header "1. 本机网络与代理环境"

DEFAULT_IF=$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')
LOCAL_IP=$(ipconfig getifaddr "$DEFAULT_IF" 2>/dev/null || echo "未知")
GATEWAY=$(route -n get default 2>/dev/null | awk '/gateway:/{print $2}')
DNS_SERVERS=$(scutil --dns 2>/dev/null | awk '/nameserver\[[0-9]+\]/{print $3}' | awk '!seen[$0]++' | tr '\n' ' ' | sed 's/ $//')

print_kv "默认网卡" "${DEFAULT_IF:-未知} (本机 IP: ${LOCAL_IP:-未知}, 网关: ${GATEWAY:-未知})"
print_kv "DNS 服务器" "${DNS_SERVERS:-未知}"

ENV_PROXY=""
for var in http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY; do
  val="${(P)var}"
  if [[ -n "$val" ]]; then
    ENV_PROXY+="$var=$val "
  fi
done
if [[ -n "$ENV_PROXY" ]]; then
  print_kv "Shell 代理变量" "${YELLOW}${ENV_PROXY}${NC}"
else
  print_kv "Shell 代理变量" "${GREEN}未设置 (直连)${NC}"
fi

SYS_HTTP_PROXY=$(scutil --proxy 2>/dev/null | awk '/HTTPEnable/{print $3}')
SYS_SOCKS_PROXY=$(scutil --proxy 2>/dev/null | awk '/SOCKSEnable/{print $3}')
SYS_PROXY_DESC=""
if [[ "$SYS_HTTP_PROXY" == "1" ]]; then
  HTTP_HOST=$(scutil --proxy 2>/dev/null | awk '/HTTPProxy /{print $3}')
  HTTP_PORT=$(scutil --proxy 2>/dev/null | awk '/HTTPPort/{print $3}')
  SYS_PROXY_DESC+="HTTP(${HTTP_HOST}:${HTTP_PORT}) "
fi
if [[ "$SYS_SOCKS_PROXY" == "1" ]]; then
  SOCKS_HOST=$(scutil --proxy 2>/dev/null | awk '/SOCKSProxy /{print $3}')
  SOCKS_PORT=$(scutil --proxy 2>/dev/null | awk '/SOCKSPort/{print $3}')
  SYS_PROXY_DESC+="SOCKS(${SOCKS_HOST}:${SOCKS_PORT}) "
fi
if [[ -n "$SYS_PROXY_DESC" ]]; then
  print_kv "系统全局代理" "${YELLOW}${SYS_PROXY_DESC}${NC}"
else
  print_kv "系统全局代理" "${GREEN}未开启${NC}"
fi

# 2. 出口 IP 信息
print_header "2. 出口 IP 信息"

DIRECT_IPV4=$(curl --noproxy '*' -s4 -m 6 https://api.ipify.org 2>/dev/null || curl --noproxy '*' -s4 -m 6 https://ipv4.icanhazip.com 2>/dev/null | tr -d '[:space:]')
CURRENT_IPV4=$(curl -s4 -m 6 https://api.ipify.org 2>/dev/null || curl -s4 -m 6 https://ipv4.icanhazip.com 2>/dev/null | tr -d '[:space:]')
DIRECT_IPV6=$(curl --noproxy '*' -s6 -m 4 https://api6.ipify.org 2>/dev/null || curl --noproxy '*' -s6 -m 4 https://ipv6.icanhazip.com 2>/dev/null | tr -d '[:space:]')

if [[ -n "$DIRECT_IPV4" ]]; then
  if [[ -n "$CURRENT_IPV4" && "$CURRENT_IPV4" != "$DIRECT_IPV4" ]]; then
    print_kv "直连 IPv4" "${CYAN}${DIRECT_IPV4}${NC}"
    print_kv "当前代理 IPv4" "${YELLOW}${CURRENT_IPV4}${NC}"
    TARGET_IP="$CURRENT_IPV4"
  else
    print_kv "出口 IPv4" "${CYAN}${DIRECT_IPV4}${NC}"
    TARGET_IP="$DIRECT_IPV4"
  fi
elif [[ -n "$CURRENT_IPV4" ]]; then
  print_kv "出口 IPv4" "${CYAN}${CURRENT_IPV4}${NC}"
  TARGET_IP="$CURRENT_IPV4"
else
  print_kv "出口 IPv4" "${RED}获取失败${NC}"
  TARGET_IP=""
fi

if [[ -n "$DIRECT_IPV6" ]]; then
  print_kv "出口 IPv6" "${CYAN}${DIRECT_IPV6}${NC}"
else
  print_kv "出口 IPv6" "${DIM}未分配 / 不可用${NC}"
fi

if [[ -n "$TARGET_IP" ]]; then
  IP_API_JSON=$(curl -s -m 8 "http://ip-api.com/json/${TARGET_IP}?fields=status,message,country,countryCode,regionName,city,isp,org,as,asname,mobile,proxy,hosting,query")
  IPINFO_JSON=$(curl -s -m 8 "https://ipinfo.io/${TARGET_IP}/json")

  python3 - "$IP_API_JSON" "$IPINFO_JSON" <<'PYEOF'
import sys, json, unicodedata

def as_dict(obj):
    return obj if isinstance(obj, dict) else {}

def pad(s, width=20):
    w = sum(2 if unicodedata.east_asian_width(c) in ("F", "W") else 1 for c in s)
    return s + " " * max(0, width - w)

ip_api, ipinfo = {}, {}
try:
    ip_api = as_dict(json.loads(sys.argv[1])) if sys.argv[1].strip() else {}
except Exception:
    pass
try:
    ipinfo = as_dict(json.loads(sys.argv[2])) if sys.argv[2].strip() else {}
except Exception:
    pass

country = ip_api.get("country") or ipinfo.get("country") or "未知"
region = ip_api.get("regionName") or ipinfo.get("region") or ""
city = ip_api.get("city") or ipinfo.get("city") or ""
loc = ", ".join([x for x in [country, region, city] if x])

asn = ip_api.get("as") or ipinfo.get("org") or "未知"
isp = ip_api.get("isp") or "未知"
org = ip_api.get("org") or ipinfo.get("org") or "未知"
tz = ipinfo.get("timezone") or "未知"

print(f"  \033[1m{pad('地理位置')}\033[0m : {loc}")
print(f"  \033[1m{pad('ASN / 运营商')}\033[0m : {asn} | ISP: {isp}")
print(f"  \033[1m{pad('所属组织 (Org)')}\033[0m : {org}")
print(f"  \033[1m{pad('时区')}\033[0m : {tz}")
PYEOF
fi

# 3. IP 纯净度与欺诈值评估
print_header "3. IP 纯净度与欺诈值评估"

if [[ -n "$TARGET_IP" ]]; then
  IPAPI_IS_JSON=$(curl -s -m 8 "https://api.ipapi.is/?q=${TARGET_IP}")
  SCAM_HTML=$(curl -sL -m 8 -A "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36" "https://scamalytics.com/ip/${TARGET_IP}" 2>/dev/null)

  python3 - "$TARGET_IP" "$IP_API_JSON" "$IPAPI_IS_JSON" "$SCAM_HTML" <<'PYEOF'
import sys, json, re, unicodedata

def as_dict(obj):
    return obj if isinstance(obj, dict) else {}

def pad(s, width=20):
    w = sum(2 if unicodedata.east_asian_width(c) in ("F", "W") else 1 for c in s)
    return s + " " * max(0, width - w)

ip_api, ipapi_is = {}, {}
scam_html = sys.argv[4] or ""

try:
    ip_api = as_dict(json.loads(sys.argv[2])) if sys.argv[2].strip() else {}
except Exception:
    pass
try:
    ipapi_is = as_dict(json.loads(sys.argv[3])) if sys.argv[3].strip() else {}
except Exception:
    pass

api_proxy = ip_api.get("proxy")
api_hosting = ip_api.get("hosting")
api_mobile = ip_api.get("mobile")

is_dc = ipapi_is.get("is_datacenter")
is_proxy = ipapi_is.get("is_proxy")
is_vpn = ipapi_is.get("is_vpn")
is_tor = ipapi_is.get("is_tor")
is_abuser = ipapi_is.get("is_abuser")

company_info = as_dict(ipapi_is.get("company"))
asn_info = as_dict(ipapi_is.get("asn"))
company_type = company_info.get("type", "未知")
asn_type = asn_info.get("type", "未知")
abuser_score = asn_info.get("abuser_score", "")

scam_score, scam_risk = None, None
m_score = re.search(r'"score"\s*:\s*"(\d+)"|Fraud Score:\s*(\d+)', scam_html, re.I)
if m_score:
    scam_score = m_score.group(1) or m_score.group(2)
m_risk = re.search(r'"risk"\s*:\s*"([a-zA-Z]+)"', scam_html, re.I)
if m_risk:
    scam_risk = m_risk.group(1)

if is_dc is True or api_hosting is True or company_type == "hosting":
    ip_type_str = "\033[0;33m数据中心 / 机房 IP (Hosting/DC)\033[0m"
elif api_mobile is True:
    ip_type_str = "\033[0;32m移动蜂窝网络 IP (Mobile)\033[0m"
elif company_type == "isp" or asn_type == "isp":
    ip_type_str = "\033[0;32m原生住宅 / 家宽 IP (Residential/ISP)\033[0m"
else:
    ip_type_str = f"混合/商业类型 (Company: {company_type}, ASN: {asn_type})"

print(f"  \033[1m{pad('IP 属性分类')}\033[0m : {ip_type_str}")

if scam_score is not None:
    s_int = int(scam_score)
    if s_int <= 20:
        col, lvl = "\033[0;32m", "极佳 (Low Risk)"
    elif s_int <= 50:
        col, lvl = "\033[0;33m", "中等 (Medium Risk)"
    else:
        col, lvl = "\033[0;31m", "高风险 (High Risk)"
    risk_txt = f" - {scam_risk}" if scam_risk else ""
    print(f"  \033[1m{pad('Scamalytics 欺诈分')}\033[0m : {col}{scam_score}/100 ({lvl}{risk_txt})\033[0m")
else:
    print(f"  \033[1m{pad('Scamalytics 欺诈分')}\033[0m : \033[2m未获取到 (可能触发网页人机验证)\033[0m")

if abuser_score:
    print(f"  \033[1m{pad('ipapi.is 滥用评分')}\033[0m : {abuser_score}")

def fmt_bool(val):
    if val is True:
        return "\033[0;31m是\033[0m"
    elif val is False:
        return "\033[0;32m否\033[0m"
    return "\033[2m未知\033[0m"

flags = (
    f"代理(ip-api): {fmt_bool(api_proxy)} | "
    f"机房(ip-api): {fmt_bool(api_hosting)} | "
    f"VPN: {fmt_bool(is_vpn)} | "
    f"代理: {fmt_bool(is_proxy)} | "
    f"Tor: {fmt_bool(is_tor)} | "
    f"滥用标记: {fmt_bool(is_abuser)}"
)
print(f"  \033[1m{pad('纯净度风险标记')}\033[0m : {flags}")
PYEOF
else
  echo "  ${RED}无有效出口 IP，跳过纯净度检测${NC}"
fi

# 4. 流媒体与 AI 服务解锁情况
print_header "4. 流媒体与 AI 服务解锁情况"

UA="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

NF_NON_ORIG=$(curl -sL -m 8 -A "$UA" -o /dev/null -w "%{http_code}" "https://www.netflix.com/title/81280792")
NF_ORIG=$(curl -sL -m 8 -A "$UA" -o /dev/null -w "%{http_code}" "https://www.netflix.com/title/80018499")
NF_REGION=$(curl -sI -m 8 -A "$UA" "https://www.netflix.com/title/81280792" | grep -i "^location:" | sed -E 's|.*netflix\.com/([a-zA-Z-]+)/.*|\1|' | tr -d '\r')
[[ -z "$NF_REGION" ]] && NF_REGION="US/Default"
if [[ "$NF_NON_ORIG" == "200" ]]; then
  print_kv "Netflix" "${GREEN}完整解锁 (非自制剧 + 自制剧, 区域: ${NF_REGION})${NC}"
elif [[ "$NF_ORIG" == "200" ]]; then
  print_kv "Netflix" "${YELLOW}仅解锁自制剧 (Originals Only)${NC}"
else
  print_kv "Netflix" "${RED}未解锁 / 受限 (HTTP ${NF_NON_ORIG}/${NF_ORIG})${NC}"
fi

YT_HTML=$(curl -sL -m 8 -A "$UA" "https://www.youtube.com/premium")
if echo "$YT_HTML" | grep -q "Premium is not available in your country"; then
  print_kv "YouTube Premium" "${RED}不支持当前地区${NC}"
else
  YT_REGION=$(echo "$YT_HTML" | grep -o '"countryCode":"[A-Z]*"' | head -n1 | cut -d'"' -f4)
  if [[ -n "$YT_REGION" ]]; then
    print_kv "YouTube Premium" "${GREEN}已解锁 (区域: ${YT_REGION})${NC}"
  else
    print_kv "YouTube Premium" "${GREEN}可访问 (未识别具体区域代码)${NC}"
  fi
fi

DP_CODE=$(curl -sL -m 8 -A "$UA" -o /dev/null -w "%{http_code}" "https://www.disneyplus.com/")
if [[ "$DP_CODE" == "200" || "$DP_CODE" == "302" ]]; then
  print_kv "Disney+" "${GREEN}可访问 / 解锁 (HTTP ${DP_CODE})${NC}"
else
  print_kv "Disney+" "${RED}受限 / 不可用 (HTTP ${DP_CODE})${NC}"
fi

TT_HTML=$(curl -sL -m 8 -A "$UA" "https://www.tiktok.com/")
TT_REGION=$(echo "$TT_HTML" | grep -o '"region":"[A-Z]*"' | head -n1 | cut -d'"' -f4)
if [[ -n "$TT_REGION" ]]; then
  print_kv "TikTok" "${GREEN}已解锁 (区域: ${TT_REGION})${NC}"
elif echo "$TT_HTML" | grep -qi "tiktok"; then
  print_kv "TikTok" "${GREEN}可访问 (区域未明示)${NC}"
else
  print_kv "TikTok" "${RED}不可用 / 被屏蔽${NC}"
fi

GPT_TRACE=$(curl -sL -m 8 "https://chatgpt.com/cdn-cgi/trace")
GPT_LOC=$(echo "$GPT_TRACE" | awk -F= '/^loc=/{print $2}' | tr -d '\r')
GPT_CODE=$(curl -sL -m 8 -A "$UA" -o /dev/null -w "%{http_code}" "https://chatgpt.com/")
if [[ "$GPT_CODE" == "200" || "$GPT_CODE" == "302" || "$GPT_CODE" == "403" ]]; then
  if [[ "$GPT_LOC" =~ ^(CN|HK|RU|BY|KP|IR)$ ]]; then
    print_kv "ChatGPT (OpenAI)" "${RED}地区受限 (CF 节点地区: ${GPT_LOC})${NC}"
  else
    print_kv "ChatGPT (OpenAI)" "${GREEN}支持访问 (地区: ${GPT_LOC:-未知}, HTTP ${GPT_CODE})${NC}"
  fi
else
  print_kv "ChatGPT (OpenAI)" "${RED}连接异常 (HTTP ${GPT_CODE})${NC}"
fi

CLAUDE_TRACE=$(curl -sL -m 8 "https://claude.ai/cdn-cgi/trace")
CLAUDE_LOC=$(echo "$CLAUDE_TRACE" | awk -F= '/^loc=/{print $2}' | tr -d '\r')
if [[ -n "$CLAUDE_LOC" ]]; then
  if [[ "$CLAUDE_LOC" =~ ^(CN|HK|RU|BY|KP|IR)$ ]]; then
    print_kv "Claude (Anthropic)" "${RED}地区受限 (地区: ${CLAUDE_LOC})${NC}"
  else
    print_kv "Claude (Anthropic)" "${GREEN}支持访问 (地区: ${CLAUDE_LOC})${NC}"
  fi
else
  print_kv "Claude (Anthropic)" "${YELLOW}检测超时或异常${NC}"
fi

GEM_CODE=$(curl -sL -m 8 -A "$UA" -o /dev/null -w "%{http_code}" "https://gemini.google.com/")
if [[ "$GEM_CODE" == "200" || "$GEM_CODE" == "302" ]]; then
  print_kv "Google Gemini" "${GREEN}可访问 (HTTP ${GEM_CODE})${NC}"
else
  print_kv "Google Gemini" "${RED}受限 / 异常 (HTTP ${GEM_CODE})${NC}"
fi

# 5. 网络延迟、抖动与丢包测试
print_header "5. 网络延迟、抖动与丢包测试 (每目标 10 包)"

echo "  ${BOLD}$(pad_label '目标节点' 24) $(pad_label 'IP 地址' 16) $(pad_label '丢包率' 10) 最小 / 平均 / 最大 / 抖动 (ms)${NC}"
echo "  ----------------------------------------------------------------------"

test_ping() {
  local label="$1"
  local host="$2"
  local out loss stats loss_color loss_num label_p host_p loss_p
  out=$(ping -c 10 -i 0.2 -W 2000 "$host" 2>/dev/null)
  loss=$(echo "$out" | awk -F', ' '/packet loss/{for(i=1;i<=NF;i++) if($i ~ /packet loss/) print $i}' | awk '{print $1}')
  stats=$(echo "$out" | awk -F'= ' '/round-trip|rtt/{print $2}' | awk '{print $1}')
  [[ -z "$loss" ]] && loss="100.0%"
  [[ -z "$stats" ]] && stats="超时 / 不可达"

  loss_color="$GREEN"
  loss_num=${loss%\%}
  if (( $(echo "$loss_num > 0" | bc -l 2>/dev/null || echo 0) )); then
    loss_color="$YELLOW"
  fi
  if (( $(echo "$loss_num >= 50" | bc -l 2>/dev/null || echo 0) )); then
    loss_color="$RED"
  fi

  label_p=$(pad_label "$label" 24)
  host_p=$(pad_label "$host" 16)
  loss_p=$(pad_label "$loss" 10)
  printf "  %s %s ${loss_color}%s${NC} %s\n" "$label_p" "$host_p" "$loss_p" "$stats"
}

test_ping "Cloudflare DNS" "1.1.1.1"
test_ping "Google DNS" "8.8.8.8"
test_ping "Quad9 DNS" "9.9.9.9"
test_ping "阿里 DNS (中国大陆)" "223.5.5.5"
test_ping "腾讯 DNS (中国大陆)" "119.29.29.29"

# 6. 直连互联网网速测试
print_header "6. 直连互联网网速测试"

echo "  ${DIM}[1/2] 正在通过 curl (--noproxy '*') 测试 Cloudflare 节点直连下载与上传速率...${NC}"
DL_SPEED_BYTES=$(curl --noproxy '*' -s -m 15 -o /dev/null -w "%{speed_download}" "https://speed.cloudflare.com/__down?bytes=25000000" 2>/dev/null)
DL_MBPS=$(python3 -c "print(f'{float(${DL_SPEED_BYTES:-0}) * 8 / 1_000_000:.2f}')" 2>/dev/null || echo "0.00")

UL_SPEED_BYTES=$(dd if=/dev/zero bs=1048576 count=5 2>/dev/null | curl --noproxy '*' -s -m 15 -X POST --data-binary @- -o /dev/null -w "%{speed_upload}" "https://speed.cloudflare.com/__up" 2>/dev/null)
UL_MBPS=$(python3 -c "print(f'{float(${UL_SPEED_BYTES:-0}) * 8 / 1_000_000:.2f}')" 2>/dev/null || echo "0.00")

print_kv "Cloudflare 直连下载" "${GREEN}${DL_MBPS} Mbps${NC}"
print_kv "Cloudflare 直连上传" "${GREEN}${UL_MBPS} Mbps${NC}"

if command -v networkQuality >/dev/null 2>&1; then
  echo "  ${DIM}[2/2] 正在运行 macOS 原生 networkQuality 综合测速 (约需 10-15 秒)...${NC}"
  NQ_JSON=$(networkQuality -s -c 2>/dev/null)
  python3 - "$NQ_JSON" <<'PYEOF'
import sys, json, unicodedata

def pad(s, width=20):
    w = sum(2 if unicodedata.east_asian_width(c) in ("F", "W") else 1 for c in s)
    return s + " " * max(0, width - w)

try:
    d = json.loads(sys.argv[1])
    dl = d.get("dl_throughput", 0) / 1_000_000
    ul = d.get("ul_throughput", 0) / 1_000_000
    dl_rpm = round(d.get("dl_responsiveness", 0))
    ul_rpm = round(d.get("ul_responsiveness", 0))
    base_rtt = round(d.get("base_rtt", 0))
    print(f"  \033[1m{pad('macOS 原生下行')}\033[0m : \033[0;32m{dl:.2f} Mbps\033[0m (响应度: {dl_rpm} RPM)")
    print(f"  \033[1m{pad('macOS 原生上行')}\033[0m : \033[0;32m{ul:.2f} Mbps\033[0m (响应度: {ul_rpm} RPM)")
    print(f"  \033[1m{pad('基准往返延迟')}\033[0m : {base_rtt} ms")
except Exception as e:
    print(f"  \033[0;33mnetworkQuality 解析失败: {e}\033[0m")
PYEOF
fi

echo ""
echo "${BOLD}${CYAN}══════════════════════════════════════════════════════════════════════${NC}"
echo "${BOLD}${GREEN}  检测完成！${NC}"
echo "${BOLD}${CYAN}══════════════════════════════════════════════════════════════════════${NC}"
