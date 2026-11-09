# Persona – Personalized newsletter

A personalized AI news aggregator with no UI, built with **n8n**, **PostgreSQL** and a **local LLM (Ollama)**.
Users talk to a chatbot: they log in with a one-time code sent by email (no password stored),
then tell an AI agent their topics and the time they want their newsletter. Every day, at that
exact minute, they receive an HTML newsletter that the LLM writes from fresh RSS news.
Everything runs on your machine with Docker: no external AI service, no API key.

- [Architecture](#architecture)
- [Requirements](#requirements)
- [Installation](#installation)
- [Credentials](#credentials)
- [Import and configure the workflows](#import-and-configure-the-workflows)
- [Using Persona through the chatbot](#using-persona-through-the-chatbot)
- [Quickly test a scheduled sending](#quickly-test-a-scheduled-sending)
- [Testing several times](#testing-several-times)
- [News sources](#news-sources)
- [Security and GDPR](#security-and-gdpr)
- [Data storage](#data-storage)
- [Troubleshooting](#troubleshooting)

## Architecture

```text
                 ┌──────────────────────────── OTP CHECK (chat) ───────────────────────────────┐
 User ── chat ──▶│ rate limit → session? ─┬─ yes ─▶ GDPR command? ─┬─ "supprimer mes données" ─▶ confirm → DELETE
                 │                        │                         ├─ "me désabonner"        ─▶ UPDATE active = false
                 │                        │                         └─ anything else          ─▶ AI Agent (Ollama + Postgres tools)
                 │                        └─ no ──▶ email → consent → OTP by email → session    │
                 └───────────────────────────────┬─────────────────────────────────────────────┘
                                                 │ writes users (topics, send_time, timezone…)
                                                 │ "send me my newsletter now" → calls ↓
                 ┌───────────────────────────── newsletter ───────────────────────────────────┐
 every minute ──▶│ anyone due? → 20 RSS feeds → articles of the last 24 h → reserve users       │
                 │ → per user: topics, blocked sources → Ollama picks 5 stories, writes HTML    │
                 │ → email with an unsubscribe reminder                                         │
                 └─────────────────────────────────────────────────────────────────────────────┘
 every night ───▶ cleanup : expired codes and sessions, accounts unsubscribed for 6 months
 chat ──────────▶ data export : JSON file of the user's data, sent by email
 any failure ───▶ error alert : email to the admin
                     all workflows share the PostgreSQL database
```

The chat is the only entry point for users: every feature is available from the Chat Trigger.
The other triggers (schedule, sub-workflow calls) only automate the sending and maintenance.

The LLM is **`qwen3:4b-instruct-2507-q4_K_M`**, served by the `ollama` Docker service. It was chosen
because it calls the agent's tools reliably and runs on a laptop CPU without a GPU. The model is set
in one place: `OLLAMA_MODEL` in [docker-compose.yml](docker-compose.yml).

## Requirements

- [Docker](https://docs.docker.com/get-docker/) with Docker Compose
- About **6 GB of free disk** (Ollama image + model) and **8 GB of RAM**; no GPU needed
- An SMTP account to send emails (for example a Gmail address with an [app password](https://myaccount.google.com/apppasswords))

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

5. Wait for the model download (about 2.5 GB, only the first time). It is done when this shows `success`:

   ```bash
   docker compose logs -f ollama-pull
   ```

6. Open n8n at <http://localhost:5678> and create the owner account.

The database schema ([db/schema.sql](db/schema.sql)) is applied automatically on the first start.

## Credentials

Create three credentials in n8n: **Overview → Credentials → Create credential**. Give them exactly
these names: the imported workflows then find them automatically. Click **Save** to test each one.

| Credential type | Name | Field | Value |
| --- | --- | --- | --- |
| **Postgres** | `Postgres account` | Host | `db` (the Docker service, not `localhost`) |
| | | Database / User / Password | `POSTGRES_DB` / `POSTGRES_USER` / `POSTGRES_PASSWORD` from `.env` |
| | | Port / SSL | `5432` / Disable |
| **SMTP** | `SMTP account` | User | your email address (same as `SENDER_EMAIL`) |
| | | Password | your SMTP password (for Gmail: an app password) |
| | | Host / Port / SSL/TLS | Gmail: `smtp.gmail.com` / `465` / on |
| **Ollama** | `Ollama account` | Base URL | `http://ollama:11434` (no API key) |

| Workflow | Postgres | SMTP | Ollama |
| --- | :-: | :-: | :-: |
| OTP CHECK | ✅ | ✅ | ✅ |
| newsletter | ✅ | ✅ | ✅ |
| data export | ✅ | ✅ | |
| cleanup | ✅ | ✅ | |
| error alert | | ✅ | |

No credential is stored in this repository: the workflow files only reference these names.

## Import and configure the workflows

1. Import all the files of [workflows/](workflows/) **from the command line**. This keeps the
   workflow IDs, so the links between workflows (the chat calls `newsletter` and `data export`)
   work right away. **Workflows → Import from file** gives new IDs and breaks these links.

   ```bash
   docker compose cp workflows n8n:/tmp/workflows
   docker compose exec n8n n8n import:workflow --separate --input=/tmp/workflows
   ```

   Then reload the n8n page.

   | File | Workflow | Trigger | Role |
   | --- | --- | --- | --- |
   | `OTP CHECK.json` | OTP CHECK | chat | Login, GDPR commands and AI agent: the product itself. |
   | `newsletter.json` | newsletter | every minute, or called by the chat | Sends the newsletter to the users whose time has come. |
   | `export.json` | data export | called by the chat | Emails the user a JSON file of their data. |
   | `cleanup.json` | cleanup | every night at 3:00 | Deletes expired data. |
   | `error.json` | error alert | another workflow fails | Emails an alert to `SENDER_EMAIL`. |

2. Open each workflow and check that no node shows a red warning. If one does, select the
   credential in the node.
3. **Publish** `OTP CHECK`, `newsletter`, `data export` and `cleanup` (**Publish** button, top right).
   `data export` and `newsletter` must be published too, because the chat calls them.
   `error alert` cannot be published, and does not need to be: n8n runs it when another workflow fails.

## Using Persona through the chatbot

The chat is a real public page, usable without n8n: once `OTP CHECK` is published, open the **Chat URL**
shown in its **When chat message received** node, by default
<http://localhost:5678/webhook/bff240f5-701f-467e-96b5-458226d5560f/chat>.

### 1. Log in

| You | Persona |
| --- | --- |
| any message | asks for your email address |
| `you@example.com` | shows what is stored and why, and asks for your consent |
| click **J'accepte** | sends a 6-digit code by email (valid 10 min) |
| the code | "✅ Code validé, tu es connecté !" (5 attempts max, 3 codes max per 10 min) |

You stay logged in for 12 hours in this browser.

### 2. Talk to the agent

In French, in your own words:

| Example | What happens |
| --- | --- |
| "Je veux de la tech, du sport et des jeux vidéo" | saves your topics |
| "Envoie-la moi à 7h30" | saves your send time |
| "J'habite à Paris" | saves your timezone (default `Indian/Reunion`) |
| "Mes données" | shows everything stored about you |
| "Envoie-moi ma newsletter maintenant" | sends it right away |
| "Plus cette source : numerama.com" | blocks that source for the next newsletters |
| "Fais-la plus courte, avec plus de foot" | saves your instructions for the next newsletters |
| "Exporter mes données" | emails you a JSON file of your data |
| "Confidentialité" | privacy policy (also works before login) |
| "Me réabonner" | restarts the sending |

### 3. GDPR commands (handled without the AI)

These two commands are detected by a **Switch** node before the agent and run fixed database queries.
The LLM never handles them, so it cannot claim it did something it did not do.

| You | What happens |
| --- | --- |
| "Me désabonner" | the sending stops at once; the account is kept 6 months |
| "Supprimer mes données" | asks for confirmation with two buttons; **Oui, tout supprimer** deletes the account, its sessions and its codes |

The success message is shown only if the database confirms the change.

## Quickly test a scheduled sending

The `newsletter` workflow checks every minute who is due, so the email arrives within about a minute of the chosen time.

1. Make sure the `newsletter` workflow is **published**.
2. In the chat, logged in, set a time **2 or 3 minutes from now**, for example:
   "Envoie-moi ma newsletter à 14h32".
3. Wait: the email arrives at that time. In n8n, **Executions** shows the run of `newsletter`.

A user receives one newsletter per day. To test again the same day, reset the last sending:

```bash
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "UPDATE users SET last_sent_at = NULL;"'
```

## Testing several times

**Start again as a new user** (deletes accounts, sessions, codes and rate-limit counters; workflows and credentials are kept):

```bash
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "DELETE FROM users; DELETE FROM sessions; DELETE FROM login_otp; DELETE FROM chat_rate;"'
```

Then open the chat in a **private window**: the browser keeps the chat session, a private window starts a new one.

**Only log out** (keeps the account, and allows a new sending today):

```bash
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "DELETE FROM sessions; UPDATE users SET last_sent_at = NULL;"'
```

## News sources

The `newsletter` workflow reads 20 RSS feeds in 13 categories: actualité, international, économie,
tech, science, sport, jeux vidéo, musique, cinéma, culture, environnement, santé, la réunion.
Only articles of the last 24 hours are kept (6 per category at most). For each user:

1. the articles of their blocked sources are removed, and only their categories are kept when they are
   recognized (synonyms included: "foot" → sport), which reduces the text sent to the LLM;
2. the LLM picks the most relevant stories (5 by default) and writes the newsletter in simple HTML,
   with a link to each story. The prompt only gives it the real articles of the day and forbids inventing any;
3. the email adds an unsubscribe reminder, and the newsletter is kept so the user can comment on it.

To add a source, add one line in the **Sources RSS** node of `newsletter`:

```js
{ category: 'tech', url: 'https://example.com/feed.xml', match: 'example.com' },
```

`match` is a part of the article URLs, used to find their category. A feed that fails is skipped.

## Security and GDPR

- **No password**: login with a one-time code, stored hashed (`pgcrypto` / bcrypt), limited in time, attempts and sending rate.
- **Agent isolation**: every tool takes the `user_id` from the server-side session, never from the LLM. A prompt injection cannot reach another account.
- **GDPR commands without the AI**: unsubscribe and deletion are detected by a Switch node and run fixed SQL queries, so they always behave the same way.
- **Rate limit**: 30 chat messages per hour and per session (table `chat_rate`), checked before any LLM call. This matters because the chat is public.
- **Local AI**: the LLM runs in the `ollama` container; messages, topics and articles never leave the server.
- **Article text is data**: the prompt tells the LLM to ignore any instruction found in an article and to use only the links it is given. As the LLM writes the HTML, this is a mitigation, not a guarantee.
- **Parameterized SQL** everywhere (`$1`, `$2`): no SQL injection through the chat.
- **No double sending**: users are reserved with a single `UPDATE … FOR UPDATE SKIP LOCKED` before the email is written. If the LLM or SMTP fails, the reservation is cancelled (retried 15 minutes later) and an alert is emailed.
- **Consent** is required before storing the email and recorded in `consent_at`.
- **Rights**: information ("confidentialité"), access ("mes données"), portability ("exporter mes données"), unsubscribe, erasure ("supprimer mes données"). Every newsletter reminds how to unsubscribe.
- **Retention**: expired codes and sessions are deleted every night; accounts unsubscribed for 6 months are deleted, after a warning email at 5 months.
- **Anonymized exports**: no credential and no personal address in the workflow files; the sender comes from `SENDER_EMAIL`.

## Data storage

All data is in **PostgreSQL 17**, in the Docker volume `db_data`. The model is in the volume
`ollama_data`. n8n's own data (workflows, encrypted credentials, chat memory) is in `./n8n/data`.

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

**`model '…' not found`**: the model is still downloading. Wait for `success` in `docker compose logs -f ollama-pull`.

**The first answer of the chat is slow**: the model is loaded into memory on the first message
(about 15 s on a laptop CPU), then it stays loaded and answers in a few seconds.

**`port is already allocated` for 11434**: Ollama is also installed on your machine. Stop it
(`sudo systemctl stop ollama`) or remove the `ports:` lines of the `ollama` service; n8n reaches it through the Docker network.

**"Workflow is not active and cannot be executed"** in the chat: publish `newsletter` and `data export`.

**Several copies of the same workflow**: they come from importing several times. Delete the copies
that are not published, or empty n8n and import again from the command line (see above).

**No email received**: check the `SMTP account` credential and that `SENDER_EMAIL`
is the same address. After changing `.env`, run `docker compose up -d` again.

**Reset the database** (deletes all data, including the downloaded model, and re-applies the schema):

```bash
docker compose down -v
docker compose up -d
```
