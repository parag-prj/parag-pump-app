ALTER TABLE public.shifts
  ADD COLUMN IF NOT EXISTS enabled_nozzles jsonb NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS phonepe_in_at timestamptz,
  ADD COLUMN IF NOT EXISTS phonepe_out_at timestamptz,
  ADD COLUMN IF NOT EXISTS device_verified boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS device_verified_at timestamptz,
  ADD COLUMN IF NOT EXISTS device_verified_by uuid REFERENCES auth.users(id);

ALTER TABLE public.staff_devices
  ADD COLUMN IF NOT EXISTS verified_entry_count integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS total_entry_count integer NOT NULL DEFAULT 0;

CREATE TABLE IF NOT EXISTS public.inventory_stock_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  category text NOT NULL CHECK (category IN ('oil_bottle', 'petrol_pouch', 'diesel_pouch')),
  item_name text,
  quantity integer NOT NULL CHECK (quantity > 0),
  created_by uuid REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.inventory_stock_transactions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS inventory_stock_admin_all ON public.inventory_stock_transactions;
CREATE POLICY inventory_stock_admin_all ON public.inventory_stock_transactions
  FOR ALL TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.profiles
      WHERE id = auth.uid() AND role = 'admin'
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.profiles
      WHERE id = auth.uid() AND role = 'admin'
    )
  );

