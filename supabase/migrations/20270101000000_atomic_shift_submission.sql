DROP FUNCTION IF EXISTS public.submit_shift_atomic(jsonb, jsonb, jsonb, jsonb, uuid, text);

CREATE OR REPLACE FUNCTION public.submit_shift_atomic(
  p_shift jsonb,
  p_meter_readings jsonb DEFAULT '[]'::jsonb,
  p_oil_sales jsonb DEFAULT '[]'::jsonb,
  p_udhari_transactions jsonb DEFAULT '[]'::jsonb
)
RETURNS bigint
LANGUAGE plpgsql
AS $$
DECLARE
  v_shift_id bigint;
BEGIN
  IF auth.uid() IS NULL OR (p_shift->>'dsm_id')::uuid <> auth.uid() THEN
    RAISE EXCEPTION 'Authenticated user does not match the shift DSM';
  END IF;

  INSERT INTO public.shifts (
    shift_date,
    opening_at,
    closing_at,
    shift_type,
    machine_id,
    dsm_id,
    petrol_rate,
    diesel_rate,
    petrol_test_l,
    diesel_test_l,
    net_petrol_l,
    net_diesel_l,
    p_pouch_qty,
    d_pouch_qty,
    phonepe_amt,
    card_amt,
    entry_amt,
    ghar_gadi_amt,
    personal_amt,
    oil_bottle_total,
    udhari_given_total,
    udhari_jama_total,
    total_shift_sale,
    net_cash_due,
    cash_submitted,
    jasta_kami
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
    (p_shift->>'jasta_kami')::numeric
  )
  RETURNING id INTO v_shift_id;

  INSERT INTO public.shift_meter_readings (
    shift_id,
    nozzle_code,
    fuel_type,
    opening_reading,
    closing_reading
  )
  SELECT
    v_shift_id,
    meter->>'nozzle_code',
    meter->>'fuel_type',
    (meter->>'opening_reading')::numeric,
    (meter->>'closing_reading')::numeric
  FROM jsonb_array_elements(COALESCE(p_meter_readings, '[]'::jsonb)) AS meter_row(meter);

  INSERT INTO public.oil_sales (
    shift_id,
    product_id,
    product_name,
    qty,
    unit_price,
    unit_dealer_price
  )
  SELECT
    v_shift_id,
    NULLIF(oil->>'product_id', '')::bigint,
    oil->>'product_name',
    (oil->>'qty')::integer,
    (oil->>'unit_price')::numeric,
    NULLIF(oil->>'unit_dealer_price', '')::numeric
  FROM jsonb_array_elements(COALESCE(p_oil_sales, '[]'::jsonb)) AS oil_row(oil);

  INSERT INTO public.udhari_transactions (
    shift_id,
    customer_name,
    tx_type,
    amount,
    tx_date,
    created_by
  )
  SELECT
    v_shift_id,
    udhari->>'customer_name',
    udhari->>'tx_type',
    (udhari->>'amount')::numeric,
    (udhari->>'tx_date')::date,
    (udhari->>'created_by')::uuid
  FROM jsonb_array_elements(COALESCE(p_udhari_transactions, '[]'::jsonb)) AS udhari_row(udhari);

  RETURN v_shift_id;
END;
$$;

REVOKE ALL ON FUNCTION public.submit_shift_atomic(jsonb, jsonb, jsonb, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_shift_atomic(jsonb, jsonb, jsonb, jsonb) TO authenticated;

CREATE UNIQUE INDEX IF NOT EXISTS shifts_unique_machine_date_type_dsm_idx
  ON public.shifts (machine_id, shift_date, shift_type, dsm_id);
