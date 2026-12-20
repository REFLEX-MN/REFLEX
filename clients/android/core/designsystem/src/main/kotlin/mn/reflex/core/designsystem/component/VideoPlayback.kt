package mn.reflex.core.designsystem.component

/** Which layer a video surface should currently show. */
enum class VideoSurfaceLayer { VIDEO, POSTER }

/** Resolved playback state for a cover or gallery video. */
data class VideoPlaybackDecision(
    val surface: VideoSurfaceLayer,
    val playWhenReady: Boolean
)

/**
 * Pure play/pause-on-visibility rule shared by the home covers and the
 * product gallery video page:
 * - a missing/blank URL or a failed playback shows the poster image only;
 * - the video plays only while the screen lifecycle is resumed AND the
 *   surface is the active one (e.g. the settled pager page). Anything else
 *   keeps the player paused so backgrounded screens never play.
 */
fun resolveVideoPlayback(
    videoUrl: String?,
    playbackFailed: Boolean,
    isLifecycleResumed: Boolean,
    isActiveOnScreen: Boolean
): VideoPlaybackDecision {
    val hasVideo = !videoUrl.isNullOrBlank() && !playbackFailed
    return VideoPlaybackDecision(
        surface = if (hasVideo) VideoSurfaceLayer.VIDEO else VideoSurfaceLayer.POSTER,
        playWhenReady = hasVideo && isLifecycleResumed && isActiveOnScreen
    )
}
