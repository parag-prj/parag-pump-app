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
  const { data: shiftId, error } = await supabase.rpc("submit_shift_atomic", {
    p_shift: shiftRow,
    p_meter_readings: meterRows,
    p_oil_sales: oilRows,
    p_udhari_transactions: udhariRows,
    p_staff_member_id: shiftRow.staff_member_id,
    p_device_id: shiftRow.submitted_device_id
  });
  if (error) throw error;
  if (!shiftId) throw new Error("The shift was not created.");
  return shiftId;
}

export async function getStaffMembers() {
  const { data, error } = await supabase
    .from("staff_members")
    .select("id, full_name, qr_code")
    .eq("active", true)
    .order("full_name");
  if (error) throw error;
  return data || [];
}

export async function ensureStaffDevice(deviceId, deviceLabel = "") {
  const { data, error } = await supabase.rpc("ensure_staff_device", {
    p_device_id: deviceId,
    p_device_label: deviceLabel
  });
  if (error) throw error;
  return data;
}

export async function getStaffDevices() {
  const { data, error } = await supabase
    .from("staff_devices")
    .select("*")
    .order("created_at", { ascending: false });
  if (error) throw error;
  return data || [];
}

export async function setStaffDeviceStatus(deviceId, active) {
  const { error } = await supabase.rpc("set_staff_device_status", {
    p_device_id: deviceId,
    p_active: active
  });
  if (error) throw error;
  if (active) await verifyStaffDevice(deviceId);
}

export async function verifyStaffDevice(deviceId) {
  const { error } = await supabase.rpc("verify_staff_device", {
    p_device_id: deviceId
  });
  if (error) throw error;
}

export async function getDeviceEntries(deviceId) {
  const { data, error } = await supabase
    .from("shifts")
    .select("id, shift_date, shift_type, machine_id, staff_member_name, staff_member_qr_code, submitted_at, device_verified")
    .eq("submitted_device_id", deviceId)
    .order("submitted_at", { ascending: false });
  if (error) throw error;
  return data || [];
}

export async function saveStaffMember(id, fullName, qrCode) {
  const { error } = await supabase.rpc("save_staff_member", {
    p_id: id || null,
    p_full_name: fullName,
    p_qr_code: qrCode
  });
  if (error) throw error;
}

export async function getAdminStock() {
  const { data, error } = await supabase.rpc("get_admin_stock");
  if (error) throw error;
  return data || [];
}

export async function addStock(category, itemName, quantity) {
  const { error } = await supabase.rpc("add_inventory_stock", {
    p_category: category,
    p_item_name: itemName || null,
    p_quantity: quantity
  });
  if (error) throw error;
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
    .from("view_udhari_ledger_v2")
    .select("*");
  if (error) throw error;
  return data;
}

export async function getUdhariTransactions() {
  const { data, error } = await supabase
    .from("udhari_transactions")
    .select("id, customer_name, tx_type, amount, tx_date, via_staff_member_name, via_staff_member_qr_code")
    .order("tx_date", { ascending: false })
    .order("created_at", { ascending: false });
  if (error) throw error;
  return data || [];
}

export async function getStaffVariance() {
  const { data, error } = await supabase
    .from("view_staff_variance")
    .select("*");
  if (error) throw error;
  return data;
}