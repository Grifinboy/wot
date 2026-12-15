# Веб-панель AzerothCore

Статус, запуск, остановка и перезапуск AuthServer и WorldServer, просмотр вывода,
ввод команд WorldServer и reload ale. Linux, Python 3.9+, tmux, procps.
Без Node.js, базы данных панели и pip-зависимостей.

## Запуск

Под обычным пользователем AzerothCore:

    sudo apt install python3 tmux procps
    ~/wot-panel/web-panel/start.sh

Или:

    python3 ~/wot-panel/web-panel/panel.py

Панель автоматически выводит адреса для браузера (порт 8090).
По умолчанию слушает все IPv4-интерфейсы, HTTP принимает только из частных
сетей RFC1918, loopback и CGNAT (например, Tailscale). Не публикуйте порт
в интернет; HTTP не шифрует пароль. Для удалённого защищённого доступа
используйте VPN или HTTPS.

Логин admin. При первом запуске автоматически создаётся случайный пароль
в файле ~/.config/wot-panel/admin.password с правами 600.
Посмотреть пароль:

    cat ~/.config/wot-panel/admin.password

Изменить пароль (12–256 печатных символов, одна строка):

    nano ~/.config/wot-panel/admin.password

После изменения перезапустите панель. Файл вне Git, сохраняется при обновлениях.
Пароль при запуске не запрашивается.

По умолчанию бинарники берутся из ~/azerothcore/env/dist/bin.
Дополнительные параметры (необязательные): --bin, --port, --bind.
Например, HTTPS с доверенным браузеру сертификатом на IP сервера:

    python3 ~/wot-panel/web-panel/panel.py --tls-cert /path/cert.pem --tls-key /path/key.pem

## Первый запуск

Если серверы уже запущены вручную или через systemd, сначала остановите их
штатным способом. Панель обнаружит такие процессы и не станет запускать
вторую копию. Затем запустите AuthServer, после него WorldServer.
MySQL запускается отдельно.

Чтобы панель осталась работать после закрытия SSH:

    tmux new -s wot-panel
    ~/wot-panel/web-panel/start.sh

Ctrl+B, затем D — отсоединение. Возврат: tmux attach -t wot-panel.

Игровые процессы находятся в отдельном tmux-сокете chronicles-game;
закрытие браузера их не останавливает. Подключение по SSH для диагностики:

    tmux -L chronicles-game attach -t chronicles-worldserver
    tmux -L chronicles-game attach -t chronicles-authserver

Не вводите команды одновременно из SSH и веб-панели.
Панель не использует sudo или произвольные команды оболочки.
Остановка WorldServer — server shutdown 1, AuthServer — Ctrl+C.
Перезапуск ждёт остановки до 60 секунд, без принудительного kill.
Статус "Запущен" означает наличие процесса, а не готовность реалма.
Панель не устанавливает автозапуск ОС и не управляет внешними процессами.
