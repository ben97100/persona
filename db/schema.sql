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


-- Flux RSS lus par la newsletter (une ligne par flux ; active = FALSE pour en couper un)
CREATE TABLE IF NOT EXISTS sources (
    id        SERIAL  PRIMARY KEY,
    category  TEXT    NOT NULL,
    url       TEXT    NOT NULL UNIQUE,
    active    BOOLEAN NOT NULL DEFAULT TRUE
);

INSERT INTO sources (category, url) VALUES
    ('international', 'https://www.lemonde.fr/international/rss_full.xml'),
    ('économie', 'https://www.lemonde.fr/economie/rss_full.xml'),
    ('économie', 'https://feeds.bbci.co.uk/news/business/rss.xml'),
    ('tech', 'https://www.lemonde.fr/pixels/rss_full.xml'),
    ('tech', 'https://www.numerama.com/feed/'),
    ('tech', 'https://www.01net.com/actualites/feed/'),
    ('science', 'https://www.lemonde.fr/sciences/rss_full.xml'),
    ('science', 'https://www.sciencesetavenir.fr/rss.xml'),
    ('sport', 'https://www.lemonde.fr/sport/rss_full.xml'),
    ('sport', 'https://www.francetvinfo.fr/sports.rss'),
    ('jeux vidéo', 'http://www.gamekult.com/feeds/actu.html'),
    ('jeux vidéo', 'https://www.jeuxvideo.com/rss/rss.xml'),
    ('musique', 'https://www.resmusica.com/feed/'),
    ('cinéma', 'https://www.lemonde.fr/cinema/rss_full.xml'),
    ('culture', 'https://www.lemonde.fr/culture/rss_full.xml'),
    ('environnement', 'https://www.lemonde.fr/planete/rss_full.xml'),
    ('santé', 'https://www.lemonde.fr/sante/rss_full.xml'),
    ('la réunion', 'https://www.clicanoo.re/rss'),
    ('actualité', 'https://www.france24.com/fr/rss'),
    ('actualité', 'https://www.lemonde.fr/rss/une.xml')
ON CONFLICT (url) DO NOTHING;
