package mn.reflex.core.designsystem.component

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import mn.reflex.core.designsystem.BuildConfig

/**
 * Muted looping video with an image poster, used by the home campaign cover,
 * the event takeover and the product gallery video page.
 *
 * Behavior:
 * - the poster image shows while the video buffers and stays as the full
 *   fallback if playback fails for any reason;
 * - playback runs only while the lifecycle is resumed and [isActive] is true
 *   (see [resolveVideoPlayback]); backgrounding the app pauses it;
 * - the player is released as soon as this leaves composition; a URL change
 *   also releases the previous player before the new one is used.
 */
@Composable
fun ReflexVideoSurface(
    videoUrl: String,
    posterUrl: String?,
    modifier: Modifier = Modifier,
    isActive: Boolean = true,
    soundOn: Boolean = false,
    cropToFill: Boolean = true,
    contentDescription: String? = null
) {
    var playbackFailed by remember(videoUrl) { mutableStateOf(false) }
    var firstFrameRendered by remember(videoUrl) { mutableStateOf(false) }
    val isResumed = rememberIsLifecycleResumed()
    val decision = resolveVideoPlayback(videoUrl, playbackFailed || BuildConfig.REFLEX_QA_EMULATORS, isResumed, isActive)

    Box(modifier = modifier) {
        if (decision.surface == VideoSurfaceLayer.VIDEO) {
            VideoLayer(
                videoUrl = videoUrl,
                playWhenReady = decision.playWhenReady,
                soundOn = soundOn,
                cropToFill = cropToFill,
                onFirstFrame = { firstFrameRendered = true },
                onError = { playbackFailed = true },
                modifier = Modifier.fillMaxSize()
            )
        }
        // Poster overlays the video until the first frame renders, and is the
        // only layer when there is no playable video.
        if (decision.surface == VideoSurfaceLayer.POSTER || !firstFrameRendered) {
            CachedImage(
                url = posterUrl,
                contentDescription = contentDescription,
                modifier = Modifier.fillMaxSize()
            )
        }
    }
}

@Composable
@androidx.annotation.OptIn(UnstableApi::class)
private fun VideoLayer(
    videoUrl: String,
    playWhenReady: Boolean,
    soundOn: Boolean,
    cropToFill: Boolean,
    onFirstFrame: () -> Unit,
    onError: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val player = remember(videoUrl) {
        ExoPlayer.Builder(context).build().apply {
            repeatMode = Player.REPEAT_MODE_ONE
            volume = 0f
            setMediaItem(MediaItem.fromUri(videoUrl))
            prepare()
        }
    }

    // Keyed on the player instance: a URL change or leaving composition
    // disposes (releases) the old player, so it can never leak.
    DisposableEffect(player) {
        val listener = object : Player.Listener {
            override fun onRenderedFirstFrame() = onFirstFrame()
            override fun onPlayerError(error: PlaybackException) = onError()
        }
        player.addListener(listener)
        onDispose {
            player.removeListener(listener)
            player.release()
        }
    }

    SideEffect {
        player.playWhenReady = playWhenReady
        player.volume = if (soundOn) 1f else 0f
    }

    AndroidView(
        factory = { viewContext ->
            PlayerView(viewContext).apply {
                useController = false
                resizeMode = if (cropToFill) {
                    AspectRatioFrameLayout.RESIZE_MODE_ZOOM
                } else {
                    AspectRatioFrameLayout.RESIZE_MODE_FIT
                }
                setShutterBackgroundColor(android.graphics.Color.TRANSPARENT)
            }
        },
        update = { view -> view.player = player },
        modifier = modifier
    )
}

/** True while the nearest lifecycle owner is at least RESUMED. */
@Composable
private fun rememberIsLifecycleResumed(): Boolean {
    val lifecycleOwner = LocalLifecycleOwner.current
    var isResumed by remember(lifecycleOwner) {
        mutableStateOf(lifecycleOwner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED))
    }
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, _ ->
            isResumed = lifecycleOwner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }
    return isResumed
}
