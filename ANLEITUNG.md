# Kingdoms of Honor – Online stellen

Diese Anleitung bringt das Spiel in **5 Schritten** online. Du brauchst etwa 30–45 Minuten.

| Dienst | Wofür? | Kosten |
|---|---|---|
| **GitHub** | Speichert die Spieldateien und stellt sie als Webseite bereit (GitHub Pages) | kostenlos |
| **Supabase** | Datenbank, Konten und Login, Spielstände, Allianzen, Chat, Arena, Auktionshaus | kostenloser Plan reicht für den Start |
| **Brevo** | Verschickt die E-Mails bei der Registrierung und beim Passwort-Zurücksetzen | kostenloser Plan (300 E-Mails/Tag) |

## Was ist in diesem Ordner?

```
index.html                     ← das Spiel
config.js                      ← hier kommen deine Supabase-Zugangsdaten rein (Schritt 3)
.nojekyll                      ← sorgt dafür, dass GitHub Pages die Dateien unverändert ausliefert
supabase/schema.sql            ← legt die komplette Datenbank an (Schritt 2)
email-templates/*.html         ← deutsche E-Mail-Vorlagen (Schritt 4)
ANLEITUNG.md                   ← diese Anleitung
```

> **Ohne `config.js`-Daten läuft das Spiel wie bisher offline.** Das ist praktisch zum Testen.

---

## Schritt 1 – GitHub: Repository anlegen und Seite veröffentlichen

1. Konto erstellen bzw. anmelden auf **https://github.com**.
2. Oben rechts auf **„+“ → „New repository“**.
   - Name: z. B. `kingdoms-of-honor`
   - Sichtbarkeit: **Public** (GitHub Pages ist im kostenlosen Plan nur für öffentliche Repositories verfügbar)
   - Auf **„Create repository“** klicken.
3. Auf der neuen Seite **„uploading an existing file“** anklicken. Dann **alle Dateien und Ordner aus diesem Paket** hineinziehen: `index.html`, `config.js`, `.nojekyll`, die Ordner `supabase` und `email-templates`, `ANLEITUNG.md`.
   - Tipp: `.nojekyll` ist eine „versteckte“ Datei. Unter macOS blendest du solche Dateien im Finder mit `Cmd + Shift + .` ein, unter Windows im Explorer über *Ansicht → Ausgeblendete Elemente*.
   - Unten auf **„Commit changes“** klicken.
4. Im Repository auf **Settings → Pages** gehen:
   - *Source*: **Deploy from a branch**
   - *Branch*: **main**, Ordner **/ (root)** → **Save**
5. Nach 1–2 Minuten steht oben die Adresse, z. B.
   **`https://DEINNAME.github.io/kingdoms-of-honor/`**
   **Notiere diese Adresse.** Du brauchst sie in Schritt 4.

Wenn du die Seite jetzt öffnest, läuft das Spiel noch im Offline-Modus. Das ist richtig so.

---

## Schritt 2 – Supabase: Projekt und Datenbank anlegen

1. Auf **https://supabase.com** registrieren und **„New project“** anlegen.
   - Name: `kingdoms-of-honor`
   - Datenbank-Passwort: ein sicheres Passwort, gut aufbewahren
   - Region: **Central EU (Frankfurt)** (für Spieler in Deutschland am schnellsten und DSGVO-freundlich)
   - Warten, bis das Projekt fertig ist (ca. 2 Minuten).
2. Links auf **SQL Editor** → **„New query“**.
3. Den **kompletten Inhalt** von `supabase/schema.sql` hineinkopieren und auf **„Run“** klicken.
   Am Ende muss **„Success. No rows returned“** erscheinen. Die Datei darf jederzeit erneut ausgeführt werden, zum Beispiel nach einem Update.
4. Kontrolle: Unter **Table Editor** siehst du jetzt diese Tabellen:
   - `profiles`, `saves`
   - `alliances`, `alliance_members`, `alliance_chat`
   - `arena_log`
   - `ah_listings`, `ah_payouts`
5. Live-Chat prüfen: **Database → Publications → `supabase_realtime`**. Dort muss die Tabelle **`alliance_chat`** eingeschaltet sein. Das SQL-Skript erledigt das normalerweise automatisch.

---

## Schritt 3 – Spiel mit Supabase verbinden (`config.js`)

