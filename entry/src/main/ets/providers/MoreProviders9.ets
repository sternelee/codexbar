/**
 * 服务商第十批（对照源工程 QuickJS 插件逐行迁移，均为 API Key 直连）：
 * - Sofya:         GET sofya.co/v1/auth/me（Bearer；credits / plan_credits / purchased_credits 三池 + 免费档月度重置）
 * - Munito:        GET api.munito.ai/admin/v1/limits + organization（Bearer Admin Key；day / month 两条花费泳道）
 * - TrustedRouter: GET api.trustedrouter.com/v1/key（Bearer；微美元整数 → 美元，key 限额出主窗口 + 四段花费明细）
 * - Tavily:        GET api.tavily.com/usage（Bearer；account plan / API key / PAYG 三组积分行）
 * - DevPass:       GET api.llmgateway.io/v1/key（Bearer；devPlan 计划积分 + 高级周额度两窗口）
 * - FLORA:         GET app.flora.ai/api/v1/workspaces/{ws}/usage（Bearer + 第二凭证 Workspace ID）
 * - Future AGI:    GET api.futureagi.com/usage/v2/usage-overview/（x-api-key + X-Secret-Key 第二凭证）
 * - Aerostack:     GET api.aerostack.dev/api/billing/usage（Bearer 账户 JWT；usage.ai_tokens 月度计数）
 * - Cosmic AI:     GET dapi.cosmicjs.com/v3/projects/usage?project_id=（Bearer PAT + 第二凭证 Project ID；输入/输出 token 两窗口）
 */

import { Http } from '../net/Http';
import { asArray, asObj, Json, optNum, optStr } from '../net/Json';
import {
  AuthKind,
  makeWindow,
  pct,
  ProviderCostSnapshot,
  ProviderDescriptor,
  ProviderDetailRow,
  ProviderDetailSection,
  ProviderIdentitySnapshot,
  ProviderSetting,
  RateWindow,
  UsageSnapshot
} from '../model/Models';
import { UsageProvider } from './ProviderBase';
import { Format } from '../common/Format';
import { LT } from '../common/I18n';

// ---------------------------------------------------------------------------
// Sofya（三池积分；免费档显示月度重置）
// ---------------------------------------------------------------------------

class SofyaProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'sofya',
    title: 'Sofya',
    authKind: AuthKind.API_KEY,
    accentColor: '#7C3AED',
    authHint: LT('粘贴 Sofya API Key'),
    authUrl: 'https://sofya.co',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const key = setting.credential.trim();
    if (key.length === 0) {
      return UsageSnapshot.failure(LT('未配置 API Key'));
    }
    const resp = await Http.get('https://sofya.co/v1/auth/me', {
      'authorization': `Bearer ${key}`,
      'accept': 'application/json',
    });
    if (!resp.ok) {
      return UsageSnapshot.failure(resp.errorText());
    }
    const data = asObj(resp.json());
    if (data == null) {
      return UsageSnapshot.failure(LT('Sofya 返回了无法识别的账户积分响应'));
    }
    const rows = sofyaRows(data);
    if (rows == null || rows.length === 0) {
      return UsageSnapshot.failure(LT('Sofya 返回了无法识别的账户积分响应'));
    }
    const rawEligible = data['is_free_tier'];
    if (rawEligible !== undefined && rawEligible !== null && typeof rawEligible !== 'boolean') {
      return UsageSnapshot.failure(LT('Sofya 返回了无法识别的账户积分响应'));
    }
    const eligible = rawEligible === true;
    const reset = optStr(data, 'credits_reset_at');
    if (reset != null) {
      const resetMs = isoResetMs(reset);
      if (resetMs === 0) {
        return UsageSnapshot.failure(LT('Sofya 返回了无法识别的账户积分响应'));
      }
      if (eligible) {
        rows.push({ label: LT('月度重置'), value: Format.dateTime(resetMs) + ' UTC' });
      }
    }
    const snap = UsageSnapshot.success(null, null, null);
    const credits = optNum(data, 'credits');
    if (credits != null) {
      snap.providerCost = {
        remaining: credits,
        used: 0,
        currency: 'USD',
        displayText: Format.creditsNumber(credits),
      };
    }
    snap.identity = {
      accountEmail: '',
      accountOrganization: '',
      loginMethod: rawEligible === true ? LT('免费档') : rawEligible === false ? LT('按量付费') : 'API',
    };
    snap.details = [{ title: LT('账户积分'), rows: rows }];
    return snap;
  }
}

/** Sofya 三池积分行（对照插件 for-of：null/undefined 跳过，非有限负数解析失败）；至少一行 */
export function sofyaRows(data: Record<string, Json>): ProviderDetailRow[] | null {
  const rows: ProviderDetailRow[] = [];
  const specs: string[][] = [
    ['credits', LT('可用积分')],
    ['plan_credits', LT('计划积分')],
    ['purchased_credits', LT('已购积分')],
  ];
  for (let i = 0; i < specs.length; i++) {
    const raw = data[specs[i][0]];
    if (raw === null || raw === undefined) {
      continue;
    }
    if (typeof raw !== 'number' || !isFinite(raw) || raw < 0) {
      return null;
    }
    rows.push({ label: specs[i][1], value: Format.creditsNumber(raw) });
  }
  return rows.length > 0 ? rows : null;
}

/** ISO 时间串 → Unix 毫秒（要求 YYYY-MM-DDTHH:mm:ss 可带小数与时区；非法返回 0；对照插件正则 + 日期合法性） */
export function isoResetMs(value: string): number {
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$/.test(value)) {
    return 0;
  }
  const ms = Date.parse(value);
  if (!isFinite(ms)) {
    return 0;
  }
  // 日历合法性：Sofya 插件额外校验 day 不超过当月天数
  const year = Number(value.slice(0, 4));
  const month = Number(value.slice(5, 7));
  const day = Number(value.slice(8, 10));
  const daysInMonth = new Date(Date.UTC(year, month, 0)).getUTCDate();
  if (day > daysInMonth) {
    return 0;
  }
  return ms;
}

