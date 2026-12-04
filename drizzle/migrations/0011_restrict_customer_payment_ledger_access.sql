REVOKE ALL ON TABLE public.customer_opening_balances, public.payments, public.customer_payment_allocations FROM anon, authenticated;
GRANT SELECT ON TABLE public.customer_opening_balances, public.payments, public.customer_payment_allocations TO authenticated;
GRANT ALL ON TABLE public.customer_opening_balances, public.payments, public.customer_payment_allocations TO service_role;
DO $access_check$
BEGIN
  IF has_table_privilege('anon','public.payments','SELECT')
     OR has_table_privilege('anon','public.customer_opening_balances','SELECT')
     OR has_table_privilege('anon','public.customer_payment_allocations','SELECT') THEN
    RAISE EXCEPTION 'Anonymous read access remains on a private ledger table';
  END IF;
  IF has_table_privilege('authenticated','public.payments','INSERT')
     OR has_table_privilege('authenticated','public.payments','UPDATE')
     OR has_table_privilege('authenticated','public.payments','DELETE')
     OR has_table_privilege('authenticated','public.customer_opening_balances','INSERT')
     OR has_table_privilege('authenticated','public.customer_opening_balances','UPDATE')
     OR has_table_privilege('authenticated','public.customer_opening_balances','DELETE')
     OR has_table_privilege('authenticated','public.customer_payment_allocations','INSERT')
     OR has_table_privilege('authenticated','public.customer_payment_allocations','UPDATE')
     OR has_table_privilege('authenticated','public.customer_payment_allocations','DELETE') THEN
    RAISE EXCEPTION 'Direct write access remains on an immutable ledger table';
  END IF;
  IF NOT has_table_privilege('authenticated','public.payments','SELECT')
     OR NOT has_table_privilege('authenticated','public.customer_opening_balances','SELECT')
     OR NOT has_table_privilege('authenticated','public.customer_payment_allocations','SELECT') THEN
    RAISE EXCEPTION 'Signed-in read access is missing from a ledger table';
  END IF;
END;
$access_check$;