1. In Supabase: **Project Settings → API**. In neueren Oberflächen heißt das **„Data API“** bzw. **„API Keys“**.
2. Kopiere:
   - **Project URL**, z. B. `https://abcdefghijk.supabase.co`
   - den **anon / public** Schlüssel. Er heißt in neueren Projekten auch **„publishable key“** und beginnt mit `eyJ…` oder `sb_publishable_…`.
3. Öffne auf GitHub die Datei **`config.js`**, klicke auf das **Stift-Symbol (Edit)** und trage die Werte ein:
   ```js
   window.CB_CONFIG = {
     supabaseUrl: "https://abcdefghijk.supabase.co",
     supabaseAnonKey: "eyJhbGciOi..."
   };
   ```
   Dann **„Commit changes“**.

> ⚠️ Trage **niemals** den `service_role`- bzw. `secret`-Schlüssel ein. Der anon/publishable-Schlüssel darf öffentlich sein. Die Datenbank schützt sich selbst über die Regeln aus `schema.sql`.

---

## Schritt 4 – Brevo: E-Mails für Registrierung und Passwort

### 4a) Brevo einrichten
1. Konto anlegen auf **https://www.brevo.com** (kostenloser Plan).
2. **Absender bestätigen**: *Senders, Domains & Dedicated IPs → Senders → Add a sender*, z. B. `noreply@deinedomain.de`.
   - Mit eigener Domain: unter **Domains** die Domain hinzufügen und die angezeigten DNS-Einträge (SPF, DKIM, DMARC) bei deinem Domain-Anbieter eintragen. Dann landen die Mails nicht im Spam.
   - Ohne eigene Domain kannst du zum Testen deine normale E-Mail-Adresse als Absender bestätigen. Die Zustellung ist dann aber weniger zuverlässig.
