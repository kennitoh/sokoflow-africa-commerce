-- Temporary database-only verification. Random test owners isolate all fixture rows from live businesses.
DO $debt_tests$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_other uuid := gen_random_uuid();
  v_customer_credit uuid;
  v_customer_split uuid;
  v_customer_overpay uuid;
  v_customer_void uuid;
  v_customer_cancel uuid;
  v_customer_order_payment uuid;
  v_customer_opening uuid;
  v_customer_concurrent uuid;
  v_other_customer uuid;
  v_credit_order uuid;
  v_split_old uuid;
  v_split_new uuid;
  v_overpay_order uuid;
  v_void_order uuid;
  v_cancel_order uuid;
  v_order_payment_order uuid;
  v_concurrent_order uuid;
  v_other_order uuid;
  v_payment uuid;
  v_other_payment uuid;
  v_result jsonb;
  v_total numeric;
  v_paid numeric;
  v_owed numeric;
  v_credit numeric;
  v_count integer;
  v_policy_count integer;
  v_failed boolean;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',v_owner::text,true);
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',v_owner,'role','authenticated')::text,true);

  INSERT INTO public.customers(user_id,name) VALUES (v_owner,'Debt test credit') RETURNING id INTO v_customer_credit;
  INSERT INTO public.customers(user_id,name) VALUES (v_owner,'Debt test split') RETURNING id INTO v_customer_split;
  INSERT INTO public.customers(user_id,name) VALUES (v_owner,'Debt test overpay') RETURNING id INTO v_customer_overpay;
  INSERT INTO public.customers(user_id,name) VALUES (v_owner,'Debt test void') RETURNING id INTO v_customer_void;
  INSERT INTO public.customers(user_id,name) VALUES (v_owner,'Debt test cancellation') RETURNING id INTO v_customer_cancel;
  INSERT INTO public.customers(user_id,name) VALUES (v_owner,'Debt test order payment') RETURNING id INTO v_customer_order_payment;
  INSERT INTO public.customers(user_id,name) VALUES (v_owner,'Debt test opening balance') RETURNING id INTO v_customer_opening;
  INSERT INTO public.customers(user_id,name) VALUES (v_owner,'Debt test concurrent') RETURNING id INTO v_customer_concurrent;
  INSERT INTO public.customers(user_id,name) VALUES (v_other,'Other tenant debt test') RETURNING id INTO v_other_customer;

  -- Credit sale of 500; repayment of 200 leaves 300 owed and does not change order value.
  INSERT INTO public.orders(user_id,customer_id,customer_name,subtotal,total,created_at)
  VALUES(v_owner,v_customer_credit,'Debt test credit',500,500,now()-interval '2 days') RETURNING id INTO v_credit_order;
  v_result := public.record_customer_payment(v_customer_credit,200,'cash',NULL,'first repayment','test-credit-200');
  SELECT total,amount_paid INTO v_total,v_paid FROM public.orders WHERE id=v_credit_order;
  SELECT balance_owed,account_credit INTO v_owed,v_credit FROM public.customer_debt_balances() WHERE customer_id=v_customer_credit;
  IF v_total<>500 OR v_paid<>200 OR v_owed<>300 OR v_credit<>0 THEN
    RAISE EXCEPTION 'TEST FAILED: credit sale/payment balance (total %, paid %, owed %, credit %)',v_total,v_paid,v_owed,v_credit;
  END IF;

  -- Oldest order receives repayment first.
  INSERT INTO public.orders(user_id,customer_id,customer_name,subtotal,total,created_at)
  VALUES(v_owner,v_customer_split,'Debt test split',100,100,now()-interval '3 days') RETURNING id INTO v_split_old;
  INSERT INTO public.orders(user_id,customer_id,customer_name,subtotal,total,created_at)
  VALUES(v_owner,v_customer_split,'Debt test split',200,200,now()-interval '1 day') RETURNING id INTO v_split_new;
  v_result := public.record_customer_payment(v_customer_split,150,'mpesa','TESTREF01',NULL,'test-split-150');
  SELECT amount_paid INTO v_paid FROM public.orders WHERE id=v_split_old;
  IF v_paid<>100 THEN RAISE EXCEPTION 'TEST FAILED: oldest order was not paid first'; END IF;
  SELECT amount_paid INTO v_paid FROM public.orders WHERE id=v_split_new;
  IF v_paid<>50 THEN RAISE EXCEPTION 'TEST FAILED: remaining payment allocation was not applied to the next oldest order'; END IF;

  -- Retry with the same idempotency key records exactly one payment.
  v_result := public.record_customer_payment(v_customer_split,150,'mpesa','TESTREF01',NULL,'test-split-150');
  IF coalesce((v_result->>'duplicate')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION 'TEST FAILED: repeated repayment was not identified as a duplicate';
  END IF;
  SELECT count(*) INTO v_count FROM public.payments WHERE user_id=v_owner AND idempotency_key='test-split-150';
  IF v_count<>1 THEN RAISE EXCEPTION 'TEST FAILED: repeated repayment created % payment rows',v_count; END IF;
  SELECT amount_paid INTO v_paid FROM public.orders WHERE id=v_split_new;
  IF v_paid<>50 THEN RAISE EXCEPTION 'TEST FAILED: duplicate repayment changed the order twice'; END IF;

  -- Excess repayment remains visible as customer account credit.
  INSERT INTO public.orders(user_id,customer_id,customer_name,subtotal,total)
  VALUES(v_owner,v_customer_overpay,'Debt test overpay',50,50) RETURNING id INTO v_overpay_order;
  v_result := public.record_customer_payment(v_customer_overpay,80,'bank',NULL,NULL,'test-overpay-80');
  SELECT balance_owed,account_credit INTO v_owed,v_credit FROM public.customer_debt_balances() WHERE customer_id=v_customer_overpay;
  IF v_owed<>0 OR v_credit<>30 OR (v_result->>'credit_on_account')::numeric<>30 THEN
    RAISE EXCEPTION 'TEST FAILED: overpayment credit (owed %, credit %, result %)',v_owed,v_credit,v_result;
  END IF;

  -- Voiding reverses an allocated repayment and creates an audit entry.
  INSERT INTO public.orders(user_id,customer_id,customer_name,subtotal,total)
  VALUES(v_owner,v_customer_void,'Debt test void',200,200) RETURNING id INTO v_void_order;
  v_result := public.record_customer_payment(v_customer_void,50,'cash',NULL,NULL,'test-void-50');
  v_payment := (v_result->>'payment_id')::uuid;
  PERFORM public.void_customer_payment(v_payment,'Entered against wrong customer');
  SELECT amount_paid INTO v_paid FROM public.orders WHERE id=v_void_order;
  SELECT balance_owed INTO v_owed FROM public.customer_debt_balances() WHERE customer_id=v_customer_void;
  IF v_paid<>0 OR v_owed<>200 THEN RAISE EXCEPTION 'TEST FAILED: void did not restore the customer balance'; END IF;
  SELECT count(*) INTO v_count FROM public.activity_log WHERE user_id=v_owner AND entity_id=v_payment AND action='payment_voided';
  IF v_count<>1 THEN RAISE EXCEPTION 'TEST FAILED: void audit entry missing'; END IF;

  -- Opening balance can be repaid and contributes to the same customer balance.
  v_result := public.record_customer_opening_balance(v_customer_opening,300,current_date-10,'Old notebook debt','test-opening-300');
  v_result := public.record_customer_payment(v_customer_opening,100,'cash',NULL,NULL,'test-opening-pay-100');
  SELECT balance_owed INTO v_owed FROM public.customer_debt_balances() WHERE customer_id=v_customer_opening;
  IF v_owed<>200 THEN RAISE EXCEPTION 'TEST FAILED: opening-balance repayment left % owed',v_owed; END IF;

  -- Order-specific payment, refund and voids maintain the same order total and payment status source.
  INSERT INTO public.orders(user_id,customer_id,customer_name,subtotal,total)
  VALUES(v_owner,v_customer_order_payment,'Debt test order payment',100,100) RETURNING id INTO v_order_payment_order;
  v_result := public.record_order_payment(v_order_payment_order,60,'mpesa','TESTREF02',NULL,'test-order-pay-60');
  v_result := public.record_order_refund(v_order_payment_order,10,'cash',NULL,'small refund','test-order-refund-10');
  SELECT amount_paid,total INTO v_paid,v_total FROM public.orders WHERE id=v_order_payment_order;
  IF v_paid<>50 OR v_total<>100 THEN RAISE EXCEPTION 'TEST FAILED: order refund changed totals unexpectedly'; END IF;
  v_payment := (v_result->>'payment_id')::uuid;
  PERFORM public.void_customer_payment(v_payment,'Refund entry was incorrect');
  SELECT amount_paid INTO v_paid FROM public.orders WHERE id=v_order_payment_order;
  IF v_paid<>60 THEN RAISE EXCEPTION 'TEST FAILED: voiding a refund did not restore the prior payment'; END IF;
  SELECT id INTO v_payment FROM public.payments WHERE user_id=v_owner AND idempotency_key='test-order-pay-60';
  PERFORM public.void_customer_payment(v_payment,'Payment entry was incorrect');
  SELECT amount_paid INTO v_paid FROM public.orders WHERE id=v_order_payment_order;
  IF v_paid<>0 THEN RAISE EXCEPTION 'TEST FAILED: voiding an order payment did not reverse its effect'; END IF;

  -- Part-payment on a cancelled order is excluded from debt and remains account credit.
  INSERT INTO public.orders(user_id,customer_id,customer_name,subtotal,total,amount_paid,payment_status)
  VALUES(v_owner,v_customer_cancel,'Debt test cancellation',100,100,40,'partial') RETURNING id INTO v_cancel_order;
  PERFORM public.cancel_order(v_cancel_order);
  SELECT balance_owed,account_credit INTO v_owed,v_credit FROM public.customer_debt_balances() WHERE customer_id=v_customer_cancel;
  IF v_owed<>0 OR v_credit<>40 THEN RAISE EXCEPTION 'TEST FAILED: cancelled part-payment credit (owed %, credit %)',v_owed,v_credit; END IF;

  -- The customer row lock serializes two repayments; verify the combined balance under sequential execution.
  INSERT INTO public.orders(user_id,customer_id,customer_name,subtotal,total)
  VALUES(v_owner,v_customer_concurrent,'Debt test concurrency',1000,1000) RETURNING id INTO v_concurrent_order;
  PERFORM public.record_customer_payment(v_customer_concurrent,400,'cash',NULL,NULL,'test-concurrent-a');
  PERFORM public.record_customer_payment(v_customer_concurrent,400,'cash',NULL,NULL,'test-concurrent-b');
  SELECT amount_paid INTO v_paid FROM public.orders WHERE id=v_concurrent_order;
  SELECT balance_owed INTO v_owed FROM public.customer_debt_balances() WHERE customer_id=v_customer_concurrent;
  IF v_paid<>800 OR v_owed<>200 THEN RAISE EXCEPTION 'TEST FAILED: combined repayments do not match balance'; END IF;

  -- A second tenant's customer and payment cannot be changed through owner-scoped functions.
  PERFORM set_config('request.jwt.claim.sub',v_other::text,true);
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',v_other,'role','authenticated')::text,true);
  INSERT INTO public.orders(user_id,customer_id,customer_name,subtotal,total)
  VALUES(v_other,v_other_customer,'Other tenant debt test',100,100) RETURNING id INTO v_other_order;
  v_result := public.record_customer_payment(v_other_customer,10,'cash',NULL,NULL,'test-other-payment');
  v_other_payment := (v_result->>'payment_id')::uuid;

  PERFORM set_config('request.jwt.claim.sub',v_owner::text,true);
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',v_owner,'role','authenticated')::text,true);
  v_failed := false;
  BEGIN
    PERFORM public.record_customer_payment(v_other_customer,10,'cash',NULL,NULL,'test-cross-tenant-create');
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='Customer not found' THEN v_failed:=true; ELSE RAISE; END IF;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'TEST FAILED: cross-tenant repayment was not rejected'; END IF;
  v_failed := false;
  BEGIN
    PERFORM public.void_customer_payment(v_other_payment,'Cross-tenant attempt');
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='Payment not found' THEN v_failed:=true; ELSE RAISE; END IF;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'TEST FAILED: cross-tenant payment void was not rejected'; END IF;
  SELECT count(*) INTO v_count FROM public.customer_debt_balances() WHERE customer_id=v_other_customer;
  IF v_count<>0 THEN RAISE EXCEPTION 'TEST FAILED: another tenant customer appeared in balance results'; END IF;

  -- RLS and grants are owner-only; public/anonymous callers cannot execute the financial functions.
  SELECT count(*) INTO v_policy_count FROM pg_policy
  WHERE polrelid IN ('public.payments'::regclass,'public.customer_opening_balances'::regclass,'public.customer_payment_allocations'::regclass)
    AND polcmd='r' AND pg_get_expr(polqual,polrelid)='(auth.uid() = user_id)';
  IF v_policy_count<>3 THEN RAISE EXCEPTION 'TEST FAILED: owner-only read policies are missing'; END IF;
  IF has_function_privilege('anon','public.record_customer_payment(uuid,numeric,text,text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'TEST FAILED: anonymous execution is enabled';
  END IF;
  PERFORM set_config('request.jwt.claim.sub','',true);
  PERFORM set_config('request.jwt.claims','{}',true);
  v_failed := false;
  BEGIN
    PERFORM public.record_customer_payment(v_customer_credit,1,'cash',NULL,NULL,'test-signed-out');
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='Not authenticated' THEN v_failed:=true; ELSE RAISE; END IF;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'TEST FAILED: signed-out repayment was not rejected'; END IF;

  -- Remove only rows belonging to the two random test owners before this verification migration commits.
  EXECUTE 'ALTER TABLE public.customer_payment_allocations DISABLE TRIGGER customer_payment_allocations_immutable';
  EXECUTE 'ALTER TABLE public.payments DISABLE TRIGGER payments_immutable';
  EXECUTE 'ALTER TABLE public.customer_opening_balances DISABLE TRIGGER customer_opening_balances_immutable';
  DELETE FROM public.customer_payment_allocations WHERE user_id IN (v_owner,v_other);
  DELETE FROM public.payments WHERE user_id IN (v_owner,v_other);
  DELETE FROM public.customer_opening_balances WHERE user_id IN (v_owner,v_other);
  DELETE FROM public.orders WHERE user_id IN (v_owner,v_other);
  DELETE FROM public.activity_log WHERE user_id IN (v_owner,v_other);
  DELETE FROM public.customers WHERE user_id IN (v_owner,v_other);
  EXECUTE 'ALTER TABLE public.customer_payment_allocations ENABLE TRIGGER customer_payment_allocations_immutable';
  EXECUTE 'ALTER TABLE public.payments ENABLE TRIGGER payments_immutable';
  EXECUTE 'ALTER TABLE public.customer_opening_balances ENABLE TRIGGER customer_opening_balances_immutable';
END;
$debt_tests$;