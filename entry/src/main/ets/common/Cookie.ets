/**
 * CodexBar Mobile — Cookie 输入规整
 *
 * 用户在设置里往往整段粘贴 `Cookie: …` 头、DevTools 的 cURL 抓包，或只粘贴裸令牌。
 * 直接把这坨文本塞进请求头会让服务端解析出错误的 Cookie 名，因此这里统一抽出
 * `name=value; name2=value2` 串（对照 macOS CookieHeaderNormalizer）。
 */

/** 对照 macOS CookieHeaderNormalizer.headerPatterns */
const COOKIE_HEADER_PATTERNS: RegExp[] = [
  /-h\s*'cookie:\s*([^']+)'/i,
  /-h\s*"cookie:\s*([^"]+)"/i,
  /\bcookie:\s*'([^']+)'/i,
  /\bcookie:\s*"([^"]+)"/i,
  /\bcookie:\s*([^\r\n]+)/i,
  /(?:^|\s)(?:--cookie|-b)\s*'([^']+)'/i,
  /(?:^|\s)(?:--cookie|-b)\s*"([^"]+)"/i,
  /(?:^|\s)-b([^\s=]+=[^\s]+)/i,
  /(?:^|\s)(?:--cookie|-b)\s+([^\s]+)/i,
];

/** 去首尾成对引号 */
function stripCookieQuotes(text: string): string {
  if (text.length < 2) {
    return text;
  }
  const head = text.charAt(0);
  const tail = text.charAt(text.length - 1);
  if ((head === '\'' && tail === '\'') || (head === '"' && tail === '"')) {
    return text.substring(1, text.length - 1);
  }
  return text;
}

/** 从 cURL / `Cookie:` 头 / 裸串里抽出 Cookie 串 */
export function normalizeCookieHeader(raw: string): string {
  let value = raw == null ? '' : raw.trim();
  if (value.length === 0) {
    return '';
  }
  for (let i = 0; i < COOKIE_HEADER_PATTERNS.length; i++) {
    const m = COOKIE_HEADER_PATTERNS[i].exec(value);
    if (m != null && m.length > 1 && m[1] != null) {
      const captured = m[1].trim();
      if (captured.length > 0) {
        value = captured;
        break;
      }
    }
  }
  if (value.toLowerCase().startsWith('cookie:')) {
    value = value.substring('cookie:'.length).trim();
  }
  return stripCookieQuotes(value).trim();
}

/** 一条 Cookie（名称 / 值） */
export interface CookiePair {
  name: string;
  value: string;
}

/**
 * 拆分 Cookie 串为键值对。空名 / 空值的项丢弃；
 * 值里允许出现 `=`（只按第一个等号切分）。
 */
export function parseCookiePairs(raw: string): CookiePair[] {
  const text = normalizeCookieHeader(raw);
  const out: CookiePair[] = [];
  if (text.length === 0) {
    return out;
  }
  const parts = text.split(';');
  for (let i = 0; i < parts.length; i++) {
    const part = parts[i].trim();
    const eq = part.indexOf('=');
    if (eq <= 0) {
      continue;
    }
    const name = part.substring(0, eq).trim();
    const value = part.substring(eq + 1).trim();
    if (name.length === 0 || value.length === 0) {
      continue;
    }
    out.push({ name: name, value: value });
  }
  return out;
}