3. **SMTP-Schlüssel erzeugen**: Zahnrad → **SMTP & API** (https://app.brevo.com/settings/keys/smtp) → Reiter **SMTP** → **„Generate a new SMTP key“**. Den Schlüssel sofort kopieren, er wird nur einmal angezeigt.
   Auf derselben Seite steht dein **Login**. Das ist entweder deine Konto-E-Mail oder eine Adresse wie `12345@smtp-brevo.com`.

### 4b) Brevo in Supabase eintragen
In Supabase: **Authentication → Emails → SMTP Settings** → **„Enable custom SMTP“** einschalten:

| Feld | Wert |
|---|---|
| Sender email | dein bestätigter Brevo-Absender, z. B. `noreply@deinedomain.de` |
| Sender name | `Kingdoms of Honor` |
| Host | `smtp-relay.brevo.com` |
| Port | `587` |
| Username | dein **SMTP-Login** aus Brevo (nicht `smtp-relay.brevo.com`!) |
| Password | der **SMTP-Schlüssel** (nicht der API-Schlüssel!) |

→ **Save changes**.

### 4c) Adressen und Bestätigung einstellen
**Authentication → URL Configuration**:
- **Site URL**: deine GitHub-Pages-Adresse aus Schritt 1, z. B. `https://DEINNAME.github.io/kingdoms-of-honor/`
- **Redirect URLs** → *Add URL*: dieselbe Adresse und zusätzlich `https://DEINNAME.github.io/kingdoms-of-honor/**`

**Authentication → Sign In / Providers → Email**:
- **Email** aktiviert
- **Confirm email** eingeschaltet (Spieler müssen ihre E-Mail bestätigen)
- Mindestlänge des Passworts: **8**

### 4d) Deutsche E-Mail-Vorlagen
**Authentication → Emails → Templates**. Für jede Vorlage Betreff und Inhalt aus dem Ordner `email-templates` übernehmen:

| Vorlage in Supabase | Datei | Betreff |
|---|---|---|
| Confirm signup | `1-registrierung-bestaetigen.html` | Willkommen bei Kingdoms of Honor – bitte bestätige deine E-Mail |
| Reset Password | `2-passwort-zuruecksetzen.html` | Kingdoms of Honor – neues Passwort festlegen |
| Change Email Address | `3-email-aendern.html` | Kingdoms of Honor – neue E-Mail-Adresse bestätigen |

### 4e) Limit für E-Mails
Unter **Authentication → Rate Limits** kannst du die Zahl der E-Mails pro Stunde erhöhen. Mit eigenem SMTP liegt der Standard bei 30 pro Stunde, Brevo erlaubt im kostenlosen Plan 300 pro Tag.

---

## Schritt 5 – Testen

1. Die GitHub-Pages-Adresse öffnen. Jetzt erscheint der **Anmelden-Bildschirm** statt des Offline-Starts.
2. **„Neues Konto erstellen“**: Spielername, E-Mail und Passwort eingeben.
3. In deinem Postfach die E-Mail von *Kingdoms of Honor* öffnen und auf **„E-Mail bestätigen“** klicken.
4. Anmelden, Charakter erstellen, spielen. Der Spielstand wird automatisch alle ~20 Sekunden und beim Schließen online gespeichert. Im **Menü → Konto** kannst du auch sofort speichern oder dich abmelden.
5. Mit einem **zweiten Konto** (z. B. in einem privaten Browserfenster) prüfen:
   - Arena: Beide Spieler erscheinen in der Rangliste und können sich angreifen.
   - Allianz: Konto A gründet eine Allianz, Konto B tritt bei, dann im Chat schreiben. Die Nachrichten kommen sofort an.
   - Auktionshaus: Konto A stellt einen Gegenstand ein, Konto B findet ihn über die Filter und kauft ihn. Konto A bekommt das Gold beim nächsten Öffnen des Auktionshauses.

### Häufige Probleme

| Problem | Lösung |
|---|---|
| Es erscheint weiter das Offline-Menü | `config.js` prüfen: Steht dort noch `DEIN-PROJEKT`? Browser-Cache leeren (Strg + F5). Nach dem Speichern auf GitHub dauert es 1–2 Minuten, bis die Änderung online ist. |
| „E-Mail oder Passwort ist falsch“ direkt nach der Registrierung | Erst den Bestätigungslink in der E-Mail anklicken. |
| Keine E-Mail kommt an | Spam-Ordner prüfen. In Brevo unter *Transactional → Logs* nachsehen. Ist der SMTP-Login richtig (nicht `smtp-relay.brevo.com`)? Ist der Absender bestätigt? |
| „email rate limit exceeded“ | Custom SMTP ist nicht aktiv (dann nur 2 E-Mails pro Stunde) oder das Limit unter *Rate Limits* ist zu niedrig. |
| Bestätigungslink führt auf `localhost` | Site URL und Redirect URLs in Schritt 4c eintragen. |
| Chat aktualisiert sich nicht live | Schritt 2.5: `alliance_chat` in der Publication `supabase_realtime` einschalten. Spätestens nach 60 Sekunden wird sonst neu geladen. |
| Fehler beim SQL | Die komplette Datei auf einmal ausführen, nicht nur Teile. |

---

## Wichtig zu wissen

- **Sicherheit der Datenbank:** Alle Tabellen sind durch Row Level Security geschützt. Arena- und Allianzkämpfe, Punkte, Käufe im Auktionshaus und Allianzaktionen rechnet der Server aus. So kann z. B. niemand ein Angebot doppelt kaufen oder sich selbst Punkte geben.
- **Grenze dieser Version:** Ressourcen, Gold, Inventar und Kampfkraft werden weiterhin **im Browser** berechnet und als Spielstand hochgeladen. Wer sich mit den Entwicklerwerkzeugen des Browsers auskennt, könnte seinen eigenen Spielstand manipulieren. Für eine kleine Spielerrunde ist das in Ordnung. Für ein großes öffentliches Spiel müsste die Spiellogik Schritt für Schritt auf den Server wandern, zum Beispiel mit Supabase Edge Functions.
- **Datenschutz:** Für ein öffentliches Spiel in Deutschland brauchst du ein **Impressum** und eine **Datenschutzerklärung**. Darin müssen Supabase und Brevo als Auftragsverarbeiter genannt sein. Mit beiden Anbietern schließt du dafür einen Auftragsverarbeitungsvertrag (DPA/AVV) ab. Das ist keine Rechtsberatung, im Zweifel bitte fachkundig prüfen lassen.
- **Updates einspielen:** Neue `index.html` auf GitHub hochladen und die alte ersetzen. Wenn sich `schema.sql` geändert hat, die Datei erneut im SQL Editor ausführen.