// ---------------------------------------------------------------------------
// Munito（Admin Key；day / month 两条花费泳道 + 组织信息）
// ---------------------------------------------------------------------------

class MunitoProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'munito',
    title: 'Munito',
    authKind: AuthKind.API_KEY,
    accentColor: '#0F766E',
    authHint: LT('粘贴 Munito Admin API Key（需 Read account data 权限）'),
    authUrl: 'https://munito.ai',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const key = setting.credential.trim();
    if (key.length === 0) {
      return UsageSnapshot.failure(LT('未配置 API Key'));
    }
    const headers: Record<string, string> = {
      'authorization': `Bearer ${key}`,
      'accept': 'application/json',
    };
    const resp = await Http.get('https://api.munito.ai/admin/v1/limits', headers);
    if (!resp.ok) {
      if (resp.code === 403) {
        return UsageSnapshot.failure(LT('Munito 拒绝了该 Key：Admin API 需要带 Read account data 权限的 Key'));
      }
      return UsageSnapshot.failure(resp.errorText());
    }
    const root = asObj(resp.json());
    if (root == null) {
      return UsageSnapshot.failure(LT('Munito 返回了无法识别的花费限额响应'));
    }
    const periods = munitoPeriods(root);
    if (periods == null) {
      return UsageSnapshot.failure(LT('Munito 返回了无法识别的花费限额响应'));
    }
    // 组织信息是尽力而为的伴随读取；花费与限额以 limits 为准
    let org: Record<string, Json> | null = null;
    const respOrg = await Http.get('https://api.munito.ai/admin/v1/organization', headers);
    if (respOrg.ok) {
      org = asObj(respOrg.json());
    }
    const rows: ProviderDetailRow[] = [];
    if (periods.day != null) {
      munitoMoneyRow(rows, LT('今日'), periods.day);
    }
    if (periods.month != null) {
      munitoMoneyRow(rows, LT('本月'), periods.month);
    }
    const usageTier = optStr(root, 'usage_tier') ?? (org != null ? optStr(org, 'usage_tier') : null);
    if (usageTier != null && usageTier.trim().length > 0) {
      rows.push({ label: LT('用量层级'), value: usageTier.trim() });
    }
    const details: ProviderDetailSection[] = [];
    if (rows.length > 0) {
      details.push({ title: LT('花费限额'), rows: rows });
    }
    const orgRows: ProviderDetailRow[] = [];
    if (org != null) {
      const status = (optStr(org, 'status') ?? '').trim();
      if (status.length > 0) {
        orgRows.push({ label: LT('状态'), value: status.charAt(0).toUpperCase() + status.slice(1) });
      }
      const region = (optStr(org, 'data_region') ?? '').trim();
      if (region.length > 0) {
        orgRows.push({ label: LT('数据区域'), value: region });
      }
    }
    if (orgRows.length > 0) {
      details.push({ title: LT('组织'), rows: orgRows });
    }
    const day = periods.day;
    const month = periods.month;
    const snap = UsageSnapshot.success(
      day != null && day.limit != null && day.limit > 0 ? makeWindow(pct(day.spent, day.limit), 0, true) : null,
      month != null && month.limit != null && month.limit > 0 ? makeWindow(pct(month.spent, month.limit), 0, true) : null,
      null
    );
    snap.primaryLabel = LT('今日');
    snap.secondaryLabel = LT('本月');
    const costPeriod = month ?? day;
    if (costPeriod != null) {
      snap.providerCost = {
        remaining: costPeriod.limit != null && costPeriod.limit > 0 ? Math.max(0, costPeriod.limit - costPeriod.spent) : 0,
        used: costPeriod.spent,
        currency: 'USD',
        displayText: Format.money(costPeriod.spent, 'USD'),
        period: month != null ? LT('本月') : LT('今日'),
        limit: costPeriod.limit ?? 0,
        balanceText: costPeriod.limit != null && costPeriod.limit > 0 ? Format.money(costPeriod.spent, 'USD') : undefined,
      };
    }
    snap.identity = {
      accountEmail: '',
      accountOrganization: org != null ? (optStr(org, 'name') ?? '').trim() : '',
      loginMethod: LT('Admin API Key'),
    };
    snap.details = details;
    return snap;
  }
}

/** Munito 周期条目 */
export interface MunitoPeriod {
  period: string;
  spent: number;
  limit: number | null;
  organizationLimit: number | null;
  accountLimit: number | null;
  stoppedUntilMs: number;
}

/** Munito periods[] 解析结果：day / month 两条（缺哪条为 null） */
export interface MunitoLimits {
  day: MunitoPeriod | null;
  month: MunitoPeriod | null;
}

/** Munito periods[] 解析（对照插件：只取 day / month；spent 必填非负，限额可空；stopped_until 校验 ISO）；任一条非法返回 null */
export function munitoPeriods(root: Record<string, Json>): MunitoLimits | null {
  const list = asArray(root['periods']);
  if (list == null) {
    return null;
  }
  const limits: MunitoLimits = { day: null, month: null };
  for (let i = 0; i < list.length; i++) {
    const entry = asObj(list[i]);
    if (entry == null) {
      return null;
    }
    const kind = (optStr(entry, 'period') ?? '').trim();
    if (kind !== 'day' && kind !== 'month') {
      continue;
    }
    const spentRaw = entry['spent_usd'];
    const spent = munitoMoney(spentRaw === undefined ? null : spentRaw);
    if (spent == null) {
      return null;
    }
    const limit = munitoOptionalMoney(entry['limit_usd'] === undefined ? null : entry['limit_usd']);
    if (limit === undefined) {
      return null;
    }
    const organizationLimit = munitoOptionalMoney(entry['organization_limit_usd'] === undefined ? null : entry['organization_limit_usd']);
    if (organizationLimit === undefined) {
      return null;
    }
    const accountLimit = munitoOptionalMoney(entry['account_limit_usd'] === undefined ? null : entry['account_limit_usd']);
    if (accountLimit === undefined) {
      return null;
    }
    let stoppedUntilMs = 0;
    const stopped = (optStr(entry, 'stopped_until') ?? '').trim();
    if (stopped.length > 0) {
      stoppedUntilMs = isoResetMs(stopped);
      if (stoppedUntilMs === 0) {
        return null;
      }
    }
    const parsed: MunitoPeriod = {
      period: kind,
      spent: spent,
      limit: limit ?? null,
      organizationLimit: organizationLimit ?? null,
      accountLimit: accountLimit ?? null,
      stoppedUntilMs: stoppedUntilMs,
    };
    if (kind === 'day') {
      limits.day = parsed;
    } else {
      limits.month = parsed;
    }
  }
  return limits;
}

