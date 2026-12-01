/**
 * 服务商第十一批（对照源工程 QuickJS 插件逐行迁移）：
 * - Exa:        GET admin-api.exa.ai/team-management/api-keys/{id}/usage?start_date=&end_date=（x-api-key Service Key + 第二凭证 API key ID；
 *               本月 UTC 区间，响应 period 必须与请求严格一致）
 * - Aixy:       GET {base}/v1/usage（Bearer + 可选 Base URL 第二凭证；budgets[] 最多 64 条嵌套校验，
 *               hard 优先 / known 优先 / 用量降序，前两条出主次窗口，其余进 extraRateWindows）
 * - Chatbox AI: GET api.chatboxai.app/api/license/detail/realtime（Authorization 头直接放 license key；
 *               plan / total / rewards / expansion / images 五池，plan 出主窗口（含下次刷新重置）、expansion 出次窗口）
 */

import { Http } from '../net/Http';
import { asArray, asObj, Json, optNum, optStr } from '../net/Json';
import {
  AuthKind,
  makeWindow,
  NamedRateWindow,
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
import { isoResetMs } from './MoreProviders9';

// ---------------------------------------------------------------------------
// Exa（Service Key + API key ID；本月 UTC 区间逐 key 花费）
// ---------------------------------------------------------------------------

class ExaProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'exa',
    title: 'Exa',
    authKind: AuthKind.API_KEY,
    accentColor: '#1E40AF',
    authHint: LT('粘贴 Exa Service Key（Team Management）；第二栏必填 API key ID（不是 Service Key）'),
    authUrl: 'https://dashboard.exa.ai',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const key = setting.credential.trim();
    const id = setting.credential2.trim();
    if (key.length === 0) {
      return UsageSnapshot.failure(LT('未配置 Service Key'));
    }
    if (id.length === 0 || id === '.' || id === '..') {
      return UsageSnapshot.failure(LT('请填写 Exa API key ID（不是 Service Key）'));
    }
    // 本月 1 日 UTC 至当前整秒
    const endMs = Math.floor(Date.now() / 1000) * 1000;
    const end = new Date(endMs);
    const startMs = Date.UTC(end.getUTCFullYear(), end.getUTCMonth(), 1);
    const url = `https://admin-api.exa.ai/team-management/api-keys/${encodeURIComponent(id)}/usage` +
      `?start_date=${encodeURIComponent(new Date(startMs).toISOString())}` +
      `&end_date=${encodeURIComponent(end.toISOString())}`;
    const resp = await Http.get(url, {
      'x-api-key': key,
      'accept': 'application/json',
    });
    if (!resp.ok) {
      if (resp.code === 401) {
        return UsageSnapshot.failure(LT('Exa 拒绝了 Service Key；普通搜索 API Key 不支持'));
      }
      if (resp.code === 403) {
        return UsageSnapshot.failure(LT('Exa 需要启用 Team Management，且 Service Key 与 API Key ID 必须属于同一团队'));
      }
      return UsageSnapshot.failure(resp.errorText());
    }
    const data = asObj(resp.json());
    if (data == null) {
      return UsageSnapshot.failure(LT('Exa 返回了无法识别的 API Key 用量响应'));
    }
    const totalCost = optNum(data, 'total_cost_usd');
    if (totalCost == null || totalCost < 0) {
      return UsageSnapshot.failure(LT('Exa 返回了无法识别的 API Key 用量响应'));
    }
    const period = asObj(data['period']);
    const periodStart = period != null ? isoResetMs(optStr(period, 'start') ?? '') : 0;
    const periodEnd = period != null ? isoResetMs(optStr(period, 'end') ?? '') : 0;
    // 响应的 period 必须与请求严格一致（对照插件 Date.parse 比较）
    if (periodStart !== startMs || periodEnd !== endMs) {
      return UsageSnapshot.failure(LT('Exa 返回了无法识别的 API Key 用量响应'));
    }
    const snap = UsageSnapshot.success(null, null, null);
    snap.providerCost = {
      remaining: 0,
      used: totalCost,
      currency: 'USD',
      displayText: Format.money(totalCost, 'USD'),
      period: LT('本月（UTC）'),
    };
    snap.identity = { accountEmail: '', accountOrganization: '', loginMethod: LT('Service Key') };
    snap.details = [{
      title: LT('本月（UTC）'),
      rows: [{ label: LT('消费'), value: Format.money(totalCost, 'USD') }],
    }];
    return snap;
  }
}

