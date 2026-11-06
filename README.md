# Persona – Personalized newsletter

A personalized newsletter service built with **n8n** and **PostgreSQL**.
Users log in through a chat with a one-time code sent by email (no password stored),
then talk to an AI agent to choose their topics and send time. Every day they receive
a newsletter that an LLM writes from RSS feeds.

## Architecture

```text
                 ┌──────────────────────────── OTP CHECK (chat) ─────────────────────────────┐
 User ── chat ──▶│ Check session ─┬─ valid ──▶ AI Agent (Gemini + memory + Postgres tools)   │
                 │                └─ none ───▶ email → consent → OTP by email → session       │
                 └───────────────────────────────┬───────────────────────────────────────────┘
                                                 │ writes users (topics, send_time, active…)
                                                 │ "Recevoir ma newsletter" → calls the workflow ↓
                 ┌───────────────────────────── newsletter ─────────────────────────────────┐
 every 30 min ──▶│ RSS feeds → articles of the day → users due → LLM → HTML email → mark sent │
                 └───────────────────────────────────────────────────────────────────────────┘
                 ┌────────────────────────────── cleanup ───────────────────────────────────┐
 every night ───▶│ delete expired OTP codes and sessions                                    │
                 └───────────────────────────────────────────────────────────────────────────┘
                              all three share the PostgreSQL database
                 any failure ──▶ error alert ──▶ email to the admin
```

## Stack

- **n8n**: workflow automation (chat, AI agent, emails, RSS)
- **Google Gemini**: AI agent in the chat and newsletter writing
- **PostgreSQL 17**: users, OTP codes, sessions
- **Docker Compose**: runs everything locally

## Getting started

1. Create a `.env` file at the root:

   ```env
   GENERIC_TIMEZONE=Indian/Reunion
   POSTGRES_DB=persona
   POSTGRES_USER=persona
   POSTGRES_PASSWORD=change-me
   SENDER_EMAIL=you@example.com   # sender address of every email
   # N8N_DIR=./n8n   # optional, where n8n stores its data
   ```

2. Create the n8n folders yourself (otherwise Docker creates them as root and n8n crashes with `EACCES`):

   ```bash
   mkdir -p n8n/data n8n/local-files
   ```

3. Start the services:

   ```bash
   docker compose up -d
   ```

4. Open n8n at <http://localhost:5678>.

