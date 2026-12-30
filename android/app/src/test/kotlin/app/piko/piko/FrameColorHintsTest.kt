package app.piko.piko

import androidx.media3.common.C
import androidx.media3.common.ColorInfo
import org.junit.Assert.*
import org.junit.Test

class FrameColorHintsTest {
    @Test fun equivalentEightBitSdrGetsTheCopiersDefaultHint() {
        val color = ColorInfo.SDR_BT709_LIMITED.buildUpon().setLumaBitdepth(8).setChromaBitdepth(8).build()
        assertSame(ColorInfo.SDR_BT709_LIMITED, FrameColorHints.normalized(color))
        assertNull(FrameColorHints.normalized(null))
    }
    @Test fun differentRangesSpacesTransfersAndBitDepthsAreNeverRelabeled() {
        val base = ColorInfo.SDR_BT709_LIMITED
        for (different in listOf(base.buildUpon().setColorRange(C.COLOR_RANGE_FULL).build(),
            base.buildUpon().setColorSpace(C.COLOR_SPACE_BT601).build(),
            base.buildUpon().setColorTransfer(C.COLOR_TRANSFER_HLG).build(),
            base.buildUpon().setLumaBitdepth(10).setChromaBitdepth(10).build())) {
            assertSame(different,FrameColorHints.normalized(different))
        }
    }
}
