# Parag Petroleum PWA (`parag-pump-app`)

## Overview
Mobile-first Progressive Web App for shift settlement, meter auditing, Udhari tracking, and daily reconciliation at **Parag Petroleum**.

- **Repository:** `parag-prj/parag-pump-app` (`D:\Parag\repo\parag-pump-app`)
- **Live URL (Cloudflare Workers):** `https://parag-pump-app.parag27jaiswal10.workers.dev`
- **Local Dev URL (VS Code Live Server):** `http://127.0.0.1:5500/index.html`
- **Backend:** Supabase (Auth, PostgreSQL + PostgREST, Row Level Security)

## Project Structure
- `index.html` — Login screen, role-based tabs (`Shift Entry`, `Daily DSR`, `Udhari`, `Variance`), `v20` card-based Shift Entry layout, 24h `HH:MM` dropdowns, color-coded audit slips, and WhatsApp share/copy helpers.
- `core/calc.js` — Shared shift math (`calculateShift`, `calcNozzleDiff`, `getShiftDateTimeInfo`, `formatINR`, `POUCH_RATES`, `USUAL_UDHARI`).
- `services/auth.js` — Supabase client initialization, login/logout, and active user profile lookup.
- `services/config.js` — Project URL and publishable/anon key configuration.
- `services/dataApi.js` — Data access layer (`getOilProducts`, `getLastClosingReadings`, `submitShift`, `getDailyDSR`, `getUdhariLedger`, `getStaffVariance`).
- `supabase/migrations/` — Database migration(s), including atomic shift submission and duplicate-shift protection.
- `manifest.json` & `sw.js` — PWA metadata and service worker caching.

## UI & Mobile Layout Notes
- **Tabs:** 4-column grid so `Shift Entry`, `Daily DSR`, `Udhari`, and `Variance` fit without horizontal clipping on narrow screens.
- **Time Pickers:** 24-hour `HH:MM` `<select>` dropdowns replace native `<input type="time">` fields to prevent **Close Time** overflow on mobile.
- **Rollover Handling:** `getShiftDateTimeInfo` detects when `closeTime < openTime` and flags a `+1 Day` rollover.
- **Fuel Rates:** Petrol defaults to `113.12` and Diesel to `99.76`. Manual changes are stored in browser `localStorage` under `pp_petrol_rate` and `pp_diesel_rate`, then restored on app initialization. Clear Form preserves these rates.
- **PhonePe QR Selector:** Card 9 provides per-shift QR selection for 663 A (Ujwal), 190 B (Vedant), 243 B (Ram), 798 A (Juber), and 295 A (Abhijeet). The selected QR is shown on the shift slip and included in the WhatsApp summary.
- **Shift Person Selector:** Staff login users select the operating person from Ujwal, Vedant, Ram, Juber, or Abhijeet. The selected person/QR is stored with the shift and shown in slips/reports.
- **Three Login Roles:** Admin, Manager, and Staff are the only application login roles. All staff devices use the shared Staff login.
- **Device Registration:** Staff browsers receive and persist a `pp_device_id` UUID in `localStorage`. The browser registers the ID as pending, and only an Admin may approve it.
- **Device Verification:** Staff can submit with an unverified/pending device. Pending submissions remain marked unverified; approving the device retroactively verifies all entries submitted from that device.
- **Admin Operations:** Admin can add/update shift-person names and QR codes, add oil-bottle/petrol-pouch/diesel-pouch stock, and approve/revoke devices.
- **Stock Tracking:** Sales consume stock. If no opening stock was added, the available balance becomes negative until the Admin adds stock.
- **Admin Stock and Staff Management:** Admin Ops allows stock additions and editing/adding shift-person names and QR codes.
- **Device Entry Review:** Admin can view the shifts submitted by each device and their verification status.
- **PhonePe Timing:** Staff can record separate PhonePe in/out times independently of shift opening/closing times.
- **Nozzle Selection:** Staff can select only the nozzles used for a split-staff shift; unselected nozzles are excluded from validation and calculations.
- **Shift Submission:** Shift, meter, oil, and Udhari inserts are submitted through the `submit_shift_atomic` Supabase RPC in one database transaction.
- **Shift Validation:** Submission requires all opening and closing meter readings and rejects invalid or closing-before-opening meter values.
- **Report Rendering:** Dynamic database and custom-entry values are HTML-escaped before insertion into report tables/slips.
- **Cleared `v20` Quirks:** `clearShiftBtn` resets `#udhariJamaList` alongside `#oilList` and `#udhariList`, and oil rows start empty rather than pre-filled.

## Roles & Access Control
- **Public Sign-Up:** Disabled; accounts are provisioned in Supabase Auth (`Authentication -> Users`) with `Auto Confirm User` enabled.
- **Profiles Table (`public.profiles`):** Stores `id`, `full_name`, `role` (`staff`, `manager`, `admin`), and `qr_code`.
- **Staff / DSM:** Accesses `Shift Entry`; oil catalog reads from `oil_products_staff` (no dealer-price exposure).
- **Manager / Admin:** Accesses `Daily DSR`, `Udhari`, and `Variance` views; `admin` reads `oil_products`.
- **Future In-App Staff Creation:** Requires a Supabase Edge Function (Deno/TypeScript) verifying an `admin` JWT before calling `auth.admin.createUser()` with the server-side `service_role` key.

## Local Testing & Deployment Loop
1. Edit files in VS Code and preview via **Live Server** (`127.0.0.1:5500`).
2. Toggle Chrome DevTools device toolbar (`Ctrl + Shift + M`) to test phone widths (~360–412px) and confirm no console/module errors.
3. Apply the migrations in `supabase/migrations/` to the target Supabase project before testing atomic submission. Resolve any existing duplicate machine/date/type/DSM rows if the migration's unique index reports a conflict.
4. Create the three login accounts (Admin, Manager, and Staff) and assign their `public.profiles.role` values. Staff devices should register through the Staff login and then be approved from the Admin → Devices tab.
5. Test fuel-rate persistence across refreshes, shift-person selection, QR selections, device approval/pending/rejection, overnight rollover, complete meter validation, duplicate-shift rejection, and successful/failed atomic submission.
6. Batch verified changes into a single commit and push:
   ```powershell
   git add .
   git commit -m "Merge v20 shift entry UI and fix mobile layout"
   git push
   ```
7. Confirm the Cloudflare Workers redeploy, then remove any dummy test rows from Supabase **Table Editor**.