/** Munito 金额：数字或纯数字串（可负？源工程要求 >= 0） */
function munitoMoney(value: Json): number | null {
  let n = NaN;
  if (typeof value === 'number') {
    n = value;
  } else if (typeof value === 'string' && /^\s*-?\d+(?:\.\d+)?\s*$/.test(value)) {
    n = Number(value);
  }
  return isFinite(n) && n >= 0 ? n : null;
}

/** 可空金额：null/undefined → null（表示缺省）；非法 → undefined（表示解析失败） */
function munitoOptionalMoney(value: Json): number | null | undefined {
  if (value == null) {
    return null;
  }
  const n = munitoMoney(value);
  return n == null ? undefined : n;
}

/** 花费行："$x of $y" + 行内进度；组织/账户限额与主限额不同才另起一行 */
function munitoMoneyRow(rows: ProviderDetailRow[], label: string, entry: MunitoPeriod): void {
  const spend = Format.money(entry.spent, 'USD');
  const hasLimit = entry.limit != null && entry.limit > 0;
  rows.push({
    label: label,
    value: hasLimit ? `${spend} / ${Format.money(entry.limit!, 'USD')}` : spend,
    progress: hasLimit ? { used: entry.spent, total: entry.limit! } : undefined,
  });
  if (entry.organizationLimit != null && entry.organizationLimit > 0 && entry.organizationLimit !== entry.limit) {
    rows.push({ label: `${label} ${LT('组织限额')}`, value: Format.money(entry.organizationLimit, 'USD') });
  }
  if (entry.accountLimit != null && entry.accountLimit > 0 && entry.accountLimit !== entry.limit) {
    rows.push({ label: `${label} ${LT('账户限额')}`, value: Format.money(entry.accountLimit, 'USD') });
  }
  if (entry.stoppedUntilMs > 0) {
    rows.push({ label: `${label} ${LT('停止至')}`, value: Format.dateTime(entry.stoppedUntilMs) });
  }
}

// ---------------------------------------------------------------------------
// TrustedRouter（微美元整数；key 限额主窗口 + 四段花费）
// ---------------------------------------------------------------------------

class TrustedRouterProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'trustedrouter',
    title: 'TrustedRouter',
    authKind: AuthKind.API_KEY,
    accentColor: '#B45309',
    authHint: LT('粘贴 TrustedRouter API Key'),
    authUrl: 'https://trustedrouter.com',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const key = setting.credential.trim();
    if (key.length === 0) {
      return UsageSnapshot.failure(LT('未配置 API Key'));
    }
    const resp = await Http.get('https://api.trustedrouter.com/v1/key', {
      'authorization': `Bearer ${key}`,
      'accept': 'application/json',
    });
    if (!resp.ok) {
      return UsageSnapshot.failure(resp.errorText());
    }
    const root = asObj(resp.json());
    const data = root == null ? null : asObj(root['data']);
    if (data == null) {
      return UsageSnapshot.failure(LT('TrustedRouter 返回了无法识别的响应'));
    }
    // 微美元整数（1 USD = 1,000,000）；非安全整数或负数一律解析失败
    const usage = microDollars(data['usage_microdollars']);
    const daily = microDollars(data['usage_daily_microdollars']);
    const weekly = microDollars(data['usage_weekly_microdollars']);
    const monthly = microDollars(data['usage_monthly_microdollars']);
    if (usage == null || daily == null || weekly == null || monthly == null) {
      return UsageSnapshot.failure(LT('TrustedRouter 返回了无法识别的响应'));
    }
    const limitRaw = data['limit_microdollars'];
    const remainingRaw = data['limit_remaining_microdollars'];
    // 两个字段必须同时有或同时无
    if ((limitRaw == null) !== (remainingRaw == null)) {
      return UsageSnapshot.failure(LT('TrustedRouter 返回了无法识别的响应'));
    }
    let limit = 0;
    let remaining = 0;
    let hasLimit = false;
    if (limitRaw != null && remainingRaw != null) {
      const l = microDollars(limitRaw);
      const r = microDollars(remainingRaw);
      if (l == null || r == null) {
        return UsageSnapshot.failure(LT('TrustedRouter 返回了无法识别的响应'));
      }
      limit = l;
      remaining = r;
      hasLimit = true;
    }
    // 剩余额度已扣除在途预留，不按 usage 反推
    const spent = hasLimit ? Math.max(0, limit - remaining) : 0;
    const snap = UsageSnapshot.success(
      hasLimit && limit > 0 ? makeWindow(pct(spent, limit), 0, true) : null,
      null,
      null
    );
    if (hasLimit) {
      snap.providerCost = {
        remaining: remaining,
        used: spent,
        currency: 'USD',
        displayText: Format.money(remaining, 'USD'),
        limit: limit,
      };
    }
    const rows: ProviderDetailRow[] = [];
    if (hasLimit) {
      rows.push({ label: LT('剩余'), value: Format.money(remaining, 'USD') });
      rows.push({ label: LT('限额'), value: Format.money(limit, 'USD') });
    }
    rows.push({ label: LT('今日'), value: Format.money(daily, 'USD') });
    rows.push({ label: LT('本周'), value: Format.money(weekly, 'USD') });
    rows.push({ label: LT('本月'), value: Format.money(monthly, 'USD') });
    rows.push({ label: LT('累计消费'), value: Format.money(usage, 'USD') });
    snap.details = [{ title: LT('用量'), rows: rows }];
    return snap;
  }
}

