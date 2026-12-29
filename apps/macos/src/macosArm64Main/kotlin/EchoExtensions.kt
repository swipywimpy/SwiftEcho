@file:OptIn(ExperimentalForeignApi::class)

package dev.brahmkshatriya.echo.mac

import androidx.compose.runtime.snapshotFlow
import dev.brahmkshatriya.echo.app.extensions.ActiveWebViewRequest
import dev.brahmkshatriya.echo.app.extensions.EchoAppRuntime
import dev.brahmkshatriya.echo.app.extensions.ExtensionLoadState
import dev.brahmkshatriya.echo.app.extensions.ManagedExtension
import dev.brahmkshatriya.echo.app.extensions.roleLabel
import dev.brahmkshatriya.echo.app.extensions.scopedPersistentWebViewProfileName
import dev.brahmkshatriya.echo.dsl.EchoSettingCodec
import dev.brahmkshatriya.echo.host.EchoResolvedExtensionCandidate
import dev.brahmkshatriya.echo.host.EchoResolvedSource
import dev.brahmkshatriya.echo.host.EchoResolvedStore
import dev.brahmkshatriya.echo.manifest.EchoAdultContent
import dev.brahmkshatriya.echo.manifest.EchoRuntimeKind
import dev.brahmkshatriya.echo.models.AuthMethodSpec
import dev.brahmkshatriya.echo.models.Capability
import dev.brahmkshatriya.echo.models.EchoError
import dev.brahmkshatriya.echo.models.EchoException
import dev.brahmkshatriya.echo.models.FormField
import dev.brahmkshatriya.echo.models.SettingSchemaItem
import dev.brahmkshatriya.echo.models.WebCookie
import dev.brahmkshatriya.echo.models.WebProfile
import dev.brahmkshatriya.echo.models.WebViewResult
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.usePinned
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch
import platform.Foundation.NSData
import platform.Foundation.create

/**
 * Everything about the extensions themselves. Each `onFinished` gets null, or a message saying what
 * went wrong.
 */
