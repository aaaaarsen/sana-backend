-- +goose Up
-- Чат AiSana. Тексты чатов и заметок никогда не пишем в логи (ТЗ, раздел 4).

CREATE TABLE chat_sessions (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id         uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    created_at      timestamptz NOT NULL DEFAULT now(),
    last_message_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX chat_sessions_user_idx ON chat_sessions (user_id, last_message_at DESC);

-- user_id дублируется намеренно: удаление всей истории и проверки владельца
-- выполняются без JOIN. Удаление строк физическое (F-25).
CREATE TABLE chat_messages (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    session_id uuid NOT NULL REFERENCES chat_sessions (id) ON DELETE CASCADE,
    user_id    uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    role       text NOT NULL CHECK (role IN ('user', 'aisana')),
    text       text NOT NULL CHECK (char_length(text) BETWEEN 1 AND 8000),
    risk_flag  text NOT NULL DEFAULT 'none' CHECK (risk_flag IN ('none', 'crisis')),
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX chat_messages_session_idx ON chat_messages (session_id, created_at);
CREATE INDEX chat_messages_user_idx ON chat_messages (user_id);

-- Учёт лимитов и стоимости. Отдельная таблица, чтобы пользователь не мог обойти
-- дневной лимит, удалив историю чата. Удаляется только вместе с аккаунтом.
-- day считает приложение (календарный день по Asia/Almaty).
CREATE TABLE usage_daily (
    user_id       uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    day           date NOT NULL,
    messages      integer NOT NULL DEFAULT 0,
    input_tokens  bigint NOT NULL DEFAULT 0,
    output_tokens bigint NOT NULL DEFAULT 0,
    PRIMARY KEY (user_id, day)
);

-- +goose Down
DROP TABLE usage_daily;
DROP TABLE chat_messages;
DROP TABLE chat_sessions;
