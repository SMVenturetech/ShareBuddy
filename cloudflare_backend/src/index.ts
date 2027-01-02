import {
  generateOtpCode,
  hashPassword,
  hashResetOtp,
  signJwt,
  verifyJwt,
  verifyPassword,
  verifyResetOtp,
} from './auth';
import { computeMemberBalances, simplifyDebts, simplifyDebtsByFamily } from './balances';
import {
  Env,
  ExpenseItemRow,
  ExpensePayerRow,
  ExpenseRow,
  ExpenseSplitRow,
  GroupRow,
  PasswordResetRow,
  PaymentReminderRow,
  PublicUser,
  RecurringBillRow,
  SettlementRow,
  SignupVerificationRow,
  UserRow,
} from './types';

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization',
};

function json(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json',
      ...CORS_HEADERS,
    },
  });
}

function errorJson(message: string, status = 400): Response {
  return json({ error: message }, status);
}

async function readBody<T>(request: Request): Promise<T | null> {
  try {
    return (await request.json()) as T;
  } catch {
    return null;
  }
}

function generateInviteCode(): string {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  const bytes = crypto.getRandomValues(new Uint8Array(6));
  return Array.from(bytes, (b) => chars[b % chars.length]).join('');
}

function escapeHtml(input: string): string {
  return input
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function normalizeUpiId(raw?: string | null): { value: string | null; valid: boolean } {
  const trimmed = (raw ?? '').trim().toLowerCase();
  if (!trimmed) return { value: null, valid: true };
  const valid = /^[a-z0-9._-]{2,}@[a-z0-9.-]{2,}$/.test(trimmed);
  return { value: trimmed, valid };
}

function normalizeWhatsappPhone(raw?: string | null): { value: string | null; valid: boolean } {
  const trimmed = (raw ?? '').trim();
  if (!trimmed) return { value: null, valid: true };
  const cleaned = trimmed.replace(/[\s\-()]/g, '');
  const valid = /^\+?\d{10,15}$/.test(cleaned);
  return { value: cleaned, valid };
}

function fmtDateYmd(y: number, m: number, d: number): string {
  return `${String(y).padStart(4, '0')}-${String(m).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
}

function daysInUtcMonth(y: number, m: number): number {
  return new Date(Date.UTC(y, m, 0)).getUTCDate();
}

function isoWeekdayUtc(y: number, m: number, d: number): number {
  const w = new Date(Date.UTC(y, m - 1, d)).getUTCDay();
  return w === 0 ? 7 : w; // 1=Mon .. 7=Sun
}

function nthWeekdayOfMonthUtc(y: number, m: number, ordinal: number, weekday: number): string {
  const firstWd = isoWeekdayUtc(y, m, 1);
  const offset = (weekday - firstWd + 7) % 7;
  const maxDay = daysInUtcMonth(y, m);
  let day = 1 + offset + (Math.max(1, Math.min(4, ordinal)) - 1) * 7;
  while (day > maxDay) day -= 7;
  return fmtDateYmd(y, m, day);
}

function computeNextDueDate(
  fromDateStr: string,
  frequency: 'weekly' | 'monthly',
  scheduleRule: string,
  forceNextCycle = false
): string {
  const clean = /^\d{4}-\d{2}-\d{2}$/.test(fromDateStr)
    ? fromDateStr
    : new Date().toISOString().slice(0, 10);
  const [y0, m0, d0] = clean.split('-').map((n) => parseInt(n, 10));

  if (frequency === 'weekly') {
    const targetWd = Math.max(1, Math.min(7, parseInt(scheduleRule.split(':')[1] || '1', 10) || 1));
    const base = new Date(Date.UTC(y0, m0 - 1, d0));
    if (forceNextCycle) base.setUTCDate(base.getUTCDate() + 7);
    for (let step = 1; step <= 14; step++) {
      const candidate = new Date(base.getTime());
      if (!forceNextCycle || step > 1) {
        candidate.setUTCDate(base.getUTCDate() + (forceNextCycle ? step - 1 : step));
      }
      const w = candidate.getUTCDay() === 0 ? 7 : candidate.getUTCDay();
      if (w === targetWd) {
        return candidate.toISOString().slice(0, 10);
      }
    }
    base.setUTCDate(base.getUTCDate() + 7);
    return base.toISOString().slice(0, 10);
  }

  // Monthly rule: monthly_day:5 or monthly_weekday:1:1
  const parts = scheduleRule.split(':');
  const candidateForMonth = (y: number, m: number): string => {
    if (parts[0] === 'monthly_weekday') {
      const ord = parseInt(parts[1] || '1', 10) || 1;
      const wd = parseInt(parts[2] || '1', 10) || 1;
      return nthWeekdayOfMonthUtc(y, m, ord, wd);
    }
    const dayNum = Math.max(1, Math.min(28, parseInt(parts[1] || String(d0), 10) || 1));
    return fmtDateYmd(y, m, Math.min(dayNum, daysInUtcMonth(y, m)));
  };

  let nextM = forceNextCycle ? m0 + 1 : m0;
  let nextY = y0;
  if (nextM > 12) {
    nextM = 1;
    nextY += 1;
  }
  let cand = candidateForMonth(nextY, nextM);
  if (cand <= clean) {
    nextM += 1;
    if (nextM > 12) {
      nextM = 1;
      nextY += 1;
    }
    cand = candidateForMonth(nextY, nextM);
  }
  return cand;
}

const WEEKDAY_NAMES = ['', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const ORDINAL_NAMES = ['', '1st', '2nd', '3rd', '4th'];

function describeScheduleRule(frequency: string, rule: string): string {
  const parts = (rule || '').split(':');
  if (frequency === 'weekly') {
    const wd = parseInt(parts[1] || '1', 10) || 1;
    return `Every ${WEEKDAY_NAMES[wd] || 'week'}`;
  }
  if (parts[0] === 'monthly_weekday') {
    const ord = parseInt(parts[1] || '1', 10) || 1;
    const wd = parseInt(parts[2] || '1', 10) || 1;
    return `Every ${ORDINAL_NAMES[ord] || '1st'} ${WEEKDAY_NAMES[wd] || 'Monday'} of month`;
  }
  const day = parseInt(parts[1] || '1', 10) || 1;
  return `Every ${day} of the month`;
}

function formatCurrencyText(amountCents: number, currency: string): string {
  const sym = currency === 'INR' ? '₹' : `${currency} `;
  return `${sym}${(amountCents / 100).toFixed(2)}`;
}

async function sendResendEmail(
  env: Env,
  params: { to: string[]; subject: string; text: string; html: string }
): Promise<{ ok: boolean; error?: string }> {
  if (!env.RESEND_API_KEY) {
    return {
      ok: false,
      error:
        'Email service is not configured on the server yet. Add RESEND_API_KEY in GitHub Secrets and re-run Deploy Cloudflare Backend.',
    };
  }
  const from = env.RESEND_FROM?.trim() || 'XpenseSplit <onboarding@resend.dev>';
  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${env.RESEND_API_KEY}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ from, ...params }),
  });
  if (!res.ok) {
    const detail = await res.text().catch(() => '');
    return {
      ok: false,
      error: `Failed to send email (${res.status}). ${detail}`.trim(),
    };
  }
  return { ok: true };
}

async function sendOtpEmail(
  env: Env,
  params: {
    toEmail: string;
    userName: string;
    otp: string;
    subject: string;
    introText: string;
    ignoreNote: string;
  }
): Promise<{ ok: boolean; error?: string }> {
  return sendResendEmail(env, {
    to: [params.toEmail],
    subject: params.subject,
    text: `Hi ${params.userName},\n\n${params.introText} ${params.otp}\n\nThis code expires in 15 minutes. ${params.ignoreNote}`,
    html: `<p>Hi ${escapeHtml(params.userName)},</p><p>${escapeHtml(params.introText)}</p><p style="font-size:24px;font-weight:700;letter-spacing:4px;">${params.otp}</p><p>This code expires in 15 minutes. ${escapeHtml(params.ignoreNote)}</p>`,
  });
}

async function authenticate(request: Request, env: Env): Promise<PublicUser | null> {
  const authHeader = request.headers.get('Authorization') ?? '';
  if (!authHeader.startsWith('Bearer ')) return null;
  const token = authHeader.slice(7).trim();
  if (!token) return null;

  const payload = await verifyJwt(token, env.JWT_SECRET);
  if (!payload) return null;

  const user = await env.DB.prepare(
    "SELECT id, name, email, avatar_data AS avatarData, upi_id AS upiId, whatsapp_phone AS whatsappPhone FROM users WHERE id = ? AND password_hash != 'DELETED'"
  )
    .bind(payload.sub)
    .first<PublicUser>();
  return user ?? null;
}

async function isGroupMember(db: D1Database, groupId: string, userId: string): Promise<boolean> {
  const row = await db
    .prepare('SELECT 1 AS ok FROM group_members WHERE group_id = ? AND user_id = ?')
    .bind(groupId, userId)
    .first<{ ok: number }>();
  return Boolean(row);
}

async function getGroupAccess(
  db: D1Database,
  groupId: string,
  userId: string
): Promise<{ group: GroupRow; isMember: boolean } | null> {
  const group = await db.prepare('SELECT * FROM groups WHERE id = ?').bind(groupId).first<GroupRow>();
  if (!group) return null;
  const isMember = await isGroupMember(db, groupId, userId);
  return { group, isMember };
}

function computeItemizedSplits(
  items: Array<{ name: string; amountCents: number; sharedBy: string[] }>,
  adjustmentCents: number
): Array<{ userId: string; shareCents: number }> {
  const subtotalByUser = new Map<string, number>();
  let itemsSubtotal = 0;

  for (const item of items) {
    const uniqueUsers = Array.from(new Set(item.sharedBy));
    if (uniqueUsers.length === 0) continue;
    itemsSubtotal += item.amountCents;
    const base = Math.floor(item.amountCents / uniqueUsers.length);
    let rem = item.amountCents % uniqueUsers.length;
    for (const uid of uniqueUsers) {
      const share = base + (rem > 0 ? 1 : 0);
      if (rem > 0) rem--;
      subtotalByUser.set(uid, (subtotalByUser.get(uid) ?? 0) + share);
    }
  }

  const finalByUser = new Map(subtotalByUser);
  if (adjustmentCents !== 0 && itemsSubtotal > 0) {
    const entries = Array.from(subtotalByUser.entries())
      .filter(([, sub]) => sub > 0)
      .map(([userId, sub]) => {
        const exact = (adjustmentCents * sub) / itemsSubtotal;
        const baseAdj = Math.trunc(exact);
        return {
          userId,
          sub,
          adj: baseAdj,
          frac: Math.abs(exact - baseAdj),
        };
      });

    let remaining = adjustmentCents - entries.reduce((acc, e) => acc + e.adj, 0);
    const byFrac = [...entries].sort((a, b) => b.frac - a.frac);
    const step = remaining > 0 ? 1 : -1;
    let idx = 0;
    let guard = 0;
    while (remaining !== 0 && byFrac.length > 0 && guard < byFrac.length * 4) {
      const target = byFrac[idx % byFrac.length];
      if (step > 0 || target.sub + target.adj > 0) {
        target.adj += step;
        remaining -= step;
      }
      idx++;
      guard++;
    }

    for (const e of entries) {
      finalByUser.set(e.userId, Math.max(0, e.sub + e.adj));
    }
  }

  return Array.from(finalByUser.entries())
    .filter(([, shareCents]) => shareCents > 0)
    .map(([userId, shareCents]) => ({ userId, shareCents }));
}

async function parseAndValidateExpense(
  request: Request,
  db: D1Database,
  groupId: string
): Promise<
  | { error: string }
  | {
      description: string;
      amountCents: number;
      paidBy: string;
      payers: Array<{ userId: string; paidCents: number }>;
      splitType: 'equal' | 'exact' | 'percentage' | 'items';
      storageSplitType: 'equal' | 'exact' | 'percentage';
      splitMode: 'items' | null;
      adjustmentCents: number;
      items: Array<{ name: string; amountCents: number; sharedBy: string[] }>;
      category: string;
      expenseDate: string;
      splits: Array<{ userId: string; shareCents: number }>;
      recurring?: { frequency: 'weekly' | 'monthly'; scheduleRule: string } | null;
      recurringBillId?: string | null;
      clientMutationId?: string | null;
    }
> {
  const body = await readBody<{
    description?: string;
    amountCents?: number;
    paidBy?: string;
    payers?: Array<{ userId: string; paidCents: number }>;
    splitType?: 'equal' | 'exact' | 'percentage' | 'items';
    adjustmentCents?: number;
    items?: Array<{ name?: string; amountCents?: number; sharedBy?: string[] }>;
    category?: string;
    expenseDate?: string;
    splits?: Array<{ userId: string; shareCents: number }>;
    recurring?: { frequency?: string; scheduleRule?: string } | null;
    recurringBillId?: string | null;
    clientMutationId?: string | null;
  }>(request);

  const description = body?.description?.trim() ?? '';
  let amountCents = Math.round(body?.amountCents ?? 0);
  let paidBy = body?.paidBy ?? '';
  const splitType = body?.splitType ?? 'equal';
  const category = body?.category?.trim() || 'Other';
  const expenseDate = body?.expenseDate?.trim() || new Date().toISOString().slice(0, 10);
  const rawSplits = body?.splits ?? [];
  const rawPayers = body?.payers ?? [];
  const rawItems = body?.items ?? [];
  const adjustmentCents = Math.round(body?.adjustmentCents ?? 0);

  if (!description) return { error: 'Description is required.' };
  if (!['equal', 'exact', 'percentage', 'items'].includes(splitType)) {
    return { error: 'Invalid split type.' };
  }

  const memberRows = await db
    .prepare('SELECT user_id FROM group_members WHERE group_id = ?')
    .bind(groupId)
    .all<{ user_id: string }>();
  const memberSet = new Set(memberRows.results.map((r) => r.user_id));

  let items: Array<{ name: string; amountCents: number; sharedBy: string[] }> = [];
  let splits: Array<{ userId: string; shareCents: number }> = [];

  if (splitType === 'items') {
    if (!Array.isArray(rawItems) || rawItems.length === 0) {
      return { error: 'Add at least one item for an itemized split.' };
    }
    let itemsSubtotal = 0;
    for (const rawItem of rawItems) {
      const itemName = (rawItem?.name ?? '').trim();
      const itemCents = Math.round(rawItem?.amountCents ?? 0);
      const sharedBy = Array.from(new Set((rawItem?.sharedBy ?? []).filter(Boolean)));
      if (!itemName) {
        return { error: 'Every item needs a name.' };
      }
      if (!Number.isInteger(itemCents) || itemCents <= 0) {
        return { error: `Item "${itemName}" must have an amount greater than zero.` };
      }
      if (sharedBy.length === 0) {
        return { error: `Select at least one person for "${itemName}".` };
      }
      for (const uid of sharedBy) {
        if (!memberSet.has(uid)) {
          return { error: 'All item participants must be members of the group.' };
        }
      }
      itemsSubtotal += itemCents;
      items.push({ name: itemName, amountCents: itemCents, sharedBy });
    }
    const expectedTotal = itemsSubtotal + adjustmentCents;
    if (expectedTotal <= 0) {
      return { error: 'Items total plus tax/discount must be greater than zero.' };
    }
    if (amountCents <= 0) {
      amountCents = expectedTotal;
    } else if (amountCents !== expectedTotal) {
      return {
        error: `Items + tax/discount (${expectedTotal}) must equal total amount (${amountCents}).`,
      };
    }
    splits = computeItemizedSplits(items, adjustmentCents);
  } else {
    if (amountCents <= 0) return { error: 'Amount must be greater than zero.' };
    if (rawSplits.length === 0) {
      return { error: 'At least one split participant is required.' };
    }
    let splitSum = 0;
    for (const s of rawSplits) {
      if (!memberSet.has(s.userId)) {
        return { error: 'All split participants must be members of the group.' };
      }
      if (!Number.isInteger(s.shareCents) || s.shareCents < 0) {
        return { error: 'Split shares must be non-negative integer cents.' };
      }
      splitSum += s.shareCents;
      splits.push({ userId: s.userId, shareCents: s.shareCents });
    }
    if (splitSum !== amountCents) {
      return { error: `Split shares (${splitSum}) must equal total amount (${amountCents}).` };
    }
  }

  let payers: Array<{ userId: string; paidCents: number }> = [];
  if (Array.isArray(rawPayers) && rawPayers.length > 0) {
    const payerAgg = new Map<string, number>();
    let paidSum = 0;
    for (const p of rawPayers) {
      const uid = (p?.userId ?? '').trim();
      const paidCents = Math.round(p?.paidCents ?? 0);
      if (!uid || !memberSet.has(uid)) {
        return { error: 'All payers must be members of the group.' };
      }
      if (!Number.isInteger(paidCents) || paidCents < 0) {
        return { error: 'Payer amounts must be non-negative integer cents.' };
      }
      if (paidCents > 0) {
        payerAgg.set(uid, (payerAgg.get(uid) ?? 0) + paidCents);
        paidSum += paidCents;
      }
    }
    if (payerAgg.size === 0 || paidSum !== amountCents) {
      return { error: `Payer amounts (${paidSum}) must equal total amount (${amountCents}).` };
    }
    payers = Array.from(payerAgg.entries()).map(([userId, paidCents]) => ({
      userId,
      paidCents,
    }));
    const sorted = [...payers].sort((a, b) => b.paidCents - a.paidCents);
    paidBy = sorted[0].userId;
  } else {
    if (!memberSet.has(paidBy)) {
      return { error: 'Payer must be a member of the group.' };
    }
    payers = [{ userId: paidBy, paidCents: amountCents }];
  }

  let recurring: { frequency: 'weekly' | 'monthly'; scheduleRule: string } | null = null;
  if (body?.recurring && body.recurring.frequency) {
    const freq = body.recurring.frequency;
    if (freq !== 'weekly' && freq !== 'monthly') {
      return { error: 'Recurring frequency must be weekly or monthly.' };
    }
    const rule = (body.recurring.scheduleRule ?? '').trim();
    if (!rule) {
      return { error: 'Schedule rule is required for recurring bills.' };
    }
    recurring = { frequency: freq, scheduleRule: rule };
  }

  const storageSplitType: 'equal' | 'exact' | 'percentage' =
    splitType === 'items' ? 'exact' : splitType;
  const splitMode: 'items' | null = splitType === 'items' ? 'items' : null;

  return {
    description,
    amountCents,
    paidBy,
    payers,
    splitType,
    storageSplitType,
    splitMode,
    adjustmentCents,
    items,
    category,
    expenseDate,
    splits,
    recurring,
    recurringBillId: body?.recurringBillId?.trim() || null,
    clientMutationId: body?.clientMutationId?.trim() || null,
  };
}

async function loadGroupDetails(db: D1Database, groupId: string) {
  const group = await db
    .prepare('SELECT * FROM groups WHERE id = ?')
    .bind(groupId)
    .first<GroupRow>();
  if (!group) return null;

  const membersRes = await db
    .prepare(
      `SELECT u.id,
              u.name,
              u.email,
              u.avatar_data AS avatarData,
              u.upi_id AS upiId,
              u.whatsapp_phone AS whatsappPhone,
              COALESCE(u.is_guest, 0) AS isGuest,
              gm.family_group AS familyGroup
       FROM group_members gm
       JOIN users u ON u.id = gm.user_id
       WHERE gm.group_id = ?
       ORDER BY u.name ASC`
    )
    .bind(groupId)
    .all<PublicUser & { isGuest?: number | boolean }>();
  const members: PublicUser[] = membersRes.results.map((m) => ({
    ...m,
    isGuest: Boolean(m.isGuest),
    familyGroup: m.familyGroup ?? null,
  }));

  const recurringRes = await db
    .prepare(
      `SELECT * FROM recurring_bills
       WHERE group_id = ? AND active = 1
       ORDER BY next_due_date ASC, created_at DESC`
    )
    .bind(groupId)
    .all<RecurringBillRow>();
  const recurringRows = recurringRes.results;

  const expensesRes = await db
    .prepare(
      `SELECT * FROM expenses
       WHERE group_id = ?
       ORDER BY expense_date DESC, created_at DESC`
    )
    .bind(groupId)
    .all<ExpenseRow>();
  const expenses = expensesRes.results;

  let splits: ExpenseSplitRow[] = [];
  let expensePayers: ExpensePayerRow[] = [];
  let expenseItems: ExpenseItemRow[] = [];
  if (expenses.length > 0) {
    const placeholders = expenses.map(() => '?').join(', ');
    const expenseIds = expenses.map((e) => e.id);
    const [splitsRes, payersRes, itemsRes] = await Promise.all([
      db
        .prepare(`SELECT * FROM expense_splits WHERE expense_id IN (${placeholders})`)
        .bind(...expenseIds)
        .all<ExpenseSplitRow>(),
      db
        .prepare(`SELECT * FROM expense_payers WHERE expense_id IN (${placeholders})`)
        .bind(...expenseIds)
        .all<ExpensePayerRow>(),
      db
        .prepare(
          `SELECT * FROM expense_items WHERE expense_id IN (${placeholders}) ORDER BY sort_order ASC`
        )
        .bind(...expenseIds)
        .all<ExpenseItemRow>(),
    ]);
    splits = splitsRes.results;
    expensePayers = payersRes.results;
    expenseItems = itemsRes.results;
  }

  const settlementsRes = await db
    .prepare(
      `SELECT * FROM settlements
       WHERE group_id = ?
       ORDER BY created_at DESC`
    )
    .bind(groupId)
    .all<SettlementRow>();
  const settlements = settlementsRes.results;

  const balances = computeMemberBalances(members, expenses, splits, settlements, expensePayers);
  const isFamilyTrip = group.group_type !== 'circle' && group.trip_mode === 'family';
  const simplifiedDebts = isFamilyTrip
    ? simplifyDebtsByFamily(balances, members, group.created_by)
    : simplifyDebts(balances);

  const memberNameById = new Map(members.map((m) => [m.id, m.name]));
  const splitsByExpense = new Map<string, ExpenseSplitRow[]>();
  for (const s of splits) {
    const list = splitsByExpense.get(s.expense_id) ?? [];
    list.push(s);
    splitsByExpense.set(s.expense_id, list);
  }
  const payersByExpense = new Map<string, ExpensePayerRow[]>();
  for (const p of expensePayers) {
    const list = payersByExpense.get(p.expense_id) ?? [];
    list.push(p);
    payersByExpense.set(p.expense_id, list);
  }
  const itemsByExpense = new Map<string, ExpenseItemRow[]>();
  for (const it of expenseItems) {
    const list = itemsByExpense.get(it.expense_id) ?? [];
    list.push(it);
    itemsByExpense.set(it.expense_id, list);
  }

  const enrichedExpenses = expenses.map((e) => {
    const rawPayers = payersByExpense.get(e.id) ?? [];
    const payers =
      rawPayers.length > 0
        ? rawPayers.map((p) => ({
            userId: p.user_id,
            userName: memberNameById.get(p.user_id) ?? 'Unknown',
            paidCents: p.paid_cents,
          }))
        : [
            {
              userId: e.paid_by,
              userName: memberNameById.get(e.paid_by) ?? 'Unknown',
              paidCents: e.amount_cents,
            },
          ];
    const primaryName = payers[0]?.userName ?? (memberNameById.get(e.paid_by) ?? 'Unknown');
    const paidByName =
      payers.length > 1 ? `${primaryName} + ${payers.length - 1}` : primaryName;
    const rawItems = itemsByExpense.get(e.id) ?? [];
    const items = rawItems.map((it) => {
      let sharedBy: string[] = [];
      try {
        const parsed = JSON.parse(it.shared_by_json);
        if (Array.isArray(parsed)) {
          sharedBy = parsed.filter((x): x is string => typeof x === 'string');
        }
      } catch {
        sharedBy = [];
      }
      return {
        name: it.name,
        amountCents: it.amount_cents,
        sharedBy,
      };
    });

    return {
      id: e.id,
      groupId: e.group_id,
      description: e.description,
      amountCents: e.amount_cents,
      paidBy: e.paid_by,
      paidByName,
      payers,
      splitType: e.split_mode === 'items' ? 'items' : e.split_type,
      adjustmentCents: e.adjustment_cents ?? 0,
      items,
      category: e.category,
      expenseDate: e.expense_date,
      createdAt: e.created_at,
      splits: (splitsByExpense.get(e.id) ?? []).map((s) => ({
        userId: s.user_id,
        userName: memberNameById.get(s.user_id) ?? 'Unknown',
        shareCents: s.share_cents,
      })),
    };
  });

  const enrichedSettlements = settlements.map((s) => ({
    id: s.id,
    groupId: s.group_id,
    fromUserId: s.from_user_id,
    fromUserName: memberNameById.get(s.from_user_id) ?? 'Unknown',
    toUserId: s.to_user_id,
    toUserName: memberNameById.get(s.to_user_id) ?? 'Unknown',
    amountCents: s.amount_cents,
    method: s.method || 'manual',
    receiptRef: s.receipt_ref ?? null,
    note: s.note,
    createdBy: s.created_by,
    createdAt: s.created_at,
  }));

  const todayYmd = new Date().toISOString().slice(0, 10);
  const memberById = new Map(members.map((m) => [m.id, m]));
  const recurringBills = recurringRows.map((r) => {
    let parsedSplits: Array<{ userId: string; shareCents: number }> = [];
    try {
      parsedSplits = JSON.parse(r.splits_json) as Array<{ userId: string; shareCents: number }>;
    } catch {
      parsedSplits = [];
    }
    const payer = memberById.get(r.paid_by);
    return {
      id: r.id,
      groupId: r.group_id,
      groupName: group.name,
      groupType: group.group_type || 'trip',
      currency: group.currency,
      description: r.description,
      amountCents: r.amount_cents,
      paidBy: r.paid_by,
      paidByName: payer?.name ?? 'Member',
      payerUpiId: payer?.upiId ?? null,
      splitType: r.split_type,
      category: r.category,
      frequency: r.frequency,
      scheduleRule: r.schedule_rule,
      scheduleLabel: describeScheduleRule(r.frequency, r.schedule_rule),
      nextDueDate: r.next_due_date,
      isDue: r.next_due_date <= todayYmd,
      splits: parsedSplits.map((sp) => ({
        userId: sp.userId,
        userName: memberNameById.get(sp.userId) ?? 'Unknown',
        shareCents: sp.shareCents,
      })),
    };
  });

  return {
    group: {
      id: group.id,
      name: group.name,
      currency: group.currency,
      inviteCode: group.invite_code,
      createdBy: group.created_by,
      createdByName: memberNameById.get(group.created_by) ?? 'Creator',
      groupType: group.group_type || 'trip',
      tripMode: group.trip_mode === 'family' ? 'family' : 'individual',
      status: group.status || 'active',
      completedAt: group.completed_at ?? null,
      completedBy: group.completed_by ?? null,
      completedByName: group.completed_by ? memberNameById.get(group.completed_by) ?? null : null,
      archived: Boolean(group.archived),
      archivedAt: group.archived_at ?? null,
      avatarData: group.avatar_data ?? null,
      createdAt: group.created_at,
    },
    members,
    expenses: enrichedExpenses,
    settlements: enrichedSettlements,
    balances,
    simplifiedDebts,
    recurringBills,
  };
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const url = new URL(request.url);
    const path = url.pathname;
    const method = request.method;

    try {
      if (method === 'GET' && path === '/api/health') {
        return json({ ok: true, service: 'sharebuddy-api' });
      }

      // ---- AUTH ROUTES ----
      if (method === 'POST' && path === '/api/auth/send-signup-otp') {
        const body = await readBody<{ name?: string; email?: string }>(request);
        const name = body?.name?.trim() || 'there';
        const email = body?.email?.trim().toLowerCase() ?? '';

        if (!email.includes('@')) {
          return errorJson('Please provide a valid email address.');
        }

        const existing = await env.DB.prepare('SELECT id FROM users WHERE email = ?')
          .bind(email)
          .first<{ id: string }>();
        if (existing) {
          return errorJson('An account with this email already exists. Please log in.', 409);
        }

        const now = new Date().toISOString();
        const expiresAt = new Date(Date.now() + 15 * 60 * 1000).toISOString();
        const verificationId = crypto.randomUUID();
        const otp = generateOtpCode();
        const otpHash = await hashResetOtp(`signup:${email}`, otp, env.JWT_SECRET);

        await env.DB.batch([
          env.DB.prepare(
            'UPDATE signup_verifications SET used_at = ? WHERE email = ? AND used_at IS NULL'
          ).bind(now, email),
          env.DB.prepare(
            'INSERT INTO signup_verifications (id, email, otp_hash, expires_at, attempts, used_at, created_at) VALUES (?, ?, ?, ?, 0, NULL, ?)'
          ).bind(verificationId, email, otpHash, expiresAt, now),
        ]);

        const sent = await sendOtpEmail(env, {
          toEmail: email,
          userName: name,
          otp,
          subject: 'Your XpenseSplit verification code',
          introText: 'Use this 6-digit code to verify your email and create your XpenseSplit account:',
          ignoreNote: 'If you did not try to sign up, you can ignore this email.',
        });
        if (!sent.ok) {
          await env.DB.prepare('DELETE FROM signup_verifications WHERE id = ?')
            .bind(verificationId)
            .run();
          return errorJson(sent.error ?? 'Failed to send verification email.', 502);
        }

        return json({
          ok: true,
          message: `A 6-digit verification code has been sent to ${email}.`,
        });
      }

      if (method === 'POST' && path === '/api/auth/register') {
        const body = await readBody<{
          name?: string;
          email?: string;
          password?: string;
          otp?: string;
          upiId?: string | null;
          whatsappPhone?: string | null;
        }>(request);
        const name = body?.name?.trim() ?? '';
        const email = body?.email?.trim().toLowerCase() ?? '';
        const password = body?.password ?? '';
        const otp = body?.otp?.trim() ?? '';
        const upi = normalizeUpiId(body?.upiId);
        const wa = normalizeWhatsappPhone(body?.whatsappPhone);

        if (name.length < 2) return errorJson('Name must be at least 2 characters.');
        if (!email.includes('@')) return errorJson('Please provide a valid email address.');
        if (password.length < 6) return errorJson('Password must be at least 6 characters.');
        if (!upi.valid) {
          return errorJson('Please enter a valid UPI ID (e.g. name@okicici) or leave it blank.');
        }
        if (!wa.valid) {
          return errorJson('Please enter a valid WhatsApp number (10-15 digits) or leave blank.');
        }
        if (!/^\d{6}$/.test(otp)) {
          return errorJson('Please enter the 6-digit verification code sent to your email.');
        }

        const existing = await env.DB.prepare('SELECT id FROM users WHERE email = ?')
          .bind(email)
          .first<{ id: string }>();
        if (existing) {
          return errorJson('An account with this email already exists.', 409);
        }

        const verifyRow = await env.DB.prepare(
          `SELECT * FROM signup_verifications
           WHERE email = ? AND used_at IS NULL
           ORDER BY created_at DESC
           LIMIT 1`
        )
          .bind(email)
          .first<SignupVerificationRow>();

        if (!verifyRow || new Date(verifyRow.expires_at).getTime() <= Date.now()) {
          return errorJson('Invalid or expired verification code. Please request a new code.', 400);
        }

        if (verifyRow.attempts >= 5) {
          return errorJson(
            'Too many invalid attempts. Please request a new verification code.',
            429
          );
        }

        const validOtp = await verifyResetOtp(
          `signup:${email}`,
          otp,
          verifyRow.otp_hash,
          env.JWT_SECRET
        );
        if (!validOtp) {
          await env.DB.prepare('UPDATE signup_verifications SET attempts = attempts + 1 WHERE id = ?')
            .bind(verifyRow.id)
            .run();
          return errorJson('Invalid or expired verification code.', 400);
        }

        const id = crypto.randomUUID();
        const passwordHash = await hashPassword(password);
        const now = new Date().toISOString();

        await env.DB.batch([
          env.DB.prepare('UPDATE signup_verifications SET used_at = ? WHERE id = ?').bind(
            now,
            verifyRow.id
          ),
          env.DB.prepare(
            'INSERT INTO users (id, name, email, password_hash, upi_id, whatsapp_phone, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)'
          ).bind(id, name, email, passwordHash, upi.value, wa.value, now),
        ]);

        const user: PublicUser = {
          id,
          name,
          email,
          avatarData: null,
          upiId: upi.value,
          whatsappPhone: wa.value,
        };
        const token = await signJwt(user, env.JWT_SECRET);
        return json({ token, user }, 201);
      }

      if (method === 'POST' && path === '/api/auth/login') {
        const body = await readBody<{ email?: string; password?: string }>(request);
        const email = body?.email?.trim().toLowerCase() ?? '';
        const password = body?.password ?? '';

        if (!email || !password) {
          return errorJson('Email and password are required.');
        }

        const userRow = await env.DB.prepare("SELECT * FROM users WHERE email = ? AND password_hash != 'DELETED'")
          .bind(email)
          .first<UserRow>();
        if (!userRow) {
          return errorJson('Invalid email or password.', 401);
        }
        if (userRow.password_hash === 'GOOGLE_OAUTH' || userRow.password_hash === 'EMAIL_OTP') {
          return errorJson(
            'This account uses Continue with Google or Email Code login. Use those options or Forgot Password to set a password.',
            401
          );
        }
        if (!(await verifyPassword(password, userRow.password_hash))) {
          return errorJson('Invalid email or password.', 401);
        }

        const user: PublicUser = {
          id: userRow.id,
          name: userRow.name,
          email: userRow.email,
          avatarData: userRow.avatar_data ?? null,
          upiId: userRow.upi_id ?? null,
          whatsappPhone: userRow.whatsapp_phone ?? null,
        };
        const token = await signJwt(user, env.JWT_SECRET);
        return json({ token, user });
      }

      if (method === 'POST' && path === '/api/auth/google') {
        const body = await readBody<{ idToken?: string }>(request);
        const idToken = body?.idToken?.trim() ?? '';
        if (!idToken) {
          return errorJson('Google ID token is required.');
        }

        let tokenInfoRes: Response;
        try {
          tokenInfoRes = await fetch(
            `https://oauth2.googleapis.com/tokeninfo?id_token=${encodeURIComponent(idToken)}`
          );
        } catch {
          return errorJson('Unable to verify Google Sign-In right now. Try again shortly.', 502);
        }

        const info = (await tokenInfoRes.json().catch(() => null)) as {
          email?: string;
          email_verified?: string | boolean;
          name?: string;
          aud?: string;
        } | null;

        if (!tokenInfoRes.ok || !info || !info.email) {
          return errorJson('Invalid or expired Google sign-in token.', 401);
        }

        const emailVerified = info.email_verified === true || info.email_verified === 'true';
        if (!emailVerified) {
          return errorJson('Your Google email address is not verified.', 403);
        }

        if (env.GOOGLE_CLIENT_ID && env.GOOGLE_CLIENT_ID.trim().length > 0) {
          const allowedAudiences = env.GOOGLE_CLIENT_ID.split(',')
            .map((s) => s.trim())
            .filter(Boolean);
          if (allowedAudiences.length > 0 && (!info.aud || !allowedAudiences.includes(info.aud))) {
            return errorJson('Google token audience mismatch.', 401);
          }
        }

        const email = info.email.trim().toLowerCase();
        const derivedName = (info.name ?? '').trim() || email.split('@')[0] || 'Member';
        let userRow = await env.DB.prepare("SELECT * FROM users WHERE email = ? AND password_hash != 'DELETED'")
          .bind(email)
          .first<UserRow>();

        if (!userRow) {
          const id = crypto.randomUUID();
          const now = new Date().toISOString();
          await env.DB.prepare(
            "INSERT INTO users (id, name, email, password_hash, created_at) VALUES (?, ?, ?, 'GOOGLE_OAUTH', ?)"
          )
            .bind(id, derivedName, email, now)
            .run();
          const user: PublicUser = {
            id,
            name: derivedName,
            email,
            avatarData: null,
            upiId: null,
            whatsappPhone: null,
          };
          const token = await signJwt(user, env.JWT_SECRET);
          return json({ token, user }, 201);
        }

        const user: PublicUser = {
          id: userRow.id,
          name: userRow.name,
          email: userRow.email,
          avatarData: userRow.avatar_data ?? null,
          upiId: userRow.upi_id ?? null,
          whatsappPhone: userRow.whatsapp_phone ?? null,
        };
        const token = await signJwt(user, env.JWT_SECRET);
        return json({ token, user });
      }

      if (method === 'POST' && path === '/api/auth/email-otp/send') {
        const body = await readBody<{ email?: string; name?: string }>(request);
        const email = body?.email?.trim().toLowerCase() ?? '';
        const nameHint = body?.name?.trim() ?? '';
        if (!email.includes('@')) {
          return errorJson('Please provide a valid email address.');
        }

        const existing = await env.DB.prepare("SELECT name FROM users WHERE email = ? AND password_hash != 'DELETED'")
          .bind(email)
          .first<{ name: string }>();

        const now = new Date().toISOString();
        const expiresAt = new Date(Date.now() + 15 * 60 * 1000).toISOString();
        const verificationId = crypto.randomUUID();
        const otp = generateOtpCode();
        const otpHash = await hashResetOtp(`login:${email}`, otp, env.JWT_SECRET);

        await env.DB.batch([
          env.DB.prepare(
            'UPDATE signup_verifications SET used_at = ? WHERE email = ? AND used_at IS NULL'
          ).bind(now, email),
          env.DB.prepare(
            'INSERT INTO signup_verifications (id, email, otp_hash, expires_at, attempts, used_at, created_at) VALUES (?, ?, ?, ?, 0, NULL, ?)'
          ).bind(verificationId, email, otpHash, expiresAt, now),
        ]);

        const sent = await sendOtpEmail(env, {
          toEmail: email,
          userName: existing?.name || nameHint || 'there',
          otp,
          subject: 'Your XpenseSplit login code',
          introText: 'Use this 6-digit code to sign in to XpenseSplit (no password needed):',
          ignoreNote: 'If you did not request this login code, you can ignore this email.',
        });
        if (!sent.ok) {
          await env.DB.prepare('DELETE FROM signup_verifications WHERE id = ?')
            .bind(verificationId)
            .run();
          return errorJson(sent.error ?? 'Failed to send login code.', 502);
        }

        return json({
          ok: true,
          isExistingUser: Boolean(existing),
          message: `A 6-digit login code has been sent to ${email}.`,
        });
      }

      if (method === 'POST' && path === '/api/auth/email-otp/verify') {
        const body = await readBody<{ email?: string; otp?: string; name?: string }>(request);
        const email = body?.email?.trim().toLowerCase() ?? '';
        const otp = body?.otp?.trim() ?? '';
        const providedName = body?.name?.trim() ?? '';

        if (!email.includes('@')) return errorJson('Please provide a valid email address.');
        if (!/^\d{6}$/.test(otp)) return errorJson('Please enter the 6-digit code.');

        const verifyRow = await env.DB.prepare(
          `SELECT * FROM signup_verifications
           WHERE email = ? AND used_at IS NULL
           ORDER BY created_at DESC
           LIMIT 1`
        )
          .bind(email)
          .first<SignupVerificationRow>();

        if (!verifyRow || new Date(verifyRow.expires_at).getTime() <= Date.now()) {
          return errorJson('Invalid or expired login code. Please request a new code.', 400);
        }
        if (verifyRow.attempts >= 5) {
          return errorJson('Too many invalid attempts. Please request a new code.', 429);
        }

        const validOtp = await verifyResetOtp(
          `login:${email}`,
          otp,
          verifyRow.otp_hash,
          env.JWT_SECRET
        );
        if (!validOtp) {
          await env.DB.prepare('UPDATE signup_verifications SET attempts = attempts + 1 WHERE id = ?')
            .bind(verifyRow.id)
            .run();
          return errorJson('Invalid or expired login code.', 400);
        }

        const now = new Date().toISOString();
        const existing = await env.DB.prepare("SELECT * FROM users WHERE email = ? AND password_hash != 'DELETED'")
          .bind(email)
          .first<UserRow>();

        if (existing) {
          await env.DB.prepare('UPDATE signup_verifications SET used_at = ? WHERE id = ?')
            .bind(now, verifyRow.id)
            .run();
          const user: PublicUser = {
            id: existing.id,
            name: existing.name,
            email: existing.email,
            avatarData: existing.avatar_data ?? null,
            upiId: existing.upi_id ?? null,
            whatsappPhone: existing.whatsapp_phone ?? null,
          };
          const token = await signJwt(user, env.JWT_SECRET);
          return json({ token, user });
        }

        const fallbackName = email
          .split('@')[0]
          .replace(/[._-]+/g, ' ')
          .replace(/\b\w/g, (c) => c.toUpperCase())
          .trim();
        const finalName = providedName.length >= 2 ? providedName : fallbackName || 'Member';
        const id = crypto.randomUUID();
        await env.DB.batch([
          env.DB.prepare('UPDATE signup_verifications SET used_at = ? WHERE id = ?').bind(
            now,
            verifyRow.id
          ),
          env.DB.prepare(
            "INSERT INTO users (id, name, email, password_hash, created_at) VALUES (?, ?, ?, 'EMAIL_OTP', ?)"
          ).bind(id, finalName, email, now),
        ]);

        const user: PublicUser = {
          id,
          name: finalName,
          email,
          avatarData: null,
          upiId: null,
          whatsappPhone: null,
        };
        const token = await signJwt(user, env.JWT_SECRET);
        return json({ token, user }, 201);
      }

      if (method === 'POST' && path === '/api/auth/forgot-password') {
        const body = await readBody<{ email?: string }>(request);
        const email = body?.email?.trim().toLowerCase() ?? '';
        if (!email.includes('@')) {
          return errorJson('Please provide a valid email address.');
        }

        if (!env.RESEND_API_KEY) {
          return errorJson(
            'Password reset email is not configured on the server yet. Add RESEND_API_KEY in GitHub Secrets and re-run Deploy Cloudflare Backend.',
            503
          );
        }

        const userRow = await env.DB.prepare(
          "SELECT id, name, email FROM users WHERE email = ? AND password_hash != 'DELETED'"
        )
          .bind(email)
          .first<PublicUser>();

        if (userRow) {
          const now = new Date().toISOString();
          const expiresAt = new Date(Date.now() + 15 * 60 * 1000).toISOString();
          const resetId = crypto.randomUUID();
          const otp = generateOtpCode();
          const otpHash = await hashResetOtp(email, otp, env.JWT_SECRET);

          await env.DB.batch([
            env.DB.prepare(
              'UPDATE password_resets SET used_at = ? WHERE user_id = ? AND used_at IS NULL'
            ).bind(now, userRow.id),
            env.DB.prepare(
              'INSERT INTO password_resets (id, user_id, email, otp_hash, expires_at, attempts, used_at, created_at) VALUES (?, ?, ?, ?, ?, 0, NULL, ?)'
            ).bind(resetId, userRow.id, email, otpHash, expiresAt, now),
          ]);

          const sent = await sendOtpEmail(env, {
            toEmail: userRow.email,
            userName: userRow.name,
            otp,
            subject: 'Your XpenseSplit password reset code',
            introText: 'Use this 6-digit code to reset your XpenseSplit password:',
            ignoreNote: 'If you did not request a password reset, you can ignore this email.',
          });
          if (!sent.ok) {
            await env.DB.prepare('DELETE FROM password_resets WHERE id = ?').bind(resetId).run();
            return errorJson(sent.error ?? 'Failed to send reset email.', 502);
          }
        }

        return json({
          ok: true,
          message: 'If an account exists for that email, a 6-digit reset code has been sent.',
        });
      }

      if (method === 'POST' && path === '/api/auth/reset-password') {
        const body = await readBody<{ email?: string; otp?: string; newPassword?: string }>(
          request
        );
        const email = body?.email?.trim().toLowerCase() ?? '';
        const otp = body?.otp?.trim() ?? '';
        const newPassword = body?.newPassword ?? '';

        if (!email.includes('@')) {
          return errorJson('Please provide a valid email address.');
        }
        if (!/^\d{6}$/.test(otp)) {
          return errorJson('Please enter the 6-digit reset code.');
        }
        if (newPassword.length < 6) {
          return errorJson('New password must be at least 6 characters.');
        }

        const resetRow = await env.DB.prepare(
          `SELECT * FROM password_resets
           WHERE email = ? AND used_at IS NULL
           ORDER BY created_at DESC
           LIMIT 1`
        )
          .bind(email)
          .first<PasswordResetRow>();

        if (!resetRow || new Date(resetRow.expires_at).getTime() <= Date.now()) {
          return errorJson('Invalid or expired reset code. Please request a new one.', 400);
        }

        if (resetRow.attempts >= 5) {
          return errorJson(
            'Too many invalid attempts. Please request a new reset code.',
            429
          );
        }

        const validOtp = await verifyResetOtp(email, otp, resetRow.otp_hash, env.JWT_SECRET);
        if (!validOtp) {
          await env.DB.prepare('UPDATE password_resets SET attempts = attempts + 1 WHERE id = ?')
            .bind(resetRow.id)
            .run();
          return errorJson('Invalid or expired reset code.', 400);
        }

        const now = new Date().toISOString();
        const passwordHash = await hashPassword(newPassword);
        await env.DB.batch([
          env.DB.prepare('UPDATE users SET password_hash = ? WHERE id = ?').bind(
            passwordHash,
            resetRow.user_id
          ),
          env.DB.prepare('UPDATE password_resets SET used_at = ? WHERE id = ?').bind(
            now,
            resetRow.id
          ),
        ]);

        return json({
          ok: true,
          message: 'Password updated. You can now log in with your new password.',
        });
      }

      // All routes below require authentication
      const currentUser = await authenticate(request, env);
      if (!currentUser) {
        return errorJson('Unauthorized. Please log in again.', 401);
      }

      if (method === 'GET' && path === '/api/auth/me') {
        return json({ user: currentUser });
      }

      if (method === 'PUT' && path === '/api/auth/me') {
        const body = await readBody<{
          name?: string;
          avatarData?: string | null;
          upiId?: string | null;
          whatsappPhone?: string | null;
        }>(request);
        const name = body?.name?.trim() ?? currentUser.name;
        if (name.length < 2) {
          return errorJson('Name must be at least 2 characters.');
        }

        let avatarData: string | null = currentUser.avatarData ?? null;
        if (body && 'avatarData' in body) {
          if (body.avatarData === null || body.avatarData === '') {
            avatarData = null;
          } else if (typeof body.avatarData === 'string') {
            if (body.avatarData.length > 80_000) {
              return errorJson('Profile photo is too large. Please pick a smaller image.');
            }
            avatarData = body.avatarData;
          }
        }

        let upiId: string | null = currentUser.upiId ?? null;
        if (body && 'upiId' in body) {
          const parsed = normalizeUpiId(body.upiId);
          if (!parsed.valid) {
            return errorJson('Please enter a valid UPI ID (e.g. name@okicici) or leave blank.');
          }
          upiId = parsed.value;
        }

        let whatsappPhone: string | null = currentUser.whatsappPhone ?? null;
        if (body && 'whatsappPhone' in body) {
          const parsedWa = normalizeWhatsappPhone(body.whatsappPhone);
          if (!parsedWa.valid) {
            return errorJson(
              'Please enter a valid WhatsApp number (10-15 digits) or leave blank.'
            );
          }
          whatsappPhone = parsedWa.value;
        }

        await env.DB.prepare(
          'UPDATE users SET name = ?, avatar_data = ?, upi_id = ?, whatsapp_phone = ? WHERE id = ?'
        )
          .bind(name, avatarData, upiId, whatsappPhone, currentUser.id)
          .run();

        const updated: PublicUser = {
          id: currentUser.id,
          name,
          email: currentUser.email,
          avatarData,
          upiId,
          whatsappPhone,
        };
        return json({ user: updated });
      }

      if (method === 'DELETE' && path === '/api/auth/me') {
        await env.DB.prepare('DELETE FROM password_resets WHERE user_id = ?')
          .bind(currentUser.id)
          .run();

        const soloGroups = await env.DB.prepare(
          `SELECT g.id FROM groups g
           WHERE g.created_by = ?
             AND NOT EXISTS (
               SELECT 1 FROM group_members gm
               WHERE gm.group_id = g.id AND gm.user_id != ?
             )`
        )
          .bind(currentUser.id, currentUser.id)
          .all<{ id: string }>();

        for (const g of soloGroups.results) {
          await env.DB.prepare('DELETE FROM groups WHERE id = ?').bind(g.id).run();
        }

        const refCheck = await env.DB.prepare(
          `SELECT (
             (SELECT COUNT(*) FROM groups WHERE created_by = ?) +
             (SELECT COUNT(*) FROM expenses WHERE paid_by = ? OR created_by = ?) +
             (SELECT COUNT(*) FROM expense_payers WHERE user_id = ?) +
             (SELECT COUNT(*) FROM expense_splits WHERE user_id = ?) +
             (SELECT COUNT(*) FROM settlements WHERE from_user_id = ? OR to_user_id = ? OR created_by = ?)
           ) AS total_refs`
        )
          .bind(
            currentUser.id,
            currentUser.id,
            currentUser.id,
            currentUser.id,
            currentUser.id,
            currentUser.id,
            currentUser.id,
            currentUser.id
          )
          .first<{ total_refs: number }>();

        if ((refCheck?.total_refs ?? 0) === 0) {
          await env.DB.batch([
            env.DB.prepare('DELETE FROM group_members WHERE user_id = ?').bind(currentUser.id),
            env.DB.prepare('DELETE FROM users WHERE id = ?').bind(currentUser.id),
          ]);
        } else {
          await env.DB.prepare(
            "UPDATE users SET name = 'Deleted User', email = ?, password_hash = 'DELETED', avatar_data = NULL, upi_id = NULL, whatsapp_phone = NULL WHERE id = ?"
          )
            .bind(`deleted_${currentUser.id}@removed.local`, currentUser.id)
            .run();
        }

        return json({ deleted: true });
      }

      // ---- SUMMARY & GROUPS ----
      if (method === 'GET' && path === '/api/groups') {
        const groupsRes = await env.DB.prepare(
          `SELECT g.*
           FROM groups g
           JOIN group_members gm ON gm.group_id = g.id
           WHERE gm.user_id = ?
           ORDER BY g.created_at DESC`
        )
          .bind(currentUser.id)
          .all<GroupRow>();

        const summaries = await Promise.all(
          groupsRes.results.map(async (g) => {
            const details = await loadGroupDetails(env.DB, g.id);
            const isFamily = g.group_type !== 'circle' && g.trip_mode === 'family';
            let myBalance =
              details?.balances.find((b) => b.userId === currentUser.id)?.netCents ?? 0;
            if (isFamily && details) {
              const myFam = details.members.find((m) => m.id === currentUser.id)?.familyGroup?.trim();
              if (myFam) {
                const famIds = new Set(
                  details.members
                    .filter((m) => m.familyGroup?.trim().toLowerCase() === myFam.toLowerCase())
                    .map((m) => m.id)
                );
                myBalance = details.balances
                  .filter((b) => famIds.has(b.userId))
                  .reduce((acc, b) => acc + b.netCents, 0);
              }
            }
            const totalGroupSpendCents = (details?.expenses ?? []).reduce(
              (acc, e) => acc + e.amountCents,
              0
            );
            const myShareCents = (details?.expenses ?? []).reduce((acc, e) => {
              const s = e.splits.find((sp) => sp.userId === currentUser.id);
              return acc + (s?.shareCents ?? 0);
            }, 0);
            const myPaidCents = (details?.expenses ?? []).reduce((acc, e) => {
              const pSum = (e.payers ?? [])
                .filter((p) => p.userId === currentUser.id)
                .reduce((s, p) => s + p.paidCents, 0);
              return acc + pSum;
            }, 0);

            return {
              id: g.id,
              name: g.name,
              currency: g.currency,
              inviteCode: g.invite_code,
              createdBy: g.created_by,
              groupType: g.group_type || 'trip',
              tripMode: g.trip_mode === 'family' ? 'family' : 'individual',
              status: g.status || 'active',
              completedAt: g.completed_at ?? null,
              completedBy: g.completed_by ?? null,
              archived: Boolean(g.archived),
              archivedAt: g.archived_at ?? null,
              avatarData: g.avatar_data ?? null,
              createdAt: g.created_at,
              memberCount: details?.members.length ?? 1,
              recurringCount: details?.recurringBills.length ?? 0,
              myNetCents: myBalance,
              totalGroupSpendCents,
              myShareCents,
              myPaidCents,
              members: (details?.members ?? []).map((m) => ({
                id: m.id,
                name: m.name,
                email: m.email,
                avatarData: m.avatarData ?? null,
                upiId: m.upiId ?? null,
                whatsappPhone: m.whatsappPhone ?? null,
                isGuest: Boolean(m.isGuest),
                familyGroup: m.familyGroup ?? null,
              })),
            };
          })
        );

        return json({ groups: summaries });
      }

      if (method === 'GET' && path === '/api/summary') {
        const groupsRes = await env.DB.prepare(
          `SELECT g.*
           FROM groups g
           JOIN group_members gm ON gm.group_id = g.id
           WHERE gm.user_id = ?`
        )
          .bind(currentUser.id)
          .all<GroupRow>();

        let totalOwedToYouCents = 0;
        let totalYouOweCents = 0;
        let totalMySpentCents = 0;
        let totalMyPaidCents = 0;
        const perCurrency = new Map<string, number>();
        const groupSpendStats: Array<{
          groupId: string;
          groupName: string;
          groupType: string;
          currency: string;
          status: string;
          totalGroupSpendCents: number;
          myShareCents: number;
          myPaidCents: number;
          memberCount: number;
          avgPerHeadCents: number;
        }> = [];
        const dueRecurringBills: Array<Record<string, unknown>> = [];
        const friendNetMap = new Map<
          string,
          {
            userId: string;
            name: string;
            email: string;
            avatarData: string | null;
            upiId: string | null;
            whatsappPhone: string | null;
            netCents: number;
            currency: string;
            defaultGroupId: string;
          }
        >();
        const recentActivity: Array<{
          id: string;
          type: 'expense' | 'settlement';
          groupId: string;
          groupName: string;
          currency: string;
          category: string;
          title: string;
          subtitle: string;
          amountCents: number;
          impactType: 'lent' | 'borrowed' | 'settled_paid' | 'settled_received' | 'not_involved';
          impactCents: number;
          createdAt: string;
        }> = [];

        for (const g of groupsRes.results) {
          const details = await loadGroupDetails(env.DB, g.id);
          if (!details) continue;
          const isFamily = g.group_type !== 'circle' && g.trip_mode === 'family';
          let myNet = details.balances.find((b) => b.userId === currentUser.id)?.netCents ?? 0;
          if (isFamily) {
            const myFam = details.members.find((m) => m.id === currentUser.id)?.familyGroup?.trim();
            if (myFam) {
              const famIds = new Set(
                details.members
                  .filter((m) => m.familyGroup?.trim().toLowerCase() === myFam.toLowerCase())
                  .map((m) => m.id)
              );
              myNet = details.balances
                .filter((b) => famIds.has(b.userId))
                .reduce((acc, b) => acc + b.netCents, 0);
            }
          }
          if (myNet > 0) totalOwedToYouCents += myNet;
          if (myNet < 0) totalYouOweCents += -myNet;
          perCurrency.set(g.currency, (perCurrency.get(g.currency) ?? 0) + myNet);

          const groupTotal = details.expenses.reduce((acc, e) => acc + e.amountCents, 0);
          const groupMyShare = details.expenses.reduce((acc, e) => {
            const s = e.splits.find((sp) => sp.userId === currentUser.id);
            return acc + (s?.shareCents ?? 0);
          }, 0);
          const groupMyPaid = details.expenses.reduce((acc, e) => {
            const pSum = (e.payers ?? [])
              .filter((p) => p.userId === currentUser.id)
              .reduce((s, p) => s + p.paidCents, 0);
            return acc + pSum;
          }, 0);

          totalMySpentCents += groupMyShare;
          totalMyPaidCents += groupMyPaid;

          const memberCount = details.members.length || 1;
          groupSpendStats.push({
            groupId: g.id,
            groupName: g.name,
            groupType: g.group_type || 'trip',
            currency: g.currency,
            status: g.status || 'active',
            totalGroupSpendCents: groupTotal,
            myShareCents: groupMyShare,
            myPaidCents: groupMyPaid,
            memberCount,
            avgPerHeadCents: Math.round(groupTotal / memberCount),
          });

          if ((g.status || 'active') !== 'completed') {
            for (const rb of details.recurringBills) {
              if (rb.isDue) {
                dueRecurringBills.push(rb);
              }
            }
          }

          for (const m of details.members) {
            if (m.id === currentUser.id) continue;
            if (!friendNetMap.has(m.id)) {
              friendNetMap.set(m.id, {
                userId: m.id,
                name: m.name,
                email: m.email,
                avatarData: m.avatarData ?? null,
                upiId: m.upiId ?? null,
                whatsappPhone: m.whatsappPhone ?? null,
                netCents: 0,
                currency: g.currency,
                defaultGroupId: g.id,
              });
            }
          }

          // Accumulate pairwise balances from simplified debts or direct expense/settlement math
          for (const d of details.simplifiedDebts) {
            if (d.toUserId === currentUser.id) {
              const entry = friendNetMap.get(d.fromUserId);
              if (entry) entry.netCents += d.amountCents;
            } else if (d.fromUserId === currentUser.id) {
              const entry = friendNetMap.get(d.toUserId);
              if (entry) entry.netCents -= d.amountCents;
            }
          }

          if (g.archived !== 1) {
            for (const e of details.expenses.slice(0, 50)) {
              const myShare = e.splits
                .filter((s) => s.userId === currentUser.id)
                .reduce((acc, s) => acc + s.shareCents, 0);
              const myPaid = (e.payers ?? [])
                .filter((p) => p.userId === currentUser.id)
                .reduce((acc, p) => acc + p.paidCents, 0);
              const myNetExp = myPaid - myShare;
              let impactType: 'lent' | 'borrowed' | 'not_involved' = 'not_involved';
              let impactCents = 0;
              if (myNetExp > 0) {
                impactType = 'lent';
                impactCents = myNetExp;
              } else if (myNetExp < 0) {
                impactType = 'borrowed';
                impactCents = -myNetExp;
              }

              recentActivity.push({
                id: e.id,
                type: 'expense',
                groupId: g.id,
                groupName: g.name,
                currency: g.currency,
                category: e.category,
                title: e.description,
                subtitle: `${e.paidByName} paid`,
                amountCents: e.amountCents,
                impactType,
                impactCents,
                createdAt: e.createdAt,
              });
            }

            for (const s of details.settlements.slice(0, 25)) {
              const impactType: 'settled_paid' | 'settled_received' | 'not_involved' =
                s.fromUserId === currentUser.id
                  ? 'settled_paid'
                  : s.toUserId === currentUser.id
                  ? 'settled_received'
                  : 'not_involved';

              recentActivity.push({
                id: s.id,
                type: 'settlement',
                groupId: g.id,
                groupName: g.name,
                currency: g.currency,
                category: 'settlement',
                title: `${s.fromUserName} paid ${s.toUserName}`,
                subtitle: s.note || 'Settlement',
                amountCents: s.amountCents,
                impactType,
                impactCents: s.amountCents,
                createdAt: s.createdAt,
              });
            }
          }
        }

        recentActivity.sort((a, b) => b.createdAt.localeCompare(a.createdAt));
        dueRecurringBills.sort((a, b) =>
          String(a.nextDueDate ?? '').localeCompare(String(b.nextDueDate ?? ''))
        );

        const remindersRes = await env.DB.prepare(
          `SELECT pr.*,
                  g.name AS group_name,
                  g.currency AS group_currency,
                  fu.name AS from_user_name,
                  tu.name AS to_user_name,
                  tu.upi_id AS to_upi_id
           FROM payment_reminders pr
           JOIN groups g ON g.id = pr.group_id
           JOIN users fu ON fu.id = pr.from_user_id
           JOIN users tu ON tu.id = pr.to_user_id
           WHERE pr.target_user_id = ?
             AND pr.dismissed_at IS NULL
           ORDER BY pr.created_at DESC
           LIMIT 30`
        )
          .bind(currentUser.id)
          .all<
            PaymentReminderRow & {
              group_name: string;
              group_currency: string;
              from_user_name: string;
              to_user_name: string;
              to_upi_id: string | null;
            }
          >();

        const paymentReminders = remindersRes.results.map((r) => ({
          id: r.id,
          groupId: r.group_id,
          groupName: r.group_name,
          currency: r.group_currency,
          fromUserId: r.from_user_id,
          fromUserName: r.from_user_name,
          toUserId: r.to_user_id,
          toUserName: r.to_user_name,
          toUpiId: r.to_upi_id ?? null,
          settlementId: r.settlement_id ?? null,
          kind: r.kind,
          amountCents: r.amount_cents,
          message: r.message,
          channel: r.channel,
          createdAt: r.created_at,
        }));

        return json({
          totalOwedToYouCents,
          totalYouOweCents,
          netCents: totalOwedToYouCents - totalYouOweCents,
          totalMySpentCents,
          totalMyPaidCents,
          groupSpendStats,
          dueRecurringBills,
          paymentReminders,
          currencyTotals: Object.fromEntries(perCurrency.entries()),
          friendBalances: Array.from(friendNetMap.values()),
          recentActivity: recentActivity.slice(0, 200),
        });
      }

      if (method === 'POST' && path === '/api/groups') {
        const body = await readBody<{
          name?: string;
          currency?: string;
          groupType?: string;
          tripMode?: string;
          avatarData?: string | null;
        }>(request);
        const name = body?.name?.trim() ?? '';
        const currency = (body?.currency?.trim().toUpperCase() || 'INR').slice(0, 5);
        const groupType = body?.groupType === 'circle' ? 'circle' : 'trip';
        const tripMode = groupType === 'trip' && body?.tripMode === 'family' ? 'family' : 'friends';
        let avatarData: string | null = null;
        if (typeof body?.avatarData === 'string' && body.avatarData.trim().length > 0) {
          if (body.avatarData.length > 55_000) {
            return errorJson('Group photo is too large. Please pick a smaller image.');
          }
          avatarData = body.avatarData;
        }

        if (name.length < 2) return errorJson('Group name must be at least 2 characters.');

        const groupId = crypto.randomUUID();
        const inviteCode = generateInviteCode();
        const now = new Date().toISOString();

        await env.DB.batch([
          env.DB.prepare(
            'INSERT INTO groups (id, name, currency, invite_code, created_by, group_type, trip_mode, avatar_data, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)'
          ).bind(groupId, name, currency, inviteCode, currentUser.id, groupType, tripMode, avatarData, now),
          env.DB.prepare(
            'INSERT INTO group_members (group_id, user_id, joined_at) VALUES (?, ?, ?)'
          ).bind(groupId, currentUser.id, now),
        ]);

        return json(
          {
            group: {
              id: groupId,
              name,
              currency,
              inviteCode,
              createdBy: currentUser.id,
              groupType,
              tripMode,
              archived: false,
              archivedAt: null,
              avatarData,
              createdAt: now,
              memberCount: 1,
              myNetCents: 0,
            },
          },
          201
        );
      }

      if (method === 'POST' && path === '/api/groups/join') {
        const body = await readBody<{ inviteCode?: string }>(request);
        const inviteCode = body?.inviteCode?.trim().toUpperCase() ?? '';
        if (!inviteCode) return errorJson('Invite code is required.');

        const group = await env.DB.prepare('SELECT * FROM groups WHERE invite_code = ?')
          .bind(inviteCode)
          .first<GroupRow>();
        if (!group) return errorJson('Invalid invite code.', 404);
        if (group.status === 'completed') {
          return errorJson('This group is completed and locked for history.', 403);
        }

        const alreadyMember = await isGroupMember(env.DB, group.id, currentUser.id);
        if (!alreadyMember) {
          await env.DB.prepare(
            'INSERT INTO group_members (group_id, user_id, joined_at) VALUES (?, ?, ?)'
          )
            .bind(group.id, currentUser.id, new Date().toISOString())
            .run();
        }

        return json({
          group: {
            id: group.id,
            name: group.name,
            currency: group.currency,
            inviteCode: group.invite_code,
          },
        });
      }

      // ---- GROUP DETAIL & SUB-RESOURCES ----
      const groupMatch = path.match(/^\/api\/groups\/([^/]+)$/);
      if (groupMatch && method === 'GET') {
        const groupId = groupMatch[1];
        if (!(await isGroupMember(env.DB, groupId, currentUser.id))) {
          return errorJson('You do not have access to this group.', 403);
        }
        const details = await loadGroupDetails(env.DB, groupId);
        if (!details) return errorJson('Group not found.', 404);
        return json(details);
      }
      if (groupMatch && method === 'PUT') {
        const groupId = groupMatch[1];
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access) return errorJson('Group not found.', 404);
        if (!access.isMember) return errorJson('You do not have access to this group.', 403);
        if (access.group.status === 'completed') {
          return errorJson('This group is completed. Reopen it before editing.', 403);
        }

        const body = await readBody<{
          name?: string;
          avatarData?: string | null;
        }>(request);

        let name = access.group.name;
        if (typeof body?.name === 'string') {
          const trimmed = body.name.trim();
          if (trimmed.length < 2) return errorJson('Group name must be at least 2 characters.');
          name = trimmed;
        }

        let avatarData: string | null = access.group.avatar_data ?? null;
        if (body && 'avatarData' in body) {
          if (body.avatarData === null || body.avatarData === '') {
            avatarData = null;
          } else if (typeof body.avatarData === 'string') {
            if (body.avatarData.length > 55_000) {
              return errorJson('Group photo is too large. Please pick a smaller image.');
            }
            avatarData = body.avatarData;
          }
        }

        await env.DB.prepare('UPDATE groups SET name = ?, avatar_data = ? WHERE id = ?')
          .bind(name, avatarData, groupId)
          .run();

        return json({ group: { id: groupId, name, avatarData } });
      }

      const completeMatch = path.match(/^\/api\/groups\/([^/]+)\/complete$/);
      if (completeMatch && method === 'POST') {
        const groupId = completeMatch[1];
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access) return errorJson('Group not found.', 404);
        if (!access.isMember) return errorJson('You do not have access to this group.', 403);

        const now = new Date().toISOString();
        await env.DB.prepare(
          "UPDATE groups SET status = 'completed', completed_at = ?, completed_by = ? WHERE id = ?"
        )
          .bind(now, currentUser.id, groupId)
          .run();

        return json({ status: 'completed', completedAt: now, completedBy: currentUser.id });
      }

      const reopenMatch = path.match(/^\/api\/groups\/([^/]+)\/reopen$/);
      if (reopenMatch && method === 'POST') {
        const groupId = reopenMatch[1];
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access) return errorJson('Group not found.', 404);
        if (!access.isMember) return errorJson('You do not have access to this group.', 403);
        if (access.group.created_by !== currentUser.id) {
          return errorJson('Only the group creator can reopen a completed group.', 403);
        }

        await env.DB.prepare(
          "UPDATE groups SET status = 'active', completed_at = NULL, completed_by = NULL, archived = 0, archived_at = NULL WHERE id = ?"
        )
          .bind(groupId)
          .run();

        return json({ status: 'active' });
      }

      const archiveMatch = path.match(/^\/api\/groups\/([^/]+)\/archive$/);
      if (archiveMatch && method === 'POST') {
        const groupId = archiveMatch[1];
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access) return errorJson('Group not found.', 404);
        if (!access.isMember) return errorJson('You do not have access to this group.', 403);
        if (access.group.status !== 'completed') {
          return errorJson('Complete the trip or group before archiving it.');
        }

        const now = new Date().toISOString();
        await env.DB.prepare(
          'UPDATE groups SET archived = 1, archived_at = ? WHERE id = ?'
        )
          .bind(now, groupId)
          .run();

        return json({ archived: true, archivedAt: now });
      }

      const unarchiveMatch = path.match(/^\/api\/groups\/([^/]+)\/unarchive$/);
      if (unarchiveMatch && method === 'POST') {
        const groupId = unarchiveMatch[1];
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access) return errorJson('Group not found.', 404);
        if (!access.isMember) return errorJson('You do not have access to this group.', 403);

        await env.DB.prepare(
          'UPDATE groups SET archived = 0, archived_at = NULL WHERE id = ?'
        )
          .bind(groupId)
          .run();

        return json({ archived: false });
      }

      const guestsMatch = path.match(/^\/api\/groups\/([^/]+)\/guests$/);
      if (guestsMatch && method === 'POST') {
        const groupId = guestsMatch[1];
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access || !access.isMember) {
          return errorJson('You do not have access to this group.', 403);
        }
        if (access.group.status === 'completed') {
          return errorJson('This group is completed. Only the group creator can reopen it.', 403);
        }
        if (access.group.group_type !== 'circle') {
          return errorJson('Guest members are only supported in Everyday Circle groups.');
        }

        const body = await readBody<{
          name?: string;
          whatsappPhone?: string | null;
          upiId?: string | null;
        }>(request);
        const name = body?.name?.trim() ?? '';
        if (name.length < 2) {
          return errorJson('Guest name must be at least 2 characters.');
        }

        const upiParsed = normalizeUpiId(body?.upiId);
        if (upiParsed.error) return errorJson(upiParsed.error);
        const phoneParsed = normalizeWhatsappPhone(body?.whatsappPhone);
        if (phoneParsed.error) return errorJson(phoneParsed.error);

        const guestId = crypto.randomUUID();
        const guestEmail = `guest_${guestId.replace(/-/g, '').slice(0, 14)}@guest.xpensesplit.local`;
        const now = new Date().toISOString();

        await env.DB.batch([
          env.DB.prepare(
            `INSERT INTO users (id, name, email, password_hash, upi_id, whatsapp_phone, is_guest, guest_created_by, created_at)
             VALUES (?, ?, ?, 'GUEST', ?, ?, 1, ?, ?)`
          ).bind(guestId, name, guestEmail, upiParsed.value, phoneParsed.value, currentUser.id, now),
          env.DB.prepare(
            'INSERT INTO group_members (group_id, user_id, joined_at) VALUES (?, ?, ?)'
          ).bind(groupId, guestId, now),
        ]);

        return json(
          {
            member: {
              id: guestId,
              name,
              email: guestEmail,
              avatarData: null,
              upiId: upiParsed.value,
              whatsappPhone: phoneParsed.value,
              isGuest: true,
              familyGroup: null,
            },
          },
          201
        );
      }

      const memberFamilyMatch = path.match(/^\/api\/groups\/([^/]+)\/members\/([^/]+)\/family$/);
      if (memberFamilyMatch && method === 'PUT') {
        const [, groupId, targetUserId] = memberFamilyMatch;
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access || !access.isMember) {
          return errorJson('You do not have access to this group.', 403);
        }
        if (access.group.status === 'completed') {
          return errorJson('This group is completed. Reopen it before editing families.', 403);
        }
        if (access.group.group_type !== 'trip' || access.group.trip_mode !== 'family') {
          return errorJson('Family links are only available in Family Trip mode.');
        }
        if (!(await isGroupMember(env.DB, groupId, targetUserId))) {
          return errorJson('User is not a member of this trip.', 404);
        }

        const body = await readBody<{ familyGroup?: string | null }>(request);
        const rawFamily = typeof body?.familyGroup === 'string' ? body.familyGroup.trim() : '';
        const familyGroup = rawFamily.length > 0 ? rawFamily.slice(0, 40) : null;

        await env.DB.prepare(
          'UPDATE group_members SET family_group = ? WHERE group_id = ? AND user_id = ?'
        )
          .bind(familyGroup, groupId, targetUserId)
          .run();

        return json({ userId: targetUserId, familyGroup });
      }

      const membersMatch = path.match(/^\/api\/groups\/([^/]+)\/members$/);
      if (membersMatch && method === 'POST') {
        const groupId = membersMatch[1];
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access || !access.isMember) {
          return errorJson('You do not have access to this group.', 403);
        }
        if (access.group.status === 'completed') {
          return errorJson('This group is completed. Only the group creator can reopen it.', 403);
        }
        const body = await readBody<{ email?: string }>(request);
        const email = body?.email?.trim().toLowerCase() ?? '';
        if (!email) return errorJson('Member email is required.');

        const userToAdd = await env.DB.prepare(
          "SELECT id, name, email, avatar_data AS avatarData, upi_id AS upiId, whatsapp_phone AS whatsappPhone FROM users WHERE email = ? AND password_hash != 'DELETED'"
        )
          .bind(email)
          .first<PublicUser>();
        if (!userToAdd) {
          return errorJson(
            'No user found with that email. Ask them to register first or share the group invite code.',
            404
          );
        }

        const alreadyMember = await isGroupMember(env.DB, groupId, userToAdd.id);
        if (alreadyMember) {
          return errorJson('User is already a member of this group.', 409);
        }

        await env.DB.prepare(
          'INSERT INTO group_members (group_id, user_id, joined_at) VALUES (?, ?, ?)'
        )
          .bind(groupId, userToAdd.id, new Date().toISOString())
          .run();

        return json({ member: userToAdd }, 201);
      }

      const expensesMatch = path.match(/^\/api\/groups\/([^/]+)\/expenses$/);
      if (expensesMatch && method === 'POST') {
        const groupId = expensesMatch[1];
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access || !access.isMember) {
          return errorJson('You do not have access to this group.', 403);
        }
        if (access.group.status === 'completed') {
          return errorJson('This group is completed. Only the group creator can reopen it.', 403);
        }

        const validated = await parseAndValidateExpense(request, env.DB, groupId);
        if ('error' in validated) {
          return errorJson(validated.error);
        }

        if (validated.clientMutationId) {
          const existing = await env.DB.prepare(
            'SELECT id FROM expenses WHERE group_id = ? AND client_mutation_id = ? LIMIT 1'
          )
            .bind(groupId, validated.clientMutationId)
            .first<{ id: string }>();
          if (existing) {
            return json({ expenseId: existing.id, deduplicated: true }, 200);
          }
        }

        const expenseId = crypto.randomUUID();
        const now = new Date().toISOString();

        const statements: D1PreparedStatement[] = [
          env.DB.prepare(
            `INSERT INTO expenses
             (id, group_id, description, amount_cents, paid_by, split_type, split_mode, adjustment_cents, category, created_by, expense_date, created_at, client_mutation_id)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
          ).bind(
            expenseId,
            groupId,
            validated.description,
            validated.amountCents,
            validated.paidBy,
            validated.storageSplitType,
            validated.splitMode,
            validated.adjustmentCents,
            validated.category,
            currentUser.id,
            validated.expenseDate,
            now,
            validated.clientMutationId ?? null
          ),
          ...validated.splits.map((s) =>
            env.DB.prepare(
              'INSERT INTO expense_splits (id, expense_id, user_id, share_cents) VALUES (?, ?, ?, ?)'
            ).bind(crypto.randomUUID(), expenseId, s.userId, s.shareCents)
          ),
          ...validated.payers.map((p) =>
            env.DB.prepare(
              'INSERT INTO expense_payers (id, expense_id, user_id, paid_cents) VALUES (?, ?, ?, ?)'
            ).bind(crypto.randomUUID(), expenseId, p.userId, p.paidCents)
          ),
          ...validated.items.map((it, idx) =>
            env.DB.prepare(
              'INSERT INTO expense_items (id, expense_id, name, amount_cents, shared_by_json, sort_order) VALUES (?, ?, ?, ?, ?, ?)'
            ).bind(
              crypto.randomUUID(),
              expenseId,
              it.name,
              it.amountCents,
              JSON.stringify(it.sharedBy),
              idx
            )
          ),
        ];

        let recurringBillId: string | null = null;
        if (validated.recurring) {
          recurringBillId = crypto.randomUUID();
          const nextDueDate = computeNextDueDate(
            validated.expenseDate,
            validated.recurring.frequency,
            validated.recurring.scheduleRule,
            true
          );
          statements.push(
            env.DB.prepare(
              `INSERT INTO recurring_bills
               (id, group_id, description, amount_cents, paid_by, split_type, category, frequency, schedule_rule, next_due_date, last_notified_date, splits_json, active, created_by, created_at)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, 1, ?, ?)`
            ).bind(
              recurringBillId,
              groupId,
              validated.description,
              validated.amountCents,
              validated.paidBy,
              validated.storageSplitType,
              validated.category,
              validated.recurring.frequency,
              validated.recurring.scheduleRule,
              nextDueDate,
              JSON.stringify(validated.splits),
              currentUser.id,
              now
            )
          );
        }

        if (validated.recurringBillId) {
          const prevBill = await env.DB.prepare(
            'SELECT * FROM recurring_bills WHERE id = ? AND group_id = ? AND active = 1'
          )
            .bind(validated.recurringBillId, groupId)
            .first<RecurringBillRow>();
          if (prevBill) {
            const advancedDue = computeNextDueDate(
              prevBill.next_due_date,
              prevBill.frequency,
              prevBill.schedule_rule,
              true
            );
            statements.push(
              env.DB.prepare(
                `UPDATE recurring_bills
                 SET description = ?, amount_cents = ?, paid_by = ?, split_type = ?, category = ?, splits_json = ?, next_due_date = ?, last_notified_date = NULL
                 WHERE id = ? AND group_id = ?`
              ).bind(
                validated.description,
                validated.amountCents,
                validated.paidBy,
                validated.storageSplitType,
                validated.category,
                JSON.stringify(validated.splits),
                advancedDue,
                prevBill.id,
                groupId
              )
            );
          }
        }

        await env.DB.batch(statements);
        return json({ expenseId, recurringBillId }, 201);
      }

      const expenseItemMatch = path.match(/^\/api\/groups\/([^/]+)\/expenses\/([^/]+)$/);
      if (expenseItemMatch && method === 'PUT') {
        const [, groupId, expenseId] = expenseItemMatch;
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access || !access.isMember) {
          return errorJson('You do not have access to this group.', 403);
        }
        if (access.group.status === 'completed') {
          return errorJson('This group is completed. Only the group creator can reopen it.', 403);
        }

        const existing = await env.DB.prepare(
          'SELECT id FROM expenses WHERE id = ? AND group_id = ?'
        )
          .bind(expenseId, groupId)
          .first<{ id: string }>();
        if (!existing) {
          return errorJson('Expense not found.', 404);
        }

        const validated = await parseAndValidateExpense(request, env.DB, groupId);
        if ('error' in validated) {
          return errorJson(validated.error);
        }

        const statements: D1PreparedStatement[] = [
          env.DB.prepare(
            `UPDATE expenses
             SET description = ?, amount_cents = ?, paid_by = ?, split_type = ?, split_mode = ?, adjustment_cents = ?, category = ?, expense_date = ?
             WHERE id = ? AND group_id = ?`
          ).bind(
            validated.description,
            validated.amountCents,
            validated.paidBy,
            validated.storageSplitType,
            validated.splitMode,
            validated.adjustmentCents,
            validated.category,
            validated.expenseDate,
            expenseId,
            groupId
          ),
          env.DB.prepare('DELETE FROM expense_splits WHERE expense_id = ?').bind(expenseId),
          env.DB.prepare('DELETE FROM expense_payers WHERE expense_id = ?').bind(expenseId),
          env.DB.prepare('DELETE FROM expense_items WHERE expense_id = ?').bind(expenseId),
          ...validated.splits.map((s) =>
            env.DB.prepare(
              'INSERT INTO expense_splits (id, expense_id, user_id, share_cents) VALUES (?, ?, ?, ?)'
            ).bind(crypto.randomUUID(), expenseId, s.userId, s.shareCents)
          ),
          ...validated.payers.map((p) =>
            env.DB.prepare(
              'INSERT INTO expense_payers (id, expense_id, user_id, paid_cents) VALUES (?, ?, ?, ?)'
            ).bind(crypto.randomUUID(), expenseId, p.userId, p.paidCents)
          ),
          ...validated.items.map((it, idx) =>
            env.DB.prepare(
              'INSERT INTO expense_items (id, expense_id, name, amount_cents, shared_by_json, sort_order) VALUES (?, ?, ?, ?, ?, ?)'
            ).bind(
              crypto.randomUUID(),
              expenseId,
              it.name,
              it.amountCents,
              JSON.stringify(it.sharedBy),
              idx
            )
          ),
        ];

        await env.DB.batch(statements);
        return json({ expenseId, updated: true });
      }

      if (expenseItemMatch && method === 'DELETE') {
        const [, groupId, expenseId] = expenseItemMatch;
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access || !access.isMember) {
          return errorJson('You do not have access to this group.', 403);
        }
        if (access.group.status === 'completed') {
          return errorJson('This group is completed. Only the group creator can reopen it.', 403);
        }

        await env.DB.batch([
          env.DB.prepare('DELETE FROM expense_splits WHERE expense_id = ?').bind(expenseId),
          env.DB.prepare('DELETE FROM expense_payers WHERE expense_id = ?').bind(expenseId),
          env.DB.prepare('DELETE FROM expense_items WHERE expense_id = ?').bind(expenseId),
          env.DB.prepare('DELETE FROM expenses WHERE id = ? AND group_id = ?').bind(
            expenseId,
            groupId
          ),
        ]);
        return json({ deleted: true });
      }

      const settlementsMatch = path.match(/^\/api\/groups\/([^/]+)\/settlements$/);
      if (settlementsMatch && method === 'POST') {
        const groupId = settlementsMatch[1];
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access || !access.isMember) {
          return errorJson('You do not have access to this group.', 403);
        }
        if (access.group.status === 'completed') {
          return errorJson('This group is completed. Only the group creator can reopen it.', 403);
        }

        const body = await readBody<{
          fromUserId?: string;
          toUserId?: string;
          amountCents?: number;
          method?: string;
          receiptRef?: string;
          note?: string;
        }>(request);

        const fromUserId = body?.fromUserId ?? '';
        const toUserId = body?.toUserId ?? '';
        const amountCents = Math.round(body?.amountCents ?? 0);
        const rawMethod = (body?.method ?? '').trim().toLowerCase();
        const method =
          rawMethod === 'upi' || rawMethod === 'outside' ? rawMethod : 'manual';
        const receiptRef = (body?.receiptRef ?? '').trim() || null;
        const note = body?.note?.trim() ?? '';

        if (!fromUserId || !toUserId || fromUserId === toUserId) {
          return errorJson('Valid payer and recipient are required.');
        }
        if (amountCents <= 0) {
          return errorJson('Settlement amount must be greater than zero.');
        }
        if (
          !(await isGroupMember(env.DB, groupId, fromUserId)) ||
          !(await isGroupMember(env.DB, groupId, toUserId))
        ) {
          return errorJson('Both users must be group members.');
        }

        const settlementId = crypto.randomUUID();
        const now = new Date().toISOString();
        await env.DB.prepare(
          `INSERT INTO settlements
           (id, group_id, from_user_id, to_user_id, amount_cents, method, receipt_ref, note, created_by, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
        )
          .bind(
            settlementId,
            groupId,
            fromUserId,
            toUserId,
            amountCents,
            method,
            receiptRef,
            note,
            currentUser.id,
            now
          )
          .run();

        // Clear any pending due reminders for this debt now that receipt is confirmed
        await env.DB.prepare(
          `UPDATE payment_reminders
           SET dismissed_at = ?
           WHERE group_id = ?
             AND from_user_id = ?
             AND to_user_id = ?
             AND kind = 'due_reminder'
             AND dismissed_at IS NULL`
        )
          .bind(now, groupId, fromUserId, toUserId)
          .run();

        // Option 1: Immediately notify receiver so they have full visibility + 1-tap Undo
        if (currentUser.id !== toUserId) {
          const usersRes = await env.DB.prepare(
            `SELECT id, name, email FROM users WHERE id IN (?, ?) AND password_hash != 'DELETED'`
          )
            .bind(fromUserId, toUserId)
            .all<PublicUser>();
          const payerUser = usersRes.results.find((u) => u.id === fromUserId);
          const receiverUser = usersRes.results.find((u) => u.id === toUserId);
          const payerName = payerUser?.name ?? currentUser.name;
          const amtText = formatCurrencyText(amountCents, access.group.currency);
          const viaLabel =
            method === 'upi' ? 'UPI' : method === 'outside' ? 'Outside' : 'Settlement';
          const refPart = receiptRef ? ` (Ref: ${receiptRef})` : '';
          const alertMsg = `${payerName} confirmed paying you ${amtText} via ${viaLabel}${refPart} in ${access.group.name}. Tap Not Received / Undo if there's an issue.`;

          await env.DB.prepare(
            `INSERT INTO payment_reminders
             (id, group_id, target_user_id, from_user_id, to_user_id, settlement_id, kind, amount_cents, message, channel, sent_by, created_at)
             VALUES (?, ?, ?, ?, ?, ?, 'settlement_confirm', ?, ?, 'system', ?, ?)`
          )
            .bind(
              crypto.randomUUID(),
              groupId,
              toUserId,
              fromUserId,
              toUserId,
              settlementId,
              amountCents,
              alertMsg,
              currentUser.id,
              now
            )
            .run();

          if (receiverUser?.email && receiverUser.email.includes('@')) {
            await sendResendEmail(env, {
              to: [receiverUser.email],
              subject: `${payerName} marked ${amtText} paid in ${access.group.name}`,
              text: `Hi ${receiverUser.name},\n\n${alertMsg}\n\nOpen XpenseSplit if you need to undo or review it.`,
              html: `<p>Hi ${escapeHtml(receiverUser.name)},</p><p>${escapeHtml(alertMsg)}</p><p>Open <strong>XpenseSplit</strong> to review your balance or tap <strong>Not Received / Undo</strong> if needed.</p>`,
            }).catch(() => ({ ok: false }));
          }
        }

        return json({ settlementId }, 201);
      }

      const settlementItemMatch = path.match(/^\/api\/groups\/([^/]+)\/settlements\/([^/]+)$/);
      if (settlementItemMatch && method === 'DELETE') {
        const [, groupId, settlementId] = settlementItemMatch;
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access || !access.isMember) {
          return errorJson('You do not have access to this group.', 403);
        }
        if (access.group.status === 'completed') {
          return errorJson('This group is completed. Reopen it before modifying settlements.', 403);
        }

        const existing = await env.DB.prepare(
          'SELECT * FROM settlements WHERE id = ? AND group_id = ?'
        )
          .bind(settlementId, groupId)
          .first<SettlementRow>();
        if (!existing) {
          return errorJson('Settlement not found.', 404);
        }
        const canDelete =
          existing.to_user_id === currentUser.id ||
          existing.created_by === currentUser.id ||
          access.group.created_by === currentUser.id;
        if (!canDelete) {
          return errorJson('Only the recipient, recorder, or group creator can undo this settlement.', 403);
        }

        const now = new Date().toISOString();
        await env.DB.batch([
          env.DB.prepare('DELETE FROM settlements WHERE id = ? AND group_id = ?').bind(
            settlementId,
            groupId
          ),
          env.DB.prepare(
            `UPDATE payment_reminders
             SET dismissed_at = ?
             WHERE settlement_id = ? AND dismissed_at IS NULL`
          ).bind(now, settlementId),
        ]);

        // If the receiver marked it Not Received, alert the payer back
        if (currentUser.id === existing.to_user_id && existing.from_user_id !== currentUser.id) {
          const amtText = formatCurrencyText(existing.amount_cents, access.group.currency);
          const msg = `${currentUser.name} marked your ${amtText} settlement in ${access.group.name} as Not Received and reopened the balance.`;
          await env.DB.prepare(
            `INSERT INTO payment_reminders
             (id, group_id, target_user_id, from_user_id, to_user_id, kind, amount_cents, message, channel, sent_by, created_at)
             VALUES (?, ?, ?, ?, ?, 'due_reminder', ?, ?, 'system', ?, ?)`
          )
            .bind(
              crypto.randomUUID(),
              groupId,
              existing.from_user_id,
              existing.from_user_id,
              existing.to_user_id,
              existing.amount_cents,
              msg,
              currentUser.id,
              now
            )
            .run();
        }

        return json({ deleted: true });
      }

      const remindMatch = path.match(/^\/api\/groups\/([^/]+)\/remind$/);
      if (remindMatch && method === 'POST') {
        const groupId = remindMatch[1];
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access || !access.isMember) {
          return errorJson('You do not have access to this group.', 403);
        }
        if (access.group.status === 'completed') {
          return errorJson('This group is completed.', 403);
        }

        const body = await readBody<{
          fromUserId?: string;
          toUserId?: string;
          amountCents?: number;
          kind?: string;
        }>(request);
        const fromUserId = (body?.fromUserId ?? '').trim();
        const toUserId = (body?.toUserId ?? '').trim();
        const amountCents = Math.max(0, Math.round(body?.amountCents ?? 0));
        const kind = body?.kind === 'upi_nudge' ? 'upi_nudge' : 'due_reminder';

        if (!fromUserId || !toUserId || fromUserId === toUserId) {
          return errorJson('Valid payer and recipient are required.');
        }
        if (
          !(await isGroupMember(env.DB, groupId, fromUserId)) ||
          !(await isGroupMember(env.DB, groupId, toUserId))
        ) {
          return errorJson('Both users must be group members.');
        }
        if (kind === 'due_reminder' && amountCents <= 0) {
          return errorJson('Pending amount must be greater than zero.');
        }

        const targetUserId = kind === 'upi_nudge' ? toUserId : fromUserId;
        const cooldownCutoff = new Date(Date.now() - 6 * 60 * 60 * 1000).toISOString();
        const recent = await env.DB.prepare(
          `SELECT id FROM payment_reminders
           WHERE group_id = ?
             AND target_user_id = ?
             AND from_user_id = ?
             AND to_user_id = ?
             AND kind = ?
             AND created_at > ?
           LIMIT 1`
        )
          .bind(groupId, targetUserId, fromUserId, toUserId, kind, cooldownCutoff)
          .first<{ id: string }>();

        if (recent) {
          return errorJson('A reminder was already sent recently. Try again in a few hours.', 429);
        }

        const usersRes = await env.DB.prepare(
          `SELECT id, name, email, upi_id AS upiId, COALESCE(is_guest, 0) AS isGuest FROM users WHERE id IN (?, ?) AND password_hash != 'DELETED'`
        )
          .bind(fromUserId, toUserId)
          .all<PublicUser>();
        const fromUser = usersRes.results.find((u) => u.id === fromUserId);
        const toUser = usersRes.results.find((u) => u.id === toUserId);
        if (!fromUser || !toUser) {
          return errorJson('Member account not found.', 404);
        }

        const amtText = formatCurrencyText(amountCents, access.group.currency);
        let message = '';
        let subject = '';
        let emailRecipient = fromUser;

        if (kind === 'upi_nudge') {
          emailRecipient = toUser;
          subject = `Add your UPI ID in XpenseSplit (${access.group.name})`;
          message = `${fromUser.name} wants to pay you${amountCents > 0 ? ` ${amtText}` : ''} in ${access.group.name}. Add your UPI ID in Profile for instant 1-tap UPI settlement!`;
        } else if (toUser.upiId && toUser.upiId.trim().length > 0) {
          subject = `Payment Reminder: ${amtText} due to ${toUser.name} (${access.group.name})`;
          message = `Reminder: You owe ${toUser.name} ${amtText} in ${access.group.name}. Pay directly via UPI (${toUser.upiId}) and confirm receipt in XpenseSplit.`;
        } else {
          subject = `Payment Reminder: ${amtText} due to ${toUser.name} (${access.group.name})`;
          message = `Reminder: You owe ${toUser.name} ${amtText} in ${access.group.name}. Settle outside (cash/bank) and tap Confirm Receipt in XpenseSplit.`;
        }

        const now = new Date().toISOString();
        await env.DB.prepare(
          `INSERT INTO payment_reminders
           (id, group_id, target_user_id, from_user_id, to_user_id, kind, amount_cents, message, channel, sent_by, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'manual', ?, ?)`
        )
          .bind(
            crypto.randomUUID(),
            groupId,
            targetUserId,
            fromUserId,
            toUserId,
            kind,
            amountCents,
            message,
            currentUser.id,
            now
          )
          .run();

        let emailSent = false;
        const canEmail =
          !emailRecipient.isGuest &&
          Boolean(emailRecipient.email) &&
          emailRecipient.email.includes('@') &&
          !emailRecipient.email.endsWith('@guest.xpensesplit.local');
        if (canEmail) {
          const emailRes = await sendResendEmail(env, {
            to: [emailRecipient.email],
            subject,
            text: `Hi ${emailRecipient.name},\n\n${message}`,
            html: `<p>Hi ${escapeHtml(emailRecipient.name)},</p><p>${escapeHtml(message)}</p>`,
          }).catch(() => ({ ok: false }));
          emailSent = emailRes.ok;
        }

        return json({ sent: true, emailSent }, 201);
      }

      const dismissReminderMatch = path.match(/^\/api\/reminders\/([^/]+)\/dismiss$/);
      if (dismissReminderMatch && method === 'POST') {
        const reminderId = dismissReminderMatch[1];
        const now = new Date().toISOString();
        await env.DB.prepare(
          `UPDATE payment_reminders
           SET dismissed_at = ?
           WHERE id = ? AND target_user_id = ? AND dismissed_at IS NULL`
        )
          .bind(now, reminderId, currentUser.id)
          .run();
        return json({ dismissed: true });
      }

      const recPostMatch = path.match(/^\/api\/groups\/([^/]+)\/recurring\/([^/]+)\/post$/);
      if (recPostMatch && method === 'POST') {
        const [, groupId, billId] = recPostMatch;
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access || !access.isMember) {
          return errorJson('You do not have access to this group.', 403);
        }
        if (access.group.status === 'completed') {
          return errorJson('This group is completed.', 403);
        }
        const bill = await env.DB.prepare(
          'SELECT * FROM recurring_bills WHERE id = ? AND group_id = ? AND active = 1'
        )
          .bind(billId, groupId)
          .first<RecurringBillRow>();
        if (!bill) return errorJson('Recurring bill not found.', 404);

        const body = await readBody<{
          description?: string;
          amountCents?: number;
          splits?: Array<{ userId: string; shareCents: number }>;
        }>(request);

        let splits: Array<{ userId: string; shareCents: number }> = [];
        try {
          splits = body?.splits ?? (JSON.parse(bill.splits_json) as Array<{ userId: string; shareCents: number }>);
        } catch {
          splits = [];
        }
        const description = body?.description?.trim() || bill.description;
        const amountCents = body?.amountCents ? Math.round(body.amountCents) : bill.amount_cents;
        if (amountCents <= 0 || splits.length === 0) {
          return errorJson('Invalid amount or split configuration.');
        }
        const splitSum = splits.reduce((acc, s) => acc + s.shareCents, 0);
        if (splitSum !== amountCents) {
          return errorJson('Split shares must equal total amount.');
        }

        const expenseId = crypto.randomUUID();
        const today = new Date().toISOString().slice(0, 10);
        const now = new Date().toISOString();
        const nextDue = computeNextDueDate(bill.next_due_date, bill.frequency, bill.schedule_rule, true);

        await env.DB.batch([
          env.DB.prepare(
            `INSERT INTO expenses
             (id, group_id, description, amount_cents, paid_by, split_type, category, created_by, expense_date, created_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
          ).bind(
            expenseId,
            groupId,
            description,
            amountCents,
            bill.paid_by,
            bill.split_type,
            bill.category,
            currentUser.id,
            today,
            now
          ),
          ...splits.map((s) =>
            env.DB.prepare(
              'INSERT INTO expense_splits (id, expense_id, user_id, share_cents) VALUES (?, ?, ?, ?)'
            ).bind(crypto.randomUUID(), expenseId, s.userId, s.shareCents)
          ),
          env.DB.prepare(
            'UPDATE recurring_bills SET amount_cents = ?, description = ?, splits_json = ?, next_due_date = ?, last_notified_date = NULL WHERE id = ?'
          ).bind(amountCents, description, JSON.stringify(splits), nextDue, bill.id),
        ]);

        return json({ expenseId, nextDueDate: nextDue }, 201);
      }

      const recSkipMatch = path.match(/^\/api\/groups\/([^/]+)\/recurring\/([^/]+)\/skip$/);
      if (recSkipMatch && method === 'POST') {
        const [, groupId, billId] = recSkipMatch;
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access || !access.isMember) {
          return errorJson('You do not have access to this group.', 403);
        }
        const bill = await env.DB.prepare(
          'SELECT * FROM recurring_bills WHERE id = ? AND group_id = ? AND active = 1'
        )
          .bind(billId, groupId)
          .first<RecurringBillRow>();
        if (!bill) return errorJson('Recurring bill not found.', 404);

        const nextDue = computeNextDueDate(bill.next_due_date, bill.frequency, bill.schedule_rule, true);
        await env.DB.prepare(
          'UPDATE recurring_bills SET next_due_date = ?, last_notified_date = NULL WHERE id = ?'
        )
          .bind(nextDue, bill.id)
          .run();
        return json({ nextDueDate: nextDue });
      }

      const recItemMatch = path.match(/^\/api\/groups\/([^/]+)\/recurring\/([^/]+)$/);
      if (recItemMatch && method === 'DELETE') {
        const [, groupId, billId] = recItemMatch;
        const access = await getGroupAccess(env.DB, groupId, currentUser.id);
        if (!access || !access.isMember) {
          return errorJson('You do not have access to this group.', 403);
        }
        await env.DB.prepare(
          'UPDATE recurring_bills SET active = 0 WHERE id = ? AND group_id = ?'
        )
          .bind(billId, groupId)
          .run();
        return json({ deleted: true });
      }

      return errorJson('Route not found.', 404);
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Internal server error';
      return errorJson(message, 500);
    }
  },

  async scheduled(_event: ScheduledEvent, env: Env): Promise<void> {
    if (!env.RESEND_API_KEY) return;
    const today = new Date().toISOString().slice(0, 10);
    const dueBills = await env.DB.prepare(
      `SELECT rb.*, g.name AS group_name, g.currency AS group_currency, g.status AS group_status
       FROM recurring_bills rb
       JOIN groups g ON g.id = rb.group_id
       WHERE rb.active = 1
         AND COALESCE(g.status, 'active') != 'completed'
         AND COALESCE(g.archived, 0) = 0
         AND rb.next_due_date <= ?
         AND (rb.last_notified_date IS NULL OR rb.last_notified_date < rb.next_due_date)`
    )
      .bind(today)
      .all<RecurringBillRow & { group_name: string; group_currency: string }>();

    for (const bill of dueBills.results) {
      let splits: Array<{ userId: string; shareCents: number }> = [];
      try {
        splits = JSON.parse(bill.splits_json) as Array<{ userId: string; shareCents: number }>;
      } catch {
        splits = [];
      }
      const userIds = Array.from(new Set([bill.paid_by, ...splits.filter((s) => s.shareCents > 0).map((s) => s.userId)]));
      if (userIds.length === 0) continue;

      const placeholders = userIds.map(() => '?').join(', ');
      const usersRes = await env.DB.prepare(
        `SELECT id, name, email, upi_id AS upiId, COALESCE(is_guest, 0) AS isGuest FROM users WHERE id IN (${placeholders}) AND password_hash != 'DELETED'`
      )
        .bind(...userIds)
        .all<PublicUser>();

      const payer = usersRes.results.find((u) => u.id === bill.paid_by);
      const amtStr = (bill.amount_cents / 100).toFixed(2);
      const sym = bill.group_currency === 'INR' ? '₹' : `${bill.group_currency} `;
      const emails = usersRes.results
        .filter((u) => !u.isGuest && u.email.includes('@') && !u.email.endsWith('@guest.xpensesplit.local'))
        .map((u) => u.email);
      if (emails.length === 0) continue;

      const upiLine = payer?.upiId ? `\nPay via UPI (${payer.name}): ${payer.upiId}` : '';
      const sent = await sendResendEmail(env, {
        to: emails,
        subject: `Due Reminder: ${bill.description} (${sym}${amtStr}) in ${bill.group_name}`,
        text: `Hi team,\n\nYour recurring bill "${bill.description}" (${sym}${amtStr}) in "${bill.group_name}" is due (${bill.next_due_date}).\nPaid by: ${payer?.name || 'Member'}${upiLine}\n\nOpen XpenseSplit to confirm & Post in 1 tap (or edit the amount if the subscription rate changed).`,
        html: `<p>Hi team,</p><p>Your recurring bill <strong>${escapeHtml(bill.description)}</strong> (<strong>${sym}${amtStr}</strong>) in <strong>${escapeHtml(bill.group_name)}</strong> is due (<strong>${escapeHtml(bill.next_due_date)}</strong>).</p><p>Paid by: <strong>${escapeHtml(payer?.name || 'Member')}</strong>${payer?.upiId ? `<br/>UPI ID: <strong>${escapeHtml(payer.upiId)}</strong>` : ''}</p><p>Open <strong>XpenseSplit</strong> to confirm &amp; Post in 1 tap (or edit the amount if your plan rate changed).</p>`,
      });

      if (sent.ok) {
        await env.DB.prepare('UPDATE recurring_bills SET last_notified_date = ? WHERE id = ?')
          .bind(bill.next_due_date, bill.id)
          .run();
      }
    }

    // Auto-remind unpaid debts older than 48 hours with no receipt confirmation yet
    const cutoff48h = new Date(Date.now() - 48 * 60 * 60 * 1000).toISOString();
    const staleGroups = await env.DB.prepare(
      `SELECT g.id, g.name, g.currency
       FROM groups g
       JOIN expenses e ON e.group_id = g.id
       WHERE COALESCE(g.status, 'active') != 'completed'
         AND COALESCE(g.archived, 0) = 0
       GROUP BY g.id
       HAVING MAX(e.created_at) <= ?
       LIMIT 15`
    )
      .bind(cutoff48h)
      .all<{ id: string; name: string; currency: string }>();

    let autoEmailsSent = 0;
    for (const g of staleGroups.results) {
      if (autoEmailsSent >= 10) break;
      const details = await loadGroupDetails(env.DB, g.id);
      if (!details || details.simplifiedDebts.length === 0) continue;

      const memberById = new Map(details.members.map((m) => [m.id, m]));
      for (const debt of details.simplifiedDebts) {
        if (autoEmailsSent >= 10) break;
        const recentReminder = await env.DB.prepare(
          `SELECT id FROM payment_reminders
           WHERE group_id = ?
             AND from_user_id = ?
             AND to_user_id = ?
             AND kind = 'due_reminder'
             AND created_at > ?
           LIMIT 1`
        )
          .bind(g.id, debt.fromUserId, debt.toUserId, cutoff48h)
          .first<{ id: string }>();
        if (recentReminder) continue;

        const fromUser = memberById.get(debt.fromUserId);
        const toUser = memberById.get(debt.toUserId);
        if (
          !fromUser ||
          !toUser ||
          fromUser.isGuest ||
          !fromUser.email.includes('@') ||
          fromUser.email.endsWith('@guest.xpensesplit.local')
        ) {
          continue;
        }

        const amtText = formatCurrencyText(debt.amountCents, g.currency);
        const message = toUser.upiId
          ? `Friendly reminder: You owe ${toUser.name} ${amtText} in ${g.name}. Pay via UPI (${toUser.upiId}) and confirm receipt in XpenseSplit.`
          : `Friendly reminder: You owe ${toUser.name} ${amtText} in ${g.name}. Settle outside and confirm receipt in XpenseSplit.`;

        const nowIso = new Date().toISOString();
        await env.DB.prepare(
          `INSERT INTO payment_reminders
           (id, group_id, target_user_id, from_user_id, to_user_id, kind, amount_cents, message, channel, sent_by, created_at)
           VALUES (?, ?, ?, ?, ?, 'due_reminder', ?, ?, 'auto_cron', ?, ?)`
        )
          .bind(
            crypto.randomUUID(),
            g.id,
            debt.fromUserId,
            debt.fromUserId,
            debt.toUserId,
            debt.amountCents,
            message,
            debt.toUserId,
            nowIso
          )
          .run();

        await sendResendEmail(env, {
          to: [fromUser.email],
          subject: `Pending Settlement: ${amtText} for ${g.name}`,
          text: `Hi ${fromUser.name},\n\n${message}`,
          html: `<p>Hi ${escapeHtml(fromUser.name)},</p><p>${escapeHtml(message)}</p>`,
        }).catch(() => ({ ok: false }));

        autoEmailsSent++;
      }
    }
  },
};
