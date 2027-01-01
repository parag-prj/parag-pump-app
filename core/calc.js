export const USUAL_UDHARI = [
    "Guddu seth",
    "Ijaj bhai",
    "Bablu",
    "Sajjad",
    "Sharad dive"
  ];
  
  export const POUCH_RATES = {
    petrol: 10,
    diesel: 35
  };
  
  export function round2(n) {
    return Math.round((Number(n) || 0) * 100) / 100;
  }
  
  export function formatINR(num) {
    return (Number(num) || 0).toLocaleString("en-IN", {
      minimumFractionDigits: 2,
      maximumFractionDigits: 2
    });
  }
  
  export function addDaysToISO(isoStr, days) {
    if (!isoStr) return "";
    const [y, m, d] = isoStr.split("-").map(Number);
    if (!y || !m || !d) return "";
    const dt = new Date(y, m - 1, d + days);
    const dd = String(dt.getDate()).padStart(2, "0");
    const mm = String(dt.getMonth() + 1).padStart(2, "0");
    return `${dd}-${mm}-${dt.getFullYear()}`;
  }

  export function addDaysToISODate(isoStr, days) {
    if (!isoStr) return "";
    const [y, m, d] = isoStr.split("-").map(Number);
    if (!y || !m || !d) return "";
    const dt = new Date(y, m - 1, d + days);
    const dd = String(dt.getDate()).padStart(2, "0");
    const mm = String(dt.getMonth() + 1).padStart(2, "0");
    return `${dt.getFullYear()}-${mm}-${dd}`;
  }
  
  export function getShiftDateTimeInfo(dateISO, openTime, closeTime) {
    const openDateStr = dateISO ? dateISO.split("-").reverse().join("-") : "";
    let closeDateStr = openDateStr;
    let isNextDay = false;
  
    if (openTime && closeTime) {
      const [oh, om] = openTime.split(":").map(Number);
      const [ch, cm] = closeTime.split(":").map(Number);
      if (ch * 60 + cm < oh * 60 + om) {
        isNextDay = true;
        closeDateStr = dateISO ? addDaysToISO(dateISO, 1) : "+1 Day";
      }
    }
  
    return {
      openDateStr,
      closeDateStr,
      openTime: openTime || "",
      closeTime: closeTime || "",
      isNextDay,
      openDisplay: openTime ? (openDateStr ? `${openDateStr} ${openTime}` : openTime) : "--",
      closeDisplay: closeTime ? (closeDateStr ? `${closeDateStr} ${closeTime}` : closeTime) : "--",
      hasAnyTime: Boolean(openTime || closeTime)
    };
  }
  
  export function calcNozzleDiff(opening, closing) {
    const openingText = String(opening ?? "").trim();
    const closingText = String(closing ?? "").trim();
    if (!openingText || !closingText) return { valid: false, diff: 0 };
    const o = Number(openingText);
    const c = Number(closingText);
    if (!Number.isFinite(o) || !Number.isFinite(c)) return { valid: false, diff: 0 };
    if (c < o) return { valid: false, diff: 0 };
    return { valid: true, diff: round2(c - o) };
  }
  
  export function calculateShift(input) {
    const a1 = calcNozzleDiff(input.a1Open, input.a1Close);
    const b1 = calcNozzleDiff(input.b1Open, input.b1Close);
    const a2 = calcNozzleDiff(input.a2Open, input.a2Close);
    const b2 = calcNozzleDiff(input.b2Open, input.b2Close);
  
    const pTest = Number(input.petrolTest) || 0;
    const dTest = Number(input.dieselTest) || 0;
    const netPetrol = Math.max(0, round2(a1.diff + b1.diff - pTest));
    const netDiesel = Math.max(0, round2(a2.diff + b2.diff - dTest));
  
    const pRate = Number(input.petrolRate) || 0;
    const dRate = Number(input.dieselRate) || 0;
    const petrolSale = round2(netPetrol * pRate);
    const dieselSale = round2(netDiesel * dRate);
  
    const pPouchQty = Math.max(0, Math.floor(Number(input.petrolPouchQty) || 0));
    const dPouchQty = Math.max(0, Math.floor(Number(input.dieselPouchQty) || 0));
    const oilPouchSale = pPouchQty * POUCH_RATES.petrol + dPouchQty * POUCH_RATES.diesel;
  
    const totalShiftSale = round2(petrolSale + dieselSale + oilPouchSale);
  
    const oilBottleTotal = round2(
      (input.oilEntries || []).reduce((sum, item) => sum + round2(item.qty * item.rate), 0)
    );
    const udhariGivenTotal = round2(
      (input.udhariGiven || []).reduce((sum, item) => sum + (Number(item.amount) || 0), 0)
    );
    const udhariJamaTotal = round2(
      (input.udhariJama || []).reduce((sum, item) => sum + (Number(item.amount) || 0), 0)
    );
  
    const phonepe = Number(input.phonepeAmt) || 0;
    const card = Number(input.cardAmt) || 0;
    const entry = Number(input.entryAmt) || 0;
    const gharGadi = Number(input.gharGadiAmt) || 0;
    const personal = Number(input.personalAmt) || 0;
    const cashSubmitted = Number(input.cashSubmittedAmt) || 0;
  
    const netCashDue = round2(
      totalShiftSale + oilBottleTotal + udhariJamaTotal - phonepe - card - entry - udhariGivenTotal - gharGadi - personal
    );
    const jastaKami = round2(cashSubmitted - netCashDue);
  
    let statusLabel = "हिशोब बरोबर (Barobar)";
    if (jastaKami < -0.005) statusLabel = "कमी पैसे जमा (Kami)";
    else if (jastaKami > 0.005) statusLabel = "जास्त पैसे जमा (Jasta)";
  
    return {
      nozzles: { a1, b1, a2, b2 },
      netPetrol,
      netDiesel,
      petrolSale,
      dieselSale,
      oilPouchSale,
      totalShiftSale,
      oilBottleTotal,
      udhariGivenTotal,
      udhariJamaTotal,
      netCashDue,
      cashSubmitted,
      jastaKami,
      statusLabel
    };
  }