/** Exa 本月 UTC 区间：返回 [startMs, endMs]（end 取整秒；对照插件 floor(now/1000)*1000） */
export function exaMonthRange(nowMs: number): number[] {
  const endMs = Math.floor(nowMs / 1000) * 1000;
  const end = new Date(endMs);
  return [Date.UTC(end.getUTCFullYear(), end.getUTCMonth(), 1), endMs];
}

// ---------------------------------------------------------------------------
// Aixy（Bearer + 可选 Base URL；budgets[] 多预算）
// ---------------------------------------------------------------------------

/** Aixy 预算条目（解析后） */
export interface AixyBudget {
  id: string;
  title: string;
  known: boolean;
  hard: boolean;
  spent: number;
  reserved: number;
  remaining: number;
  limit: number;
  used: number;
  window: RateWindow;
}

class AixyProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'aixy',
    title: 'Aixy',
    authKind: AuthKind.API_KEY,
    accentColor: '#0E7490',
    authHint: LT('粘贴 Aixy 项目 API Key；第二栏可选自托管 Base URL（默认 https://api.aixy-gateway.com）'),
    authUrl: 'https://aixy-gateway.com',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const key = setting.credential.trim();
    if (key.length === 0) {
      return UsageSnapshot.failure(LT('未配置 API Key'));
    }
    const rawBase = setting.credential2.trim().length > 0 ? setting.credential2.trim() : 'https://api.aixy-gateway.com';
    const base = rawBase.replace(/\/+$/, '');
    if (/[?#]/.test(base)) {
      return UsageSnapshot.failure(LT('Aixy Base URL 不能包含查询串或片段'));
    }
    const endpoint = `${base.replace(/\/v1$/, '')}/v1/usage`;
    const resp = await Http.get(endpoint, {
      'authorization': `Bearer ${key}`,
      'accept': 'application/json',
    });
    if (!resp.ok) {
      if (resp.code === 404) {
        return UsageSnapshot.failure(LT('该 Aixy 实例不提供用量端点，请升级网关或检查 Base URL'));
      }
      return UsageSnapshot.failure(resp.errorText());
    }
    const root = asObj(resp.json());
    if (root == null || optStr(root, 'object') !== 'key.usage' || optStr(root, 'currency') !== 'USD') {
      return UsageSnapshot.failure(LT('Aixy：不支持的用量合约'));
    }
    const asOf = isoResetMs(optStr(root, 'as_of') ?? '');
    if (asOf === 0) {
      return UsageSnapshot.failure(LT('Aixy：缺少观测时间'));
    }
    const keyObj = asObj(root['key']);
    if (keyObj == null) {
      return UsageSnapshot.failure(LT('Aixy：预期为对象'));
    }
    const keyID = (optStr(keyObj, 'id') ?? '').trim();
    if (keyID.length === 0) {
      return UsageSnapshot.failure(LT('Aixy：无效文本'));
    }
    const budgetsRaw = asArray(root['budgets']);
    if (budgetsRaw == null || budgetsRaw.length > 64) {
      return UsageSnapshot.failure(budgetsRaw == null ? LT('Aixy：无效的预算列表') : LT('Aixy：预算过多'));
    }
    const budgets = aixyBudgets(budgetsRaw, keyID, keyObj);
    if (budgets == null) {
      return UsageSnapshot.failure(LT('Aixy：预算校验失败'));
    }
    const known = budgets.filter(b => b.known);
    const selected = known.slice(0, 2);
    const details: ProviderDetailSection[] = [{
      title: LT('Aixy Key'),
      rows: [
        { label: LT('Key'), value: aixyBounded(optStr(keyObj, 'name') ?? keyID) },
        { label: LT('项目'), value: aixyBounded(optStr(keyObj, 'project_name') ?? optStr(keyObj, 'project_id') ?? '') },
        { label: LT('观测时间'), value: new Date(asOf).toISOString() },
      ],
    }];
    for (let offset = 0; offset < budgets.length; offset += 24) {
      const rows: ProviderDetailRow[] = [];
      const slice = budgets.slice(offset, offset + 24);
      for (let i = 0; i < slice.length; i++) {
        const b = slice[i];
        rows.push({
          label: b.title,
          value: b.known
            ? `${Format.money(b.remaining, 'USD')} / ${Format.money(b.limit, 'USD')} ${LT('剩余')}`
            : LT('不可用'),
          secondary: b.known
            ? `${Format.money(b.spent, 'USD')} ${LT('已用')}${b.hard ? ` · ${Format.money(b.reserved, 'USD')} ${LT('预留')}` : ''}`
            : undefined,
          progress: b.known ? { used: b.used, total: b.limit } : undefined,
        });
      }
      details.push({ title: LT('适用预算'), rows: rows });
    }
    // 7 天汇总
    const usage = asObj(root['usage']);
    let cost: ProviderCostSnapshot | null = null;
    if (usage != null) {
      if (optStr(usage, 'window') !== '7d') {
        return UsageSnapshot.failure(LT('Aixy：不支持的报表周期'));
      }
      const requests = aixyCount(usage['requests']);
      const tokens = aixyCount(usage['total_tokens']);
      const attributed = aixyCount(usage['attributed_requests']);
      const partial = aixyCount(usage['partial_requests']);
      const spend = aixyNumber(usage['spend_usd']);
      if (requests === undefined || tokens === undefined || attributed === undefined || partial === undefined ||
        spend === undefined) {
        return UsageSnapshot.failure(LT('Aixy：无效的计数'));
      }
      if (attributed! > requests! || partial! > attributed! || (spend! > 0 && attributed! === 0)) {
        return UsageSnapshot.failure(LT('Aixy：归因覆盖无效'));
      }
      if (spend != null) {
        cost = {
          remaining: 0,
          used: spend,
          currency: 'USD',
          displayText: Format.money(spend, 'USD'),
          period: LT('近 7 天 · 已归因'),
        };
      }
      details.push({
        title: LT('近 7 天 · 本 Key'),
        rows: [
          { label: LT('请求数'), value: Format.creditsNumber(requests!) },
          { label: LT('Token'), value: Format.creditsNumber(tokens!) },
          { label: LT('已归因消费'), value: spend == null ? LT('不可用') : Format.money(spend, 'USD') },
          { label: LT('费用覆盖'), value: `${attributed} / ${requests} ${LT('请求')}`, secondary: `${partial} ${LT('部分')}` },
        ],
      });
    } else {
      details.push({ title: LT('近 7 天 · 本 Key'), rows: [{ label: LT('用量'), value: LT('不可用') }] });
    }
    const snap = UsageSnapshot.success(
      selected.length > 0 ? selected[0].window : null,
      selected.length > 1 ? selected[1].window : null,
      null
    );
    snap.extraRateWindows = budgets
      .filter(b => selected.indexOf(b) < 0)
      .map((b): NamedRateWindow => ({ id: b.id, title: b.title, window: b.window }));
    snap.providerCost = cost;
    snap.identity = { accountEmail: '', accountOrganization: keyID, loginMethod: LT('API Key') };
    snap.details = details;
    return snap;
  }
}

