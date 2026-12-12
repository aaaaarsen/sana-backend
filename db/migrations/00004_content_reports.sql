-- +goose Up
-- Контент (практики, ситуации) пишет исследователь и загружает через сиды в репозитории.
-- Тексты хранятся как jsonb {"ru": ..., "kk": ..., "en": ...}; ключ ru обязателен.
-- ETag ответа считается от содержимого, версия контента отдельно не хранится.

CREATE TABLE practices (
    id           text PRIMARY KEY CHECK (id ~ '^[a-z0-9-]{3,64}$'),
    type         text NOT NULL CHECK (type IN ('breathing', 'meditation', 'grounding')),
    title        jsonb NOT NULL CHECK (title ? 'ru'),
    duration_sec integer NOT NULL CHECK (duration_sec > 0),
    content_url  text,
    sort_order   integer NOT NULL DEFAULT 0,
    active       boolean NOT NULL DEFAULT true,
    updated_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE situations (
    id         text PRIMARY KEY CHECK (id ~ '^[a-z0-9-]{3,64}$'),
    category   text NOT NULL CHECK (char_length(category) BETWEEN 1 AND 64),
    title      jsonb NOT NULL CHECK (title ? 'ru'),
    -- {"ru": ["шаг 1", "шаг 2"], "kk": [...], "en": [...]}
    steps      jsonb NOT NULL CHECK (steps ? 'ru'),
    offline    boolean NOT NULL DEFAULT true,
    sort_order integer NOT NULL DEFAULT 0,
    active     boolean NOT NULL DEFAULT true,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- Недельный отчёт AiSana: создаёт worker по данным, которые пользователь разрешил отправить.
CREATE TABLE weekly_reports (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id      uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    week_start   date NOT NULL CHECK (EXTRACT(ISODOW FROM week_start) = 1),
    summary_text text NOT NULL,
    stats        jsonb NOT NULL DEFAULT '{}',
    created_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (user_id, week_start)
);

-- +goose Down
DROP TABLE weekly_reports;
DROP TABLE situations;
DROP TABLE practices;
