import {
  ExpensePayerRow,
  ExpenseRow,
  ExpenseSplitRow,
  MemberBalance,
  PublicUser,
  SettlementRow,
  SimplifiedDebt,
} from './types';

/**
 * Computes each member's net balance in cents:
 *   positive => others owe this member
 *   negative => this member owes others
 */
export function computeMemberBalances(
  members: PublicUser[],
  expenses: ExpenseRow[],
  splits: ExpenseSplitRow[],
  settlements: SettlementRow[],
  expensePayers: ExpensePayerRow[] = []
): MemberBalance[] {
  const netByUser = new Map<string, number>();
  for (const m of members) {
    netByUser.set(m.id, 0);
  }

  const payersByExpense = new Map<string, ExpensePayerRow[]>();
  for (const p of expensePayers) {
    const list = payersByExpense.get(p.expense_id) ?? [];
    list.push(p);
    payersByExpense.set(p.expense_id, list);
  }

  for (const exp of expenses) {
    const ep = payersByExpense.get(exp.id);
    if (ep && ep.length > 0) {
      for (const p of ep) {
        netByUser.set(p.user_id, (netByUser.get(p.user_id) ?? 0) + p.paid_cents);
      }
    } else {
      netByUser.set(exp.paid_by, (netByUser.get(exp.paid_by) ?? 0) + exp.amount_cents);
    }
  }

  for (const sp of splits) {
    netByUser.set(sp.user_id, (netByUser.get(sp.user_id) ?? 0) - sp.share_cents);
  }

  for (const st of settlements) {
    netByUser.set(st.from_user_id, (netByUser.get(st.from_user_id) ?? 0) + st.amount_cents);
    netByUser.set(st.to_user_id, (netByUser.get(st.to_user_id) ?? 0) - st.amount_cents);
  }

  return members.map((m) => ({
    userId: m.id,
    name: m.name,
    email: m.email,
    netCents: netByUser.get(m.id) ?? 0,
  }));
}

/**
 * Greedy debt simplification algorithm: minimizes the number of transfers
 * needed to settle all group balances.
 */
export function simplifyDebts(balances: MemberBalance[]): SimplifiedDebt[] {
  const creditors = balances
    .filter((b) => b.netCents > 0)
    .map((b) => ({ ...b }))
    .sort((a, b) => b.netCents - a.netCents);

  const debtors = balances
    .filter((b) => b.netCents < 0)
    .map((b) => ({ ...b, oweCents: -b.netCents }))
    .sort((a, b) => b.oweCents - a.oweCents);

  const debts: SimplifiedDebt[] = [];
  let i = 0;
  let j = 0;

  while (i < debtors.length && j < creditors.length) {
    const debtor = debtors[i];
    const creditor = creditors[j];
    const transfer = Math.min(debtor.oweCents, creditor.netCents);

    if (transfer > 0) {
      debts.push({
        fromUserId: debtor.userId,
        fromUserName: debtor.name,
        toUserId: creditor.userId,
        toUserName: creditor.name,
        amountCents: transfer,
      });
    }

    debtor.oweCents -= transfer;
    creditor.netCents -= transfer;

    if (debtor.oweCents === 0) i++;
    if (creditor.netCents === 0) j++;
  }

  return debts;
}

/**
 * Rolls up net balances per familyGroup (couples/families sharing one wallet)
 * before running greedy debt simplification. Ungrouped members stay solo.
 */
export function simplifyDebtsByFamily(
  balances: MemberBalance[],
  members: PublicUser[],
  creatorId?: string
): SimplifiedDebt[] {
  const memberById = new Map(members.map((m) => [m.id, m]));
  type Bucket = {
    key: string;
    familyName: string | null;
    netCents: number;
    items: MemberBalance[];
  };

  const buckets = new Map<string, Bucket>();
  for (const b of balances) {
    const m = memberById.get(b.userId);
    const fam = m?.familyGroup?.trim() || null;
    const key = fam ? `family:${fam.toLowerCase()}` : `user:${b.userId}`;
    const existing = buckets.get(key);
    if (existing) {
      existing.netCents += b.netCents;
      existing.items.push(b);
    } else {
      buckets.set(key, {
        key,
        familyName: fam,
        netCents: b.netCents,
        items: [b],
      });
    }
  }

  const pickRep = (bucket: Bucket, preferCreditor: boolean): MemberBalance => {
    const sorted = [...bucket.items].sort((a, b) => {
      const ma = memberById.get(a.userId);
      const mb = memberById.get(b.userId);
      if (preferCreditor) {
        const aUpi = ma?.upiId ? 1 : 0;
        const bUpi = mb?.upiId ? 1 : 0;
        if (aUpi !== bUpi) return bUpi - aUpi;
      }
      if (creatorId) {
        if (a.userId === creatorId && b.userId !== creatorId) return -1;
        if (b.userId === creatorId && a.userId !== creatorId) return 1;
      }
      return preferCreditor ? b.netCents - a.netCents : a.netCents - b.netCents;
    });
    return sorted[0];
  };

  const creditors = Array.from(buckets.values())
    .filter((b) => b.netCents > 0)
    .map((b) => ({ bucket: b, rep: pickRep(b, true), rem: b.netCents }))
    .sort((a, b) => b.rem - a.rem);

  const debtors = Array.from(buckets.values())
    .filter((b) => b.netCents < 0)
    .map((b) => ({ bucket: b, rep: pickRep(b, false), rem: -b.netCents }))
    .sort((a, b) => b.rem - a.rem);

  const debts: SimplifiedDebt[] = [];
  let i = 0;
  let j = 0;
  while (i < debtors.length && j < creditors.length) {
    const d = debtors[i];
    const c = creditors[j];
    const transfer = Math.min(d.rem, c.rem);
    if (transfer > 0) {
      debts.push({
        fromUserId: d.rep.userId,
        fromUserName: d.rep.name,
        fromFamilyName: d.bucket.familyName,
        toUserId: c.rep.userId,
        toUserName: c.rep.name,
        toFamilyName: c.bucket.familyName,
        amountCents: transfer,
      });
    }
    d.rem -= transfer;
    c.rem -= transfer;
    if (d.rem === 0) i++;
    if (c.rem === 0) j++;
  }

  return debts;
}
