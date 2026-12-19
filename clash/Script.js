// =============================================================================
// Clash Verge Rev — Global Extension Script (双订阅智能聚合分流)
// 自动整合本机已保存的「魔戒.net」与「红杏云」订阅，按场景自动测速选最快节点：
//   1. 普通情况（无 AI）     -> ⚡ 魔戒·港日新最快（香港 / 日本 / 新加坡）
//   2. 仅 GPT 运行          -> ⚡ 魔戒·日新GPT最快（日本 / 新加坡）
//   3. 仅反重力 / 双 AI 运行 -> ⚡ 红杏·韩新最快：
//        • 排除「新加坡04」
//        • 优先在「新加坡01」「韩国01」中选最快（timeout: 400ms）
//        • 两者均 >400ms 或异常时，自动故障转移到红杏云其余韩/新最快节点
//        • 所有红杏云韩国/新加坡节点（除新加坡04）全部列出，支持随时手动切换
// 配合 ~/.config/sketchybar/plugins/clash_smart.sh 自动切换总出口与 TUN 开关。
// =============================================================================

const PROFILES_DIR =
  "/Users/lxh/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/profiles";

const MOJIE_FILE = `${PROFILES_DIR}/RiXqu4CWmRFQ.yaml`;
const HONGXING_FILE = `${PROFILES_DIR}/R1VbkXtF1SZn.yaml`;

const SMART_MAIN = "🚀 智能总出口";
const GROUP_MOJIE_ALL = "⚡ 魔戒·港日新最快";
const GROUP_MOJIE_GPT = "⚡ 魔戒·日新GPT最快";
const GROUP_HONGXING_AI = "⚡ 红杏·韩新最快";
const GROUP_HONGXING_PRIMARY = "⚡ 红杏·首选(新01/韩01)";
const GROUP_HONGXING_BACKUP = "⚡ 红杏·备用(韩新其余)";
const GROUP_HONGXING_MANUAL = "🇰🇷🇸🇬 红杏·韩新节点";

const TEST_URL = "https://www.gstatic.com/generate_204";
const EXCLUDE_NOISE = "官网|邮箱|剩余|过期|异常|到期|流量|套餐|邀请|群组|BT|尼日利亚";

const DIRECT_KEEP_GROUPS = new Set([
  "🎯 直连",
  "DIRECT",
  "📺 哔哩哔哩",
  "哔哩哔哩",
  "抖音",
  "🍎 苹果",
  "苹果服务",
  "🪟 微软",
  "微软服务",
  "磁力下载",
]);

const MANAGED_GROUPS = new Set([
  SMART_MAIN,
  GROUP_MOJIE_ALL,
  GROUP_MOJIE_GPT,
  GROUP_HONGXING_AI,
  GROUP_HONGXING_PRIMARY,
  GROUP_HONGXING_BACKUP,
  GROUP_HONGXING_MANUAL,
]);