const AIXY_SCOPE_LABELS: string[] = ['organization', 'project', 'team', 'user', 'api_key'];
const AIXY_INTERVAL_LABELS: string[] = ['daily', 'weekly', 'monthly', 'lifetime'];

/** Aixy budgets[] 解析（对照插件：id 去重、scope/interval 枚举、enforcement、shared、applies_to 归属、availability 三态）；任一条非法返回 null */
export function aixyBudgets(list: Json[], keyID: string, key: Record<string, Json>): AixyBudget[] | null {
  const out: AixyBudget[] = [];
  const ids: Set<string> = new Set<string>();
  const projectID = key['project_id'];
  for (let i = 0; i < list.length; i++) {
    const b = asObj(list[i]);
    if (b == null) {
      return null;
    }
    const id = (optStr(b, 'id') ?? '').trim();
    if (id.length === 0 || ids.has(id)) {
      return null;
    }
    ids.add(id);
    const scope = (optStr(b, 'scope') ?? '').trim();
    const interval = (optStr(b, 'interval') ?? '').trim();
    if (AIXY_SCOPE_LABELS.indexOf(scope) < 0 || AIXY_INTERVAL_LABELS.indexOf(interval) < 0) {
      return null;
    }
    const enforcement = optStr(b, 'enforcement') ?? '';
    const hard = enforcement === 'hard';
    if (!hard && enforcement !== 'monitor') {
      return null;
    }
    if (typeof b['shared'] !== 'boolean') {
      return null;
    }
    const limit = aixyNumber(b['limit_usd'] === undefined ? null : b['limit_usd']);
    if (limit == null || limit <= 0) {
      return null;
    }
    // applies_to 必须非空且每条都归属本 key 与本项目
    const applies = asArray(b['applies_to']);
    if (applies == null || applies.length === 0) {
      return null;
    }
    for (let j = 0; j < applies.length; j++) {
      const item = asObj(applies[j]);
      if (item == null || item['api_key_id'] !== keyID || item['project_id'] !== projectID) {
        return null;
      }
    }
    const availability = asObj(b['availability']);
    if (availability == null) {
      return null;
    }
    const availStatus = optStr(availability, 'status') ?? '';
    if (availStatus !== 'available' && availStatus !== 'unavailable' && availStatus !== 'not_enforced') {
      return null;
    }
    const spendStatus = optStr(b, 'spend_status') ?? '';
    if (spendStatus !== 'available' && spendStatus !== 'unavailable') {
      return null;
    }
    const known = hard ? availStatus === 'available' : spendStatus === 'available';
    // 对照插件：格式错（null）任何时候都失败；缺字段（undefined）只在 known 时失败
    const spent = aixyNumber(hard ? availability['spent_usd'] : b['spend_usd']);
    const reserved = hard ? aixyNumber(availability['reserved_usd']) : 0;
    const remaining = aixyNumber(hard ? availability['remaining_usd'] : b['remaining_usd']);
    if (spent === null || reserved === null || remaining === null) {
      return null;
    }
    if (known && (spent === undefined || reserved === undefined || remaining === undefined)) {
      return null;
    }
    const used = known ? spent! + reserved! : 0;
    if (!isFinite(used)) {
      return null;
    }
    const startsAt = aixyDate(b['starts_at']);
    const resetsAt = aixyDate(b['resets_at']);
    if (startsAt != null && resetsAt != null && resetsAt <= startsAt) {
      return null;
    }
    const minutes = startsAt != null && resetsAt != null ? Math.round((resetsAt! - startsAt!) / 60000) : 0;
    const title = aixyBounded(`${aixyLabel(scope)} · ${aixyLabel(interval)} · ` +
      `${(b['shared'] as boolean) ? LT('共享') : LT('个人')} · ${hard ? LT('硬性') : LT('监控')}`);
    out.push({
      id: `aixy-${id}`,
      title: title,
      known: known,
      hard: hard,
      // known=false 时 spent/reserved/remaining 允许缺省，明细只显示「不可用」，这里归 0
      spent: spent ?? 0,
      reserved: reserved ?? 0,
      remaining: remaining ?? 0,
      limit: limit,
      used: used,
      window: makeWindow(known ? pct(used, limit) : 0, resetsAt ?? 0, known),
    });
  }
  // hard 优先 → known 优先 → 用量降序 → id 升序
  out.sort((a, b) => {
    if (a.hard !== b.hard) {
      return a.hard ? -1 : 1;
    }
    if (a.known !== b.known) {
      return a.known ? -1 : 1;
    }
    if (a.window.usedPercent !== b.window.usedPercent) {
      return b.window.usedPercent - a.window.usedPercent;
    }
    return a.id < b.id ? -1 : a.id > b.id ? 1 : 0;
  });
  return out;
}

