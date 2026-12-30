package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class OverlayAnimationTest {
    private fun sample(a: OverlayAnimation,t: Long,length: Long = 3000000,editing: Boolean = false) =
        a.sample(t,1000000,length,.1,.2,.35,.35,.6,editing)
    @Test fun fadeIsLinearClampedAndMultipliesOpacity() {
        val a=OverlayAnimation("fade","fade",1000,1000)
        for((time,alpha) in listOf(999999L to 0.0,1000000L to 0.0,1250000L to .15,
            1500000L to .3,2000000L to .6,2500000L to .6,3500000L to .3,4000000L to 0.0)) {
            assertEquals(alpha,sample(a,time).alpha,1e-10)
        }
    }
    @Test fun microsecondWindowsFitBothEndsWithoutChangingRequests() {
        val a=OverlayAnimation("fade","zoom",1000,2000)
        assertEquals(OverlayAnimation.Timing(333333,666668),a.effective(1000001))
        assertEquals(OverlayAnimation.Timing(0,0),a.effective(0))
        assertEquals(1000L,a.enterMs);assertEquals(2000L,a.exitMs)
        assertEquals(.6,sample(a,1333333,1000001).alpha,1e-10)
    }
    @Test fun slideUsesLegalAnchorsEvenOutsideAllFourEdges() {
        for(edge in listOf("left","right","top","bottom")) {
            val a=OverlayAnimation("slide","slide",1000,1000,edge,edge)
            val first=sample(a,1000000)
            when(edge) {
                "left" -> assertEquals(-.35,first.x,1e-10)
                "right" -> assertEquals(1.0,first.x,1e-10)
                "top" -> assertEquals(-.35,first.y,1e-10)
                "bottom" -> assertEquals(1.0,first.y,1e-10)
            }
            for(time in listOf(1000000L,1250000L,1500000L,1999999L,2500000L,3500000L,3999999L)) {
                val p=sample(a,time)
                for(v in listOf(p.backgroundX,p.backgroundY,p.anchorX,p.anchorY)) assertTrue(v in -1.0..1.0)
                assertEquals(p.centerX,p.backgroundX-p.width*p.anchorX,1e-10)
                assertEquals(p.centerY,p.backgroundY-p.height*p.anchorY,1e-10)
            }
        }
    }
    @Test fun zoomIsCenteredNonsingularAndFades() {
        val a=OverlayAnimation("zoom","zoom",1000,1000)
        assertEquals(.07,sample(a,1000000).width,1e-10)
        assertEquals(0.0,sample(a,1000000).alpha,0.0)
        assertEquals(.21,sample(a,1500000).width,1e-10)
        for(t in listOf(1000000L,1500000L,2500000L,3999999L)) {
            val p=sample(a,t)
            assertEquals(.275,p.x+p.width/2,1e-10);assertEquals(.375,p.y+p.height/2,1e-10)
            assertTrue(p.width>0 && p.height>0)
        }
    }
    @Test fun randomSeeksRestingViewAndZeroDurationsHaveNoRetainedState() {
        val a=OverlayAnimation("slide","zoom",1500,1500)
        val first=sample(a,1300000);sample(a,3900000);sample(a,900000)
        assertEquals(first,sample(a,1300000))
        assertEquals(OverlayPose(.1,.2,.35,.35,.6),sample(a,1000000,editing=true))
        assertEquals(0.0,sample(a,999999,editing=true).alpha,0.0)
        val instant=OverlayAnimation("fade","zoom",0,0)
        assertEquals(OverlayPose(.1,.2,.35,.35,.6),sample(instant,1000000))
    }
    @Test fun malformedAnimationDataCannotReachTheShader() {
        val base=mapOf<String,Any?>("enter" to "fade","exit" to "slide","enterMs" to 1000,
            "exitMs" to 1000,"enterEdge" to "left","exitEdge" to "right")
        assertEquals(OverlayAnimation(),OverlayAnimation.read(null))
        for(bad in listOf(mapOf("enter" to "spin"),mapOf("exitEdge" to "center"),mapOf("enterMs" to -1),
            mapOf("exitMs" to 10001),mapOf("enterMs" to .5),mapOf("enterMs" to Double.NaN),mapOf("exitMs" to "500"))) {
            assertThrows(IllegalArgumentException::class.java) { OverlayAnimation.read(base+bad) }
        }
        assertThrows(IllegalArgumentException::class.java) { OverlayAnimation.read(base-"enterEdge") }
    }
}