PostgreSQL is reachable at `localhost:5432`. The schema in [db/schema.sql](db/schema.sql) is applied automatically on the first start only (see [Troubleshooting](#troubleshooting) after a schema change).

## Workflows

The workflows are in [workflows/](workflows/). Import them in n8n with **Workflows → Import from file**, in this order: `error`, `newsletter`, `export`, `cleanup`, `OTP CHECK` (the chat calls `newsletter` and `export`).

| Workflow | Trigger | Description |
| --- | --- | --- |
| `OTP CHECK.json` | Chat | Checks the chat session. Logged-in users talk to the AI agent; others log in: email, GDPR consent, 6-digit code by email (hashed, 10 min, 5 attempts, max 3 codes per 10 min), session of 12 h. |
| `newsletter.json` | Every 30 min, or called by the chat | Reads the RSS feeds once, reserves the users who are due (send time passed and not sent today, or asked from the chat), writes a personalized HTML newsletter with Gemini and sends it. If Gemini or SMTP fails, the reservation is cancelled (retried 30 min later) and an alert is emailed. |
| `cleanup.json` | Every night at 3:00 | Deletes expired OTP codes, sessions and message counters. Warns users unsubscribed for 5 months, then deletes their account at 6 months (GDPR retention period). |
| `export.json` | Called by the chat | Builds a JSON file with all the user's data and emails it to the account address (GDPR portability). |
| `error.json` | When another workflow fails | Emails an alert to `SENDER_EMAIL` with the workflow, node, error message and execution link. |

After importing, set up the credentials in n8n: **Postgres account** (host `db`, port `5432`, values from `.env`), **SMTP account**, and **Google Gemini**.

The three other workflows use `error alert` as their error workflow. If n8n gave it a new ID on import, select it again in each workflow under **Settings → Error workflow**.

**No double sending**: the users are reserved with a single `UPDATE … FROM (SELECT … FOR UPDATE SKIP LOCKED) RETURNING` before the email is written. If the schedule and the chat run at the same time, the second run skips the users already taken.

### What the agent can do

| User says | Tool |
| --- | --- |
| "I like tech and video games" | Modifier centres d'intérêt |
| "send it at 7:30", "I live in Paris" | Modifier heure d'envoi, Modifier fuseau horaire |
| "send me my newsletter now" | Recevoir ma newsletter (runs the newsletter workflow) |
| "mes données" | Voir mon profil (every stored field) |
| "exporter mes données" | Exporter mes données (runs the export workflow) |
| "confidentialité" | Privacy policy (also answered before login) |
| "me désabonner" / "me réabonner" | Se désabonner, Se réabonner |
| "supprimer mes données" | Supprimer mes données (after explicit confirmation) |
| "stats" (admins only) | Statistiques |

## Security and GDPR

- **No password**: login with a one-time code, stored hashed (`pgcrypto` / bcrypt), limited in time, attempts and sending rate.
- **Agent isolation**: every tool takes the `user_id` from the server-side session, never from the LLM. A prompt injection cannot reach another account.
- **Admin role**: the `Statistiques` query returns nothing unless the session user has `role = 'admin'`. The check is in SQL, not in the prompt. To make someone admin:

  ```bash
  docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "UPDATE users SET role = '"'"'admin'"'"' WHERE email = '"'"'you@example.com'"'"';"'
  ```

- **Rate limit**: 30 chat messages per hour and per session (table `chat_rate`), checked before any Gemini call.
- **Consent** is required before storing the email and recorded in `consent_at`. The consent message mentions Gemini as a processor.
- **Rights**: information ("confidentialité"), access ("mes données"), portability ("exporter mes données"), unsubscribe, erasure ("supprimer mes données" deletes the user, sessions and OTP codes). Every newsletter reminds how to unsubscribe.
- **Retention**: expired codes and sessions are deleted every night; accounts unsubscribed for 6 months are deleted, after a warning email at 5 months.
- **Minimization**: only email, topics and send settings are stored.
- **Anonymized exports**: no personal address in the workflow files; the sender comes from `SENDER_EMAIL`.

See [docs/registre-traitements.md](docs/registre-traitements.md) (record of processing activities) and [docs/tests-injection.md](docs/tests-injection.md) (prompt injection tests).

## Database

| Table | Content |
| --- | --- |
| `users` | email, role, topics, send time, timezone, subscription, last send, "send now" flag, GDPR consent, unsubscribe and deletion-warning dates |
| `login_otp` | hashed OTP codes, attempts, expiry (10 min) |
| `sessions` | chat session → user, expiry (12 h) |
| `chat_rate` | messages per session and per hour (rate limit) |

## Troubleshooting

**`EACCES: permission denied, open '/home/node/.n8n/config'`**: the `n8n/` folder belongs to root. Fix it with:

```bash
docker compose down
sudo chown -R $USER:$USER n8n
docker compose up -d
```

**`column … does not exist` / `relation "chat_rate" does not exist`**: your database was created before these changes. Update it without losing data:

```bash
docker compose exec -T db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"' <<'SQL'
ALTER TABLE users ADD COLUMN IF NOT EXISTS send_now BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE users ADD COLUMN IF NOT EXISTS unsubscribed_at TIMESTAMPTZ;
ALTER TABLE users ADD COLUMN IF NOT EXISTS deletion_warned_at TIMESTAMPTZ;
UPDATE users SET unsubscribed_at = now() WHERE NOT active AND unsubscribed_at IS NULL;
CREATE TABLE IF NOT EXISTS chat_rate (
    session_id TEXT NOT NULL, hour TIMESTAMPTZ NOT NULL, count INT NOT NULL DEFAULT 1,
    PRIMARY KEY (session_id, hour)
);
SQL
```

**Empty the tables** (keeps the schema, useful between tests):

```bash
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "TRUNCATE users, sessions, login_otp, chat_rate RESTART IDENTITY CASCADE;"'
```

**Reset the database** (deletes all data and re-applies the schema):

```bash
docker compose down -v
docker compose up -d
```
