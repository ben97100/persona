# Persona – Personalized newsletter

A personalized AI news aggregator with no UI, built with **n8n** and **PostgreSQL**.
Users talk to a chatbot: they log in with a one-time code sent by email (no password stored),
then tell an AI agent their topics and the time they want their newsletter. Every day, at that
exact minute, they receive an HTML newsletter that an LLM writes from fresh RSS news.

- [Architecture](#architecture)
- [Requirements](#requirements)
- [Installation](#installation)
- [Credentials](#credentials)
- [Import and configure the workflows](#import-and-configure-the-workflows)
- [Using Persona through the chatbot](#using-persona-through-the-chatbot)
- [Quickly test a scheduled sending](#quickly-test-a-scheduled-sending)
- [News sources](#news-sources)
- [Security and GDPR](#security-and-gdpr)
- [Data storage](#data-storage)
- [Troubleshooting](#troubleshooting)

## Architecture

```text
                 ┌──────────────────────────── OTP CHECK (chat) ─────────────────────────────┐
 User ── chat ──▶│ rate limit → session? ─┬─ yes ─▶ AI Agent (Gemini + memory + Postgres tools)│
                 │                        └─ no ──▶ email → consent → OTP by email → session  │
                 └───────────────────────────────┬───────────────────────────────────────────┘
                                                 │ writes users (topics, send_time, timezone…)
                                                 │ "send me my newsletter now" → calls ↓
                 ┌───────────────────────────── newsletter ─────────────────────────────────┐
 every minute ──▶│ anyone due? → 20 RSS feeds → articles of the last 24 h → reserve users     │
                 │ → per user: topics, blocked sources → Gemini picks 5 stories (JSON)        │
                 │ → cross-check with other sources → email in the user's format              │
                 └───────────────────────────────────────────────────────────────────────────┘
 every night ───▶ cleanup : expired codes and sessions, accounts unsubscribed for 6 months
 chat ──────────▶ data export : JSON file of the user's data, sent by email
 any failure ───▶ error alert : email to the admin
                     all workflows share the PostgreSQL database
```

The chat is the only entry point for users: every feature is available from the Chat Trigger.
The other triggers (schedule, sub-workflow calls) only automate the sending and maintenance.

## Requirements

- [Docker](https://docs.docker.com/get-docker/) with Docker Compose
- An SMTP account to send emails (for example a Gmail address with an [app password](https://myaccount.google.com/apppasswords))
- A Google Gemini API key, free: <https://aistudio.google.com/apikey>

**Community nodes: none.** Only official n8n nodes are used, nothing to install.

## Installation

1. Clone the repository and go to its folder.

2. Create a `.env` file at the root:

   ```env
   GENERIC_TIMEZONE=Indian/Reunion
   POSTGRES_DB=persona
   POSTGRES_USER=persona
   POSTGRES_PASSWORD=change-me
   SENDER_EMAIL=you@gmail.com     # sender of every email, must be your SMTP account address
   # N8N_DIR=./n8n                # optional, where n8n stores its data
   ```

3. Create the n8n folders yourself (otherwise Docker creates them as root and n8n crashes with `EACCES`):

   ```bash
   mkdir -p n8n/data n8n/local-files
   ```

4. Start the services:

   ```bash
   docker compose up -d
   ```

5. Open n8n at <http://localhost:5678> and create the owner account.

The database schema ([db/schema.sql](db/schema.sql)) is applied automatically on the first start.

## Credentials

Create three credentials in n8n: **Overview → Credentials → Create credential** (or from any node,
in its **Credential** field). Give them exactly these names: the imported workflows then find them
automatically. Click **Test** / **Save** to check each one.

| Credential type | Name | Field | Value |
| --- | --- | --- | --- |
| **Postgres** | `Postgres account` | Host | `db` (the Docker service, not `localhost`) |
| | | Database / User / Password | `POSTGRES_DB` / `POSTGRES_USER` / `POSTGRES_PASSWORD` from `.env` |
| | | Port / SSL | `5432` / Disable |
| **SMTP** | `SMTP account` | User | your email address (same as `SENDER_EMAIL`) |
| | | Password | your SMTP password (for Gmail: an app password) |
| | | Host / Port / SSL/TLS | Gmail: `smtp.gmail.com` / `465` / on |
| **Google Gemini(PaLM) Api** | `Google Gemini(PaLM) Api account` | API Key | your Gemini key |

| Workflow | Postgres | SMTP | Gemini |
| --- | :-: | :-: | :-: |
| OTP CHECK | ✅ | ✅ | ✅ |
| newsletter | ✅ | ✅ | ✅ |
| data export | ✅ | ✅ | |
| cleanup | ✅ | ✅ | |
| error alert | | ✅ | |

No credential is stored in this repository: the workflow files only reference these names.

## Import and configure the workflows

1. Import the files of [workflows/](workflows/) with **Workflows → Import from file**, in this order
   (the later ones call the earlier ones):

   | # | File | Workflow | Trigger | Role |
   | --- | --- | --- | --- | --- |
   | 1 | `error.json` | error alert | another workflow fails | Emails an alert to `SENDER_EMAIL`. |
   | 2 | `newsletter.json` | newsletter | every minute, or called by the chat | Sends the newsletter to the users whose time has come. |
   | 3 | `export.json` | data export | called by the chat | Emails the user a JSON file of their data. |
   | 4 | `cleanup.json` | cleanup | every night at 3:00 | Deletes expired data. |
   | 5 | `OTP CHECK.json` | OTP CHECK | chat | Login and AI agent: the product itself. |

2. Open each workflow and check that no node shows a red warning. If one does, select the
   credential in the node.
3. In **OTP CHECK**, open the **Recevoir ma newsletter** and **Exporter mes données** nodes and check
   that they point to the `newsletter` and `data export` workflows (select them again if needed).
4. In each workflow, **Settings → Error workflow** should be `error alert` (select it again if needed).
5. **Activate** (publish) `newsletter`, `cleanup` and `OTP CHECK`.

## Using Persona through the chatbot

The chat is a real public page, usable without n8n: once `OTP CHECK` is active, open the **Chat URL**
shown in its **When chat message received** node, by default
<http://localhost:5678/webhook/bff240f5-701f-467e-96b5-458226d5560f/chat>.
For a quick test you can also click **Open chat** at the bottom of the editor.

### 1. Log in

| You | Persona |
| --- | --- |
| any message | asks for your email address |
| `you@example.com` | shows what is stored and why, and asks for your consent |
| click **J'accepte** | sends a 6-digit code by email (valid 10 min) |
| the code | "✅ Code validé, tu es connecté !" (5 attempts max, 3 codes max per 10 min) |

You stay logged in for 12 hours in this chat. Reloading the chat starts a new session.

### 2. Talk to the agent

In French or English, in your own words:

| Example | What happens |
| --- | --- |
| "Je veux de la tech, du sport et des jeux vidéo" | saves your topics |
| "Envoie-la moi à 7h30" | saves your send time |
| "J'habite à Paris" | saves your timezone (default `Indian/Reunion`) |
| "Mon profil" / "mes données" | shows everything stored about you |
| "Envoie-moi ma newsletter maintenant" | sends it right away (~20 s) |
| "Montre-moi ma dernière newsletter" | shows it in the chat |
| "Je n'ai pas aimé le 3e article, plus cette source" | blocks that source for the next newsletters |
| "Fais-la plus courte, avec plus de foot" | saves your instructions for the next newsletters |
| "Mets-moi 8 articles" | changes the number of stories (3 to 10, default 5) |
| "Je la veux en format réseaux sociaux" | changes the format: `html` (illustrated email), `texte` (plain text), `reseaux` (short post) |
| "Exporter mes données" | emails you a JSON file of your data |
| "Confidentialité" | privacy policy (also works before login) |
| "Me désabonner" / "me réabonner" | stops / restarts the sending |
| "Supprimer mes données" | deletes your account, after confirmation |
| "Stats" | global statistics, **admins only** |

To make a user admin:

```bash
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "UPDATE users SET role = '"'"'admin'"'"' WHERE email = '"'"'you@example.com'"'"';"'
```

## Quickly test a scheduled sending

The `newsletter` workflow checks every minute who is due, so the email arrives within about a minute of the chosen time.

1. Make sure the `newsletter` workflow is **active**.
2. In the chat, logged in, set your timezone and a time **2 or 3 minutes from now**, for example:
   "J'habite à Paris, envoie-moi ma newsletter à 14h32".
3. Wait: the email arrives at that time. In n8n, **Executions** shows the run of `newsletter`.

A user receives one newsletter per day. To test again the same day, reset the last sending:

```bash
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "UPDATE users SET last_sent_at = NULL;"'
```

## News sources

The `newsletter` workflow reads 20 RSS feeds in 13 categories: actualité, international, économie,
tech, science, sport, jeux vidéo, musique, cinéma, culture, environnement, santé, la réunion.
Only articles of the last 24 hours are kept (6 per category at most). For each user:

1. the articles of their blocked sources are removed, and only their categories are kept when they are
   recognized (synonyms included: "foot" → sport), which divides the tokens sent to Gemini by 4 to 6;
2. Gemini picks the most relevant stories (5 by default, 3 to 10 as the user chooses) and summarizes them, answering in JSON with article numbers:
   titles, links and images always come from the feeds, never from the LLM;
3. each story is **cross-checked**: the same news in another source of the day is shown as
   "✔ Recoupé par …", otherwise "⚠ Une seule source pour l'instant";
4. the newsletter is built in the user's format: `html` (illustrated email with the feed images),
   `texte` (plain text) or `reseaux` (short social-media-style post), and kept so the user can comment on it.

Details and measurements: [docs/optimisation.md](docs/optimisation.md).

To add a source, add one line in the **Sources RSS** node of `newsletter`:

```js
{ category: 'tech', url: 'https://example.com/feed.xml', match: 'example.com' },
```

`match` is a part of the article URLs, used to find their category. A feed that fails is skipped.

## Security and GDPR

- **No password**: login with a one-time code, stored hashed (`pgcrypto` / bcrypt), limited in time, attempts and sending rate.
- **Agent isolation**: every tool takes the `user_id` from the server-side session, never from the LLM. A prompt injection cannot reach another account.
- **Admin role**: the `Statistiques` query returns nothing unless the session user has `role = 'admin'`. The check is in SQL, not in the prompt.
- **Rate limit**: 30 chat messages per hour and per session (table `chat_rate`), checked before any Gemini call. This matters because the chat is public.
- **No content from the LLM in links or HTML**: the newsletter LLM only returns article numbers and summaries; summaries are HTML-escaped, links come from the feeds. An instruction hidden in an article cannot add a phishing link.
- **Parameterized SQL** everywhere (`$1`, `$2`): no SQL injection through the chat.
- **No double sending**: users are reserved with a single `UPDATE … FOR UPDATE SKIP LOCKED` before the email is written. If Gemini or SMTP fails, the reservation is cancelled (retried 15 minutes later) and an alert is emailed.
- **Consent** is required before storing the email and recorded in `consent_at`. The consent message mentions Gemini as a processor.
- **Rights**: information ("confidentialité"), access ("mes données"), portability ("exporter mes données"), unsubscribe, erasure ("supprimer mes données"). Every newsletter reminds how to unsubscribe.
- **Retention**: expired codes and sessions are deleted every night; accounts unsubscribed for 6 months are deleted, after a warning email at 5 months.
- **Anonymized exports**: no credential and no personal address in the workflow files; the sender comes from `SENDER_EMAIL`.

See [docs/registre-traitements.md](docs/registre-traitements.md) (record of processing activities)
and [docs/tests-injection.md](docs/tests-injection.md) (security tests).

## Data storage

All data is in **PostgreSQL 17**, in the Docker volume `db_data`. n8n's own data (workflows,
encrypted credentials, chat memory) is in `./n8n/data`.

| Table | Content |
| --- | --- |
| `users` | email, role, topics, send time, timezone, format, number of stories, instructions, blocked sources, last newsletter, subscription, last send, "send now" flag, retry time after a failure, GDPR consent, unsubscribe and deletion-warning dates |
| `login_otp` | hashed OTP codes, attempts, expiry (10 min) |
| `sessions` | chat session → user, expiry (12 h) |
| `chat_rate` | messages per session and per hour (rate limit) |

PostgreSQL is also reachable from your machine at `localhost:5432` (for psql or DBeaver).

## Troubleshooting

**`EACCES: permission denied, open '/home/node/.n8n/config'`**: the `n8n/` folder belongs to root. Fix it with:

```bash
docker compose down
sudo chown -R $USER:$USER n8n
docker compose up -d
```

**No email received**: check the `SMTP account` credential (**Test** button) and that `SENDER_EMAIL`
is the same address. After changing `.env`, run `docker compose up -d` again.

**`column … does not exist` / `relation "chat_rate" does not exist`**: your database was created before these changes. Update it without losing data:

```bash
docker compose exec -T db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"' <<'SQL'
ALTER TABLE users ADD COLUMN IF NOT EXISTS send_now BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE users ADD COLUMN IF NOT EXISTS retry_at TIMESTAMPTZ;
ALTER TABLE users ADD COLUMN IF NOT EXISTS unsubscribed_at TIMESTAMPTZ;
ALTER TABLE users ADD COLUMN IF NOT EXISTS deletion_warned_at TIMESTAMPTZ;
ALTER TABLE users ADD COLUMN IF NOT EXISTS format VARCHAR(10) NOT NULL DEFAULT 'html' CHECK (format IN ('html', 'texte', 'reseaux'));
ALTER TABLE users ADD COLUMN IF NOT EXISTS article_count SMALLINT NOT NULL DEFAULT 5 CHECK (article_count BETWEEN 3 AND 10);
ALTER TABLE users ADD COLUMN IF NOT EXISTS feedback VARCHAR(500) NOT NULL DEFAULT '';
ALTER TABLE users ADD COLUMN IF NOT EXISTS blocked_sources TEXT[] NOT NULL DEFAULT '{}';
ALTER TABLE users ADD COLUMN IF NOT EXISTS last_newsletter JSONB;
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
