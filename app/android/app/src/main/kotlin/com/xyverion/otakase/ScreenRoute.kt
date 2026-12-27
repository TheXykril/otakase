package com.xyverion.otakase

import android.content.Context
import android.media.MediaRoute2Info
import android.media.MediaRoute2ProviderService
import android.media.MediaRouter2
import android.media.RouteDiscoveryPreference
import android.media.RoutingSessionInfo
import android.os.Bundle
import androidx.annotation.RequiresApi

/// The screen something plays on as a place Android knows, so that its media
/// controls say "Living room TV" and not "This phone". Android takes such
/// places only from a service of its own kind, [ScreenRoutes] below.
@RequiresApi(31)
internal class ScreenRoute(context: Context) {
    private val router = MediaRouter2.getInstance(context)
    private val executor = context.mainExecutor
    private val found = object : MediaRouter2.RouteCallback() {
        override fun onRoutesAdded(routes: List<MediaRoute2Info>) = take()
        override fun onRoutesChanged(routes: List<MediaRoute2Info>) = take()
        override fun onRoutesUpdated(routes: List<MediaRoute2Info>) = take()
    }
    private val moved = object : MediaRouter2.TransferCallback() {
        override fun onStop(controller: MediaRouter2.RoutingController) {
            if (closing) leave()
        }
    }
    private var closing = false

    init {
        router.registerTransferCallback(executor, moved)
        // Android starts the service for an app that looks for its places.
        router.registerRouteCallback(
            executor, found,
            RouteDiscoveryPreference.Builder(listOf(ScreenRoutes.kind), false).build(),
        )
    }

    fun show(name: String) {
        if (name == ScreenRoutes.name) return
        ScreenRoutes.name = name
        ScreenRoutes.running?.tell()
    }

    private fun take() {
        val route = router.routes.firstOrNull { ScreenRoutes.kind in it.features } ?: return
        if (router.controllers.none { route in it.selectedRoutes }) router.transferTo(route)
    }

    /// Android keeps the service, and the app with it, when the search ends
    /// before the session does.
    fun close() {
        closing = true
        val service = ScreenRoutes.running
        val held = service?.getSessionInfo(id) != null
        ScreenRoutes.name = ""
        service?.tell()
        if (!held) leave()
    }

    private fun leave() {
        router.unregisterRouteCallback(found)
        router.unregisterTransferCallback(moved)
    }

    companion object {
        /// Names the session, which ties the volume to it too.
        const val id = "screen"
    }
}

/// Offers the one screen of [ScreenRoute] to this app alone.
@RequiresApi(31)
class ScreenRoutes : MediaRoute2ProviderService() {
    override fun onCreate() {
        super.onCreate()
        running = this
        tell()
    }

    override fun onDestroy() {
        running = null
        super.onDestroy()
    }

    fun tell() {
        val now = getSessionInfo(ScreenRoute.id)
        notifyRoutes(
            if (name.isEmpty()) emptyList()
            else listOf(
                MediaRoute2Info.Builder(ScreenRoute.id, name)
                    .addFeature(kind)
                    .setConnectionState(
                        if (now == null) MediaRoute2Info.CONNECTION_STATE_DISCONNECTED
                        else MediaRoute2Info.CONNECTION_STATE_CONNECTED
                    )
                    .build()
            )
        )
        if (now == null) return
        if (name.isEmpty()) notifySessionReleased(ScreenRoute.id)
        else if (now.name != name) notifySessionUpdated(RoutingSessionInfo.Builder(now).setName(name).build())
    }

    override fun onCreateSession(request: Long, packageName: String, routeId: String, hints: Bundle?) {
        if (packageName != this.packageName || name.isEmpty()) {
            notifyRequestFailed(request, REASON_REJECTED)
            return
        }
        notifySessionCreated(
            request,
            RoutingSessionInfo.Builder(ScreenRoute.id, packageName).setName(name).addSelectedRoute(routeId).build(),
        )
        // The media controls look at the screen again only when it changes.
        tell()
    }

    override fun onReleaseSession(request: Long, sessionId: String) = notifySessionReleased(sessionId)

    override fun onSelectRoute(request: Long, sessionId: String, routeId: String) = Unit
    override fun onDeselectRoute(request: Long, sessionId: String, routeId: String) = Unit
    override fun onTransferToRoute(request: Long, sessionId: String, routeId: String) = Unit

    // The volume buttons go through the media session.
    override fun onSetRouteVolume(request: Long, routeId: String, volume: Int) = Unit
    override fun onSetSessionVolume(request: Long, sessionId: String, volume: Int) = Unit

    companion object {
        /// A kind only this app looks for, so that no other one lists it.
        const val kind = "com.xyverion.otakase.SCREEN"
        internal var name = ""
        internal var running: ScreenRoutes? = null
    }
}