/** Aixy 数字：null → undefined；纯数字串转数字；非有限负数 → null（非法） */
export function aixyNumber(value: Json | undefined): number | null | undefined {
  if (value == null) {
    return undefined;
  }
  let n = NaN;
  if (typeof value === 'string' && /^\d+(?:\.\d+)?$/.test(value)) {
    n = Number(value);
  } else if (typeof value === 'number') {
    n = value;
  }
  return isFinite(n) && n >= 0 ? n : null;
}

/** Aixy 计数：safe integer 非负 */
export function aixyCount(value: Json | undefined): number | null | undefined {
  const n = aixyNumber(value);
  if (n === undefined || n === null) {
    return n;
  }
  return Number.isSafeInteger(n) ? n : null;
}

/** Aixy 日期：ISO 串（走共用 isoResetMs）；非法 → null */
function aixyDate(value: Json | undefined): number | null {
  if (value == null) {
    return null;
  }
  if (typeof value !== 'string') {
    return null;
  }
  const ms = isoResetMs(value);
  return ms === 0 ? null : ms;
}

function aixyLabel(key: string): string {
  const labels: Record<string, string> = {
    'organization': LT('组织'), 'project': LT('项目'), 'team': LT('团队'), 'user': LT('用户'), 'api_key': LT('Key'),
    'daily': LT('每日'), 'weekly': LT('每周'), 'monthly': LT('每月'), 'lifetime': LT('终身'),
  };
  return labels[key] ?? key;
}

