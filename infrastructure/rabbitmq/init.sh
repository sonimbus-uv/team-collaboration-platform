#!/bin/sh
set -eu

api="http://rabbitmq:15672/api"
admin="${RABBITMQ_ADMIN_USER}:${RABBITMQ_ADMIN_PASSWORD}"

put() {
  curl --fail --silent --show-error --user "$admin" \
    --header "content-type: application/json" \
    --request PUT --data "$2" "$api/$1" > /dev/null
}

ready=0
for _ in $(seq 1 30); do
  if curl --fail --silent --user "$admin" "$api/overview" > /dev/null; then
    ready=1
    break
  fi
  sleep 2
done

if [ "$ready" -ne 1 ]; then
  echo "La API de administración de RabbitMQ no respondió" >&2
  exit 1
fi

curl --fail --silent --show-error --user "$admin" \
  --header "content-type: application/json" \
  --request POST --data @/init/definitions.json "$api/definitions" > /dev/null
echo "Topología aplicada"

create_service_user() {
  name="$1"
  password="$2"
  write="$3"
  read="$4"

  put "users/$name" "{\"password\":\"$password\",\"tags\":\"\"}"
  put "permissions/%2F/$name" \
    "{\"configure\":\"^\$\",\"write\":\"$write\",\"read\":\"$read\"}"
  echo "Usuario $name aplicado"
}

create_service_user auth_service "${RABBITMQ_AUTH_PASSWORD}" '^sonimbus[.]events$' '^$'
create_service_user core_service "${RABBITMQ_CORE_PASSWORD}" '^sonimbus[.]events$' '^core[.]'

if [ -n "${RABBITMQ_FILES_PASSWORD:-}" ]; then
  create_service_user files_service "$RABBITMQ_FILES_PASSWORD" '^$' '^files[.]session-revoked[.]v1$'
fi

if [ -n "${RABBITMQ_REPORTS_PASSWORD:-}" ]; then
  create_service_user reports_service "$RABBITMQ_REPORTS_PASSWORD" '^$' '^reports[.]messages[.]v1$'
fi
