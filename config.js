// =====================================================================
//  Kingdoms of Honor – Verbindung zu Supabase
//  Trage hier die beiden Werte aus deinem Supabase-Projekt ein:
//  Supabase → Project Settings → API (bzw. "Data API" / "API Keys")
//
//  Der "anon"/"publishable" Schlüssel ist öffentlich und darf auf GitHub
//  stehen – geschützt wird die Datenbank durch die Regeln in schema.sql.
//  Den "service_role"/"secret" Schlüssel NIEMALS hier eintragen!
// =====================================================================
window.CB_CONFIG = {
  supabaseUrl: "https://lmqjofbwxqrxiqnroren.supabase.co",
  supabaseAnonKey: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxtcWpvZmJ3eHFyeGlxbnJvcmVuIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTc0MzIzMjQsImV4cCI6MjExMzAwODMyNH0.tePPhNgTu5OajRwmKeo3et8NpTVA6zxw7pgzOqfkrNk"
};
