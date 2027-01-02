export interface Env {
  DB: D1Database;
  JWT_SECRET: string;
  RESEND_API_KEY?: string;
  RESEND_FROM?: string;
  GOOGLE_CLIENT_ID?: string;
}

export interface PasswordResetRow {
  id: string;
  user_id: string;
  email: string;
  otp_hash: string;
  expires_at: string;
  attempts: number;
  used_at: string | null;
  created_at: string;
}

export interface SignupVerificationRow {
  id: string;
  email: string;
  otp_hash: string;
  expires_at: string;
  attempts: number;
  used_at: string | null;
  created_at: string;
}

export interface UserRow {
  id: string;
  name: string;
  email: string;
  password_hash: string;
  avatar_data?: string | null;
  upi_id?: string | null;
  whatsapp_phone?: string | null;
  is_guest?: number;
  guest_created_by?: string | null;
  created_at: string;
}

export interface PublicUser {
  id: string;
  name: string;
  email: string;
  avatarData?: string | null;
  upiId?: string | null;
  whatsappPhone?: string | null;
  isGuest?: boolean;
  familyGroup?: string | null;
}

export interface GroupRow {
  id: string;
  name: string;
  currency: string;
  invite_code: string;
  created_by: string;
  group_type?: string;
  trip_mode?: string;
  status?: string;
  completed_at?: string | null;
  completed_by?: string | null;
  archived?: number;
  archived_at?: string | null;
  avatar_data?: string | null;
  created_at: string;
}

export interface RecurringBillRow {
  id: string;
  group_id: string;
  description: string;
  amount_cents: number;
  paid_by: string;
  split_type: 'equal' | 'exact' | 'percentage';
  category: string;
  frequency: 'weekly' | 'monthly';
  schedule_rule: string;
  next_due_date: string;
  last_notified_date: string | null;
  splits_json: string;
  active: number;
  created_by: string;
  created_at: string;
}

export interface ExpenseRow {
  id: string;
  group_id: string;
  description: string;
  amount_cents: number;
  paid_by: string;
  split_type: 'equal' | 'exact' | 'percentage';
  split_mode?: string | null;
  adjustment_cents?: number;
  category: string;
  created_by: string;
  expense_date: string;
  created_at: string;
}

export interface ExpensePayerRow {
  id: string;
  expense_id: string;
  user_id: string;
  paid_cents: number;
}

export interface ExpenseItemRow {
  id: string;
  expense_id: string;
  name: string;
  amount_cents: number;
  shared_by_json: string;
  sort_order: number;
}

export interface ExpenseSplitRow {
  id: string;
  expense_id: string;
  user_id: string;
  share_cents: number;
}

export interface SettlementRow {
  id: string;
  group_id: string;
  from_user_id: string;
  to_user_id: string;
  amount_cents: number;
  method?: string;
  receipt_ref?: string | null;
  note: string;
  created_by: string;
  created_at: string;
}

export interface PaymentReminderRow {
  id: string;
  group_id: string;
  target_user_id: string;
  from_user_id: string;
  to_user_id: string;
  settlement_id?: string | null;
  kind: 'due_reminder' | 'settlement_confirm' | 'upi_nudge';
  amount_cents: number;
  message: string;
  channel: string;
  sent_by: string;
  dismissed_at?: string | null;
  created_at: string;
}

export interface SimplifiedDebt {
  fromUserId: string;
  fromUserName: string;
  fromFamilyName?: string | null;
  toUserId: string;
  toUserName: string;
  toFamilyName?: string | null;
  amountCents: number;
}

export interface MemberBalance {
  userId: string;
  name: string;
  email: string;
  netCents: number;
}
