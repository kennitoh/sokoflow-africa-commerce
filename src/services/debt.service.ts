import { supabase } from "@/integrations/supabase/client";
import type { Database } from "@/integrations/supabase/types";

export type DebtBalance =
  Database["public"]["Functions"]["customer_debt_balances"]["Returns"][number];

export type DebtPaymentEntry = Pick<
  Database["public"]["Tables"]["payments"]["Row"],
  | "id"
  | "amount"
  | "kind"
  | "method"
  | "mpesa_reference"
  | "note"
  | "order_id"
  | "status"
  | "voided_at"
  | "voided_reason"
  | "created_at"
>;

export type OpeningBalanceEntry = Pick<
  Database["public"]["Tables"]["customer_opening_balances"]["Row"],
  | "id"
  | "amount"
  | "balance_date"
  | "created_at"
  | "note"
  | "status"
  | "voided_at"
  | "voided_reason"
>;

export type CustomerDebtHistory = {
  payments: DebtPaymentEntry[];
  openingBalances: OpeningBalanceEntry[];
};

export type PaymentMethod = "cash" | "mpesa";

export const debtService = {
  async listBalances(): Promise<DebtBalance[]> {
    const { data, error } = await supabase.rpc("customer_debt_balances");
    if (error) throw new Error(error.message);
    return data ?? [];
  },

  async customerHistory(customerId: string): Promise<CustomerDebtHistory> {
    const [paymentsResult, openingBalancesResult] = await Promise.all([
      supabase
        .from("payments")
        .select(
          "id, amount, kind, method, mpesa_reference, note, order_id, status, voided_at, voided_reason, created_at",
        )
        .eq("customer_id", customerId)
        .order("created_at", { ascending: false }),
      supabase
        .from("customer_opening_balances")
        .select("id, amount, balance_date, created_at, note, status, voided_at, voided_reason")
        .eq("customer_id", customerId)
        .order("balance_date", { ascending: false }),
    ]);

    if (paymentsResult.error) throw new Error(paymentsResult.error.message);
    if (openingBalancesResult.error) throw new Error(openingBalancesResult.error.message);

    return {
      payments: paymentsResult.data ?? [],
      openingBalances: openingBalancesResult.data ?? [],
    };
  },

  async recordCustomerPayment(input: {
    customerId: string;
    amount: number;
    method: PaymentMethod;
    reference: string;
    idempotencyKey: string;
  }) {
    const { data, error } = await supabase.rpc("record_customer_payment", {
      p_customer_id: input.customerId,
      p_amount: input.amount,
      p_method: input.method,
      p_reference: input.reference,
      p_note: "",
      p_idempotency_key: input.idempotencyKey,
    });
    if (error) throw new Error(error.message);
    return data;
  },

  async recordOpeningBalance(input: {
    customerId: string;
    amount: number;
    balanceDate: string;
    note: string;
    idempotencyKey: string;
  }) {
    const { data, error } = await supabase.rpc("record_customer_opening_balance", {
      p_customer_id: input.customerId,
      p_amount: input.amount,
      p_balance_date: input.balanceDate,
      p_note: input.note,
      p_idempotency_key: input.idempotencyKey,
    });
    if (error) throw new Error(error.message);
    return data;
  },

  async recordOrderPayment(input: {
    orderId: string;
    amount: number;
    method: PaymentMethod;
    reference: string;
    idempotencyKey: string;
  }) {
    const { data, error } = await supabase.rpc("record_order_payment", {
      p_order_id: input.orderId,
      p_amount: input.amount,
      p_method: input.method,
      p_reference: input.reference,
      p_note: "",
      p_idempotency_key: input.idempotencyKey,
    });
    if (error) throw new Error(error.message);
    return data;
  },

  async voidCustomerPayment(paymentId: string, reason: string) {
    const { data, error } = await supabase.rpc("void_customer_payment", {
      p_payment_id: paymentId,
      p_reason: reason,
    });
    if (error) throw new Error(error.message);
    return data;
  },

  async voidOpeningBalance(openingBalanceId: string, reason: string) {
    const { data, error } = await supabase.rpc("void_customer_opening_balance", {
      p_opening_balance_id: openingBalanceId,
      p_reason: reason,
    });
    if (error) throw new Error(error.message);
    return data;
  },
};