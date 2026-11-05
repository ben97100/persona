# Persona – Personalized newsletter

A personalized newsletter service built with **n8n** and **PostgreSQL**.
Users log in through a chat with a one-time code sent by email (no password stored),
then talk to an AI agent to choose their topics and send time. Every day they receive
a newsletter that an LLM writes from RSS feeds.

## Architecture

```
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

The workflows are in [workflows/](workflows/). Import them in n8n with **Workflows → Import from file**, `newsletter.json` first (the chat calls it).

| Workflow | Trigger | Description |
| --- | --- | --- |
| `OTP CHECK.json` | Chat | Checks the chat session. Logged-in users talk to the AI agent; others log in: email, GDPR consent, 6-digit code by email (hashed, 10 min, 5 attempts, max 3 codes per 10 min), session of 12 h. |
| `newsletter.json` | Every 30 min, or called by the chat | Reads the RSS feeds once, selects the users who are due (send time passed and not sent today, or asked from the chat), writes a personalized HTML newsletter with Gemini, sends it and records `last_sent_at`. |
| `cleanup.json` | Every night at 3:00 | Deletes expired OTP codes and sessions (GDPR data minimization). |

After importing, set up the credentials in n8n: **Postgres account** (host `db`, port `5432`, values from `.env`), **SMTP account**, and **Google Gemini**.

### What the agent can do

| User says | Tool |
| --- | --- |
| "I like tech and video games" | Modifier centres d'intérêt |
| "send it at 7:30", "I live in Paris" | Modifier heure d'envoi, Modifier fuseau horaire |
| "send me my newsletter now" | Recevoir ma newsletter (runs the newsletter workflow) |
| "mes données" | Voir mon profil (every stored field) |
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

- **Consent** is required before storing the email and recorded in `consent_at`.
- **Rights**: access ("mes données"), unsubscribe, erasure ("supprimer mes données" deletes the user, sessions and OTP codes). Every newsletter reminds how to unsubscribe.
- **Minimization**: only email, topics and send settings are stored; expired codes and sessions are deleted every night.
- **Anonymized exports**: no personal address in the workflow files; the sender comes from `SENDER_EMAIL`.

## Database

| Table | Content |
| --- | --- |
| `users` | email, role, topics, send time, timezone, subscription, last send, "send now" flag, GDPR consent |
| `login_otp` | hashed OTP codes, attempts, expiry (10 min) |
| `sessions` | chat session → user, expiry (12 h) |

## Troubleshooting

**`EACCES: permission denied, open '/home/node/.n8n/config'`**: the `n8n/` folder belongs to root. Fix it with:

```bash
docker compose down
sudo chown -R $USER:$USER n8n
docker compose up -d
```

**`column "send_now" does not exist`**: your database was created before this column. Add it without losing data:

```bash
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "ALTER TABLE users ADD COLUMN IF NOT EXISTS send_now BOOLEAN NOT NULL DEFAULT FALSE;"'
```

**Empty the tables** (keeps the schema, useful between tests):

```bash
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "TRUNCATE users, sessions, login_otp RESTART IDENTITY CASCADE;"'
```

**Reset the database** (deletes all data and re-applies the schema):

```bash
docker compose down -v
docker compose up -d
```