/** 微美元整数 → 美元（对照插件 dollars()：必须是 safe integer 且 >= 0；否则 null） */
export function microDollars(value: Json): number | null {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0) {
    return null;
  }
  return value / 1000000;
}

// ---------------------------------------------------------------------------
// Tavily（account plan 主窗口 + API key 次窗口；PAYG 可选）
// ---------------------------------------------------------------------------

class TavilyProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'tavily',
    title: 'Tavily',
    authKind: AuthKind.API_KEY,
    accentColor: '#EA580C',
    authHint: LT('粘贴 Tavily API Key（usage 接口 10 分钟限 10 次）'),
    authUrl: 'https://app.tavily.com',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const key = setting.credential.trim();
    if (key.length === 0) {
      return UsageSnapshot.failure(LT('未配置 API Key'));
    }
    const resp = await Http.get('https://api.tavily.com/usage', {
      'authorization': `Bearer ${key}`,
      'accept': 'application/json',
    });
    if (!resp.ok) {
      return UsageSnapshot.failure(resp.errorText());
    }
    const data = asObj(resp.json());
    const account = data == null ? null : asObj(data['account']);
    const apiKey = data == null ? null : asObj(data['key']);
    if (data == null || account == null || apiKey == null) {
      return UsageSnapshot.failure(LT('Tavily 返回了无法识别的积分用量响应'));
    }
    const planUsage = tavilyCount(account['plan_usage']);
    const planLimit = tavilyCount(account['plan_limit']);
    const keyUsage = tavilyCount(apiKey['usage']);
    const keyLimit = apiKey['limit'] === null ? null : tavilyCount(apiKey['limit']);
    if (planUsage == null || planLimit == null || keyUsage == null || keyLimit === undefined) {
      return UsageSnapshot.failure(LT('Tavily 返回了无法识别的积分用量响应'));
    }
    const details: ProviderDetailSection[] = [];
    const planRows = tavilyRows(planUsage, planLimit, false);
    details.push({ title: LT('账户计划'), rows: planRows });
    const keyRows = tavilyRows(keyUsage, keyLimit, true);
    details.push({ title: LT('API Key'), rows: keyRows });
    // PAYG 组：任一字段出现才出
    const paygoUsageRaw = account['paygo_usage'];
    const paygoLimitRaw = account['paygo_limit'];
    if (paygoUsageRaw !== undefined || paygoLimitRaw !== undefined) {
      const paygoUsage = tavilyCount(paygoUsageRaw);
      const paygoLimit = tavilyCount(paygoLimitRaw);
      if (paygoUsage == null || paygoLimit === undefined) {
        return UsageSnapshot.failure(LT('Tavily 返回了无法识别的积分用量响应'));
      }
      details.push({ title: LT('按量付费'), rows: tavilyRows(paygoUsage, paygoLimit, false) });
    }
    const planRaw = account['current_plan'];
    if (planRaw !== undefined && (typeof planRaw !== 'string' || planRaw.trim().length === 0 || planRaw.length > 120)) {
      return UsageSnapshot.failure(LT('Tavily 返回了无法识别的积分用量响应'));
    }
    const plan = typeof planRaw === 'string' ? planRaw.trim() : '';
    const snap = UsageSnapshot.success(
      planLimit > 0 ? makeWindow(pct(planUsage, planLimit), 0, true) : null,
      keyLimit != null && keyLimit > 0 ? makeWindow(pct(keyUsage, keyLimit), 0, true) : null,
      null
    );
    snap.primaryLabel = LT('账户计划');
    snap.secondaryLabel = LT('API Key');
    if (planLimit > 0) {
      snap.providerCost = {
        remaining: Math.max(0, planLimit - planUsage),
        used: planUsage,
        currency: 'USD',
        displayText: Format.creditsNumber(Math.max(0, planLimit - planUsage)),
        limit: planLimit,
      };
    }
    snap.identity = { accountEmail: '', accountOrganization: '', loginMethod: plan.length > 0 ? plan : LT('API Key') };
    snap.details = details;
    return snap;
  }
}

/** Tavily 计数：safe integer 且 >= 0；否则 null */
export function tavilyCount(value: Json): number | null {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= 0 ? value : null;
}

/** Tavily 积分行（Used / Limit / Remaining；limit 为 null 时 unlimited 决定显示 Unlimited 还是不出该行） */
export function tavilyRows(usage: number, limit: number | null, unlimited: boolean): ProviderDetailRow[] {
  const rows: ProviderDetailRow[] = [];
  rows.push({ label: LT('已用'), value: `${Format.creditsNumber(usage)} ${LT('积分')}` });
  if (limit !== null) {
    rows.push({ label: LT('限额'), value: `${Format.creditsNumber(limit)} ${LT('积分')}` });
    rows.push({ label: LT('剩余'), value: `${Format.creditsNumber(Math.max(0, limit - usage))} ${LT('积分')}` });
  } else if (unlimited) {
    rows.push({ label: LT('限额'), value: LT('无限') });
  }
  return rows;
}

// ---------------------------------------------------------------------------
// DevPass（devPlan 计划积分 + 高级周额度）
// ---------------------------------------------------------------------------

class DevPassProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'devpass',
    title: 'DevPass',
    authKind: AuthKind.API_KEY,
    accentColor: '#2563EB',
    authHint: LT('粘贴 DevPass API Key（LLM Gateway 常规 Key）'),
    authUrl: 'https://llmgateway.io',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const key = setting.credential.trim();
    if (key.length === 0) {
      return UsageSnapshot.failure(LT('未配置 API Key'));
    }
    const resp = await Http.get('https://api.llmgateway.io/v1/key', {
      'authorization': `Bearer ${key}`,
      'accept': 'application/json',
    });
    if (!resp.ok) {
      if (resp.code === 403) {
        return UsageSnapshot.failure(LT('DevPass 需要常规的 LLM Gateway API Key'));
      }
      return UsageSnapshot.failure(resp.errorText());
    }
    const root = asObj(resp.json());
    const data = root == null ? null : asObj(root['data']);
    if (data == null) {
      return UsageSnapshot.failure(LT('DevPass 返回了无法识别的用量响应'));
    }
    const devPlan = optStr(data, 'devPlan') ?? '';
    if (devPlan !== 'none' && devPlan !== 'lite' && devPlan !== 'pro' && devPlan !== 'max') {
      return UsageSnapshot.failure(LT('DevPass 返回了无法识别的用量响应'));
    }
    const keyUsed = devpassMoney(data['usage']);
    if (keyUsed == null) {
      return UsageSnapshot.failure(LT('DevPass 返回了无法识别的用量响应'));
    }
    let keyLimit: number | null = null;
    if (data['limit'] !== null) {
      const l = devpassMoney(data['limit']);
      if (l == null) {
        return UsageSnapshot.failure(LT('DevPass 返回了无法识别的用量响应'));
      }
      keyLimit = l;
    }
    const keyRows: ProviderDetailRow[] = [{ label: LT('Key 累计消费'), value: Format.money(keyUsed, 'USD') }];
    if (keyLimit != null) {
      keyRows.push({ label: LT('Key 消费上限'), value: Format.money(keyLimit, 'USD') });
    }
    if (devPlan === 'none') {
      const snap = UsageSnapshot.success(null, null, null);
      snap.identity = { accountEmail: '', accountOrganization: '', loginMethod: LT('按量付费') };
      snap.details = [{ title: LT('API Key（累计）'), rows: keyRows }];
      return snap;
    }
    const used = devpassMoney(data['devPlanCreditsUsed']);
    const limit = devpassMoney(data['devPlanCreditsLimit']);
    const remaining = devpassMoney(data['devPlanCreditsRemaining']);
    const weeklyUsed = devpassMoney(data['devPlanPremiumCreditsUsed']);
    const weeklyLimit = devpassMoney(data['devPlanPremiumWeeklyLimit']);
    if (used == null || limit == null || remaining == null || weeklyUsed == null || weeklyLimit == null) {
      return UsageSnapshot.failure(LT('DevPass 返回了无法识别的用量响应'));
    }
    const resetRaw = data['devPlanPremiumWeekResetsAt'];
    let resetsAt = 0;
    if (resetRaw !== null) {
      if (typeof resetRaw !== 'string') {
        return UsageSnapshot.failure(LT('DevPass 返回了无法识别的用量响应'));
      }
      resetsAt = isoResetMs(resetRaw);
      if (resetsAt === 0) {
        return UsageSnapshot.failure(LT('DevPass 返回了无法识别的用量响应'));
      }
    }
    const snap = UsageSnapshot.success(
      limit > 0 ? makeWindow(pct(used, limit), 0, true) : null,
      weeklyLimit > 0 ? makeWindow(pct(weeklyUsed, weeklyLimit), resetsAt, true) : null,
      null
    );
    snap.primaryLabel = LT('计划积分');
    snap.secondaryLabel = LT('高级周额度');
    if (limit > 0) {
      snap.providerCost = {
        remaining: remaining,
        used: used,
        currency: 'USD',
        displayText: Format.money(remaining, 'USD'),
        limit: limit,
      };
    }
    snap.identity = { accountEmail: '', accountOrganization: '', loginMethod: `DevPass ${devpassPlanLabel(devPlan)}` };
    snap.details = [
      {
        title: LT('DevPass 积分'),
        rows: [
          { label: LT('周期已用'), value: `${Format.money(used, 'USD')} / ${Format.money(limit, 'USD')}` },
          { label: LT('周期剩余'), value: Format.money(remaining, 'USD') },
          { label: LT('高级周额度'), value: `${Format.money(weeklyUsed, 'USD')} / ${Format.money(weeklyLimit, 'USD')}` },
        ],
      },
      { title: LT('API Key（累计）'), rows: keyRows },
    ];
    return snap;
  }
}

/** DevPass 金额：纯数字串（非负、可小数）；否则 null */
export function devpassMoney(value: Json): number | null {
  if (typeof value !== 'string' || !/^\d+(?:\.\d+)?$/.test(value)) {
    return null;
  }
  const n = Number(value);
  return isFinite(n) ? n : null;
}

/** DevPass 计划名首字母大写（对照 charAt(0).toUpperCase() + slice(1)） */
export function devpassPlanLabel(plan: string): string {
  return plan.length > 0 ? plan.charAt(0).toUpperCase() + plan.slice(1) : plan;
}

// ---------------------------------------------------------------------------
// FLORA（Bearer + Workspace ID 第二凭证；本月 UTC 区间用量）
// ---------------------------------------------------------------------------

class FloraProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'flora',
    title: 'FLORA',
    authKind: AuthKind.API_KEY,
    accentColor: '#16A34A',
    authHint: LT('粘贴 FLORA API Key；第二栏必填 Workspace ID（ws_…）'),
    authUrl: 'https://app.flora.ai',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const key = setting.credential.trim();
    // 工作区列表在没有读权限时可能为空，所以账单必须显式传 Workspace ID
    const workspace = setting.credential2.trim();
    if (key.length === 0) {
      return UsageSnapshot.failure(LT('未配置 API Key'));
    }
    if (!/^ws_[A-Za-z0-9]+$/.test(workspace)) {
      return UsageSnapshot.failure(LT('请填写 FLORA Workspace ID（ws_…）'));
    }
    const now = new Date();
    const month = `${now.getUTCFullYear()}-${floraPad(now.getUTCMonth() + 1)}`;
    const today = `${month}-${floraPad(now.getUTCDate())}`;
    const resp = await Http.get(
      `https://app.flora.ai/api/v1/workspaces/${encodeURIComponent(workspace)}/usage?start_date=${month}-01&end_date=${today}`,
      {
        'authorization': `Bearer ${key}`,
        'accept': 'application/json',
      }
    );
    if (!resp.ok) {
      if (resp.code === 403) {
        return UsageSnapshot.failure(LT('FLORA 拒绝了该 Key：需要该工作区的账单权限'));
      }
      if (resp.code === 404) {
        return UsageSnapshot.failure(LT('FLORA 未找到该 Workspace ID'));
      }
      return UsageSnapshot.failure(resp.errorText());
    }
    const data = asObj(resp.json());
    if (data == null) {
      return UsageSnapshot.failure(LT('FLORA 返回了无法识别的工作区用量响应'));
    }
    const available = optNum(data, 'available_cost');
    if (available == null) {
      return UsageSnapshot.failure(LT('FLORA 返回了无法识别的工作区用量响应'));
    }
    const rawCurrency = optStr(data, 'currency') ?? '';
    const currency = /^[A-Z]{3}$/.test(rawCurrency) ? rawCurrency : 'USD';
    const scopeRaw = optStr(data, 'balance_scope') ?? '';
    const scope = scopeRaw === 'workspace' ? LT('工作区池') : scopeRaw === 'caller' ? LT('你的额度') : '';
    const rows: ProviderDetailRow[] = [{ label: LT('可用'), value: Format.money(available, currency), secondary: scope }];
    const memberLimit = asObj(data['member_limit']);
    if (scopeRaw === 'caller' && memberLimit != null) {
      const limitCost = optNum(memberLimit, 'limit_cost');
      if (limitCost != null) {
        const periodRaw = optStr(memberLimit, 'period') ?? '';
        const period = periodRaw === 'month' ? LT('月度') : periodRaw === 'all_time' ? LT('累计') : '';
        rows.push({ label: LT('成员限额'), value: Format.money(limitCost, currency), secondary: period });
      }
    }
    const spend = asObj(data['spend']);
    if (spend != null) {
      const status = optStr(spend, 'status') ?? '';
      if (status === 'available') {
        const total = optNum(spend, 'total_cost');
        if (total == null) {
          return UsageSnapshot.failure(LT('FLORA 返回了无法识别的工作区用量响应'));
        }
        rows.push({ label: LT('本月消费'), value: Format.money(total, currency) });
        const runs = spend['classified_runs'];
        if (typeof runs === 'number' && Number.isInteger(runs) && runs >= 0) {
          rows.push({ label: LT('本月运行次数'), value: Format.creditsNumber(runs) });
        }
      } else if (status === 'unavailable') {
        const reasonRaw = optStr(spend, 'reason') ?? '';
        const reason = reasonRaw === 'entitlement_missing' ? LT('计划无用量报表') :
          reasonRaw === 'permission_missing' ? LT('需要账单权限') :
          reasonRaw === 'summary_unavailable' ? LT('合计未就绪，请重试') : LT('未上报');
        rows.push({ label: LT('本月消费'), value: LT('不可用'), secondary: reason });
      }
    }
    const snap = UsageSnapshot.success(null, null, null);
    snap.providerCost = {
      remaining: available,
      used: 0,
      currency: currency,
      displayText: Format.money(available, currency),
    };
    snap.identity = { accountEmail: '', accountOrganization: '', loginMethod: LT('API Key') };
    snap.details = [{ title: LT('工作区余额'), rows: rows }];
    return snap;
  }
}

function floraPad(value: number): string {
  return value < 10 ? `0${value}` : `${value}`;
}

// ---------------------------------------------------------------------------
// Future AGI（x-api-key + X-Secret-Key；dimensions 多计量维度，ai_credits / gateway_requests 出窗口）
// ---------------------------------------------------------------------------

class FutureAgiProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'futureagi',
    title: 'Future AGI',
    authKind: AuthKind.API_KEY,
    accentColor: '#DB2777',
    authHint: LT('粘贴 Future AGI API Key；第二栏必填 Secret Key'),
    authUrl: 'https://futureagi.com',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const key = setting.credential.trim();
    const secret = setting.credential2.trim();
    if (key.length === 0) {
      return UsageSnapshot.failure(LT('未配置 API Key'));
    }
    if (secret.length === 0) {
      return UsageSnapshot.failure(LT('Future AGI 需要同时填写 API Key 与 Secret Key'));
    }
    const resp = await Http.get('https://api.futureagi.com/usage/v2/usage-overview/', {
      'x-api-key': key,
      'x-secret-key': secret,
      'accept': 'application/json',
    });
    if (!resp.ok) {
      return UsageSnapshot.failure(resp.errorText());
    }
    const body = asObj(resp.json());
    const data = body == null ? null : asObj(body['result']);
    if (body == null || body['status'] !== true || data == null) {
      return UsageSnapshot.failure(LT('Future AGI 返回了无法识别的用量概览'));
    }
    const dims = asArray(data['dimensions']);
    if (dims == null || dims.length === 0 || dims.length > 16) {
      return UsageSnapshot.failure(LT('Future AGI 返回了无法识别的用量概览'));
    }
    const start = futureagiDate(data['billing_period_start']);
    const end = futureagiDate(data['billing_period_end']);
    if (start === 0 || end === 0 || end <= start) {
      return UsageSnapshot.failure(LT('Future AGI 返回了无法识别的用量概览'));
    }
    const windowMinutes = Math.round((end - start) / 60000);
    const rows: ProviderDetailRow[] = [];
    let aiCredits: RateWindow | null = null;
    let gatewayRequests: RateWindow | null = null;
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < dims.length; i++) {
      const meter = asObj(dims[i]);
      if (meter == null) {
        return UsageSnapshot.failure(LT('Future AGI 返回了无法识别的用量概览'));
      }
      const meterKey = optStr(meter, 'key') ?? '';
      const displayName = optStr(meter, 'display_name') ?? '';
      const displayUnit = optStr(meter, 'display_unit') ?? '';
      if (meterKey.length === 0 || seen.has(meterKey) || displayName.length === 0 || displayUnit.length === 0) {
        return UsageSnapshot.failure(LT('Future AGI 返回了无法识别的用量概览'));
      }
      seen.add(meterKey);
      const used = futureagiAmount(meter['current_usage']);
      const allowance = futureagiAmount(meter['free_allowance']);
      if (used == null || allowance == null) {
        return UsageSnapshot.failure(LT('Future AGI 返回了无法识别的用量概览'));
      }
      if (allowance > 0) {
        const w = makeWindow(pct(used, allowance), end, true);
        if (meterKey === 'ai_credits') {
          aiCredits = w;
        } else if (meterKey === 'gateway_requests') {
          gatewayRequests = w;
        }
      }
      rows.push({ label: displayName, value: `${Format.creditsNumber(used)} / ${Format.creditsNumber(allowance)} ${displayUnit}` });
    }
    const totalCost = futureagiAmount(data['total_estimated_cost']);
    if (totalCost == null) {
      return UsageSnapshot.failure(LT('Future AGI 返回了无法识别的用量概览'));
    }
    const planName = optStr(data, 'plan_display_name') ?? '';
    const snap = UsageSnapshot.success(aiCredits, gatewayRequests, null);
    snap.primaryLabel = LT('AI 积分');
    snap.secondaryLabel = LT('网关请求');
    if (aiCredits != null) {
      snap.providerCost = {
        remaining: 0,
        used: 0,
        currency: 'USD',
        displayText: Format.money(totalCost, 'USD'),
        period: LT('预计费用'),
        detailText: `${LT('计费周期')}: ${Format.dateTime(start)} – ${Format.dateTime(end)}`,
      };
    }
    snap.identity = {
      accountEmail: '',
      accountOrganization: '',
      loginMethod: planName.length > 0 ? planName : 'API',
    };
    snap.details = [
      { title: LT('已用 / 免费额度'), rows: rows },
      { title: LT('计费周期'), rows: [{ label: LT('预计费用'), value: Format.money(totalCost, 'USD') }] },
    ];
    return snap;
  }
}