function aixyBounded(value: string): string {
  return value.length > 120 ? value.substring(0, 120) : value;
}

// ---------------------------------------------------------------------------
// Chatbox AI（Authorization 头直接放 license key；五池）
// ---------------------------------------------------------------------------

/** Chatbox 池 */
export interface ChatboxPool {
  used: number;
  limit: number;
}

class ChatboxProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'chatbox',
    title: 'Chatbox AI',
    authKind: AuthKind.API_KEY,
    accentColor: '#6366F1',
    authHint: LT('粘贴 Chatbox AI License Key'),
    authUrl: 'https://chatboxai.app',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const key = setting.credential.trim();
    if (key.length === 0) {
      return UsageSnapshot.failure(LT('未配置 License Key'));
    }
    if (key.length > 4096 || /\s/.test(key)) {
      return UsageSnapshot.failure(LT('Chatbox AI License Key 无效，请在设置中更新'));
    }
    const resp = await Http.get('https://api.chatboxai.app/api/license/detail/realtime', {
      'authorization': key,
      'cache-control': 'no-store',
      'accept': 'application/json',
    });
    if (!resp.ok) {
      return UsageSnapshot.failure(resp.errorText());
    }
    const root = asObj(resp.json());
    const data = root == null ? null : asObj(root['data']);
    if (data == null || root!['error'] != null) {
      return UsageSnapshot.failure(LT('Chatbox AI 返回了无法识别的响应'));
    }
    const now = Date.now();
    const detailsRaw = data['unified_token_usage_details'];
    let plan: ChatboxPool | null = null;
    let rewardsUsed = 0;
    let rewardsLimit = 0;
    if (detailsRaw !== undefined && detailsRaw !== null) {
      const list = asArray(detailsRaw);
      if (list == null || list.length > 100) {
        return UsageSnapshot.failure(LT('Chatbox AI 返回了无法识别的响应'));
      }
      for (let i = 0; i < list.length; i++) {
        const item = asObj(list[i]);
        if (item == null || typeof item['type'] !== 'string') {
          return UsageSnapshot.failure(LT('Chatbox AI 返回了无法识别的响应'));
        }
        const value = chatboxPool(item, 'token_usage', 'token_limit');
        if (item['type'] === 'plan') {
          if (plan != null) {
            return UsageSnapshot.failure(LT('Chatbox AI 返回了无法识别的响应'));
          }
          plan = value;
        } else if (value != null) {
          const expiresRaw = optStr(item, 'expires_at') ?? '';
          const expires = /^\d{4}-\d{2}-\d{2}T/.test(expiresRaw) ? Date.parse(expiresRaw) : NaN;
          if (isFinite(expires) && expires <= now) {
            continue;
          }
          rewardsUsed += value.used;
          rewardsLimit += value.limit;
          if (!Number.isSafeInteger(rewardsUsed) || !Number.isSafeInteger(rewardsLimit)) {
            return UsageSnapshot.failure(LT('Chatbox AI 返回了无法识别的响应'));
          }
        }
      }
    }
    const total = chatboxPool(data, 'unified_token_usage', 'unified_token_limit');
    const rewardRecord = asObj(data['aggregated_reward_details']);
    if (data['aggregated_reward_details'] != null && rewardRecord == null) {
      return UsageSnapshot.failure(LT('Chatbox AI 返回了无法识别的响应'));
    }
    const detailRewards: ChatboxPool | null = rewardsLimit > 0 || rewardsUsed > 0
      ? { used: rewardsUsed, limit: rewardsLimit } : null;
    const rewards = rewardRecord != null ? chatboxPool(rewardRecord, 'token_usage', 'token_limit') : detailRewards;
    const expansion = chatboxPool(data, 'expansion_pack_usage', 'expansion_pack_limit');
    const images = chatboxPool(data, 'image_used_count', 'image_total_quota');
    if (plan == null && total == null && rewards == null && expansion == null && images == null) {
      return UsageSnapshot.failure(LT('Chatbox AI 返回了无法识别的响应'));
    }
    const rows: ProviderDetailRow[] = [];
    chatboxAddPool(rows, LT('计划'), plan);
    if (plan == null) {
      chatboxAddPool(rows, LT('配额'), total);
    }
    chatboxAddPool(rows, LT('积分'), rewards);
    chatboxAddPool(rows, LT('加购积分'), expansion);
    chatboxAddPool(rows, LT('图像生成'), images);
    if (rows.length === 0) {
      rows.push({ label: LT('配额'), value: '0 / 0' });
    }
    const name = chatboxText(optStr(data, 'name'));
    const status = chatboxText(optStr(data, 'status')) ?? '';
    const expires = chatboxDate(optStr(data, 'token_expire_time')) ?? chatboxDate(optStr(data, 'expires_at'));
    const next = chatboxDate(optStr(data, 'token_next_refresh_time'));
    const usablePlan = (status.length === 0 || status === 'active') && (expires == null || expires > now);
    // 试用版没有正数计划池；奖励与图像配额不跟计划的重置节奏
    const reset = usablePlan && plan != null && plan.limit > 0 && next != null && next > now &&
      (expires == null || next < expires) ? next : 0;
    const snap = UsageSnapshot.success(
      usablePlan && plan != null && plan.limit > 0 ? makeWindow(pct(plan.used, plan.limit), reset, true) : null,
      expansion != null && expansion.limit > 0 ? makeWindow(pct(expansion.used, expansion.limit), 0, true) : null,
      null
    );
    snap.primaryLabel = LT('计划');
    snap.secondaryLabel = LT('加购积分');
    if (usablePlan && plan != null && plan.limit > 0) {
      snap.providerCost = {
        remaining: Math.max(plan.limit - plan.used, 0),
        used: plan.used,
        currency: 'USD',
        displayText: `${Format.creditsNumber(Math.max(plan.limit - plan.used, 0))} / ${Format.creditsNumber(plan.limit)}`,
        limit: plan.limit,
      };
    }
    snap.identity = { accountEmail: '', accountOrganization: '', loginMethod: name ?? LT('API Key') };
    snap.details = [{ title: LT('剩余'), rows: rows }];
    return snap;
  }
}

