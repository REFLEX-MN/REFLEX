package mn.reflex.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.unit.dp

internal object ReflexTabIcons {
    val Home: ImageVector = ImageVector.Builder(
        name = "ReflexTabHome",
        defaultWidth = 24.0.dp,
        defaultHeight = 24.0.dp,
        viewportWidth = 24.0f,
        viewportHeight = 24.0f
    ).path(
        fill = null,
        stroke = SolidColor(Color.Black),
        strokeLineWidth = 1.8f,
        strokeLineCap = StrokeCap.Round,
        strokeLineJoin = StrokeJoin.Round
    ) {
        moveTo(3.6f, 11.0f)
        lineTo(12.0f, 4.0f)
        lineTo(20.4f, 11.0f)
        moveTo(6.2f, 9.8f)
        lineTo(6.2f, 20.0f)
        lineTo(9.8f, 20.0f)
        lineTo(9.8f, 14.1f)
        lineTo(14.2f, 14.1f)
        lineTo(14.2f, 20.0f)
        lineTo(17.8f, 20.0f)
        lineTo(17.8f, 9.8f)
    }.build()

    val HomeFilled: ImageVector = ImageVector.Builder(
        name = "ReflexTabHomeFilled",
        defaultWidth = 24.0.dp,
        defaultHeight = 24.0.dp,
        viewportWidth = 24.0f,
        viewportHeight = 24.0f
    ).path(
        fill = SolidColor(Color.Black)
    ) {
        moveTo(12.0f, 3.6f)
        lineTo(3.2f, 10.9f)
        lineTo(4.7f, 12.7f)
        lineTo(5.8f, 11.8f)
        lineTo(5.8f, 19.6f)
        curveTo(5.8f, 20.4f, 6.4f, 21.0f, 7.2f, 21.0f)
        lineTo(9.8f, 21.0f)
        lineTo(9.8f, 14.2f)
        lineTo(14.2f, 14.2f)
        lineTo(14.2f, 21.0f)
        lineTo(16.8f, 21.0f)
        curveTo(17.6f, 21.0f, 18.2f, 20.4f, 18.2f, 19.6f)
        lineTo(18.2f, 11.8f)
        lineTo(19.3f, 12.7f)
        lineTo(20.8f, 10.9f)
        close()
    }.build()

    val Grid: ImageVector = ImageVector.Builder(
        name = "ReflexTabGrid",
        defaultWidth = 24.0.dp,
        defaultHeight = 24.0.dp,
        viewportWidth = 24.0f,
        viewportHeight = 24.0f
    ).path(
        fill = null,
        stroke = SolidColor(Color.Black),
        strokeLineWidth = 1.8f,
        strokeLineCap = StrokeCap.Round,
        strokeLineJoin = StrokeJoin.Round
    ) {
        moveTo(5.0f, 5.0f)
        lineTo(10.0f, 5.0f)
        lineTo(10.0f, 10.0f)
        lineTo(5.0f, 10.0f)
        close()
        moveTo(14.0f, 5.0f)
        lineTo(19.0f, 5.0f)
        lineTo(19.0f, 10.0f)
        lineTo(14.0f, 10.0f)
        close()
        moveTo(5.0f, 14.0f)
        lineTo(10.0f, 14.0f)
        lineTo(10.0f, 19.0f)
        lineTo(5.0f, 19.0f)
        close()
        moveTo(14.0f, 14.0f)
        lineTo(19.0f, 14.0f)
        lineTo(19.0f, 19.0f)
        lineTo(14.0f, 19.0f)
        close()
    }.build()

    val GridFilled: ImageVector = ImageVector.Builder(
        name = "ReflexTabGridFilled",
        defaultWidth = 24.0.dp,
        defaultHeight = 24.0.dp,
        viewportWidth = 24.0f,
        viewportHeight = 24.0f
    ).path(
        fill = SolidColor(Color.Black)
    ) {
        moveTo(5.4f, 4.6f)
        lineTo(9.6f, 4.6f)
        curveTo(10.4f, 4.6f, 11.0f, 5.2f, 11.0f, 6.0f)
        lineTo(11.0f, 9.6f)
        curveTo(11.0f, 10.4f, 10.4f, 11.0f, 9.6f, 11.0f)
        lineTo(5.4f, 11.0f)
        curveTo(4.6f, 11.0f, 4.0f, 10.4f, 4.0f, 9.6f)
        lineTo(4.0f, 6.0f)
        curveTo(4.0f, 5.2f, 4.6f, 4.6f, 5.4f, 4.6f)
        close()
        moveTo(14.4f, 4.6f)
        lineTo(18.6f, 4.6f)
        curveTo(19.4f, 4.6f, 20.0f, 5.2f, 20.0f, 6.0f)
        lineTo(20.0f, 9.6f)
        curveTo(20.0f, 10.4f, 19.4f, 11.0f, 18.6f, 11.0f)
        lineTo(14.4f, 11.0f)
        curveTo(13.6f, 11.0f, 13.0f, 10.4f, 13.0f, 9.6f)
        lineTo(13.0f, 6.0f)
        curveTo(13.0f, 5.2f, 13.6f, 4.6f, 14.4f, 4.6f)
        close()
        moveTo(5.4f, 13.0f)
        lineTo(9.6f, 13.0f)
        curveTo(10.4f, 13.0f, 11.0f, 13.6f, 11.0f, 14.4f)
        lineTo(11.0f, 18.0f)
        curveTo(11.0f, 18.8f, 10.4f, 19.4f, 9.6f, 19.4f)
        lineTo(5.4f, 19.4f)
        curveTo(4.6f, 19.4f, 4.0f, 18.8f, 4.0f, 18.0f)
        lineTo(4.0f, 14.4f)
        curveTo(4.0f, 13.6f, 4.6f, 13.0f, 5.4f, 13.0f)
        close()
        moveTo(14.4f, 13.0f)
        lineTo(18.6f, 13.0f)
        curveTo(19.4f, 13.0f, 20.0f, 13.6f, 20.0f, 14.4f)
        lineTo(20.0f, 18.0f)
        curveTo(20.0f, 18.8f, 19.4f, 19.4f, 18.6f, 19.4f)
        lineTo(14.4f, 19.4f)
        curveTo(13.6f, 19.4f, 13.0f, 18.8f, 13.0f, 18.0f)
        lineTo(13.0f, 14.4f)
        curveTo(13.0f, 13.6f, 13.6f, 13.0f, 14.4f, 13.0f)
        close()
    }.build()

