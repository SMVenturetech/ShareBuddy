import {
  generateOtpCode,
  hashPassword,
  hashResetOtp,
  signJwt,
  verifyJwt,
  verifyPassword,
  verifyResetOtp,
} from './auth';
import { computeMemberBalances, simplifyDebts } from './balances';
import {
  Env,
  ExpenseRow,
  ExpenseSplitRow,
  GroupRow,
  PasswordResetRow,
  PublicUser,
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
  if (!env.RESEND_API_KEY) {
    return {
      ok: false,
      error:
        'Email verification service is not configured on the server yet. Add RESEND_API_KEY in GitHub Secrets and re-run Deploy Cloudflare Backend.',
    };
  }

  const from = env.RESEND_FROM?.trim() || 'XpenseSplit <onboarding@resend.dev>';
  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${env.RESEND_API_KEY}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      from,
      to: [params.toEmail],
      subject: params.subject,
      text: `Hi ${params.userName},\n\n${params.introText} ${params.otp}\n\nThis code expires in 15 minutes. ${params.ignoreNote}`,
      html: `<p>Hi ${escapeHtml(params.userName)},</p><p>${escapeHtml(params.introText)}</p><p style="font-size:24px;font-weight:700;letter-spacing:4px;">${params.otp}</p><p>This code expires in 15 minutes. ${escapeHtml(params.ignoreNote)}</p>`,
    }),
  });

  if (!res.ok) {
    const detail = await res.text().catch(() => '');
    return {
      ok: false,
      error: `Failed to send verification email (${res.status}). ${detail}`.trim(),
    };
  }
  return { ok: true };
}