class EchoExtensions internal constructor(
    private val runtime: EchoAppRuntime,
    private val scope: CoroutineScope,
    private val selectSource: (String) -> Unit,
) {
    private val component = runtime.extensions

    fun observe(onChange: (EchoExtensionsState) -> Unit): EchoSubscription = observe(::state, onChange)

    fun observeMessages(onChange: (EchoExtensionMessage?) -> Unit): EchoSubscription =
        observe(
            { component.pendingMessages.firstOrNull()?.let { EchoExtensionMessage(it.id, it.text, it.actionLabel) } },
            onChange,
        )

    /** Pages extensions want opened, to sign in or to read something. Every one has to be answered. */
    fun observeWebRequests(onChange: (List<EchoWebRequest>) -> Unit): EchoSubscription =
        observe(
            {
                (listOfNotNull(component.activeWebViewRequest) + component.backgroundWebViewRequests).map {
                    EchoWebRequest(runtime, it, component.get(it.extensionId)?.name ?: it.extensionId)
                }
            },
            onChange,
        )

    private fun <T> observe(read: () -> T, onChange: (T) -> Unit): EchoSubscription {
        val job = scope.launch { snapshotFlow(read).distinctUntilChanged().collect { onChange(it) } }
        return EchoSubscription { job.cancel() }
    }

    private fun state() = EchoExtensionsState(
        installed = component.extensions.map(::info),
        available = component.notInstalledExtensions
            .filter { it.runtime == EchoRuntimeKind.Wasm && isAllowed(it.adultContent) }
            .map {
                EchoAvailableExtension(
                    it.packageId, it.name, it.description, it.version, it.repositoryName,
                    isInstalling = it.packageId in component.installingPackageIds,
                )
            },
        stores = component.savedStores.map { EchoStore(it.url, it.name) },
        isCheckingUpdates = component.isCheckingUpdates,
    )

    private fun isAllowed(content: EchoAdultContent) =
        component.showAdultExtensions || content != EchoAdultContent.Yes

    // region Managing

    fun dismissMessage(id: Long, usedAction: Boolean) = component.resolveMessage(id, usedAction)

    fun checkForUpdates(onFinished: (String?) -> Unit) = run(onFinished) { component.checkForUpdates() }

    fun update(packageId: String, onFinished: (String?) -> Unit) =
        run(onFinished) { component.updateExtensionPackage(packageId) }

    fun setEnabled(id: String, enabled: Boolean, onFinished: (String?) -> Unit) =
        run(onFinished) { component.setExtensionEnabled(id, enabled) }

    fun reload(id: String, onFinished: (String?) -> Unit) = run(onFinished) { component.reloadExtension(id) }

    fun remove(packageId: String, onFinished: (String?) -> Unit) =
        run(onFinished) { component.uninstallFilePackage(packageId) }

    fun installAvailable(packageId: String, onFinished: (String?) -> Unit) = run(onFinished) {
        val extension = component.notInstalledExtensions.firstOrNull { it.packageId == packageId }
            ?: return@run Result.failure<Any?>(IllegalStateException("This extension is no longer in the store."))
        component.installAvailableExtension(extension).onSuccess(::open)
    }

    fun removeStore(url: String) {
        scope.launch { component.removeExtensionStore(url) }
    }

    /** Looks up what is behind a link to a package, a repository or a store, without installing it. */
    fun find(link: String, onFinished: (EchoFoundExtensions?, String?) -> Unit) {
        scope.launch {
            component.resolveInstallSource(link).fold(
                onSuccess = { source ->
                    val store = (source as? EchoResolvedSource.Store)?.store
                    val all = store?.entries ?: (source as EchoResolvedSource.Packages).candidates
                    // Native packages have to be made for this app, which the ones made for Echo are not.
                    val usable = all.filter { it.runtime == EchoRuntimeKind.Wasm && isAllowed(it.adultContent) }
                    when {
                        usable.isNotEmpty() -> onFinished(EchoFoundExtensions(store, usable, ::found), null)
                        all.isEmpty() -> onFinished(null, "There are no extensions at this link.")
                        else -> onFinished(null, "None of the extensions at this link work in this app.")
                    }
                },
                onFailure = { onFinished(null, it.message ?: "SwiftEcho could not read this link.") },
            )
        }
    }

    private fun found(index: Int, candidate: EchoResolvedExtensionCandidate): EchoFoundExtension {
        val installed = component.extensions
            .firstOrNull { it.packageId == candidate.packageId || it.id == candidate.id }
        val versionCode = candidate.versionCode
        return EchoFoundExtension(
            index, candidate.name, candidate.description, candidate.version,
            isInstalled = installed != null,
            isUpdate = installed != null &&
                if (versionCode != null) versionCode > installed.versionCode else candidate.version != installed.version,
        )
    }

    /** Installs the chosen [indices] of [found], and can keep its store to list the rest. */
    fun install(
        found: EchoFoundExtensions,
        indices: List<Int>,
        savesStore: Boolean,
        onFinished: (String?) -> Unit,
    ) = run(onFinished) {
        component.installResolvedCandidates(
            candidates = indices.map { found.candidates[it] },
            saveStore = found.store.takeIf { savesStore },
        ).onSuccess(::open)
    }

    private fun open(installed: List<ManagedExtension>) {
        installed.firstOrNull { it.isOpenableContent }?.let { selectSource(it.id) }
    }

    private fun run(onFinished: (String?) -> Unit, action: suspend () -> Result<*>) {
        scope.launch {
            // Closing a sign-in page is a choice, not a failure.
            val error = action().exceptionOrNull()?.takeUnless { it.isCancelledPage }
            onFinished(error?.let { it.message ?: "Something went wrong." })
        }
    }

    // endregion

    // region Settings

    fun setSwitch(id: String, key: String, value: Boolean, onFinished: (String?) -> Unit) =
        run(onFinished) { component.updateSetting(id, key, EchoSettingCodec.encodeBoolean(value)) }

    fun setNumber(id: String, key: String, value: Int, onFinished: (String?) -> Unit) =
        run(onFinished) { component.updateSetting(id, key, EchoSettingCodec.encodeInt(value)) }

    /** For text, and for the ID of a chosen option. */
    fun setText(id: String, key: String, value: String, onFinished: (String?) -> Unit) =
        run(onFinished) { component.updateSetting(id, key, EchoSettingCodec.encodeString(value)) }

    fun setSelected(id: String, key: String, values: List<String>, onFinished: (String?) -> Unit) =
        run(onFinished) { component.updateSetting(id, key, EchoSettingCodec.encodeStringSet(values.toSet())) }

    fun runAction(id: String, key: String, onFinished: (String?) -> Unit) =
        run(onFinished) { component.invokeSettingAction(id, key) }

    // endregion

    // region Accounts

    /** Null browses without an account. */
    fun selectAccount(id: String, accountId: String?, onFinished: (String?) -> Unit) =
        run(onFinished) { component.selectAccount(id, accountId) }

    fun signOut(id: String, accountId: String, onFinished: (String?) -> Unit) =
        run(onFinished) { component.signOutAccount(id, accountId) }

    /** The page to sign in on arrives through [observeWebRequests]. */
    fun signInOnWeb(id: String, methodId: String, onFinished: (String?) -> Unit) = run(onFinished) {
        val method = component.get(id)?.authMethods
            ?.filterIsInstance<AuthMethodSpec.WebLogin>()?.firstOrNull { it.id == methodId }
            ?: return@run Result.failure<Any?>(IllegalStateException("This extension is not running."))
        component.completeWebLogin(id, method)
    }

    fun signInWithForm(id: String, methodId: String, values: Map<String, String>, onFinished: (String?) -> Unit) =
        run(onFinished) { component.submitFormLogin(id, methodId, values) }

    /** [callbackUrl] is the address the browser ended up at. */
    fun signInWithOAuth(id: String, methodId: String, callbackUrl: String, onFinished: (String?) -> Unit) =
        run(onFinished) { component.completeOAuthLogin(id, methodId, callbackUrl) }

    // endregion

    private fun info(extension: ManagedExtension) = EchoExtensionInfo(
        id = extension.id,
        packageId = extension.packageId,
        name = extension.name,
        summary = extension.description,
        version = extension.version,
        role = extension.roleLabel(),
        origin = extension.source.label,
        icon = (extension.iconBytes ?: component.readCachedAsset(extension.packageId, extension.iconPath))?.toNSData(),
        isEnabled = extension.enabled,
        isLoaded = extension.isLoaded,
        isLoading = extension.state is ExtensionLoadState.Loading,
        // Nothing plays without the only player this app has.
        canDisable = extension.canDisable && Capability.PlayerEngine !in extension.capabilities,
        canRemove = extension.canUninstall,
        error = (extension.state as? ExtensionLoadState.Error)?.message,
        newVersion = component.availableUpdates[extension.packageId]?.latestVersion,
        isUpdating = extension.packageId in component.updatingPackageIds,
        accounts = extension.accounts.map {
            EchoAccount(it.id, it.name, it.subtitle, it.avatar.displayUri(), it.avatar.displayHeaders())
        },
        accountId = extension.activeAccountId,
        loginMethods = extension.authMethods.mapNotNull(::loginMethod),
        settings = sections(extension),
    )

    private fun loginMethod(method: AuthMethodSpec): EchoLoginMethod? = when (method) {
        is AuthMethodSpec.WebLogin ->
            EchoLoginMethod(method.id, method.label, EchoLoginKind.Web, emptyList(), pageUrl = null)
        is AuthMethodSpec.OAuthLogin ->
            EchoLoginMethod(method.id, method.label, EchoLoginKind.OAuth, emptyList(), method.authorizeUrl)
        is AuthMethodSpec.FormLogin -> EchoLoginMethod(
            method.id, method.label, EchoLoginKind.Form,
            method.fields.map {
                EchoLoginField(
                    it.key, it.label, it.hint, it.default,
                    isSecret = it.type == FormField.FieldType.Password,
                    isMultiline = it.type == FormField.FieldType.Multiline,
                    isRequired = it.required,
                )
            },
            pageUrl = null,
        )
        // Drawn with Compose.
        is AuthMethodSpec.CustomUi -> null
    }

    private fun sections(extension: ManagedExtension): List<EchoSettingSection> = buildList {
        val loose = mutableListOf<EchoSetting>()
        fun flush() {
            if (loose.isEmpty()) return
            add(EchoSettingSection("Settings", null, loose.toList()))
            loose.clear()
        }
        fun visit(items: List<SettingSchemaItem>) {
            for (item in items) {
                if (item !is SettingSchemaItem.Category) {
                    setting(extension, item)?.let(loose::add)
                    continue
                }
                flush()
                val [nested, own] = item.items.partition { it is SettingSchemaItem.Category }
                val settings = own.mapNotNull { setting(extension, it) }
                if (settings.isNotEmpty()) add(EchoSettingSection(item.title, item.summary, settings))
                visit(nested)
            }
        }
        visit(extension.settingsSchema)
        flush()
    }

    private fun setting(extension: ManagedExtension, item: SettingSchemaItem): EchoSetting? {
        val raw = extension.settingsValues[item.key]
        fun make(kind: EchoSettingKind) = EchoSetting(item.key, item.title, item.summary, kind)
        return when (item) {
            is SettingSchemaItem.Switch ->
                make(EchoSettingKind.Switch).copy(isOn = raw?.let(EchoSettingCodec::decodeBoolean) ?: item.default)
            is SettingSchemaItem.Text -> make(EchoSettingKind.Text).copy(
                text = raw?.let(EchoSettingCodec::decodeString) ?: item.default,
                hint = item.hint,
                isSecret = item.secret,
            )
            is SettingSchemaItem.Slider -> {
                val max = item.max.coerceAtLeast(item.min)
                make(EchoSettingKind.Slider).copy(
                    number = (raw?.let(EchoSettingCodec::decodeInt) ?: item.default).coerceIn(item.min, max),
                    min = item.min,
                    max = max,
                    step = item.step.coerceAtLeast(1),
                )
            }
            is SettingSchemaItem.Choice -> make(EchoSettingKind.Choice).copy(
                text = raw?.let(EchoSettingCodec::decodeString) ?: item.default,
                options = item.options.map { EchoOption(it.value, it.label, it.summary) },
            )
            is SettingSchemaItem.MultiChoice -> make(EchoSettingKind.MultiChoice).copy(
                selected = (raw?.let(EchoSettingCodec::decodeStringSet) ?: item.default).toList(),
                options = item.options.map { EchoOption(it.value, it.label, it.summary) },
            )
            is SettingSchemaItem.ExtensionPicker -> make(EchoSettingKind.MultiChoice).copy(
                selected = (raw?.let(EchoSettingCodec::decodeStringSet) ?: item.default).toList(),
                options = component.extensions.filter { candidate ->
                    when {
                        item.excludeSelf && candidate.id == extension.id -> false
                        item.requiredCapabilities.isNotEmpty() ->
                            candidate.capabilities.any { it in item.requiredCapabilities }
                        else -> !item.contentOnly || candidate.hasContentCapabilities
                    }
                }.map { EchoOption(it.id, it.name, null) },
            )
            is SettingSchemaItem.Action -> make(EchoSettingKind.Action)
            is SettingSchemaItem.Category -> null
        }
    }
}

