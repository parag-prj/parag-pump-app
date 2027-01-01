ALTER TABLE public.udhari_transactions
  ADD COLUMN IF NOT EXISTS via_staff_member_id uuid REFERENCES public.staff_members(id),
  ADD COLUMN IF NOT EXISTS via_staff_member_name text,
  ADD COLUMN IF NOT EXISTS via_staff_member_qr_code text;

ALTER TABLE public.udhari_transactions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS udhari_transactions_authenticated_read ON public.udhari_transactions;
CREATE POLICY udhari_transactions_authenticated_read ON public.udhari_transactions
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.profiles
      WHERE id = auth.uid()
        AND role IN ('staff', 'manager', 'admin')
    )
  );

CREATE OR REPLACE VIEW public.view_udhari_ledger_v2 AS
SELECT
  customer_name,
  SUM(CASE WHEN tx_type = 'given' THEN amount ELSE 0 END)::numeric AS total_given,
  SUM(CASE WHEN tx_type = 'jama' THEN amount ELSE 0 END)::numeric AS total_jama,
  (SUM(CASE WHEN tx_type = 'given' THEN amount ELSE 0 END)
   - SUM(CASE WHEN tx_type = 'jama' THEN amount ELSE 0 END))::numeric AS pending_balance
FROM public.udhari_transactions
GROUP BY customer_name;

GRANT SELECT ON public.view_udhari_ledger_v2 TO authenticated;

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
    shift_id, customer_name, tx_type, amount, tx_date, created_by,
    via_staff_member_id, via_staff_member_name, via_staff_member_qr_code
  )
  SELECT v_shift_id, udhari->>'customer_name', udhari->>'tx_type',
         (udhari->>'amount')::numeric, (udhari->>'tx_date')::date,
         (udhari->>'created_by')::uuid,
         NULLIF(udhari->>'via_staff_member_id', '')::uuid,
         NULLIF(udhari->>'via_staff_member_name', ''),
         NULLIF(udhari->>'via_staff_member_qr_code', '')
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

REVOKE ALL ON FUNCTION public.submit_shift_atomic(jsonb, jsonb, jsonb, jsonb, uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_shift_atomic(jsonb, jsonb, jsonb, jsonb, uuid, text) TO authenticated;
