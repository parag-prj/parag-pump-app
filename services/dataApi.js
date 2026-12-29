import { supabase } from "./auth.js";

export async function getOilProducts(role) {
  const table = role === "admin" ? "oil_products" : "oil_products_staff";
  const { data, error } = await supabase
    .from(table)
    .select("*")
    .eq("active", true)
    .order("name");
  if (error) throw error;
  return data;
}

export async function getLastClosingReadings(machineId) {
  const { data: lastShift, error } = await supabase
    .from("shifts")
    .select("id, shift_date, shift_type")
    .eq("machine_id", machineId)
    .order("created_at", { ascending: false })
    .limit(1)
    .maybeSingle();

  if (error || !lastShift) return null;

  const { data: readings, error: rErr } = await supabase
    .from("shift_meter_readings")
    .select("nozzle_code, closing_reading")
    .eq("shift_id", lastShift.id);

  if (rErr) throw rErr;

  const map = {};
  (readings || []).forEach(r => { map[r.nozzle_code] = r.closing_reading; });
  return { lastShift, readings: map };
}

export async function submitShift(shiftRow, meterRows, oilRows, udhariRows) {
  const { data: shift, error: sErr } = await supabase
    .from("shifts")
    .insert(shiftRow)
    .select("id")
    .single();
  if (sErr) throw sErr;

  const shiftId = shift.id;

  if (meterRows.length) {
    const { error } = await supabase
      .from("shift_meter_readings")
      .insert(meterRows.map(m => ({ ...m, shift_id: shiftId })));
    if (error) throw error;
  }

  if (oilRows.length) {
    const { error } = await supabase
      .from("oil_sales")
      .insert(oilRows.map(o => ({ ...o, shift_id: shiftId })));
    if (error) throw error;
  }

  if (udhariRows.length) {
    const { error } = await supabase
      .from("udhari_transactions")
      .insert(udhariRows.map(u => ({ ...u, shift_id: shiftId })));
    if (error) throw error;
  }

  return shiftId;
}

export async function getDailyDSR(limitDays = 14) {
  const { data, error } = await supabase
    .from("view_daily_dsr")
    .select("*")
    .limit(limitDays);
  if (error) throw error;
  return data;
}

export async function getUdhariLedger() {
  const { data, error } = await supabase
    .from("view_udhari_ledger")
    .select("*");
  if (error) throw error;
  return data;
}

export async function getStaffVariance() {
  const { data, error } = await supabase
    .from("view_staff_variance")
    .select("*");
  if (error) throw error;
  return data;
}