# Persona – Personalized newsletter

An AI news aggregator with no UI, built with **n8n**, **PostgreSQL** and **local LLMs (Ollama)**.
Users talk to a chatbot: they log in with a one-time code sent by email, give their topics and a time,
and every day at that minute they receive an HTML newsletter written by the LLM from fresh RSS news.
Everything runs in Docker: no external AI service, no API key, no Code node.

More: [GDPR record](docs/registre-traitements.md) · [security tests](docs/tests-injection.md)

## Architecture

```text
chat ─▶ OTP CHECK : rate limit → session? ─┬─ no  ─▶ email → consent → code by email → session
                                           └─ yes ─▶ simple command? ─▶ fixed SQL, instant (no AI)
                                                     anything else  ─▶ AI Agent (qwen3 + 4 Postgres tools)
every minute ─▶ newsletter : anyone due? → RSS feeds → last 24 h → 80 freshest → reserve users
                             → per user: 10 best articles for their topics (no AI) → gemma3 picks 5 and writes HTML → email
every night  ─▶ cleanup     : expired codes/sessions, accounts unsubscribed for 6 months
chat         ─▶ data export : JSON file of the user's data, by email
any failure  ─▶ error alert : email to the admin            (all workflows share PostgreSQL)
```

The Chat Trigger is the only entry point for users; the other triggers only automate sending and maintenance.

**Where the AI is used, and where it is not.** The AI is used only where text must be understood or written:

| Task | Done by |
| --- | --- |
| Understand free sentences: topics ("du foot et de l'IA" → sport, tech), timezone from a city, feedback on content or tone | `qwen3:4b-instruct-2507-q4_K_M` (`OLLAMA_MODEL`) |
| Pick the most relevant articles for each reader and summarize them | `gemma3:4b` (`OLLAMA_MODEL_SUMMARY`) |
| Login, send time, "send it now", block a source, show/export data, (un)subscribe, delete account | fixed rules and SQL: instant and always correct |

Both models are set in [docker-compose.yml](docker-compose.yml). `OLLAMA_NUM_PARALLEL=2` lets the chat answer
while a newsletter is being written.

## Requirements

- [Docker](https://docs.docker.com/get-docker/) with Docker Compose, ~10 GB of disk, 16 GB of RAM recommended
  (the two models use ~8.5 GB when loaded; no GPU needed)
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
   docker compose logs -f ollama-pull   # first start only: wait until it exits (two models, ~6 GB)
   ```

3. Open <http://localhost:5678> and create the n8n owner account.

The database schema ([db/schema.sql](db/schema.sql)), including the 20 RSS sources, is applied on the first start.

## Credentials

Create them in **Overview → Credentials → Create credential**, with exactly these names:

| Type | Name | Values |
| --- | --- | --- |
| Postgres | `Postgres account` | Host `db`, port `5432`, SSL disabled, database/user/password from `.env` |
| SMTP | `SMTP account` | User = `SENDER_EMAIL`, your SMTP password; Gmail: `smtp.gmail.com`, `465`, SSL on |
| Ollama | `Ollama account` | Base URL `http://ollama:11434`; API key: leave empty (if n8n requires a value, type any text, it is ignored) |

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

After any import from the command line, **reload the n8n page before saving**: an editor tab left open on the
old version overwrites the new one when you click Save or Publish.

## Using Persona through the chatbot

Open the chat URL of the **When chat message received** node:
<http://localhost:5678/webhook/bff240f5-701f-467e-96b5-458226d5560f/chat>

| You write | Persona | Answered by |
| --- | --- | --- |
| any message, then your email | shows what is stored and asks for consent (**J'accepte** / **Je refuse**) | fixed rules |
| the 6-digit code received by email | logs you in for 12 h (code valid 10 min, 5 attempts, 3 codes per 10 min) | fixed rules |
| "Je veux de la tech et du sport" / "Ajoute la musique" | saves your topics | AI |
| "J'habite à Paris" | saves your timezone (default `Indian/Reunion`) | AI |
| "Fais-la plus courte, avec plus de foot" | saves instructions for the next newsletters | AI |
| "Envoie-la moi à 7h30" / "18h" | saves your send time | instant |
| "Envoie-moi ma newsletter" | queues it: the email arrives a few minutes later | instant |
| "Bloque numerama.com" | blocks that source | instant |
| "Mes données" | shows everything stored about you | instant |
| "Exporter mes données" | emails you a JSON file of your data | instant |
| "Confidentialité" | privacy policy (works before login too) | instant |
| "Me désabonner" / "Me réabonner" | stops / restarts the sending | instant |
| "Supprimer mes données" | asks for confirmation, then deletes the account | instant |

To log back in later (or after the 12 h session), give the same email: you get a new code and find your
account as you left it.

Instant commands are handled by fixed SQL queries, not by the LLM: their message is shown only when the
database confirms the change. AI answers take about 5 to 25 s on a laptop CPU.

## Quickly test a scheduled sending

1. In the chat, logged in: give your topics ("Je veux du foot et de l'IA"), then "HH:MM" with a time
   **2 or 3 minutes from now**.
2. Wait: `newsletter` checks every minute, the email arrives about 2 to 4 minutes after that time
   (the LLM writes it on the CPU). **Executions** in n8n shows the run.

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
| volume `ollama_data` | the two LLMs |

To add a feed: `INSERT INTO sources (category, url) VALUES ('tech', 'https://example.com/feed.xml');`

## Troubleshooting

| Problem | Fix |
| --- | --- |
| `EACCES: permission denied … /home/node/.n8n/config` | `docker compose down`, `sudo chown -R $USER:$USER n8n`, `docker compose up -d` |
| `model '…' not found` | the models are still downloading: wait until `docker compose logs -f ollama-pull` exits |
| First chat answer is slow | the model loads into memory and reads its instructions once (~1 min), then answers in a few seconds |
| A change made from the command line disappeared | an old n8n tab overwrote it: reload the page, then import again |
| `port is already allocated` (11434) | Ollama also runs on your machine: `sudo systemctl stop ollama` |
| "Workflow is not active and cannot be executed" | publish `newsletter` and `data export` |
| `relation "sources" does not exist` | `docker compose exec -T db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < db/schema.sql` |
| Several copies of a workflow | delete the unpublished copies; import only from the command line |
| No email received | test the `SMTP account` credential; `SENDER_EMAIL` must be the same address |

To stop Persona, use `docker compose down` (keeps accounts and models).
Reset everything, **deleting all accounts and the models**: `docker compose down -v && docker compose up -d`.
