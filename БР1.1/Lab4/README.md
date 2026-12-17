# ЛР4 — развёртывание RentEase на удалённом сервере

## Анализ проекта

Исходный проект находится в `БР1.1/Lab2`, а в `БР1.1/Lab3` уже описан локальный Docker Compose. Это система на Java 21 / Spring Boot: API Gateway и шесть сервисов Identity, Property, Booking, Contract, Communication и Review. У каждого сервиса своя файловая база H2 в режиме PostgreSQL; RabbitMQ обслуживает события бронирования. Сервисы собираются имеющимися многоэтапными Dockerfile из Maven-проекта Lab2. Отдельного frontend и сервера PostgreSQL в проекте нет.

Для ЛР4 установщик готовит Docker Engine, Docker Compose plugin и Nginx на Ubuntu/Debian. Новый Compose переиспользует исходники Lab2, хранит данные в именованных volumes и не публикует RabbitMQ или внутренние API-порты. Только Gateway доступен Nginx на loopback `127.0.0.1:8050`; Nginx проксирует внешний `:87` на него. Секреты создаются на сервере и хранятся в игнорируемом `.env`.

**Внешний вход у приложения один — TCP-порт `87`.** `8050` доступен только внутри самого сервера через `127.0.0.1`, а сервисные порты `8080–8086` и порты RabbitMQ доступны только во внутренней Docker-сети. В firewall для посетителей достаточно открыть `87/tcp`; `22/tcp` оставьте для административного SSH-доступа.

## Подготовка и загрузка файлов

Требуются Ubuntu/Debian с `systemd`, `sudo` и доступом в интернет. Убедитесь, что для TCP/22 открыт SSH. Перенесите папки `БР1.1/Lab2` и `БР1.1/Lab4` на сервер в `~/rentease/`, сохраняя структуру. Пример из корня репозитория в Windows PowerShell:

```powershell
$repo = 'C:\Users\Ivan\IdeaProjects\ITMO-ACS-Backend-2026-A'
$archive = Join-Path $env:TEMP 'rentease-lab4.tar.gz'
tar.exe -czf $archive -C $repo --exclude=.env 'БР1.1/Lab2' 'БР1.1/Lab4'
scp.exe -P 22 $archive gatsby@82.179.250.71:~/rentease-lab4.tar.gz
```

Подключитесь по SSH и распакуйте архив. Пароль вводится интерактивно; не помещайте его в команды, скрипты или репозиторий.

```bash
mkdir -p ~/rentease
tar -xzf ~/rentease-lab4.tar.gz -C ~/rentease
cd ~/rentease/БР1.1/Lab4
chmod +x setup-server.sh deploy.sh configure-nginx.sh
./setup-server.sh
```

`setup-server.sh` ставит Docker Engine/Compose из официального APT-репозитория Docker, Nginx, curl и OpenSSL, включает Docker/Nginx и проверяет конфигурацию. Для системных изменений потребуется `sudo`. Существующие конфиги сайтов не перезаписываются; пользователя не добавляют в привилегированную группу `docker`.

## Запуск приложения

В репозитории есть шаблон `.env.example`. Для локального запуска в PowerShell из папки `БР1.1/Lab4` скопируйте его в `.env` и установите секреты. `.env` намеренно исключён из Git, а Compose автоматически читает его из текущей папки:

```powershell
Copy-Item .env.example .env
$bytes = New-Object byte[] 32
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
try {
    $rng.GetBytes($bytes)
    $jwt = [System.BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
    $rng.GetBytes($bytes)
    $rabbit = [System.BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
} finally {
    $rng.Dispose()
}
@("JWT_SECRET=$jwt", "RABBITMQ_PASSWORD=$rabbit") | Set-Content -Encoding ascii .env
```

Убедитесь, что `.env` существует, и проверьте Compose:

```powershell
Test-Path .env
docker compose -f docker-compose.yml config --quiet
```

Для сервера не копируйте локальный `.env`: при `./deploy.sh` он создаётся там автоматически с отдельными случайными секретами.

После создания локального `.env` запустите приложение. На сервере перед запуском перейдите в папку проекта; `deploy.sh` сам создаст серверный `.env`.

```bash
cd ~/rentease/БР1.1/Lab4
./deploy.sh
docker compose --project-name rentease-lab4 -f docker-compose.yml ps
curl --fail http://127.0.0.1:8050/api/v1/health
```

На сервере при первом запуске `deploy.sh` создаёт `.env` с криптографически случайными `JWT_SECRET` и `RABBITMQ_PASSWORD` (права `0600`), валидирует Compose и собирает/запускает сервисы. Образы собираются по одному, чтобы снизить пиковую нагрузку на память сервера. Java и Maven на хосте не требуются: образы используют существующие Dockerfile Lab2. Не публикуйте `.env`; повторный запуск сохраняет его и volumes.

## Nginx и доступ извне

На сервере уже существует `fara.conf` с `listen 87` и `proxy_pass http://127.0.0.1:8050`; после запуска приложения проверьте активную конфигурацию и синтаксис:

```bash
sudo nginx -T | grep -E 'listen 87|proxy_pass'
sudo nginx -t
```

Если сайта на порту 87 нет, можно применить шаблон `nginx/rentease-lab4.conf`:

```bash
sudo ./configure-nginx.sh
```

Помощник оставляет существующий `:87 -> 127.0.0.1:8050` как есть и отказывается создавать конфликт, если `:87` уже обслуживается другим upstream. В таком случае после проверки назначения аккуратно измените существующий `fara.conf`; не создавайте второй `server` на том же порту. Если TCP/87 закрыт системным или облачным firewall, разрешите его отдельно. Не включайте UFW вслепую — это может заблокировать SSH.

После настройки доступны:

- `http://82.179.250.71:87/` — API Gateway;
- `http://82.179.250.71:87/docs` — Swagger UI;
- `http://82.179.250.71:87/api/v1/health` — проверка здоровья.

Порт приложения привязан к loopback сервера; сервисы, RabbitMQ AMQP и RabbitMQ Management UI не открываются напрямую в интернет.

## Smoke test, обновление и остановка

Smoke test с Windows PowerShell из каталога `БР1.1/Lab4`:

```powershell
..\Lab2\smoke-test.ps1 -BaseUrl 'http://82.179.250.71:87/api/v1'
```

Приложение должно быть уже запущено. В локальной проверке из этого репозитория все семь Docker-образов собрались, Gateway ответил `{"status":"healthy","service":"api-gateway"}`, а полный Lab2 smoke test прошёл (успешные сценарии и ответы `401`, `403`, `409`, `400`). Локальные тестовые контейнеры после проверки остановлены командой `down` без удаления томов.

Проверка состояния и логи на сервере:

```bash
docker compose --project-name rentease-lab4 -f docker-compose.yml ps
docker compose --project-name rentease-lab4 -f docker-compose.yml logs --tail 100
```

Чтобы обновить код, передайте новые `БР1.1/Lab2` и `БР1.1/Lab4` в тот же каталог и снова выполните `./deploy.sh`. H2 сохраняется в именованных volumes. Остановка без удаления данных:

```bash
docker compose --project-name rentease-lab4 -f docker-compose.yml down
```

Не используйте `down -v`, если данные ещё нужны.

## Ограничения

Фактическая установка и smoke test зависят от доступного SSH-сеанса с правом `sudo`. Если пароль уже был передан открытым текстом, после входа смените его; предпочтительнее настроить SSH-ключ и отключить парольный вход согласно политике сервера.