async function authenticate(request: Request, env: Env): Promise<PublicUser | null> {
  const authHeader = request.headers.get('Authorization') ?? '';
  if (!authHeader.startsWith('Bearer ')) return null;
  const token = authHeader.slice(7).trim();
  if (!token) return null;

  const payload = await verifyJwt(token, env.JWT_SECRET);
  if (!payload) return null;

  const user = await env.DB.prepare(
    "SELECT id, name, email, avatar_data AS avatarData FROM users WHERE id = ? AND password_hash != 'DELETED'"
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
      splitType: 'equal' | 'exact' | 'percentage';
      category: string;
      expenseDate: string;
      splits: Array<{ userId: string; shareCents: number }>;
    }
> {
  const body = await readBody<{
    description?: string;
    amountCents?: number;
    paidBy?: string;
    splitType?: 'equal' | 'exact' | 'percentage';
    category?: string;
    expenseDate?: string;
    splits?: Array<{ userId: string; shareCents: number }>;
  }>(request);

  const description = body?.description?.trim() ?? '';
  const amountCents = Math.round(body?.amountCents ?? 0);
  const paidBy = body?.paidBy ?? '';
  const splitType = body?.splitType ?? 'equal';
  const category = body?.category?.trim() || 'Other';
  const expenseDate = body?.expenseDate?.trim() || new Date().toISOString().slice(0, 10);
  const splits = body?.splits ?? [];

  if (!description) return { error: 'Description is required.' };
  if (amountCents <= 0) return { error: 'Amount must be greater than zero.' };
  if (!['equal', 'exact', 'percentage'].includes(splitType)) {
    return { error: 'Invalid split type.' };
  }
  if (!(await isGroupMember(db, groupId, paidBy))) {
    return { error: 'Payer must be a member of the group.' };
  }
  if (splits.length === 0) {
    return { error: 'At least one split participant is required.' };
  }

  const memberRows = await db
    .prepare('SELECT user_id FROM group_members WHERE group_id = ?')
    .bind(groupId)
    .all<{ user_id: string }>();
  const memberSet = new Set(memberRows.results.map((r) => r.user_id));

  let splitSum = 0;
  for (const s of splits) {
    if (!memberSet.has(s.userId)) {
      return { error: 'All split participants must be members of the group.' };
    }
    if (!Number.isInteger(s.shareCents) || s.shareCents < 0) {
      return { error: 'Split shares must be non-negative integer cents.' };
    }
    splitSum += s.shareCents;
  }
  if (splitSum !== amountCents) {
    return { error: `Split shares (${splitSum}) must equal total amount (${amountCents}).` };
  }

  return {
    description,
    amountCents,
    paidBy,
    splitType,
    category,
    expenseDate,
    splits,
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
      `SELECT u.id, u.name, u.email, u.avatar_data AS avatarData
       FROM group_members gm
       JOIN users u ON u.id = gm.user_id
       WHERE gm.group_id = ?
       ORDER BY u.name ASC`
    )
    .bind(groupId)
    .all<PublicUser>();
  const members = membersRes.results;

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
  if (expenses.length > 0) {
    const placeholders = expenses.map(() => '?').join(', ');
    const splitsRes = await db
      .prepare(`SELECT * FROM expense_splits WHERE expense_id IN (${placeholders})`)
      .bind(...expenses.map((e) => e.id))
      .all<ExpenseSplitRow>();
    splits = splitsRes.results;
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

  const balances = computeMemberBalances(members, expenses, splits, settlements);
  const simplifiedDebts = simplifyDebts(balances);

  const memberNameById = new Map(members.map((m) => [m.id, m.name]));
  const splitsByExpense = new Map<string, ExpenseSplitRow[]>();
  for (const s of splits) {
    const list = splitsByExpense.get(s.expense_id) ?? [];
    list.push(s);
    splitsByExpense.set(s.expense_id, list);
  }

  const enrichedExpenses = expenses.map((e) => ({
    id: e.id,
    groupId: e.group_id,
    description: e.description,
    amountCents: e.amount_cents,
    paidBy: e.paid_by,
    paidByName: memberNameById.get(e.paid_by) ?? 'Unknown',
    splitType: e.split_type,
    category: e.category,
    expenseDate: e.expense_date,
    createdAt: e.created_at,
    splits: (splitsByExpense.get(e.id) ?? []).map((s) => ({
      userId: s.user_id,
      userName: memberNameById.get(s.user_id) ?? 'Unknown',
      shareCents: s.share_cents,
    })),
  }));

  const enrichedSettlements = settlements.map((s) => ({
    id: s.id,
    groupId: s.group_id,
    fromUserId: s.from_user_id,
    fromUserName: memberNameById.get(s.from_user_id) ?? 'Unknown',
    toUserId: s.to_user_id,
    toUserName: memberNameById.get(s.to_user_id) ?? 'Unknown',
    amountCents: s.amount_cents,
    note: s.note,
    createdAt: s.created_at,
  }));

  return {
    group: {
      id: group.id,
      name: group.name,
      currency: group.currency,
      inviteCode: group.invite_code,
      createdBy: group.created_by,
      createdByName: memberNameById.get(group.created_by) ?? 'Creator',
      status: group.status || 'active',
      completedAt: group.completed_at ?? null,
      completedBy: group.completed_by ?? null,
      completedByName: group.completed_by ? memberNameById.get(group.completed_by) ?? null : null,
      createdAt: group.created_at,
    },
    members,
    expenses: enrichedExpenses,
    settlements: enrichedSettlements,
    balances,
    simplifiedDebts,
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
        }>(request);
        const name = body?.name?.trim() ?? '';
        const email = body?.email?.trim().toLowerCase() ?? '';
        const password = body?.password ?? '';
        const otp = body?.otp?.trim() ?? '';

        if (name.length < 2) return errorJson('Name must be at least 2 characters.');
        if (!email.includes('@')) return errorJson('Please provide a valid email address.');
        if (password.length < 6) return errorJson('Password must be at least 6 characters.');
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
            'INSERT INTO users (id, name, email, password_hash, created_at) VALUES (?, ?, ?, ?, ?)'
          ).bind(id, name, email, passwordHash, now),
        ]);

        const user: PublicUser = { id, name, email, avatarData: null };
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

        const userRow = await env.DB.prepare('SELECT * FROM users WHERE email = ?')
          .bind(email)
          .first<UserRow>();
        if (!userRow || !(await verifyPassword(password, userRow.password_hash))) {
          return errorJson('Invalid email or password.', 401);
        }

        const user: PublicUser = {
          id: userRow.id,
          name: userRow.name,
          email: userRow.email,
          avatarData: userRow.avatar_data ?? null,
        };
        const token = await signJwt(user, env.JWT_SECRET);
        return json({ token, user });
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
        const body = await readBody<{ name?: string; avatarData?: string | null }>(request);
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

        await env.DB.prepare('UPDATE users SET name = ?, avatar_data = ? WHERE id = ?')
          .bind(name, avatarData, currentUser.id)
          .run();

        const updated: PublicUser = {
          id: currentUser.id,
          name,
          email: currentUser.email,
          avatarData,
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
            "UPDATE users SET name = 'Deleted User', email = ?, password_hash = 'DELETED' WHERE id = ?"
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
            const myBalance =
              details?.balances.find((b) => b.userId === currentUser.id)?.netCents ?? 0;
            const totalGroupSpendCents = (details?.expenses ?? []).reduce(
              (acc, e) => acc + e.amountCents,
              0
            );
            const myShareCents = (details?.expenses ?? []).reduce((acc, e) => {
              const s = e.splits.find((sp) => sp.userId === currentUser.id);
              return acc + (s?.shareCents ?? 0);
            }, 0);
            const myPaidCents = (details?.expenses ?? [])
              .filter((e) => e.paidBy === currentUser.id)
              .reduce((acc, e) => acc + e.amountCents, 0);

            return {
              id: g.id,
              name: g.name,
              currency: g.currency,
              inviteCode: g.invite_code,
              createdBy: g.created_by,
              status: g.status || 'active',
              completedAt: g.completed_at ?? null,
              completedBy: g.completed_by ?? null,
              createdAt: g.created_at,
              memberCount: details?.members.length ?? 1,
              myNetCents: myBalance,
              totalGroupSpendCents,
              myShareCents,
              myPaidCents,
              members: (details?.members ?? []).map((m) => ({
                id: m.id,
                name: m.name,
                email: m.email,
                avatarData: m.avatarData ?? null,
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
          currency: string;
          status: string;
          totalGroupSpendCents: number;
          myShareCents: number;
          myPaidCents: number;
          memberCount: number;
          avgPerHeadCents: number;
        }> = [];
        const friendNetMap = new Map<
          string,
          {
            userId: string;
            name: string;
            email: string;
            avatarData: string | null;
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
          const myNet = details.balances.find((b) => b.userId === currentUser.id)?.netCents ?? 0;
          if (myNet > 0) totalOwedToYouCents += myNet;
          if (myNet < 0) totalYouOweCents += -myNet;
          perCurrency.set(g.currency, (perCurrency.get(g.currency) ?? 0) + myNet);

          const groupTotal = details.expenses.reduce((acc, e) => acc + e.amountCents, 0);
          const groupMyShare = details.expenses.reduce((acc, e) => {
            const s = e.splits.find((sp) => sp.userId === currentUser.id);
            return acc + (s?.shareCents ?? 0);
          }, 0);
          const groupMyPaid = details.expenses
            .filter((e) => e.paidBy === currentUser.id)
            .reduce((acc, e) => acc + e.amountCents, 0);

          totalMySpentCents += groupMyShare;
          totalMyPaidCents += groupMyPaid;

          const memberCount = details.members.length || 1;
          groupSpendStats.push({
            groupId: g.id,
            groupName: g.name,
            currency: g.currency,
            status: g.status || 'active',
            totalGroupSpendCents: groupTotal,
            myShareCents: groupMyShare,
            myPaidCents: groupMyPaid,
            memberCount,
            avgPerHeadCents: Math.round(groupTotal / memberCount),
          });

          for (const m of details.members) {
            if (m.id === currentUser.id) continue;
            if (!friendNetMap.has(m.id)) {
              friendNetMap.set(m.id, {
                userId: m.id,
                name: m.name,
                email: m.email,
                avatarData: m.avatarData ?? null,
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

          for (const e of details.expenses.slice(0, 50)) {
            const myShare = e.splits
              .filter((s) => s.userId === currentUser.id)
              .reduce((acc, s) => acc + s.shareCents, 0);
            let impactType: 'lent' | 'borrowed' | 'not_involved' = 'not_involved';
            let impactCents = 0;
            if (e.paidBy === currentUser.id) {
              const lent = e.splits
                .filter((s) => s.userId !== currentUser.id)
                .reduce((acc, s) => acc + s.shareCents, 0);
              if (lent > 0) {
                impactType = 'lent';
                impactCents = lent;
              }
            } else if (myShare > 0) {
              impactType = 'borrowed';
              impactCents = myShare;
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

        recentActivity.sort((a, b) => b.createdAt.localeCompare(a.createdAt));

        return json({
          totalOwedToYouCents,
          totalYouOweCents,
          netCents: totalOwedToYouCents - totalYouOweCents,
          totalMySpentCents,
          totalMyPaidCents,
          groupSpendStats,
          currencyTotals: Object.fromEntries(perCurrency.entries()),
          friendBalances: Array.from(friendNetMap.values()),
          recentActivity: recentActivity.slice(0, 200),
        });
      }

      if (method === 'POST' && path === '/api/groups') {
        const body = await readBody<{ name?: string; currency?: string }>(request);
        const name = body?.name?.trim() ?? '';
        const currency = (body?.currency?.trim().toUpperCase() || 'INR').slice(0, 5);

        if (name.length < 2) return errorJson('Group name must be at least 2 characters.');

        const groupId = crypto.randomUUID();
        const inviteCode = generateInviteCode();
        const now = new Date().toISOString();

        await env.DB.batch([
          env.DB.prepare(
            'INSERT INTO groups (id, name, currency, invite_code, created_by, created_at) VALUES (?, ?, ?, ?, ?, ?)'
          ).bind(groupId, name, currency, inviteCode, currentUser.id, now),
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
          "UPDATE groups SET status = 'active', completed_at = NULL, completed_by = NULL WHERE id = ?"
        )
          .bind(groupId)
          .run();

        return json({ status: 'active' });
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
          "SELECT id, name, email, avatar_data AS avatarData FROM users WHERE email = ? AND password_hash != 'DELETED'"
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

        const expenseId = crypto.randomUUID();
        const now = new Date().toISOString();

        const statements: D1PreparedStatement[] = [
          env.DB.prepare(
            `INSERT INTO expenses
             (id, group_id, description, amount_cents, paid_by, split_type, category, created_by, expense_date, created_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
          ).bind(
            expenseId,
            groupId,
            validated.description,
            validated.amountCents,
            validated.paidBy,
            validated.splitType,
            validated.category,
            currentUser.id,
            validated.expenseDate,
            now
          ),
          ...validated.splits.map((s) =>
            env.DB.prepare(
              'INSERT INTO expense_splits (id, expense_id, user_id, share_cents) VALUES (?, ?, ?, ?)'
            ).bind(crypto.randomUUID(), expenseId, s.userId, s.shareCents)
          ),
        ];

        await env.DB.batch(statements);
        return json({ expenseId }, 201);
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
             SET description = ?, amount_cents = ?, paid_by = ?, split_type = ?, category = ?, expense_date = ?
             WHERE id = ? AND group_id = ?`
          ).bind(
            validated.description,
            validated.amountCents,
            validated.paidBy,
            validated.splitType,
            validated.category,
            validated.expenseDate,
            expenseId,
            groupId
          ),
          env.DB.prepare('DELETE FROM expense_splits WHERE expense_id = ?').bind(expenseId),
          ...validated.splits.map((s) =>
            env.DB.prepare(
              'INSERT INTO expense_splits (id, expense_id, user_id, share_cents) VALUES (?, ?, ?, ?)'
            ).bind(crypto.randomUUID(), expenseId, s.userId, s.shareCents)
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
          note?: string;
        }>(request);

        const fromUserId = body?.fromUserId ?? '';
        const toUserId = body?.toUserId ?? '';
        const amountCents = Math.round(body?.amountCents ?? 0);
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
           (id, group_id, from_user_id, to_user_id, amount_cents, note, created_by, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?)`
        )
          .bind(settlementId, groupId, fromUserId, toUserId, amountCents, note, currentUser.id, now)
          .run();

        return json({ settlementId }, 201);
      }

      return errorJson('Route not found.', 404);
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Internal server error';
      return errorJson(message, 500);
    }
  },
};
