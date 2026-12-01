/**
 * 服务商第九批（对照源工程 QuickJS 插件逐行迁移，均为 API Key 直连查余额）：
 * - fal:             GET api.fal.ai/v1/account/billing?expand=credits（`Key: <KEY_ID>:<KEY_SECRET>`）
 * - Linkup:          GET api.linkup.so/v1/credits/balance（Bearer）
 * - abliteration.ai: GET api.abliteration.ai/v1/credits（Bearer；data.total_credits / total_usage 出 Credits 泳道）
 * - Tripo:           GET openapi.tripo3d.ai/v3/account/balance（Bearer；code==0 信封，balance / frozen）
 * - Soniox:          GET api.soniox.com/v1/organization/balance + usage/monthly（Bearer 组织 Key；
 *                    月度预算 > 0 时出主泳道，重置时间为下月 1 日 UTC）
 * - Atlas Cloud:     GET api.atlascloud.ai/public/v1/balance（Bearer；object=balance & scope=account 信封）
 */

import { Http } from '../net/Http';
import { asObj, Json, optNum, optStr } from '../net/Json';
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
// fal（`Key` 头认证，余额按 credits.current_balance 取）
// ---------------------------------------------------------------------------

class FalProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'fal',
    title: 'fal',
    authKind: AuthKind.API_KEY,
    accentColor: '#000000',
    authHint: LT('粘贴 fal API Key（需 billing:usage:read 权限）'),
    authUrl: 'https://fal.ai/dashboard/keys',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const key = setting.credential.trim();
    if (key.length === 0) {
      return UsageSnapshot.failure(LT('未配置 API Key'));
    }
    const resp = await Http.get('https://api.fal.ai/v1/account/billing?expand=credits', {
      'authorization': `Key ${key}`,
      'accept': 'application/json',
    });
    if (!resp.ok) {
      if (resp.code === 403) {
        return UsageSnapshot.failure(LT('fal 拒绝了该 Key：账单接口需要 billing:usage:read 权限（BILLING / READONLY / FULL 预设）'));
      }
      return UsageSnapshot.failure(resp.errorText());
    }
    const data = asObj(resp.json());
    if (data == null) {
      return UsageSnapshot.failure(LT('fal 返回了无法识别的账单响应'));
    }
    const credits = asObj(data['credits']);
    if (credits == null) {
      // 成功响应里没有 credits 不能证明余额，按源工程当「暂时不可用」处理
      return UsageSnapshot.failure(LT('fal 本次未返回积分余额，稍后刷新再试'));
    }
    // 对照插件：字符串（允许前后空白与负数）或有限数字，其余一律解析失败
    let balance = NaN;
    const raw = credits['current_balance'];
    if (typeof raw === 'string' && /^\s*-?\d+(?:\.\d+)?\s*$/.test(raw)) {
      balance = Number(raw);
    } else if (typeof raw === 'number') {
      balance = raw;
    }
    if (!isFinite(balance)) {
      const kind = raw === null ? 'null' : Array.isArray(raw) ? 'array' : typeof raw;
      return UsageSnapshot.failure(LT(`fal 返回了无法识别的积分余额 (${kind})`));
    }
    const rawCurrency = optStr(credits, 'currency') ?? '';
    const currency = /^[A-Z]{3}$/.test(rawCurrency) ? rawCurrency : 'USD';
    const identity: ProviderIdentitySnapshot = { accountEmail: '', accountOrganization: '', loginMethod: 'API key' };
    const username = (optStr(data, 'username') ?? '').trim();
    if (username.length > 0) {
      identity.accountOrganization = username;
    }
    const snap = UsageSnapshot.success(null, null, null);
    snap.providerCost = {
      remaining: balance,
      used: 0,
      currency: currency,
      displayText: Format.money(balance, currency),
    };
    snap.identity = identity;
    snap.details = [{
      title: LT('账户余额'),
      rows: [{ label: LT('积分余额'), value: Format.money(balance, currency) }],
    }];
    return snap;
  }
}

// ---------------------------------------------------------------------------
// Linkup（Bearer，单一 balance 字段）
// ---------------------------------------------------------------------------

class LinkupProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'linkup',
    title: 'Linkup',
    authKind: AuthKind.API_KEY,
    accentColor: '#1F6FEB',
    authHint: LT('粘贴 Linkup API Key'),
    authUrl: 'https://api.linkup.so',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const key = setting.credential.trim();
    if (key.length === 0) {
      return UsageSnapshot.failure(LT('未配置 API Key'));
    }
    const resp = await Http.get('https://api.linkup.so/v1/credits/balance', {
      'authorization': `Bearer ${key}`,
      'accept': 'application/json',
    });
    if (!resp.ok) {
      return UsageSnapshot.failure(resp.errorText());
    }
    const data = asObj(resp.json());
    if (data == null) {
      return UsageSnapshot.failure(LT('Linkup 返回了无法识别的积分余额'));
    }
    const raw = data['balance'];
    if (typeof raw !== 'number' || !isFinite(raw)) {
      return UsageSnapshot.failure(LT('Linkup 返回了无法识别的积分余额'));
    }
    const snap = UsageSnapshot.success(null, null, null);
    snap.providerCost = {
      remaining: raw,
      used: 0,
      currency: 'USD',
      displayText: Format.money(raw, 'USD'),
    };
    snap.identity = { accountEmail: '', accountOrganization: '', loginMethod: 'API' };
    snap.details = [{
      title: LT('账户余额'),
      rows: [{ label: LT('积分余额'), value: Format.money(raw, 'USD') }],
    }];
    return snap;
  }
}

// ---------------------------------------------------------------------------
// abliteration.ai（Bearer；data.{total_credits,total_usage} → Credits 泳道）
// ---------------------------------------------------------------------------

class AbliterationProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'abliteration',
    title: 'abliteration.ai',
    authKind: AuthKind.API_KEY,
    accentColor: '#111111',
    authHint: LT('粘贴 abliteration.ai API Key'),
    authUrl: 'https://abliteration.ai',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const key = setting.credential.trim();
    if (key.length === 0) {
      return UsageSnapshot.failure(LT('未配置 API Key'));
    }
    const resp = await Http.get('https://api.abliteration.ai/v1/credits', {
      'authorization': `Bearer ${key}`,
      'accept': 'application/json',
    });
    if (!resp.ok) {
      return UsageSnapshot.failure(resp.errorText());
    }
    const root = asObj(resp.json());
    const data = root == null ? null : asObj(root['data']);
    if (data == null) {
      return UsageSnapshot.failure(LT('abliteration.ai 返回了无法识别的响应'));
    }
    // 对照插件 money()：必须是有限且 >= 0 的数字
    const total = optNum(data, 'total_credits');
    const used = optNum(data, 'total_usage');
    if (total == null || used == null || total < 0 || used < 0) {
      return UsageSnapshot.failure(LT('abliteration.ai 返回了无法识别的响应'));
    }
    const snap = UsageSnapshot.success(abliterationWindow(total, used), null, null);
    snap.providerCost = {
      remaining: Math.max(0, total - used),
      used: used,
      currency: 'USD',
      displayText: Format.money(Math.max(0, total - used), 'USD'),
      limit: total,
    };
    const rows: ProviderDetailRow[] = [
      { label: LT('余额'), value: Format.money(Math.max(0, total - used), 'USD') },
      { label: LT('已用积分'), value: Format.money(used, 'USD') },
      { label: LT('积分总额'), value: Format.money(total, 'USD') },
    ];
    snap.details = [{ title: LT('积分'), rows: rows }];
    return snap;
  }
}

// ---------------------------------------------------------------------------
// Tripo（Bearer；{code:0,data:{balance,frozen}} 信封）
// ---------------------------------------------------------------------------

class TripoProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'tripo',
    title: 'Tripo',
    authKind: AuthKind.API_KEY,
    accentColor: '#6D28D9',
    authHint: LT('粘贴 Tripo API Key（openapi.tripo3d.ai）'),
    authUrl: 'https://www.tripo3d.ai',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const key = setting.credential.trim();
    if (key.length === 0) {
      return UsageSnapshot.failure(LT('未配置 API Key'));
    }
    const resp = await Http.get('https://openapi.tripo3d.ai/v3/account/balance', {
      'authorization': `Bearer ${key}`,
      'accept': 'application/json',
    });
    if (!resp.ok) {
      return UsageSnapshot.failure(resp.errorText());
    }
    const body = asObj(resp.json());
    if (body == null || !Number.isInteger(body['code'])) {
      return UsageSnapshot.failure(LT('Tripo 返回了无法识别的响应'));
    }
    if (body['code'] !== 0) {
      return UsageSnapshot.failure(LT('Tripo 请求失败，请稍后刷新重试'));
    }
    const data = asObj(body['data']);
    if (data == null) {
      return UsageSnapshot.failure(LT('Tripo 返回了无法识别的响应'));
    }
    // 对照插件 credits()：有限且 >= 0 的数字，最多两位小数
    const balance = optNum(data, 'balance');
    const frozen = optNum(data, 'frozen');
    if (balance == null || frozen == null || balance < 0 || frozen < 0) {
      return UsageSnapshot.failure(LT('Tripo 返回了无法识别的响应'));
    }
    const snap = UsageSnapshot.success(null, null, null);
    snap.providerCost = {
      remaining: balance,
      used: 0,
      currency: 'USD',
      displayText: Format.creditsNumber(balance),
    };
    snap.details = [{
      title: LT('积分'),
      rows: [
        // 接口的 balance 已经是可用积分；frozen 是单独的预留
        { label: LT('余额'), value: Format.creditsNumber(balance) },
        { label: LT('预留'), value: Format.creditsNumber(frozen) },
      ],
    }];
    return snap;
  }
}

