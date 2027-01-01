const { Client } = require("pg");

const client = new Client({
  host: "db.lqptczepczrqmvbwxhug.supabase.co",
  port: 5432,
  database: "postgres",
  user: "copilot_reader",
  password: process.env.SUPABASE_COPILOT_READER_PASSWORD,
  ssl: { rejectUnauthorized: false }
});

(async () => {
  await client.connect();

  const triggers = await client.query(`
    SELECT event_object_table, trigger_name, action_statement
    FROM information_schema.triggers
    WHERE trigger_schema = 'public'
    ORDER BY event_object_table, trigger_name
  `);
  console.log("TRIGGERS");
  console.log(JSON.stringify(triggers.rows, null, 2));

  const functions = await client.query(`
    SELECT p.proname,
           pg_get_function_identity_arguments(p.oid) AS arguments
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'submit_shift_atomic'
  `);
  console.log("SUBMIT_FUNCTION");
  console.log(JSON.stringify(functions.rows, null, 2));

  await client.end();
})().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
