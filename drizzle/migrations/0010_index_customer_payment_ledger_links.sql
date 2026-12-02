CREATE INDEX customer_opening_balances_customer_id_idx ON public.customer_opening_balances (customer_id);
CREATE INDEX payments_customer_id_idx ON public.payments (customer_id);
CREATE INDEX payments_order_id_idx ON public.payments (order_id);
CREATE INDEX customer_payment_allocations_order_id_idx ON public.customer_payment_allocations (order_id);
CREATE INDEX customer_payment_allocations_opening_balance_id_idx ON public.customer_payment_allocations (opening_balance_id);