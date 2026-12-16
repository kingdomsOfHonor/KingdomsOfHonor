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
  supabaseUrl: "https://DEIN-PROJEKT.supabase.co",
  supabaseAnonKey: "DEIN-ANON-KEY"
};
