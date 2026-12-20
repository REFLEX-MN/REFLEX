package mn.reflex.core.designsystem.component

import org.junit.Assert.assertEquals
import org.junit.Test

class VideoPlaybackTest {

    @Test
    fun `plays only while resumed and active on screen`() {
        val decision = resolveVideoPlayback(
            videoUrl = "https://cdn.example.invalid/cover.mp4",
            playbackFailed = false,
            isLifecycleResumed = true,
            isActiveOnScreen = true
        )
        assertEquals(VideoPlaybackDecision(VideoSurfaceLayer.VIDEO, playWhenReady = true), decision)
    }

    @Test
    fun `pauses when the page is not active or the screen is not resumed`() {
        val inactivePage = resolveVideoPlayback(
            videoUrl = "https://cdn.example.invalid/cover.mp4",
            playbackFailed = false,
            isLifecycleResumed = true,
            isActiveOnScreen = false
        )
        assertEquals(VideoPlaybackDecision(VideoSurfaceLayer.VIDEO, playWhenReady = false), inactivePage)

        val backgrounded = resolveVideoPlayback(
            videoUrl = "https://cdn.example.invalid/cover.mp4",
            playbackFailed = false,
            isLifecycleResumed = false,
            isActiveOnScreen = true
        )
        assertEquals(VideoPlaybackDecision(VideoSurfaceLayer.VIDEO, playWhenReady = false), backgrounded)
    }

    @Test
    fun `falls back to the poster when the url is unusable or playback failed`() {
        val poster = VideoPlaybackDecision(VideoSurfaceLayer.POSTER, playWhenReady = false)

        assertEquals(poster, resolveVideoPlayback(null, playbackFailed = false, isLifecycleResumed = true, isActiveOnScreen = true))
        assertEquals(poster, resolveVideoPlayback("   ", playbackFailed = false, isLifecycleResumed = true, isActiveOnScreen = true))
        assertEquals(
            poster,
            resolveVideoPlayback(
                videoUrl = "https://cdn.example.invalid/cover.mp4",
                playbackFailed = true,
                isLifecycleResumed = true,
                isActiveOnScreen = true
            )
        )
    }
}