// ---------------------------------------------------------------------------
// Soniox（Bearer 组织 Key；balance + usage/monthly，月度预算出主泳道）
// ---------------------------------------------------------------------------

class SonioxProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'soniox',
    title: 'Soniox',
    authKind: AuthKind.API_KEY,
    accentColor: '#0EA5E9',
    authHint: LT('粘贴 Soniox 组织 API Key（需 Balance and spend / Usage and limits 权限；项目 Key 不支持）'),
    authUrl: 'https://soniox.com',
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
    const resp = await Http.get('https://api.soniox.com/v1/organization/balance', headers);
    if (!resp.ok) {
      if (resp.code === 403) {
        return UsageSnapshot.failure(LT('Soniox 需要带 Balance and spend 与 Usage and limits 权限的组织 API Key；项目 Key 不支持'));
      }
      return UsageSnapshot.failure(resp.errorText());
    }
    const billing = asObj(resp.json());
    if (billing == null) {
      return UsageSnapshot.failure(LT('Soniox 返回了无效的账单数据：应为对象'));
    }
    // 对照插件 money()：字符串形式的数字（允许负数的字段用 signed=true）
    const available = sonioxMoney(optStr(billing, 'available_balance_usd'), true);
    if (available == null) {
      return UsageSnapshot.failure(LT('Soniox 返回了无效的账单数据：available_balance_usd'));
    }
    const rawInvoice = billing['invoice_billing_enabled'];
    if (typeof rawInvoice !== 'boolean') {
      return UsageSnapshot.failure(LT('Soniox 返回了无效的账单数据：invoice_billing_enabled'));
    }
    const respMonthly = await Http.get('https://api.soniox.com/v1/organization/usage/monthly', headers);
    if (!respMonthly.ok) {
      return UsageSnapshot.failure(respMonthly.errorText());
    }
    const monthly = asObj(respMonthly.json());
    if (monthly == null) {
      return UsageSnapshot.failure(LT('Soniox 返回了无效的账单数据：应为对象'));
    }
    const used = sonioxMoney(optStr(monthly, 'usage_usd'), false);
    const budget = sonioxMoney(optStr(monthly, 'monthly_budget_usd'), false);
    if (used == null) {
      return UsageSnapshot.failure(LT('Soniox 返回了无效的账单数据：usage_usd'));
    }
    if (budget == null) {
      return UsageSnapshot.failure(LT('Soniox 返回了无效的账单数据：monthly_budget_usd'));
    }
    const month = optStr(monthly, 'month') ?? '';
    const resetsAt = sonioxMonthlyResetMs(month);
    if (resetsAt === 0) {
      return UsageSnapshot.failure(LT('Soniox 返回了无效的账单数据：month'));
    }
    const snap = UsageSnapshot.success(
      budget > 0 ? makeWindow(pct(used, budget), resetsAt, true) : null,
      null,
      null
    );
    snap.providerCost = {
      remaining: rawInvoice ? 0 : available,
      used: used,
      currency: 'USD',
      displayText: rawInvoice ? Format.money(used, 'USD') : Format.money(available, 'USD'),
      period: LT('本月'),
      limit: budget,
    };
    if (rawInvoice) {
      // 发票计费没有「余额」概念，剩余额度显示为「—」
      snap.providerCost.balanceText = '—';
      snap.providerCost.displayText = Format.money(used, 'USD');
    }
    const rows: ProviderDetailRow[] = [
      { label: rawInvoice ? LT('发票计费') : LT('预付费'), value: 'USD' },
    ];
    if (budget === 0) {
      rows.push({ label: LT('月度预算'), value: Format.money(0, 'USD') });
    }
    snap.details = [{ title: LT('账单'), rows: rows }];
    return snap;
  }
}

