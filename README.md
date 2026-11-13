# Persona – Personalized newsletter

An AI news aggregator with no UI, built with **n8n**, **PostgreSQL** and a **local LLM (Ollama)**.
Users talk to a chatbot: they log in with a one-time code sent by email, give their topics and a time,
and every day at that minute they receive an HTML newsletter written by the LLM from fresh RSS news.
Everything runs in Docker: no external AI service, no API key, no Code node.

More: [keynote](docs/keynote.md) · [optimisation](docs/optimisation.md) ·
[GDPR record](docs/registre-traitements.md) · [security tests](docs/tests-injection.md)

## Architecture

```text
chat ─▶ OTP CHECK : rate limit → session? ─┬─ no  ─▶ email → consent → code by email → session
                                           └─ yes ─▶ "supprimer mes données" / "me désabonner" ─▶ fixed SQL (no AI)
                                                     anything else ─▶ AI Agent (Ollama + 9 Postgres tools)
every minute ─▶ newsletter : anyone due? → RSS feeds → last 24 h → 30 freshest → LLM writes HTML → email
every night  ─▶ cleanup     : expired codes/sessions, accounts unsubscribed for 6 months
chat         ─▶ data export : JSON file of the user's data, by email
any failure  ─▶ error alert : email to the admin            (all workflows share PostgreSQL)
```

The Chat Trigger is the only entry point for users; the other triggers only automate sending and maintenance.
The LLM is `qwen3:4b-instruct-2507-q4_K_M` (set by `OLLAMA_MODEL` in [docker-compose.yml](docker-compose.yml)).

## Requirements

- [Docker](https://docs.docker.com/get-docker/) with Docker Compose, ~6 GB of disk, 8 GB of RAM (no GPU needed)
- An SMTP account (for example Gmail with an [app password](https://myaccount.google.com/apppasswords))
- **Community nodes: none.** Only official n8n nodes.

## Installation

1. Create a `.env` file at the root:

   ```env
   GENERIC_TIMEZONE=Indian/Reunion
   POSTGRES_DB=persona
   POSTGRES_USER=persona
   POSTGRES_PASSWORD=change-me
   SENDER_EMAIL=you@gmail.com   # sender of every email = your SMTP address
   ```

2. Create the n8n folders yourself (otherwise Docker creates them as root and n8n fails with `EACCES`), then start:

   ```bash
   mkdir -p n8n/data n8n/local-files
   docker compose up -d
   docker compose logs -f ollama-pull   # first start only: wait for "success" (~2.5 GB model)
   ```

3. Open <http://localhost:5678> and create the n8n owner account.

The database schema ([db/schema.sql](db/schema.sql)), including the 20 RSS sources, is applied on the first start.

## Credentials

Create them in **Overview → Credentials → Create credential**, with exactly these names:

| Type | Name | Values |
| --- | --- | --- |
| Postgres | `Postgres account` | Host `db`, port `5432`, SSL disabled, database/user/password from `.env` |
| SMTP | `SMTP account` | User = `SENDER_EMAIL`, your SMTP password; Gmail: `smtp.gmail.com`, `465`, SSL on |
| Ollama | `Ollama account` | Base URL `http://ollama:11434`, no API key |

OTP CHECK and newsletter use all three; data export and cleanup use Postgres and SMTP; error alert uses SMTP.
No credential is stored in this repository: the workflow files only reference these names.

## Import the workflows

Import from the command line: this keeps the workflow IDs, so the chat can call `newsletter` and
`data export`. (**Import from file** in the UI gives new IDs and breaks these links.)

```bash
docker compose cp workflows n8n:/tmp/workflows
docker compose exec n8n n8n import:workflow --separate --input=/tmp/workflows
```

Reload n8n, check that no node shows a red warning, then click **Publish** on `OTP CHECK`, `newsletter`,
`data export` and `cleanup`. `error alert` cannot be published: n8n runs it when another workflow fails.

## Using Persona through the chatbot

Open the chat URL of the **When chat message received** node:
<http://localhost:5678/webhook/bff240f5-701f-467e-96b5-458226d5560f/chat>

| You write | Persona |
| --- | --- |
| any message, then your email | shows what is stored and asks for consent (**J'accepte** / **Je refuse**) |
| the 6-digit code received by email | logs you in for 12 h (code valid 10 min, 5 attempts, 3 codes per 10 min) |
| "Je veux de la tech et du sport" | saves your topics |
| "Envoie-la moi à 7h30" / "J'habite à Paris" | saves your send time / timezone (default `Indian/Reunion`) |
| "Mes données" | shows everything stored about you |
| "Envoie-moi ma newsletter maintenant" | sends it right away |
| "Plus cette source : numerama.com" | blocks that source |
| "Fais-la plus courte, avec plus de foot" | saves instructions for the next newsletters |
| "Exporter mes données" | emails you a JSON file of your data |
| "Confidentialité" | privacy policy (works before login too) |
| "Me désabonner" / "Me réabonner" | stops / restarts the sending |
| "Supprimer mes données" | asks for confirmation, then deletes the account |

Unsubscribe and deletion are handled by fixed SQL queries, not by the LLM: their success message is
shown only when the database confirms the change.

## Quickly test a scheduled sending

1. In the chat, logged in: "Envoie-moi ma newsletter à HH:MM", with a time **2 or 3 minutes from now**.
2. Wait: `newsletter` checks every minute, the email arrives about 1 minute after that time
   (the LLM needs 30 to 90 s on a laptop CPU). **Executions** in n8n shows the run.

One newsletter per day per user. To test again the same day:

```bash
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "UPDATE users SET last_sent_at = NULL;"'
```

To start again as a new user (workflows and credentials are kept), then open the chat in a private window:

```bash
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "DELETE FROM users; DELETE FROM sessions; DELETE FROM login_otp; DELETE FROM chat_rate;"'
```

## Data storage

| Where | What |
| --- | --- |
| PostgreSQL (volume `db_data`) | `users` (email, topics, time, timezone, instructions, blocked sources, consent and sending dates), `login_otp` (hashed codes), `sessions` (12 h), `chat_rate` (rate limit), `sources` (RSS feeds) |
| `./n8n/data` | n8n workflows, encrypted credentials, chat memory (git-ignored) |
| volume `ollama_data` | the LLM |

To add a feed: `INSERT INTO sources (category, url) VALUES ('tech', 'https://example.com/feed.xml');`

## Troubleshooting

| Problem | Fix |
| --- | --- |
| `EACCES: permission denied … /home/node/.n8n/config` | `docker compose down`, `sudo chown -R $USER:$USER n8n`, `docker compose up -d` |
| `model '…' not found` | the model is still downloading: wait for `success` in `docker compose logs -f ollama-pull` |
| First chat answer is slow | the model loads into memory once (~15 s), then answers in a few seconds |
| `port is already allocated` (11434) | Ollama also runs on your machine: `sudo systemctl stop ollama` |
| "Workflow is not active and cannot be executed" | publish `newsletter` and `data export` |
| `relation "sources" does not exist` | `docker compose exec -T db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < db/schema.sql` |
| Several copies of a workflow | delete the unpublished copies; import only from the command line |
| No email received | test the `SMTP account` credential; `SENDER_EMAIL` must be the same address |

Reset everything (data and model): `docker compose down -v && docker compose up -d`.
