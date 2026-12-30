package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class TitleStyleTest {
    private fun look(animIn: String = "none", animOut: String = "none", easing: String = "linear", inMs: Int = 500, outMs: Int = 400) =
        TitleLook(animIn = animIn, animOut = animOut, easing = easing, animInMs = inMs, animOutMs = outMs)

    @Test fun easingsHitTheirEndpoints() {
        for (e in TitleLook.EASINGS) {
            assertEquals(e, 0f, TitleEasing.apply(e, 0f), 1e-4f)
            assertEquals(e, 1f, TitleEasing.apply(e, 1f), 1e-3f)
        }
        assertEquals(.125f, TitleEasing.apply("easeIn", .5f), 1e-6f)
        assertEquals(.875f, TitleEasing.apply("easeOut", .5f), 1e-6f)
        assertTrue(TitleEasing.apply("overshoot", .8f) > 1f)
    }

    @Test fun fadeAndSlideEnterThenHold() {
        val l = look("fade")
        assertEquals(0f, TitlePose.at(l, 0, 2000).alpha, 1e-6f)
        assertEquals(.5f, TitlePose.at(l, 250, 2000).alpha, 1e-6f)
        assertEquals(1f, TitlePose.at(l, 1000, 2000).alpha, 1e-6f)
        val s = TitlePose.at(look("slideUp"), 0, 2000)
        assertEquals(.12f, s.dy, 1e-6f)
        assertEquals(0f, TitlePose.at(look("slideUp"), 600, 2000).dy, 1e-6f)
    }

    @Test fun outAnimationFadesTheEnd() {
        val l = look(animOut = "fade")
        assertEquals(1f, TitlePose.at(l, 1000, 2000).alpha, 1e-6f)
        assertEquals(.5f, TitlePose.at(l, 1800, 2000).alpha, 1e-6f)
        assertEquals(0f, TitlePose.at(l, 2000, 2000).alpha, 1e-6f)
        assertEquals(0f, TitlePose.at(l, -1, 2000).alpha, 1e-6f)
    }

    @Test fun shortTitlesSplitTimeBetweenInAndOut() {
        val l = look("fade", "fade", inMs = 3000, outMs = 3000)
        for (t in 0L until 1000L step 50) {
            val a = TitlePose.at(l, t, 1000).alpha
            assertTrue("t=$t a=$a", a in 0f..1f)
        }
    }

    @Test fun revealCountsLettersAndWords() {
        val text = "Hello big world"
        assertEquals(13, TitleReveal.units(text, false))
        assertEquals(3, TitleReveal.units(text, true))
        assertEquals(0, TitleReveal.endIndex(text, 0, false))
        assertEquals(3, TitleReveal.endIndex(text, 3, false))
        assertEquals(9, TitleReveal.endIndex(text, 2, true))
        assertEquals(text.length, TitleReveal.endIndex(text, 3, true))
        assertEquals(text.length, TitleReveal.endIndex(text, 99, false))
        assertEquals(0, TitleReveal.shown(0f, 13)); assertEquals(1, TitleReveal.shown(.01f, 13)); assertEquals(13, TitleReveal.shown(1f, 13))
        assertEquals(.5f, TitlePose.at(look("typewriter"), 250, 2000).reveal, 1e-6f)
    }

    @Test fun trackingShrinksToZero() {
        val l = look("tracking")
        assertEquals(.35f, TitlePose.at(l, 0, 2000).tracking, 1e-6f)
        assertEquals(0f, TitlePose.at(l, 600, 2000).tracking, 1e-6f)
    }

    @Test fun parsingRejectsBadValuesAndAcceptsMissing() {
        assertTrue(TitleLook.fromMap(null).plain)
        assertTrue(TitleLook.fromMap(mapOf("font" to "serif", "animIn" to "bounce")).font == "serif")
        assertThrows(IllegalArgumentException::class.java) { TitleLook.fromMap(mapOf("font" to "comic")) }
        assertThrows(IllegalArgumentException::class.java) { TitleLook.fromMap(mapOf("weight" to 450)) }
        assertThrows(IllegalArgumentException::class.java) { TitleLook.fromMap(mapOf("animIn" to "explode")) }
        assertThrows(IllegalArgumentException::class.java) { TitleLook.fromMap(mapOf("letterSpacing" to 2.0)) }
        assertEquals(0xFFAA3300L, TitleLook.fromMap(mapOf("colorArgb" to 0xFFAA3300L)).colorArgb)
    }

    @Test fun finishingFieldsParseAndValidate() {
        val l = TitleLook.fromMap(mapOf("gradientArgb" to 0xFFB8741AL, "gradientAngle" to 45.0, "stroke2Width" to 4.0,
            "stroke2Argb" to 0xFF00FF00L, "glow" to .8, "glowArgb" to 0xFFFF3DCBL, "boxArgb" to 0xCC101820L, "fontFile" to "/data/x/fonts/1.ttf"))
        assertTrue(l.hasFinish)
        assertFalse(l.plain)
        assertEquals(45f, l.gradientAngle, 0f)
        assertEquals(0xCC101820L, l.boxArgb)
        assertFalse(TitleLook.fromMap(mapOf("shadow" to .5)).hasFinish)
        assertThrows(IllegalArgumentException::class.java) { TitleLook.fromMap(mapOf("fontFile" to "/data/x/fonts/evil.sh")) }
        assertThrows(IllegalArgumentException::class.java) { TitleLook.fromMap(mapOf("gradientAngle" to 400.0)) }
        assertThrows(IllegalArgumentException::class.java) { TitleLook.fromMap(mapOf("glow" to 2.0)) }
        assertThrows(IllegalArgumentException::class.java) { TitleLook.fromMap(mapOf("stroke2Width" to 50.0)) }
    }

    @Test fun missingOrUnownedFontsFallBack() {
        TitleFonts.resolver = null
        assertNull(TitleFonts.load("/data/x/fonts/none.ttf"))
        TitleFonts.resolver = { throw IllegalArgumentException("outside the app") }
        assertNull(TitleFonts.load("/data/x/fonts/none.ttf"))
        TitleFonts.resolver = null
    }
}
