-- +goose Up
-- Пользователи, сессии (refresh-токены), согласия, устройства и напоминания.
-- Все таблицы с user_id удаляются каскадом вместе с аккаунтом (DELETE /v1/me).

CREATE TABLE users (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    auth_type      text NOT NULL CHECK (auth_type IN ('apple', 'anonymous')),
    -- HMAC-SHA256(pepper, Apple "sub"): по хэшу находим аккаунт при входе, сам sub не храним.
    apple_sub_hash bytea UNIQUE,
    language       text NOT NULL DEFAULT 'ru' CHECK (language IN ('ru', 'kk', 'en')),
    goals          text[] NOT NULL DEFAULT '{}'
                   CHECK (goals <@ ARRAY['sleep', 'anxiety', 'focus', 'emotions']),
    created_at     timestamptz NOT NULL DEFAULT now(),
    updated_at     timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT users_apple_sub_matches_type
        CHECK ((auth_type = 'apple') = (apple_sub_hash IS NOT NULL))
);

-- Refresh-токены. В БД только SHA-256 хэш токена.
-- family_id объединяет цепочку ротации: если предъявлен уже использованный токен
-- (rotated_at IS NOT NULL), отзываем всю семью (обнаружение повторного использования).
CREATE TABLE sessions (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id      uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    family_id    uuid NOT NULL,
    token_hash   bytea NOT NULL UNIQUE,
    device_id    uuid NOT NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    expires_at   timestamptz NOT NULL,
    rotated_at   timestamptz,
    revoked_at   timestamptz,
    rotated_from uuid REFERENCES sessions (id) ON DELETE SET NULL
);
CREATE INDEX sessions_user_id_idx ON sessions (user_id);
CREATE INDEX sessions_family_id_idx ON sessions (family_id);
CREATE INDEX sessions_expires_at_idx ON sessions (expires_at);

-- Текущие согласия (F-03). Каждое включение/выключение пишется в consent_events.
CREATE TABLE user_consents (
    user_id               uuid PRIMARY KEY REFERENCES users (id) ON DELETE CASCADE,
    policy_version        text NOT NULL,
    data_processing       boolean NOT NULL DEFAULT false,
    ai_text_transfer      boolean NOT NULL DEFAULT false,
    cloud_sync            boolean NOT NULL DEFAULT false,
    health_summary_for_ai boolean NOT NULL DEFAULT false,
    updated_at            timestamptz NOT NULL DEFAULT now()
);

-- Журнал согласий. Сейчас удаляется вместе с аккаунтом; нужно ли хранить дольше,
-- решает юридическая проверка (ТЗ, 7.5).
CREATE TABLE consent_events (
    id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id        uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    consent        text NOT NULL CHECK (consent IN
                   ('data_processing', 'ai_text_transfer', 'cloud_sync', 'health_summary_for_ai')),
    granted        boolean NOT NULL,
    policy_version text NOT NULL,
    created_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX consent_events_user_idx ON consent_events (user_id, created_at);

-- Устройства для APNs. Один токен принадлежит одному пользователю:
-- при входе в другой аккаунт на том же устройстве старая запись вытесняется.
CREATE TABLE devices (
    user_id     uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    device_id   uuid NOT NULL,
    apns_token  text NOT NULL,
    environment text NOT NULL CHECK (environment IN ('sandbox', 'production')),
    app_version text,
    updated_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, device_id)
);
CREATE UNIQUE INDEX devices_apns_token_key ON devices (apns_token);

-- Напоминания об отметке (F-13): 1-3 раза в день, время в часовом поясе пользователя.
CREATE TABLE reminder_settings (
    user_id    uuid PRIMARY KEY REFERENCES users (id) ON DELETE CASCADE,
    enabled    boolean NOT NULL DEFAULT true,
    times      time[] NOT NULL CHECK (cardinality(times) BETWEEN 1 AND 3),
    timezone   text NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- +goose Down
DROP TABLE reminder_settings;
DROP TABLE devices;
DROP TABLE consent_events;
DROP TABLE user_consents;
DROP TABLE sessions;
DROP TABLE users;
