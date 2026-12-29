package dev.brahmkshatriya.echo.app.ui.main

import dev.brahmkshatriya.echo.app.extensions.EchoExtensionHandle
import dev.brahmkshatriya.echo.models.FeedItem
import dev.brahmkshatriya.echo.models.FeedPage
import dev.brahmkshatriya.echo.models.Tab
import dev.brahmkshatriya.echo.runCatchingNonCancellation
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope

/** Shows some of the tabs an extension offers while nothing is searched for on Home instead. */
class BrowseTabMove(
    /** Names an extension's own home feed when it has no tabs. */
    private val homeTitle: String,
    private val movesToHome: (Tab) -> Boolean,
) {
    /** Search always keeps at least one tab. */
    private fun moved(tabs: List<Tab>): List<Tab> =
        tabs.filter(movesToHome).takeIf { it.size < tabs.size }.orEmpty()

    internal fun keptInSearch(tabs: List<Tab>): List<Tab> = tabs - moved(tabs).toSet()

    internal suspend fun homeTabs(handle: EchoExtensionHandle): List<Tab> = coroutineScope {
        // Home has to work without them.
        val browse = async { runCatchingNonCancellation { handle.searchTabs("") }.getOrDefault(emptyList()) }
        val own = handle.homeTabs()
        withMoved(own, moved(browse.await()).map { it.copy(id = MOVED_PREFIX + it.id) })
    }

    internal suspend fun homePage(handle: EchoExtensionHandle, tab: Tab?, cursor: String?): FeedPage<FeedItem> {
        val original = searchTab(tab)
        if (original != null) {
            // Its own idea of the tabs is Search's.
            return handle.searchResults(query = "", tab = original, cursor = cursor).copy(tabs = null)
        }
        val page = handle.homePage(tab = homeTab(tab), cursor = cursor)
        return if (page.tabs == null) page else page.copy(tabs = homeTabs(handle))
    }

    /** The tab of the extension's search behind one on Home, if it was moved there. */
    fun searchTab(tab: Tab?): Tab? =
        tab?.takeIf { it.id.startsWith(MOVED_PREFIX) }?.let { it.copy(id = it.id.removePrefix(MOVED_PREFIX)) }

    /** The extension's own home tab. Null when it has none. */
    fun homeTab(tab: Tab?): Tab? = tab?.takeIf { it.id != HOME_ID }

    private fun withMoved(own: List<Tab>, moved: List<Tab>): List<Tab> = when {
        moved.isEmpty() -> own
        own.isEmpty() -> listOf(Tab(HOME_ID, homeTitle)) + moved
        else -> own + moved
    }

    private companion object {
        const val HOME_ID = "echo:home"
        const val MOVED_PREFIX = "echo:browse:"
    }
}