/** Future AGI 金额：有限非负且不超过 MAX_SAFE_INTEGER；否则 null */
export function futureagiAmount(value: Json): number | null {
  return typeof value === 'number' && isFinite(value) && value >= 0 && value <= Number.MAX_SAFE_INTEGER ? value : null;
}

/** Future AGI 日期：YYYY-MM-DD 或带时间的 ISO；非法返回 0 */
export function futureagiDate(value: Json): number {
  if (typeof value !== 'string' ||
    !/^\d{4}-\d{2}-\d{2}(?:T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2}))?$/.test(value)) {
    return 0;
  }
  const ms = Date.parse(value);
  return isFinite(ms) ? ms : 0;
}

// ---------------------------------------------------------------------------
// Aerostack（账户 JWT；usage.ai_tokens 月度计数）
// ---------------------------------------------------------------------------

class AerostackProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'aerostack',
    title: 'Aerostack',
    authKind: AuthKind.OAUTH_TOKEN,
    accentColor: '#4F46E5',
    authHint: LT('粘贴 Aerostack 账户 JWT'),
    authUrl: 'https://aerostack.dev',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const token = setting.credential.trim();
    if (token.length === 0) {
      return UsageSnapshot.failure(LT('未配置账户 JWT'));
    }
    const resp = await Http.get('https://api.aerostack.dev/api/billing/usage', {
      'authorization': `Bearer ${token}`,
      'accept': 'application/json',
    });
    if (!resp.ok) {
      return UsageSnapshot.failure(resp.errorText());
    }
    const root = asObj(resp.json());
    const usage = root == null ? null : asObj(root['usage']);
    const tokens = usage == null ? null : asObj(usage['ai_tokens']);
    if (root == null || tokens == null) {
      return UsageSnapshot.failure(LT('Aerostack 返回了无法识别的账户 AI Token 用量响应'));
    }
    const used = aerostackCounter(tokens['used']);
    const limit = aerostackCounter(tokens['limit']);
    if (used === undefined || limit === undefined) {
      return UsageSnapshot.failure(LT('Aerostack 返回了无法识别的账户 AI Token 用量响应'));
    }
    if (used === null && limit === null) {
      return UsageSnapshot.failure(LT('Aerostack 返回了无法识别的账户 AI Token 用量响应'));
    }
    const rows: ProviderDetailRow[] = [];
    if (used != null) {
      rows.push({ label: LT('已用 Token'), value: Format.creditsNumber(used) });
    }
    if (limit != null) {
      rows.push({ label: LT('额度'), value: Format.creditsNumber(limit) });
    }
    if (used != null && limit != null) {
      rows.push({ label: LT('剩余'), value: Format.creditsNumber(Math.max(0, limit - used)) });
      if (used > limit) {
        rows.push({ label: LT('超出额度'), value: Format.creditsNumber(used - limit) });
      }
    }
    const periodRaw = root['period'];
    if (periodRaw !== undefined && periodRaw !== null) {
      if (typeof periodRaw !== 'string' || !/^\d{4}-(0[1-9]|1[0-2])$/.test(periodRaw)) {
        return UsageSnapshot.failure(LT('Aerostack 返回了无法识别的账户 AI Token 用量响应'));
      }
      rows.push({ label: LT('周期'), value: periodRaw });
    }
    const tierRaw = root['tier'];
    if (tierRaw !== undefined && tierRaw !== null && (typeof tierRaw !== 'string' || tierRaw.length > 120)) {
      return UsageSnapshot.failure(LT('Aerostack 返回了无法识别的账户 AI Token 用量响应'));
    }
    const tier = typeof tierRaw === 'string' ? tierRaw.trim() : '';
    const hasBoth = used != null && limit != null && limit > 0;
    const snap = UsageSnapshot.success(
      hasBoth ? makeWindow(pct(used!, limit!), 0, true) : null,
      null,
      null
    );
    snap.primaryLabel = LT('月度 AI Token');
    if (hasBoth) {
      snap.providerCost = {
        remaining: Math.max(0, limit! - used!),
        used: used!,
        currency: 'USD',
        displayText: Format.creditsNumber(Math.max(0, limit! - used!)),
        limit: limit!,
      };
    }
    snap.identity = { accountEmail: '', accountOrganization: '', loginMethod: tier.length > 0 ? tier : LT('账户 JWT') };
    snap.details = [{ title: LT('月度 AI Token'), rows: rows }];
    return snap;
  }
}

