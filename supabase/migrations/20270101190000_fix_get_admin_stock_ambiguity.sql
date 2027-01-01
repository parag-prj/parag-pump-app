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
           SUM(COALESCE(s.p_pouch_qty, 0))::bigint AS qty
    FROM public.shifts s
    UNION ALL
    SELECT 'diesel_pouch'::text, NULL,
           SUM(COALESCE(s.d_pouch_qty, 0))::bigint
    FROM public.shifts s
    UNION ALL
    SELECT 'oil_bottle'::text, o.product_name,
           SUM(COALESCE(o.qty, 0))::bigint
    FROM public.oil_sales o
    GROUP BY o.product_name
  ),
  categories AS (
    SELECT r.category, r.item_name FROM received r
    UNION
    SELECT c.category, c.item_name FROM consumed c
  )
  SELECT cat.category,
         cat.item_name,
         COALESCE(r.qty, 0) - COALESCE(x.qty, 0) AS balance
  FROM categories cat
  LEFT JOIN received r ON r.category = cat.category
    AND r.item_name IS NOT DISTINCT FROM cat.item_name
  LEFT JOIN consumed x ON x.category = cat.category
    AND x.item_name IS NOT DISTINCT FROM cat.item_name
  ORDER BY cat.category, cat.item_name;
END;
$$;

REVOKE ALL ON FUNCTION public.get_admin_stock() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_admin_stock() TO authenticated;
