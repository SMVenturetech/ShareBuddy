import {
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
  settlements: SettlementRow[]
): MemberBalance[] {
  const netByUser = new Map<string, number>();
  for (const m of members) {
    netByUser.set(m.id, 0);
  }

  for (const exp of expenses) {
    netByUser.set(exp.paid_by, (netByUser.get(exp.paid_by) ?? 0) + exp.amount_cents);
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
