# DSH Go RU 2.1.0-ru.1: штатная сборка и проверка Android
Тег основы: v2.1.0 (605d8742fd3441e8242e39ae1f65b8e4abe0f572).
Ожидания: com.umedjon.dshgo.ru, 12140046, 2.1.0-ru.1,
только arm64-v8a, SHA-256 сертификата
6fee8859f34c878f0d951a724f60791695c9345097aa75ac59f6e75b891be6b2.
На этапе сборки не нужны токены Google/Antigravity, Codex или SSH.

## SDK и подготовка
- Flutter 3.47.7 (официальный CI) / Dart 3.13.5 (lockfile требует >=3.13.4).
- Android SDK 36 (приложение), 35 (jni/jni_flutter), 34 (Sherpa ONNX); build-tools 36.0.0 и 35.0.0, Android SDK CMake/Ninja, NDK 28.2.13676358 для JNI и запуска tawcroot.
- JDK 17 Temurin, как в официальном CI; при использовании JDK 21 фиксируйте версию в отчёте. Gradle 9.3.1, AGP 9.1.0, Kotlin 2.4.0. Системные пакеты: Python 3, Git, Bash, архиваторы curl/tar/xz.
- Укажите пути SDK и Flutter в app/android/local.properties, а приватные файлы подписи — в signing-private/ согласно инструкции владельца. На сборочной машине ограничьте доступ к обоим файлам; не печатайте их значения и не кладите их в APK. Проверьте отпечаток итогового APK: штатный fallback может подписать сборку debug-ключом, если настройки отсутствуют.
- Для запуска локального режима проверьте закреплённые файлы runtime/out (tooling/check_runtime_bundle.py arm64). Не переименовывайте ABI, не меняйте манифест хешей, не заменяйте встроенный Android-код готовым DEX другого APK.
- Выполните `cd app && flutter pub get --enforce-lockfile`. Если зеркало Maven зависает, попробуйте явно `DSH_MAVEN_MIRRORS=0` (как официальный CI), не отключая TLS и не подменяя библиотеку другой версией. При работе без сети проверьте, что кэш собран для этих же URL репозиториев. Для повтора можно использовать новый GRADLE_USER_HOME; старый не нужно очищать.

## Сборка и отчёт
1. Нативные JVM-тесты: из app/android
   `./gradlew --stacktrace :app:testArm64DebugUnitTest -x :app:compileFlutterBuildArm64Debug`.
2. Из корня: `bash tooling/build-ru-arm64.sh`. Штатная оболочка запускает сборку ARM64 с `--ru --build-number 12140046 --no-companion --no-star`, подготавливает ресурсы русского интерфейса/SQLite и отказывается собирать релиз при отсутствии обязательных файлов подписи. Не добавляйте `--side`, `--run`, `--beta` или `--split-per-abi`.
3. APK: app/build/app/outputs/flutter-apk/app-arm64-release.apk. Сохраните журнал сборки (задачи R8) и файлы app/build/app/outputs/mapping/arm64Release (mapping/usage/seeds/configuration; проверяйте фактическое расположение при изменении Gradle).
4. Сравните итоговый манифест и ABI через `aapt2 dump badging APK` и `aapt2 dump xmltree --file AndroidManifest.xml APK`. Проверьте RU-ресурсы, активный launcher, авторитеты провайдеров, отсутствие DEBUGGABLE и отдельных суффиксов package. Проверьте `apksigner verify --verbose --print-certs APK` и `zipalign -c -P 16 4 APK`. Опубликуйте хеш и размер только после финальной проверки.
5. Проверьте итоговый DEX по всем classes*.dex: реальные классы компонентов манифеста, зарегистрированные Startup Initializer, их конструкторы, включая перечисления класса назначения для alias. Проверьте ONNX JNI штатным `python3 -I tooling/check_apk_jni.py APK`. Сверьте содержимое nativelib с предыдущим APK, разбирая все пропуски; человекочитаемое имя библиотеки не доказывает ABI. Убедитесь, что APK не содержит ключей, конфигурации подписи и профилей пользователя.
6. Совпадающие signer/package и возрастающий code подтверждают возможность обновления поверх ru.3, но не заменяют установку и сценарии TalkBack/Jieshuo на физическом телефоне. Не выдавайте автотесты компонентов за живой вход агента. Публичная отправка не входит в эти команды.

## Эталонные изображения в визуальных тестах

Для тестов геометрии интерфейса нужны Noto Sans CJK `Light`, `Regular` и
`Bold` в формате TTC (`NotoSansCJK-Light.ttc` и аналогичные). Укажите
их каталог переменной `DSH_TEST_FONT_DIR`; по умолчанию тесты ищут
`/usr/share/fonts/noto-cjk`. Это шрифты тестовой машины, не часть
APK. Основной локальный набор запускается из корня через
`bash tooling/test-ru210-ui.sh`.

В owner ZIP есть все исходники и ресурсы сборки Android. Оригинальные
скриншоты upstream с его фирменной графикой намеренно не упакованы — это
отдельные необязательные входы визуальных тестов, не используемые приложением.
Для их локального восстановления из проверенного тега сохраните его Git-репозиторий
и выполните `python3 tooling/restore-v210-test-references.py PATH_TO_UPSTREAM_GIT`.
Скрипт проверяет commit и Git blob каждого PNG, не перезаписывает эталоны нашей
версии и не создаёт «норму» из снимков проверяемой сборки.