    val Bag: ImageVector = ImageVector.Builder(
        name = "ReflexTabBag",
        defaultWidth = 24.0.dp,
        defaultHeight = 24.0.dp,
        viewportWidth = 24.0f,
        viewportHeight = 24.0f
    ).path(
        fill = null,
        stroke = SolidColor(Color.Black),
        strokeLineWidth = 1.8f,
        strokeLineCap = StrokeCap.Round,
        strokeLineJoin = StrokeJoin.Round
    ) {
        moveTo(8.2f, 9.0f)
        curveTo(8.2f, 5.8f, 15.8f, 5.8f, 15.8f, 9.0f)
        moveTo(6.2f, 8.8f)
        lineTo(17.8f, 8.8f)
        lineTo(19.0f, 20.0f)
        lineTo(5.0f, 20.0f)
        close()
    }.build()

    val BagFilled: ImageVector = ImageVector.Builder(
        name = "ReflexTabBagFilled",
        defaultWidth = 24.0.dp,
        defaultHeight = 24.0.dp,
        viewportWidth = 24.0f,
        viewportHeight = 24.0f
    ).path(
        fill = SolidColor(Color.Black),
        pathFillType = PathFillType.EvenOdd
    ) {
        moveTo(6.1f, 8.0f)
        lineTo(17.9f, 8.0f)
        lineTo(19.3f, 20.5f)
        lineTo(4.7f, 20.5f)
        close()
        moveTo(9.5f, 8.0f)
        curveTo(9.5f, 5.6f, 14.5f, 5.6f, 14.5f, 8.0f)
        lineTo(16.0f, 8.0f)
        curveTo(16.0f, 4.2f, 8.0f, 4.2f, 8.0f, 8.0f)
        close()
    }.build()

    val Person: ImageVector = ImageVector.Builder(
        name = "ReflexTabPerson",
        defaultWidth = 24.0.dp,
        defaultHeight = 24.0.dp,
        viewportWidth = 24.0f,
        viewportHeight = 24.0f
    ).path(
        fill = null,
        stroke = SolidColor(Color.Black),
        strokeLineWidth = 1.8f,
        strokeLineCap = StrokeCap.Round,
        strokeLineJoin = StrokeJoin.Round
    ) {
        moveTo(12.0f, 12.0f)
        curveTo(14.1f, 12.0f, 15.7f, 10.3f, 15.7f, 8.2f)
        curveTo(15.7f, 6.1f, 14.1f, 4.4f, 12.0f, 4.4f)
        curveTo(9.9f, 4.4f, 8.3f, 6.1f, 8.3f, 8.2f)
        curveTo(8.3f, 10.3f, 9.9f, 12.0f, 12.0f, 12.0f)
        close()
        moveTo(4.6f, 20.0f)
        curveTo(5.4f, 16.3f, 8.3f, 14.2f, 12.0f, 14.2f)
        curveTo(15.7f, 14.2f, 18.6f, 16.3f, 19.4f, 20.0f)
    }.build()

    val PersonFilled: ImageVector = ImageVector.Builder(
        name = "ReflexTabPersonFilled",
        defaultWidth = 24.0.dp,
        defaultHeight = 24.0.dp,
        viewportWidth = 24.0f,
        viewportHeight = 24.0f
    ).path(
        fill = SolidColor(Color.Black)
    ) {
        moveTo(12.0f, 12.1f)
        curveTo(14.3f, 12.1f, 16.1f, 10.2f, 16.1f, 7.9f)
        curveTo(16.1f, 5.7f, 14.3f, 3.9f, 12.0f, 3.9f)
        curveTo(9.7f, 3.9f, 7.9f, 5.7f, 7.9f, 7.9f)
        curveTo(7.9f, 10.2f, 9.7f, 12.1f, 12.0f, 12.1f)
        close()
        moveTo(4.5f, 20.4f)
        curveTo(5.1f, 16.8f, 8.1f, 14.2f, 12.0f, 14.2f)
        curveTo(15.9f, 14.2f, 18.9f, 16.8f, 19.5f, 20.4f)
        curveTo(19.6f, 20.8f, 19.3f, 21.1f, 18.9f, 21.1f)
        lineTo(5.1f, 21.1f)
        curveTo(4.7f, 21.1f, 4.4f, 20.8f, 4.5f, 20.4f)
        close()
    }.build()
}