/** Chatbox 池：used 与 limit 都在才出（safe integer 非负） */
export function chatboxPool(obj: Record<string, Json> | null, usedKey: string, limitKey: string): ChatboxPool | null {
  if (obj == null) {
    return null;
  }
  const used = chatboxCounter(obj[usedKey] ?? null);
  const limit = chatboxCounter(obj[limitKey] ?? null);
  return used != null && limit != null ? { used: used, limit: limit } : null;
}

function chatboxCounter(value: Json): number | null {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= 0 ? value : null;
}

/** Chatbox 文本：控制字符替换为空格、trim、截 100；空串 → undefined */
function chatboxText(value: string | null): string | null {
  if (value == null) {
    return null;
  }
  let out = '';
  for (let i = 0; i < value.length; i++) {
    const code = value.charCodeAt(i);
    out += code < 32 || code === 127 ? ' ' : value.charAt(i);
  }
  const trimmed = out.trim().substring(0, 100);
  return trimmed.length > 0 ? trimmed : null;
}

/** Chatbox 日期：只接受 YYYY-MM-DDTHH… 开头且年份 ≥ 1970 的 ISO 串 */
function chatboxDate(value: string | null): number | null {
  if (value == null || !/^\d{4}-\d{2}-\d{2}T/.test(value)) {
    return null;
  }
  const ms = Date.parse(value);
  if (!isFinite(ms) || new Date(ms).getUTCFullYear() < 1970) {
    return null;
  }
  return ms;
}

/** Chatbox 池行：「剩余 / 上限」；used 与 limit 都是 0 的池跳过 */
function chatboxAddPool(rows: ProviderDetailRow[], label: string, value: ChatboxPool | null): void {
  if (value == null || (value.used === 0 && value.limit === 0)) {
    return;
  }
  rows.push({
    label: label,
    value: `${Format.creditsNumber(Math.max(value.limit - value.used, 0))} / ${Format.creditsNumber(value.limit)}`,
    progress: { used: value.used, total: value.limit },
  });
}

export function createExaProvider(): UsageProvider {
  return new ExaProvider();
}

export function createAixyProvider(): UsageProvider {
  return new AixyProvider();
}

export function createChatboxProvider(): UsageProvider {
  return new ChatboxProvider();
}
