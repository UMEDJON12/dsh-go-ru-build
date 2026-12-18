package io.github.ccch1mneyyy.dsh_app.i18n

import android.content.Context
import android.content.res.Configuration
import androidx.annotation.PluralsRes
import androidx.annotation.StringRes
import io.github.ccch1mneyyy.dsh_app.BuildConfig
import java.util.Locale

/**
 * Native text in the language the app shows (设置 → 语言), not the system's.
 *
 * The Flutter side stores the choice in SharedPreferences as `app_language`
 * (`system` / `zh` / `en` / `ru`, lib/state/locale_state.dart); here it is
 * `flutter.app_language` in `FlutterSharedPreferences`. `values/` holds
 * English, `values-zh/` Chinese, `values-ru/` Russian. On "follow the system",
 * Chinese gets Chinese,
 * Russian gets Russian, everything else English. Honor the first supported
 * entry in the full locale list, the same rule as AppLocale.resolve in Dart.
 */
object AppStrings {
    /** The app's name as the phone shows it (`android:label` in AndroidManifest.xml), in every
     *  language: notification titles and their fallbacks. */
    private val russianEdition = BuildConfig.APPLICATION_ID == "com.umedjon.dshgo.ru"
    val APP_NAME = if (russianEdition) "DSH Go RU" else "DSH Go"

    private const val PREFS = "FlutterSharedPreferences"
    private const val KEY = "flutter.app_language"

    private data class LocalizedContext(val language: String, val configuration: Configuration, val context: Context)
    @Volatile private var cache: LocalizedContext? = null

    /**
     * Explicit "system" always wins. With no saved choice the Russian edition
     * can be used on an English, Tajik or Chinese phone without further setup.
     */
    internal fun preferredLanguage(saved: String?, russianEdition: Boolean): String? = when (saved) {
        "zh", "en", "ru" -> saved
        "system" -> null
        else -> if (russianEdition) "ru" else null
    }

    fun language(ctx: Context): String? = preferredLanguage(
        (ctx.applicationContext ?: ctx).getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY, null),
        russianEdition,
    )

    internal fun resolveSystemLanguage(languages: List<String>): String =
        languages.firstOrNull { it == "zh" || it == "en" || it == "ru" }
            ?: if (languages.isEmpty()) "zh" else "en"

    /** True when native text is not Chinese (English or Russian). */
    fun isEnglish(ctx: Context): Boolean =
        context(ctx).resources.configuration.locales[0].language != "zh"

    /** A context whose resources are in the app language. */
    fun context(ctx: Context): Context {
        val app = ctx.applicationContext ?: ctx
        val source = app.resources.configuration
        val lang = language(app) ?: resolveSystemLanguage(
            List(source.locales.size()) { index -> source.locales[index].language },
        )
        cache?.let { if (it.language == lang && it.configuration == source) return it.context }
        val locale = when (lang) {
            "zh" -> Locale.SIMPLIFIED_CHINESE
            "ru" -> Locale("ru", "RU")
            else -> Locale.ENGLISH
        }
        val snapshot = Configuration(source)
        val config = Configuration(snapshot).apply { setLocale(locale) }
        return app.createConfigurationContext(config).also { cache = LocalizedContext(lang, snapshot, it) }
    }

    fun get(ctx: Context, @StringRes id: Int): String = context(ctx).getString(id)

    fun get(ctx: Context, @StringRes id: Int, vararg args: Any): String = context(ctx).getString(id, *args)

    /** Resolves [id] using an explicit [localeOverride] ("zh" | "en" | "ru") when given, else [get]. */
    fun getForLocale(ctx: Context, localeOverride: String?, @StringRes id: Int): String {
        val lang = localeOverride?.takeIf { it == "zh" || it == "en" || it == "ru" } ?: return get(ctx, id)
        val app = ctx.applicationContext ?: ctx
        val locale = when (lang) {
            "zh" -> Locale.SIMPLIFIED_CHINESE
            "ru" -> Locale("ru", "RU")
            else -> Locale.ENGLISH
        }
        val config = Configuration(app.resources.configuration).apply { setLocale(locale) }
        return app.createConfigurationContext(config).getString(id)
    }

    fun plural(ctx: Context, @PluralsRes id: Int, count: Int, vararg args: Any): String =
        context(ctx).resources.getQuantityString(id, count, *args)
}