/** Soniox 金额字段：纯数字字符串（可负时 signed=true）；非合规返回 null（对照插件 money()） */
export function sonioxMoney(value: string | null, signed: boolean): number | null {
  if (value == null || !/^-?\d+(?:\.\d+)?$/.test(value.trim())) {
    return null;
  }
  const n = Number(value.trim());
  if (!isFinite(n) || (!signed && n < 0)) {
    return null;
  }
  return n;
}

/** Soniox 月度重置时间：该月 1 日 UTC 的下一个月同日（对照插件 setUTCMonth(+1)）；月份格式非法返回 0 */
export function sonioxMonthlyResetMs(month: string): number {
  if (!/^\d{4}-(0[1-9]|1[0-2])$/.test(month)) {
    return 0;
  }
  return Date.UTC(Number(month.slice(0, 4)), Number(month.slice(5, 7)), 1, 0, 0, 0, 0);
}

/** abliteration.ai Credits 泳道：总额 > 0 才出窗口（对照插件 primary 三元），百分比走 pct 截断 */
export function abliterationWindow(total: number, used: number): RateWindow | null {
  if (!isFinite(total) || !isFinite(used) || total < 0 || used < 0 || total <= 0) {
    return null;
  }
  return makeWindow(pct(used, total), 0, true);
}

// ---------------------------------------------------------------------------
// Atlas Cloud（Bearer；{object:"balance",scope:"account",available:{currency:"usd",value:"..."}}）
// ---------------------------------------------------------------------------

class AtlasCloudProvider implements UsageProvider {
  descriptor: ProviderDescriptor = {
    id: 'atlascloud',
    title: 'Atlas Cloud',
    authKind: AuthKind.API_KEY,
    accentColor: '#2563EB',
    authHint: LT('粘贴 Atlas Cloud API Key'),
    authUrl: 'https://atlascloud.ai',
  };

  async fetch(setting: ProviderSetting): Promise<UsageSnapshot> {
    const key = setting.credential.trim();
    if (key.length === 0) {
      return UsageSnapshot.failure(LT('未配置 API Key'));
    }
    const resp = await Http.get('https://api.atlascloud.ai/public/v1/balance', {
      'authorization': `Bearer ${key}`,
      'accept': 'application/json',
    });
    if (!resp.ok) {
      return UsageSnapshot.failure(resp.errorText());
    }
    const data = asObj(resp.json());
    const available = data == null ? null : asObj(data['available']);
    if (data == null || available == null) {
      return UsageSnapshot.failure(LT('Atlas Cloud 返回了无法识别的美元余额'));
    }
    const value = optStr(available, 'value') ?? '';
    if (optStr(data, 'object') !== 'balance' || optStr(data, 'scope') !== 'account' ||
      (optStr(available, 'currency') ?? '').toLowerCase() !== 'usd' || !/^-?\d+(?:\.\d+)?$/.test(value)) {
      return UsageSnapshot.failure(LT('Atlas Cloud 返回了无法识别的美元余额'));
    }
    const balance = Number(value);
    if (!isFinite(balance)) {
      return UsageSnapshot.failure(LT('Atlas Cloud 返回了无法识别的美元余额'));
    }
    const snap = UsageSnapshot.success(null, null, null);
    snap.providerCost = {
      remaining: balance,
      used: 0,
      currency: 'USD',
      displayText: Format.money(balance, 'USD'),
    };
    snap.identity = { accountEmail: '', accountOrganization: '', loginMethod: 'API' };
    snap.details = [{
      title: LT('账户余额'),
      rows: [{ label: LT('可用余额'), value: Format.money(balance, 'USD') }],
    }];
    return snap;
  }
}

export function createFalProvider(): UsageProvider {
  return new FalProvider();
}

export function createLinkupProvider(): UsageProvider {
  return new LinkupProvider();
}

export function createAbliterationProvider(): UsageProvider {
  return new AbliterationProvider();
}

export function createTripoProvider(): UsageProvider {
  return new TripoProvider();
}

export function createSonioxProvider(): UsageProvider {
  return new SonioxProvider();
}

export function createAtlasCloudProvider(): UsageProvider {
  return new AtlasCloudProvider();
}