/** Aerostack 计数器：null/undefined → null（缺省）；safe integer 非负 → 数值；其余 → undefined（非法） */
export function aerostackCounter(value: Json | undefined): number | null | undefined {
  if (value === undefined || value === null) {
    return null;
  }
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= 0 ? value : undefined;
}

// ---------------------------------------------------------------------------
// Cosmic AI（PAT + Project ID；输入 / 输出 token 两窗口，额度支持 "1.5M" 这类字符串）
// ---------------------------------------------------------------------------

class CosmicProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'cosmic',
    title: 'Cosmic AI',
    authKind: AuthKind.API_KEY,
    accentColor: '#0891B2',
    authHint: LT('粘贴 Cosmic Personal Access Token；第二栏必填 Project ID'),
    authUrl: 'https://app.cosmicjs.com',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const token = setting.credential.trim();
    const project = setting.credential2.trim();
    if (token.length === 0) {
      return UsageSnapshot.failure(LT('未配置 Personal Access Token'));
    }
    if (project.length === 0) {
      return UsageSnapshot.failure(LT('请填写 Cosmic Project ID'));
    }
    const resp = await Http.get(
      `https://dapi.cosmicjs.com/v3/projects/usage?project_id=${encodeURIComponent(project)}`,
      {
        'authorization': `Bearer ${token}`,
        'origin': 'https://app.cosmicjs.com',
        'accept': 'application/json',
      }
    );
    if (!resp.ok) {
      return UsageSnapshot.failure(resp.errorText());
    }
    const root = asObj(resp.json());
    const usageRoot = root == null ? null : asObj(root['usage']);
    const usage = usageRoot == null ? null : asObj(usageRoot['ai']);
    const planInfo = root == null ? null : asObj(root['plan_info']);
    const allowance = planInfo == null ? null : asObj(planInfo['ai_tokens']);
    if (root == null) {
      return UsageSnapshot.failure(LT('Cosmic AI 返回了无法识别的项目 AI Token 用量响应'));
    }
    const details: ProviderDetailSection[] = [];
    const input = cosmicWindow(details, LT('输入 Token'), usage, 'input_tokens', allowance, 'max_input');
    const output = cosmicWindow(details, LT('输出 Token'), usage, 'output_tokens', allowance, 'max_output');
    if (details.length === 0) {
      return UsageSnapshot.failure(LT('Cosmic AI 返回了无法识别的项目 AI Token 用量响应'));
    }
    const snap = UsageSnapshot.success(input, output, null);
    snap.primaryLabel = LT('输入 Token');
    snap.secondaryLabel = LT('输出 Token');
    snap.details = details;
    return snap;
  }
}

/** Cosmic 额度解析：数字走 count；字符串支持 "1.5M" / "200k"（对照插件 limit()）；其余 undefined */
export function cosmicLimit(value: Json | undefined): number | null | undefined {
  if (typeof value !== 'string') {
    return aerostackCounter(value);
  }
  const match = /^(\d+(?:\.\d+)?)\s*([km]?)$/i.exec(value.trim());
  if (match == null) {
    return undefined;
  }
  const scale = match[2].toLowerCase() === 'm' ? 1000000 : match[2].length > 0 ? 1000 : 1;
  return aerostackCounter(Number(match[1]) * scale);
}

/** Cosmic 单窗口：明细行（Used / Allowance / Remaining / Above）+ 窗口（used & total 都在且 total > 0） */
function cosmicWindow(
  details: ProviderDetailSection[],
  name: string,
  usage: Record<string, Json> | null,
  usedKey: string,
  allowance: Record<string, Json> | null,
  limitKey: string
): RateWindow | null {
  const rawUsed = usage == null ? null : (usage[usedKey] ?? null);
  const rawLimit = allowance == null ? null : (allowance[limitKey] ?? null);
  const used = aerostackCounter(rawUsed);
  if (used === undefined) {
    return null;
  }
  const total = cosmicLimit(rawLimit);
  if (total === undefined) {
    return null;
  }
  const rows: ProviderDetailRow[] = [];
  if (used != null) {
    rows.push({ label: LT('已用'), value: Format.creditsNumber(used) });
  }
  if (total != null) {
    rows.push({ label: LT('额度'), value: Format.creditsNumber(total) });
  } else if (typeof rawLimit === 'string' && rawLimit.trim().length > 0) {
    rows.push({
      label: LT('额度'),
      value: /^unlimited$/i.test(rawLimit.trim()) ? LT('无限') : LT('未上报'),
    });
  }
  if (used != null && total != null) {
    rows.push({ label: LT('剩余'), value: Format.creditsNumber(Math.max(0, total - used)) });
    if (used > total) {
      rows.push({ label: LT('超出额度'), value: Format.creditsNumber(used - total) });
    }
  }
  if (rows.length > 0) {
    details.push({ title: name, rows: rows });
  }
  return used != null && total != null && total > 0 ? makeWindow(pct(used, total), 0, true) : null;
}

export function createSofyaProvider(): UsageProvider {
  return new SofyaProvider();
}

export function createMunitoProvider(): UsageProvider {
  return new MunitoProvider();
}

export function createTrustedRouterProvider(): UsageProvider {
  return new TrustedRouterProvider();
}

export function createTavilyProvider(): UsageProvider {
  return new TavilyProvider();
}

export function createDevPassProvider(): UsageProvider {
  return new DevPassProvider();
}

export function createFloraProvider(): UsageProvider {
  return new FloraProvider();
}

export function createFutureAgiProvider(): UsageProvider {
  return new FutureAgiProvider();
}

export function createAerostackProvider(): UsageProvider {
  return new AerostackProvider();
}

export function createCosmicProvider(): UsageProvider {
  return new CosmicProvider();
}