CREATE OR REPLACE FUNCTION public.save_staff_member(
  p_id uuid,
  p_full_name text,
  p_qr_code text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid() AND role = 'admin'
  ) THEN
    RAISE EXCEPTION 'Admin role required';
  END IF;

  IF NULLIF(trim(p_full_name), '') IS NULL OR NULLIF(trim(p_qr_code), '') IS NULL THEN
    RAISE EXCEPTION 'Name and QR code are required';
  END IF;

  INSERT INTO public.staff_members (id, full_name, qr_code)
  VALUES (COALESCE(p_id, gen_random_uuid()), trim(p_full_name), trim(p_qr_code))
  ON CONFLICT (id) DO UPDATE
  SET full_name = EXCLUDED.full_name,
      qr_code = EXCLUDED.qr_code,
      active = true
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_inventory_stock(
  p_category text,
  p_item_name text,
  p_quantity integer
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid() AND role = 'admin'
  ) THEN
    RAISE EXCEPTION 'Admin role required';
  END IF;

  IF p_category NOT IN ('oil_bottle', 'petrol_pouch', 'diesel_pouch') THEN
    RAISE EXCEPTION 'Invalid stock category';
  END IF;

  IF p_category = 'oil_bottle' AND NULLIF(trim(COALESCE(p_item_name, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Oil bottle name is required';
  END IF;

  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'Stock quantity must be positive';
  END IF;

  INSERT INTO public.inventory_stock_transactions (
    category, item_name, quantity, created_by
  )
  VALUES (
    p_category,
    CASE WHEN p_category = 'oil_bottle' THEN trim(p_item_name) ELSE NULL END,
    p_quantity,
    auth.uid()
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.get_admin_stock()
RETURNS TABLE(category text, item_name text, balance bigint)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid() AND role = 'admin'
  ) THEN
    RAISE EXCEPTION 'Admin role required';
  END IF;

  RETURN QUERY
  WITH received AS (
    SELECT t.category, t.item_name, SUM(t.quantity)::bigint AS qty
    FROM public.inventory_stock_transactions t
    GROUP BY t.category, t.item_name
  ),
  consumed AS (
    SELECT 'petrol_pouch'::text AS category, NULL::text AS item_name,
           SUM(COALESCE(p_pouch_qty, 0))::bigint AS qty
    FROM public.shifts
    UNION ALL
    SELECT 'diesel_pouch'::text, NULL,
           SUM(COALESCE(d_pouch_qty, 0))::bigint
    FROM public.shifts
    UNION ALL
    SELECT 'oil_bottle'::text, product_name,
           SUM(COALESCE(qty, 0))::bigint
    FROM public.oil_sales
    GROUP BY product_name
  ),
  categories AS (
    SELECT category, item_name FROM received
    UNION
    SELECT category, item_name FROM consumed
  )
  SELECT c.category,
         c.item_name,
         COALESCE(r.qty, 0) - COALESCE(x.qty, 0) AS balance
  FROM categories c
  LEFT JOIN received r ON r.category = c.category
    AND r.item_name IS NOT DISTINCT FROM c.item_name
  LEFT JOIN consumed x ON x.category = c.category
    AND x.item_name IS NOT DISTINCT FROM c.item_name
  ORDER BY c.category, c.item_name;
END;
$$;

CREATE OR REPLACE FUNCTION public.verify_staff_device(p_device_id text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_count integer;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid() AND role = 'admin'
  ) THEN
    RAISE EXCEPTION 'Admin role required';
  END IF;

  UPDATE public.staff_devices
  SET active = true,
      approved_at = COALESCE(approved_at, now()),
      approved_by = auth.uid()
  WHERE device_id = p_device_id;

  GET DIAGNOSTICS v_count = ROW_COUNT;
  IF v_count = 0 THEN
    RAISE EXCEPTION 'Device not found';
  END IF;

  UPDATE public.shifts
  SET device_verified = true,
      device_verified_at = now(),
      device_verified_by = auth.uid()
  WHERE submitted_device_id = p_device_id
    AND NOT device_verified;

  UPDATE public.staff_devices
  SET verified_entry_count = (
    SELECT COUNT(*) FROM public.shifts
    WHERE submitted_device_id = p_device_id
  )
  WHERE device_id = p_device_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.submit_shift_atomic(
  p_shift jsonb,
  p_meter_readings jsonb DEFAULT '[]'::jsonb,
  p_oil_sales jsonb DEFAULT '[]'::jsonb,
  p_udhari_transactions jsonb DEFAULT '[]'::jsonb,
  p_staff_member_id uuid DEFAULT NULL,
  p_device_id text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_shift_id uuid;
  v_staff_member public.staff_members;
  v_device_verified boolean;
BEGIN
  IF auth.uid() IS NULL OR (p_shift->>'dsm_id')::uuid <> auth.uid() THEN
    RAISE EXCEPTION 'Authenticated user does not match the shift DSM';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid() AND role = 'staff'
  ) THEN
    RAISE EXCEPTION 'Staff role required';
  END IF;

  IF p_staff_member_id IS NULL THEN
    RAISE EXCEPTION 'Shift person is required';
  END IF;

  SELECT * INTO v_staff_member
  FROM public.staff_members
  WHERE id = p_staff_member_id AND active;

  IF v_staff_member.id IS NULL THEN
    RAISE EXCEPTION 'Invalid or inactive shift person';
  END IF;

  IF p_device_id IS NULL THEN
    RAISE EXCEPTION 'Device ID is required';
  END IF;

  INSERT INTO public.staff_devices (device_id, device_label)
  VALUES (p_device_id, 'Registered by staff app')
  ON CONFLICT (device_id) DO NOTHING;

  SELECT COALESCE(active, false) INTO v_device_verified
  FROM public.staff_devices
  WHERE device_id = p_device_id;

  INSERT INTO public.shifts (
    shift_date, opening_at, closing_at, shift_type, machine_id, dsm_id,
    petrol_rate, diesel_rate, petrol_test_l, diesel_test_l,
    net_petrol_l, net_diesel_l, p_pouch_qty, d_pouch_qty,
    phonepe_amt, card_amt, entry_amt, ghar_gadi_amt, personal_amt,
    oil_bottle_total, udhari_given_total, udhari_jama_total,
    total_shift_sale, net_cash_due, cash_submitted, jasta_kami,
    staff_member_id, staff_member_name, staff_member_qr_code,
    submitted_device_id, submitted_at, enabled_nozzles,
    phonepe_in_at, phonepe_out_at, device_verified
  )
  VALUES (
    (p_shift->>'shift_date')::date,
    NULLIF(p_shift->>'opening_at', '')::timestamptz,
    NULLIF(p_shift->>'closing_at', '')::timestamptz,
    p_shift->>'shift_type',
    p_shift->>'machine_id',
    (p_shift->>'dsm_id')::uuid,
    (p_shift->>'petrol_rate')::numeric,
    (p_shift->>'diesel_rate')::numeric,
    (p_shift->>'petrol_test_l')::numeric,
    (p_shift->>'diesel_test_l')::numeric,
    (p_shift->>'net_petrol_l')::numeric,
    (p_shift->>'net_diesel_l')::numeric,
    (p_shift->>'p_pouch_qty')::integer,
    (p_shift->>'d_pouch_qty')::integer,
    (p_shift->>'phonepe_amt')::numeric,
    (p_shift->>'card_amt')::numeric,
    (p_shift->>'entry_amt')::numeric,
    (p_shift->>'ghar_gadi_amt')::numeric,
    (p_shift->>'personal_amt')::numeric,
    (p_shift->>'oil_bottle_total')::numeric,
    (p_shift->>'udhari_given_total')::numeric,
    (p_shift->>'udhari_jama_total')::numeric,
    (p_shift->>'total_shift_sale')::numeric,
    (p_shift->>'net_cash_due')::numeric,
    (p_shift->>'cash_submitted')::numeric,
    (p_shift->>'jasta_kami')::numeric,
    v_staff_member.id,
    v_staff_member.full_name,
    v_staff_member.qr_code,
    p_device_id,
    now(),
    COALESCE(p_shift->'enabled_nozzles', '[]'::jsonb),
    NULLIF(p_shift->>'phonepe_in_at', '')::timestamptz,
    NULLIF(p_shift->>'phonepe_out_at', '')::timestamptz,
    v_device_verified
  )
  RETURNING id INTO v_shift_id;

  INSERT INTO public.shift_meter_readings (
    shift_id, nozzle_code, fuel_type, opening_reading, closing_reading
  )
  SELECT v_shift_id, meter->>'nozzle_code', meter->>'fuel_type',
         (meter->>'opening_reading')::numeric,
         (meter->>'closing_reading')::numeric
  FROM jsonb_array_elements(COALESCE(p_meter_readings, '[]'::jsonb)) AS meter_row(meter);

  INSERT INTO public.oil_sales (
    shift_id, product_id, product_name, qty, unit_price, unit_dealer_price
  )
  SELECT v_shift_id, oil->>'product_id', oil->>'product_name',
         (oil->>'qty')::integer, (oil->>'unit_price')::numeric,
         NULLIF(oil->>'unit_dealer_price', '')::numeric
  FROM jsonb_array_elements(COALESCE(p_oil_sales, '[]'::jsonb)) AS oil_row(oil);

  INSERT INTO public.udhari_transactions (
    shift_id, customer_name, tx_type, amount, tx_date, created_by
  )
  SELECT v_shift_id, udhari->>'customer_name', udhari->>'tx_type',
         (udhari->>'amount')::numeric, (udhari->>'tx_date')::date,
         (udhari->>'created_by')::uuid
  FROM jsonb_array_elements(COALESCE(p_udhari_transactions, '[]'::jsonb)) AS udhari_row(udhari);

  UPDATE public.staff_devices
  SET total_entry_count = (
    SELECT COUNT(*) FROM public.shifts
    WHERE submitted_device_id = p_device_id
  )
  WHERE device_id = p_device_id;

  RETURN v_shift_id;
END;
$$;

REVOKE ALL ON FUNCTION public.save_staff_member(uuid, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_staff_member(uuid, text, text) TO authenticated;
REVOKE ALL ON FUNCTION public.add_inventory_stock(text, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_inventory_stock(text, text, integer) TO authenticated;
REVOKE ALL ON FUNCTION public.get_admin_stock() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_admin_stock() TO authenticated;
REVOKE ALL ON FUNCTION public.verify_staff_device(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.verify_staff_device(text) TO authenticated;
REVOKE ALL ON FUNCTION public.submit_shift_atomic(jsonb, jsonb, jsonb, jsonb, uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_shift_atomic(jsonb, jsonb, jsonb, jsonb, uuid, text) TO authenticated;