function main(config, profileName) {
  if (!config || typeof config !== "object") return config;

  // 1. 挂载两个本地订阅文件作为 proxy-providers（在 Clash Verge 里刷新订阅即自动更新）
  config["proxy-providers"] = Object.assign({}, config["proxy-providers"] || {}, {
    "sub-mojie": {
      type: "file",
      path: MOJIE_FILE,
      override: {
        "additional-prefix": "[魔戒] ",
      },
      "health-check": {
        enable: true,
        url: TEST_URL,
        interval: 300,
      },
    },
    "sub-hongxing": {
      type: "file",
      path: HONGXING_FILE,
      override: {
        "additional-prefix": "[红杏] ",
      },
      "health-check": {
        enable: true,
        url: TEST_URL,
        interval: 180,
      },
    },
  });

  // 2. 构建智能总出口、优先/备用分级测速组、以及全部红杏云韩/新手动切换列表
  const smartGroups = [
    {
      name: SMART_MAIN,
      type: "select",
      proxies: [
        GROUP_HONGXING_AI,
        GROUP_MOJIE_ALL,
        GROUP_MOJIE_GPT,
        GROUP_HONGXING_MANUAL,
        "DIRECT",
      ],
      // 直接在总出口下方列出所有红杏云韩/新节点（排除新加坡04），方便一键手动切换
      use: ["sub-hongxing"],
      filter: "(?i)(韩国|KR|首尔|新加坡|SG)",
      "exclude-filter": `(?i)(${EXCLUDE_NOISE}|负载均衡|新加坡04)`,
    },
    {
      // 反重力主入口：优先 新加坡01/韩国01 (<=400ms)，两者都 >400ms 时自动切备用韩/新节点
      name: GROUP_HONGXING_AI,
      type: "fallback",
      proxies: [GROUP_HONGXING_PRIMARY, GROUP_HONGXING_BACKUP],
      url: TEST_URL,
      interval: 180,
      timeout: 400,
      lazy: false,
    },
    {
      // 首选组：仅在「新加坡01」「韩国01」中选最快；超过 400ms 判定超时触发 fallback
      name: GROUP_HONGXING_PRIMARY,
      type: "url-test",
      use: ["sub-hongxing"],
      filter: "(?i)(新加坡01|韩国01)",
      "exclude-filter": `(?i)(${EXCLUDE_NOISE}|负载均衡|原生|新加坡04)`,
      url: TEST_URL,
      interval: 180,
      timeout: 400,
      tolerance: 30,
      lazy: false,
    },
    {
      // 备用组：红杏云其余韩国/新加坡节点（已排除新加坡04，以及首选的新加坡01/韩国01）
      name: GROUP_HONGXING_BACKUP,
      type: "url-test",
      use: ["sub-hongxing"],
      filter: "(?i)(韩国|KR|首尔|新加坡|SG)",
      "exclude-filter": `(?i)(${EXCLUDE_NOISE}|负载均衡|新加坡04|新加坡01|韩国01)`,
      url: TEST_URL,
      interval: 300,
      tolerance: 30,
      lazy: false,
    },
    {
      // 独立手动选择组：列出所有红杏云韩国/新加坡节点（排除新加坡04）
      name: GROUP_HONGXING_MANUAL,
      type: "select",
      proxies: [GROUP_HONGXING_AI, GROUP_HONGXING_PRIMARY, GROUP_HONGXING_BACKUP],
      use: ["sub-hongxing"],
      filter: "(?i)(韩国|KR|首尔|新加坡|SG)",
      "exclude-filter": `(?i)(${EXCLUDE_NOISE}|负载均衡|新加坡04)`,
    },
    {
      name: GROUP_MOJIE_ALL,
      type: "url-test",
      use: ["sub-mojie"],
      filter: "(?i)(香港|HK|日本|JP|新加坡|SG)",
      "exclude-filter": `(?i)(${EXCLUDE_NOISE})`,
      url: TEST_URL,
      interval: 300,
      tolerance: 30,
      lazy: false,
    },
    {
      name: GROUP_MOJIE_GPT,
      type: "url-test",
      use: ["sub-mojie"],
      filter: "(?i)(日本|JP|新加坡|SG)",
      "exclude-filter": `(?i)(${EXCLUDE_NOISE}|香港|HK)`,
      url: TEST_URL,
      interval: 300,
      tolerance: 30,
      lazy: false,
    },
  ];

  const existingGroups = Array.isArray(config["proxy-groups"])
    ? config["proxy-groups"]
    : [];

  // 3. 把原订阅里所有海外/AI 代理选择组默认首位指向「🚀 智能总出口」，直连组保持不动
  const patchedGroups = existingGroups
    .filter((g) => g && !MANAGED_GROUPS.has(g.name))
    .map((g) => {
      if (g.type === "select" && !DIRECT_KEEP_GROUPS.has(g.name) && g.name !== "GLOBAL") {
        const list = Array.isArray(g.proxies) ? g.proxies.filter((p) => p !== SMART_MAIN) : [];
        return Object.assign({}, g, { proxies: [SMART_MAIN, ...list] });
      }
      return g;
    });

  config["proxy-groups"] = [...smartGroups, ...patchedGroups];

  // 4. 补强 Antigravity / OpenAI（含 GUI 与 agy/codex CLI）域名与进程规则（置顶，确保必走智能总出口）
  const extraRules = [
    "PROCESS-PATH-REGEX,^/Applications/Antigravity\\.app/.*," + SMART_MAIN,
    "PROCESS-PATH-REGEX,^/Applications/ChatGPT\\.app/.*," + SMART_MAIN,
    "PROCESS-PATH-REGEX,.*/\\.local/bin/agy$," + SMART_MAIN,
    "PROCESS-PATH-REGEX,.*/@openai/codex.*," + SMART_MAIN,
    "PROCESS-NAME,Antigravity," + SMART_MAIN,
    "PROCESS-NAME,antigravity," + SMART_MAIN,
    "PROCESS-NAME,agy," + SMART_MAIN,
    "PROCESS-NAME,ChatGPT," + SMART_MAIN,
    "PROCESS-NAME,Codex," + SMART_MAIN,
    "PROCESS-NAME,codex," + SMART_MAIN,
    "DOMAIN-SUFFIX,openai.com," + SMART_MAIN,
    "DOMAIN-SUFFIX,chatgpt.com," + SMART_MAIN,
    "DOMAIN-SUFFIX,oaistatic.com," + SMART_MAIN,
    "DOMAIN-SUFFIX,oaiusercontent.com," + SMART_MAIN,
    "DOMAIN-SUFFIX,googleapis.com," + SMART_MAIN,
    "DOMAIN-SUFFIX,generativelanguage.googleapis.com," + SMART_MAIN,
    "DOMAIN-SUFFIX,antigravity.google," + SMART_MAIN,
    "DOMAIN-SUFFIX,youtube.com," + SMART_MAIN,
    "DOMAIN-SUFFIX,googlevideo.com," + SMART_MAIN,
    "DOMAIN-SUFFIX,ytimg.com," + SMART_MAIN,
    "DOMAIN-SUFFIX,github.com," + SMART_MAIN,
    "DOMAIN-SUFFIX,githubusercontent.com," + SMART_MAIN,
  ];

  const existingRules = Array.isArray(config.rules) ? config.rules : [];
  config.rules = [...extraRules, ...existingRules];

  return config;
}
