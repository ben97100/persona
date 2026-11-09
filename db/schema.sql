-- Utilisateurs : connexion par code email, aucun mot de passe stocké
CREATE EXTENSION IF NOT EXISTS pgcrypto;   -- pour crypt() : hachage du code


CREATE TABLE IF NOT EXISTS users (
    id            SERIAL       PRIMARY KEY,
    email         VARCHAR(255) NOT NULL UNIQUE,
    name          VARCHAR(100),                         -- prénom ou nom affiché (facultatif)
    role         VARCHAR(10)  NOT NULL DEFAULT 'user' CHECK (role IN ('user', 'admin')),

    topics        TEXT[]       NOT NULL DEFAULT '{}',
    send_time     TIME         NOT NULL DEFAULT '08:00',
    timezone      VARCHAR(64)  NOT NULL DEFAULT 'Indian/Reunion',
    last_sent_at  TIMESTAMPTZ,
    active        BOOLEAN      NOT NULL DEFAULT TRUE,   -- FALSE = désabonné
    send_now      BOOLEAN      NOT NULL DEFAULT FALSE,  -- newsletter demandée via le chat
    retry_at      TIMESTAMPTZ,                          -- après un échec d'envoi : prochain essai
    format        VARCHAR(10)  NOT NULL DEFAULT 'html' CHECK (format IN ('html', 'texte', 'reseaux')),
    article_count SMALLINT     NOT NULL DEFAULT 5 CHECK (article_count BETWEEN 3 AND 10),
    feedback      VARCHAR(500) NOT NULL DEFAULT '',     -- consignes de l'utilisateur pour ses newsletters
    blocked_sources TEXT[]     NOT NULL DEFAULT '{}',   -- domaines exclus (ex : numerama.com)
    last_newsletter JSONB,                              -- articles envoyés la dernière fois (pour les retours)
    unsubscribed_at    TIMESTAMPTZ,                     -- RGPD : compte supprimé 6 mois après
    deletion_warned_at TIMESTAMPTZ,                     -- mail de prévenance envoyé avant suppression

    consent_at    TIMESTAMPTZ  NOT NULL,                -- RGPD : consentement obligatoire
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- Codes OTP à 6 chiffres envoyés par email
CREATE TABLE IF NOT EXISTS login_otp (
    id          SERIAL       PRIMARY KEY,
    email       VARCHAR(255) NOT NULL,
    code_hash   TEXT         NOT NULL,                  -- jamais le code en clair
    attempts    INT          NOT NULL DEFAULT 0,
    session_id TEXT NOT NULL,
    expires_at  TIMESTAMPTZ  NOT NULL DEFAULT now() + INTERVAL '10 minutes',
    created_at  TIMESTAMPTZ  NOT NULL DEFAULT now()
);


-- Session de chat connectée → utilisateur
CREATE TABLE IF NOT EXISTS sessions (
    session_id  TEXT         PRIMARY KEY,                 -- sessionId du Chat Trigger
    user_id     INT          NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    expires_at  TIMESTAMPTZ  NOT NULL DEFAULT now() + INTERVAL '12 hours'
);

-- Limite de messages dans le chat (protège le quota Gemini)
CREATE TABLE IF NOT EXISTS chat_rate (
    session_id  TEXT         NOT NULL,
    hour        TIMESTAMPTZ  NOT NULL,                    -- début de l'heure en cours
    count       INT          NOT NULL DEFAULT 1,
    PRIMARY KEY (session_id, hour)
);