/** What a link led to, ready for [EchoExtensions.install]. */
class EchoFoundExtensions internal constructor(
    internal val store: EchoResolvedStore?,
    internal val candidates: List<EchoResolvedExtensionCandidate>,
    describe: (Int, EchoResolvedExtensionCandidate) -> EchoFoundExtension,
) {
    /** Null when the link was not a store. */
    val storeName: String? = store?.let { it.name.ifBlank { "Extension Store" } }
    val items: List<EchoFoundExtension> = candidates.mapIndexed(describe)
}

/** A web page an extension wants opened. Finishes through [complete], [cancel] or [fail]. */
class EchoWebRequest internal constructor(
    private val runtime: EchoAppRuntime,
    private val request: ActiveWebViewRequest,
    val extensionName: String,
) {
    private val task = request.task
    private val stopPattern = task.stopUrlPattern?.takeIf { it.isNotBlank() }?.let { runCatching { Regex(it) }.getOrNull() }

    val id: Long = request.id
    val extensionId: String = request.extensionId
    val url: String = task.url
    val headers: Map<String, String> = task.headers
    val userAgent: String? = task.userAgent
    /** Where cookies are kept between requests. Null keeps nothing. */
    val profileName: String? =
        (task.profile as? WebProfile.Persistent)?.let { scopedPersistentWebViewProfileName(extensionId, it.name) }
    /** Otherwise it runs out of sight. */
    val isInteractive: Boolean = task.interactive
    val userScripts: List<String> = task.userScripts
    val finalScript: String? = task.evaluateJsOnStop?.takeIf { it.isNotBlank() }
    /** Finished once [isStopUrl], otherwise once a message arrives or the page has loaded. */
    val waitsForUrl: Boolean = !task.stopUrlPattern.isNullOrBlank()
    val waitsForMessage: Boolean = !waitsForUrl && task.awaitPostMessage

    fun isStopUrl(url: String): Boolean = stopPattern?.containsMatchIn(url) == true

    /** The addresses the extension may read cookies of. */
    fun cookieUrls(finalUrl: String): List<String> =
        (task.captureCookieUrls + finalUrl).filter { it.isNotBlank() && request.isCookieUrlAllowed(it) }.distinct()

    fun complete(
        finalUrl: String,
        cookies: Map<String, List<EchoWebCookie>>,
        scriptResult: String?,
        messages: List<String>,
    ) = runtime.extensions.completeWebView(
        id,
        WebViewResult(
            finalUrl = finalUrl,
            cookies = cookies.filterValues { it.isNotEmpty() }.mapValues { entry ->
                entry.value.map {
                    WebCookie(
                        name = it.name,
                        value = it.value,
                        domain = it.domain,
                        path = it.path,
                        secure = it.isSecure,
                        httpOnly = it.isHttpOnly,
                        expiresAtEpochSeconds = it.expiresAtSeconds.takeIf { seconds -> seconds >= 0 },
                    )
                }
            },
            jsResult = scriptResult,
            messages = messages,
        ),
    )

    fun cancel() = runtime.extensions.cancelWebView(id)

    fun fail(message: String) = runtime.extensions.failWebView(id, IllegalStateException(message))

    override fun equals(other: Any?): Boolean = other is EchoWebRequest && other.id == id

    override fun hashCode(): Int = id.hashCode()
}

private val Throwable.isCancelledPage: Boolean
    get() = ((this as? EchoException)?.error as? EchoError.Custom)?.code == "cancelled"

private fun ByteArray.toNSData(): NSData? =
    if (isEmpty()) null else usePinned { NSData.create(bytes = it.addressOf(0), length = size.toULong()) }
