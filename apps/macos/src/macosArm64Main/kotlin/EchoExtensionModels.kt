package dev.brahmkshatriya.echo.mac

import platform.Foundation.NSData

data class EchoExtensionInfo(
    val id: String,
    /** Several extensions can come in one package. Updating and removing work on the package. */
    val packageId: String,
    val name: String,
    val summary: String,
    val version: String,
    /** What it is for, like "Music" or "Lyrics". */
    val role: String,
    /** Where it came from, like "Built-in". */
    val origin: String,
    val icon: NSData?,
    val isEnabled: Boolean,
    val isLoaded: Boolean,
    val isLoading: Boolean,
    val canDisable: Boolean,
    val canRemove: Boolean,
    val error: String?,
    /** The version an update would bring. */
    val newVersion: String?,
    val isUpdating: Boolean,
    val accounts: List<EchoAccount>,
    val accountId: String?,
    val loginMethods: List<EchoLoginMethod>,
    val settings: List<EchoSettingSection>,
)

data class EchoAccount(
    val id: String,
    val name: String,
    val subtitle: String?,
    val avatarUri: String?,
    val avatarHeaders: Map<String, String>,
)

enum class EchoLoginKind { Web, Form, OAuth }

data class EchoLoginMethod(
    val id: String,
    val title: String,
    val kind: EchoLoginKind,
    val fields: List<EchoLoginField>,
    /** For [EchoLoginKind.OAuth]: the page to sign in on. */
    val pageUrl: String?,
)

data class EchoLoginField(
    val id: String,
    val title: String,
    val hint: String?,
    val initialValue: String,
    val isSecret: Boolean,
    val isMultiline: Boolean,
    val isRequired: Boolean,
)

data class EchoSettingSection(val title: String, val summary: String?, val items: List<EchoSetting>)

enum class EchoSettingKind { Switch, Text, Slider, Choice, MultiChoice, Action }

/** A setting an extension declares. Which values matter depends on [kind]. */
data class EchoSetting(
    val key: String,
    val title: String,
    val summary: String?,
    val kind: EchoSettingKind,
    val isOn: Boolean = false,
    /** The text, or the chosen option's ID. */
    val text: String = "",
    val hint: String? = null,
    val isSecret: Boolean = false,
    val number: Int = 0,
    val min: Int = 0,
    val max: Int = 0,
    val step: Int = 1,
    val options: List<EchoOption> = emptyList(),
    val selected: List<String> = emptyList(),
)

data class EchoExtensionsState(
    val installed: List<EchoExtensionInfo>,
    /** Listed by the saved stores and not installed. */
    val available: List<EchoAvailableExtension>,
    val stores: List<EchoStore>,
    val isCheckingUpdates: Boolean,
)

data class EchoAvailableExtension(
    val packageId: String,
    val name: String,
    val summary: String,
    val version: String,
    val storeName: String,
    val isInstalling: Boolean,
)

data class EchoStore(val url: String, val name: String)

/** A short notice from an extension. Answer it with `dismissMessage`. */
data class EchoExtensionMessage(val id: Long, val text: String, val actionTitle: String?)

/** One extension found behind a link. */
data class EchoFoundExtension(
    val index: Int,
    val name: String,
    val summary: String,
    val version: String,
    val isInstalled: Boolean,
    val isUpdate: Boolean,
)

data class EchoWebCookie(
    val name: String,
    val value: String,
    val domain: String,
    val path: String,
    val isSecure: Boolean,
    val isHttpOnly: Boolean,
    /** Negative when it lasts for the session. */
    val expiresAtSeconds: Long,
)
