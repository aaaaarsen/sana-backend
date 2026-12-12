DB_URL ?= postgres://sana:sana_dev_password@localhost:5432/sana?sslmode=disable

.PHONY: up down migrate-up migrate-down migrate-status lint-api generate

up:            ## Поднять локальный Postgres
	docker compose up -d postgres

down:          ## Остановить окружение
	docker compose down

migrate-up:    ## Применить миграции (нужен goose)
	goose -dir db/migrations postgres "$(DB_URL)" up

migrate-down:  ## Откатить последнюю миграцию
	goose -dir db/migrations postgres "$(DB_URL)" down

migrate-status:
	goose -dir db/migrations postgres "$(DB_URL)" status

lint-api:      ## Проверить OpenAPI-контракт
	npx --yes @redocly/cli@latest lint api/openapi.yaml

generate:      ## Сгенерировать серверный код из контракта
	go run github.com/oapi-codegen/oapi-codegen/v2/cmd/oapi-codegen@latest -config api/oapi-codegen.yaml api/openapi.yaml
