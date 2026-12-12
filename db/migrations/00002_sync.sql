-- +goose Up
-- Синхронизация MoodEntry и AssessmentResult (ТЗ, 5.1).
--
-- Как устроен курсор. У каждого пользователя свой счётчик user_sync_state.last_seq.
-- Каждая записанная версия записи получает seq из этого счётчика, а курсор pull это
-- "последний виденный seq". Счётчик обновляется в той же транзакции, что и запись,
-- и строка user_sync_state блокируется до COMMIT. Поэтому два push одного пользователя
-- сериализуются, и seq становятся видны в порядке возрастания: pull никогда не
-- пропустит запись, которая закоммитилась позже записи с большим seq.

CREATE TABLE user_sync_state (
    user_id  uuid PRIMARY KEY REFERENCES users (id) ON DELETE CASCADE,
    last_seq bigint NOT NULL DEFAULT 0
);

-- Выделяет p_count последовательных seq и возвращает первый из них.
-- Вызывать внутри транзакции push до записи строк.
-- +goose StatementBegin
CREATE FUNCTION allocate_sync_seq(p_user_id uuid, p_count integer)
RETURNS bigint
LANGUAGE plpgsql
AS $$
DECLARE
    v_first bigint;
BEGIN
    IF p_count < 1 THEN
        RAISE EXCEPTION 'p_count must be >= 1';
    END IF;
    INSERT INTO user_sync_state AS s (user_id, last_seq)
    VALUES (p_user_id, p_count)
    ON CONFLICT (user_id) DO UPDATE SET last_seq = s.last_seq + p_count
    RETURNING s.last_seq - p_count + 1 INTO v_first;
    RETURN v_first;
END;
$$;
-- +goose StatementEnd

-- Первичный ключ (user_id, id): клиентский UUID уникален только внутри пользователя,
-- чужой UUID нельзя использовать, чтобы проверить, существует ли запись.
-- Удалённая запись (tombstone) хранится без заметки и тегов; воркер удаляет
-- tombstone старше срока хранения (по умолчанию 90 дней).
CREATE TABLE mood_entries (
    user_id    uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    id         uuid NOT NULL,
    mood       smallint NOT NULL CHECK (mood BETWEEN 1 AND 5),
    tags       text[] NOT NULL DEFAULT '{}'
               CHECK (tags <@ ARRAY['study', 'work', 'relationships', 'sleep', 'health']),
    note       text CHECK (char_length(note) <= 2000),
    source     text NOT NULL CHECK (source IN ('phone', 'watch')),
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    deleted_at timestamptz,
    seq        bigint NOT NULL,
    PRIMARY KEY (user_id, id),
    CONSTRAINT mood_tombstone_is_empty
        CHECK (deleted_at IS NULL OR (note IS NULL AND tags = '{}'))
);
CREATE INDEX mood_entries_user_seq_idx ON mood_entries (user_id, seq);
CREATE INDEX mood_entries_tombstone_idx ON mood_entries (deleted_at) WHERE deleted_at IS NOT NULL;

CREATE TABLE assessment_results (
    user_id    uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    id         uuid NOT NULL,
    type       text NOT NULL CHECK (type IN ('PSS10', 'GAD7', 'WHO5')),
    answers    smallint[],
    score      smallint CHECK (score >= 0),
    level      text CHECK (char_length(level) BETWEEN 1 AND 32),
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    deleted_at timestamptz,
    seq        bigint NOT NULL,
    PRIMARY KEY (user_id, id),
    -- Живая запись содержит все поля, tombstone не содержит ни одного.
    CONSTRAINT assessment_live_or_tombstone CHECK (
        (deleted_at IS NULL AND answers IS NOT NULL AND score IS NOT NULL AND level IS NOT NULL)
        OR
        (deleted_at IS NOT NULL AND answers IS NULL AND score IS NULL AND level IS NULL)
    ),
    CONSTRAINT assessment_answers_match_type CHECK (
        answers IS NULL OR (
            cardinality(answers) = CASE type WHEN 'PSS10' THEN 10 WHEN 'GAD7' THEN 7 WHEN 'WHO5' THEN 5 END
            AND answers <@ ARRAY[0, 1, 2, 3, 4, 5]::smallint[]
        )
    )
);
CREATE INDEX assessment_results_user_seq_idx ON assessment_results (user_id, seq);
CREATE INDEX assessment_results_tombstone_idx ON assessment_results (deleted_at) WHERE deleted_at IS NOT NULL;

-- +goose Down
DROP TABLE assessment_results;
DROP TABLE mood_entries;
DROP FUNCTION allocate_sync_seq(uuid, integer);
DROP TABLE user_sync_state;
