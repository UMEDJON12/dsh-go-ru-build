# Сборка DSH Go RU 2.2.0-ru.1

Распакуйте проект в закрытый каталог на Linux x86_64. Не публикуйте содержимое signing-private и сам архив. Нужны Flutter 3.50.4, JDK 17, Python 3, curl, Android SDK 36 с Build Tools 36.0.0 и NDK 28.2.13676358. Задайте JAVA_HOME и ANDROID_HOME. Доступ к сети нужен для загрузки зависимостей и официальной среды ARM64. Скрипт проверяет SHA-256 дистрибутива v2.2.0 до извлечения.

Из корня проекта выполните

```bash
bash tooling/ru-runtime-220.sh
bash tooling/ru-build-220.sh
```

Результат находится в app/build/app/outputs/flutter-apk/app-arm64-release.apk. Сравните сертификат с предыдущим APK через apksigner verify --print-certs. Версия 12221625 предназначена для обновления 12211623. Не устанавливайте на основной телефон до завершения тестов на отдельном устройстве.
