package mn.reflex.core.designsystem.component

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import coil.compose.AsyncImage
import coil.imageLoader
import coil.request.CachePolicy
import coil.request.ImageRequest
import mn.reflex.core.designsystem.theme.ReflexColors

/**
 * Pixel size for list and grid photos. The backend CDN serves catalog
 * thumbnails 600 px wide, so grids decode them as they are and never soften
 * them. [prefetchImages] uses the same size so its entries match.
 */
const val ThumbnailSizePx = 600

/**
 * Photo on a flat surface color, with no spinner. [placeholderUrl] is a
 * smaller copy of the same photo (the list thumbnail, usually cached already),
 * shown at once until the sharp [url] lands.
 */
@Composable
fun CachedImage(
    url: String?,
    contentDescription: String?,
    modifier: Modifier = Modifier,
    contentScale: ContentScale = ContentScale.Crop,
    targetSizePx: Int? = null,
    placeholderUrl: String? = null
) {
    val context = LocalContext.current
    val imageModel = remember(context, url, targetSizePx) {
        if (targetSizePx == null) {
            url
        } else {
            ImageRequest.Builder(context)
                .data(url)
                .size(targetSizePx, targetSizePx)
                .build()
        }
    }
    var sharpLoaded by remember(url) { mutableStateOf(false) }
    Box(modifier = modifier.background(ReflexColors.ReflexCream)) {
        if (placeholderUrl != null && placeholderUrl != url && !sharpLoaded) {
            AsyncImage(
                model = remember(context, placeholderUrl) {
                    ImageRequest.Builder(context)
                        .data(placeholderUrl)
                        .size(ThumbnailSizePx, ThumbnailSizePx)
                        .build()
                },
                contentDescription = null,
                modifier = Modifier.fillMaxSize(),
                contentScale = contentScale
            )
        }
        AsyncImage(
            model = imageModel,
            contentDescription = contentDescription,
            modifier = Modifier.fillMaxSize(),
            contentScale = contentScale,
            onSuccess = { sharpLoaded = true }
        )
    }
}

/**
 * Starts downloading photos before their screens show them, into the same
 * caches [CachedImage] reads. Coil runs the requests on its own background
 * threads. [highResolution] (covers) also land in the memory cache;
 * [thumbnails] only go to the disk cache, because dozens of decoded 600 px
 * photos would push the on-screen ones out of memory.
 */
fun prefetchImages(context: Context, thumbnails: List<String>, highResolution: List<String> = emptyList()) {
    // Application context: prefetches must not hold on to a screen.
    val appContext = context.applicationContext
    val loader = appContext.imageLoader
    highResolution.forEach { url ->
        loader.enqueue(ImageRequest.Builder(appContext).data(url).build())
    }
    thumbnails.forEach { url ->
        loader.enqueue(
            ImageRequest.Builder(appContext)
                .data(url)
                .size(ThumbnailSizePx, ThumbnailSizePx)
                .memoryCachePolicy(CachePolicy.DISABLED)
                .build()
        )
    }
}
