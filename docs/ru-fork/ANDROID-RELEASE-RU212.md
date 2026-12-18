# DSH Go RU 2.1.0-ru.2: штатная сборка и проверка Android
Тег основы: v2.1.0 (605d8742fd3441e8242e39ae1f65b8e4abe0f572).
Ожидания: com.umedjon.dshgo.ru, 12140047, 2.1.0-ru.2,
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

Среда этого выпуска использовала JDK "21.0.13.1" 2026-11-17 LTS и Android Platform 36. Комплектный локальный `ru-local-sdk.init.gradle`
для модулей `jni` / `jni_flutter` использовал compileSdk 36 вместо 35,
а для четырёх модулей Sherpa ONNX — 36 вместо 34. Это только SDK компиляции
зависимых модулей в этой среде: `targetSdk` приложения и закреплённые
версии зависимостей не изменялись.

## Сборка и отчёт
1. Нативные JVM-тесты: из app/android
   `./gradlew --stacktrace -Ptarget-platform=android-arm64 :app:testArm64DebugUnitTest -x :app:compileFlutterBuildArm64Debug`.
   Этот параметр выбирает соответствующий ARM64 debug engine для тестового
   варианта и не загружает ненужные x86 и ARMv7 зависимости.
2. Из корня: `bash tooling/build-ru-arm64.sh`. Штатная оболочка запускает сборку ARM64 с `--ru --build-number 12140047 --no-companion --no-star`, подготавливает ресурсы русского интерфейса/SQLite и отказывается собирать релиз при отсутствии обязательных файлов подписи. Не добавляйте `--side`, `--run`, `--beta` или `--split-per-abi`.
3. APK: app/build/app/outputs/flutter-apk/app-arm64-release.apk. Сохраните журнал сборки (задачи R8) и файлы app/build/app/outputs/mapping/arm64Release (mapping/usage/seeds/configuration; проверяйте фактическое расположение при изменении Gradle).
4. Сравните итоговый манифест и ABI через `aapt2 dump badging APK` и `aapt2 dump xmltree --file AndroidManifest.xml APK`. Проверьте RU-ресурсы, активный launcher, авторитеты провайдеров, отсутствие DEBUGGABLE и отдельных суффиксов package. Проверьте `apksigner verify --verbose --print-certs APK` и `zipalign -c -P 16 4 APK`. Опубликуйте хеш и размер только после финальной проверки.
5. Проверьте итоговый DEX по всем classes*.dex: реальные классы компонентов манифеста, зарегистрированные Startup Initializer, их конструкторы, включая перечисления класса назначения для alias. Проверьте ONNX JNI штатным `python3 -I tooling/check_apk_jni.py APK`. Сверьте содержимое nativelib с предыдущим APK, разбирая все пропуски; человекочитаемое имя библиотеки не доказывает ABI. Убедитесь, что APK не содержит ключей, конфигурации подписи и профилей пользователя.
6. Совпадающие signer/package и возрастающий code подтверждают возможность обновления поверх 2.1.0-ru.1, но не заменяют установку и сценарии TalkBack/Jieshuo на физическом телефоне. Не выдавайте автотесты компонентов за живой вход агента. Публичная отправка не входит в эти команды.

Гостевой модуль Hive проверяется внутри фактического ARM64 rootfs по байтам исходников: см. [сборку среды](RUNTIME-RU212.md).

## Эталонные изображения в визуальных тестах

Для тестов геометрии интерфейса нужны Noto Sans CJK `Light`, `Regular` и
`Bold` в формате TTC (`NotoSansCJK-Light.ttc` и аналогичные). Укажите
их каталог переменной `DSH_TEST_FONT_DIR`; по умолчанию тесты ищут
`/usr/share/fonts/noto-cjk`. Это шрифты тестовой машины, не часть
APK. Основной локальный набор запускается из корня через
`bash tooling/test-ru212-hive.sh`. Сценарий ru210 оставлен как опорный для предыдущего выпуска.

В owner ZIP есть все исходники и ресурсы сборки Android. Оригинальные
скриншоты upstream с его фирменной графикой намеренно не упакованы — это
отдельные необязательные входы визуальных тестов, не используемые приложением.
Для их локального восстановления из проверенного тега сохраните его Git-репозиторий
и выполните `python3 tooling/restore-v210-test-references.py PATH_TO_UPSTREAM_GIT`.
Скрипт проверяет commit и Git blob каждого PNG, не перезаписывает эталоны нашей
версии и не создаёт «норму» из снимков проверяемой сборки.

## Воспроизведение разрешения зависимостей

Обычный сценарий использует репозитории самого проекта с фиксированными
версиями. Не заменяйте Gradle/Kotlin/AGP версией, взятой из другого проекта.
На машине с ограниченной сетью можно использовать отдельные cache paths:
`GRADLE_USER_HOME` для глобальных артефактов и
`GRADLE_OPTS="-Dorg.gradle.projectcachedir=/ваш/отдельный/gradle-project-cache"`
для служебного кеша конкретного дерева. Цель этой опции — изолировать
локи конфигурации; она не меняет исходники и параметры подписания.

Зависимости ML Kit `com.google.mlkit` публикуются в Google Maven. Две точно
зафиксированные зависимости JitPack проверены по опубликованным SHA-256 и
размеру: `libadb-android:3.1.1` — 60 368 байт,
`e6fcb495a20a507ca4a125afc9c554e838a84b3a15fbcc29f7deafd0f88bbb58`;
`spake2-android:2.2.1` — 87 680 байт,
`8798fb6c04b5d53a6307ed9481e9afe563227abd4e8b9e917c8514fa850071bb`.

У опубликованного `spake2-android:2.2.1` заголовок файла `.module`
использует координаты родительского репозитория `spake2-java`, тогда как
официальный POM имеет правильные координаты Android-подмодуля. Если
resolver отклоняет такой заголовок, используйте оригинальный POM и
проверенную AAR, а не правьте скачанные метаданные. Например, для обычной
сборки поместите следующий необязательный Groovy init-файл в
`$GRADLE_USER_HOME/init.d/` и задайте `DSH_ANDROID_PROJECT_DIR` как
абсолютный путь к `app/android`:

```groovy
def root = System.getenv('DSH_ANDROID_PROJECT_DIR')
gradle.beforeProject { p ->
    if (root != null && p.rootProject.projectDir.canonicalPath == new File(root).canonicalPath) {
        p.repositories {
            exclusiveContent {
                forRepository {
                    maven {
                        name = 'DshPinnedSpake2JitPack'
                        url = uri('https://jitpack.io')
                        metadataSources {
                            mavenPom()
                            ignoreGradleMetadataRedirection()
                        }
                    }
                }
                filter {
                    includeVersion('com.github.MuntashirAkon.spake2-java', 'spake2-android', '2.2.1')
                }
            }
        }
    }
}
```

Этот узкий режим не отключает Gradle metadata для других библиотек и не
меняет версии любых зависимостей.
