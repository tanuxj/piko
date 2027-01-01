package app.piko.piko

import kotlin.math.max

/** All bookends use the visible composition window; audio keeps its own gain. */
data class OverlayAnimation(val enter: String = "none", val exit: String = "none",
    val enterMs: Long = 500, val exitMs: Long = 500,
    val enterEdge: String = "left", val exitEdge: String = "right") {
    init {
        require(enter in EFFECTS && exit in EFFECTS && enterEdge in EDGES && exitEdge in EDGES)
        require(enterMs in 0L..10000L && exitMs in 0L..10000L)
    }
    data class Timing(val enterUs: Long, val exitUs: Long)
    fun effective(visibleUs: Long): Timing {
        val a = if (enter == "none") 0 else enterMs*1000
        val b = if (exit == "none") 0 else exitMs*1000
        val length = max(0, visibleUs)
        if (a+b <= length) return Timing(a,b)
        val fitted = length*a/(a+b)
        return Timing(fitted,length-fitted)
    }
    fun sample(timeUs: Long, startUs: Long, visibleUs: Long, x: Double, y: Double,
        width: Double, height: Double, opacity: Double, positioning: Boolean = false): OverlayPose {
        val local = timeUs-startUs
        if (local < 0 || local >= visibleUs) return OverlayPose(x,y,width,height,0.0)
        if (positioning) return OverlayPose(x,y,width,height,opacity)
        val fit = effective(visibleUs)
        var effect = "none"
        var edge = enterEdge
        var amount = 0.0
        if (fit.enterUs > 0 && local < fit.enterUs) {
            effect = enter; edge = enterEdge; amount = 1-local.toDouble()/fit.enterUs
        } else if (fit.exitUs > 0 && local >= visibleUs-fit.exitUs) {
            effect = exit; edge = exitEdge; amount = (local-(visibleUs-fit.exitUs)).toDouble()/fit.exitUs
        }
        val eased = amount*amount*(3-2*amount)
        if (effect == "fade") return OverlayPose(x,y,width,height,opacity*(1-amount))
        if (effect == "zoom") {
            val scale = 1-.8*eased
            return OverlayPose(x+width*(1-scale)/2,y+height*(1-scale)/2,
                width*scale,height*scale,opacity*(1-amount))
        }
        var left = x; var top = y
        if (effect == "slide") when(edge) {
            "left" -> left += (-width-x)*eased
            "right" -> left += (1-x)*eased
            "top" -> top += (-height-y)*eased
            "bottom" -> top += (1-y)*eased
        }
        return OverlayPose(left,top,width,height,opacity)
    }
    companion object {
        private val EFFECTS = setOf("none","fade","slide","zoom")
        private val EDGES = setOf("left","right","top","bottom")
        fun read(value: Any?): OverlayAnimation {
            if (value == null) return OverlayAnimation()
            require(value is Map<*, *>) { "Invalid overlay animation." }
            fun word(key: String) = value[key] as? String ?: throw IllegalArgumentException("Missing animation $key.")
            fun time(key: String): Long {
                val n = value[key] as? Number ?: throw IllegalArgumentException("Missing animation $key.")
                require(n.toDouble().isFinite() && n.toDouble() == n.toLong().toDouble() && n.toLong() in 0L..10000L)
                return n.toLong()
            }
            return OverlayAnimation(word("enter"),word("exit"),time("enterMs"),time("exitMs"),word("enterEdge"),word("exitEdge"))
        }
    }
}

data class OverlayPose(val x: Double, val y: Double, val width: Double, val height: Double, val alpha: Double,
    /** Clockwise degrees, from keyframes. */
    val rotation: Double = 0.0) {
    val centerX get() = 2*(x+width/2)-1
    val centerY get() = 1-2*(y+height/2)
    val backgroundX get() = centerX.coerceIn(-1.0,1.0)
    val backgroundY get() = centerY.coerceIn(-1.0,1.0)
    // Use a frame-edge anchor when the center is outside the canvas. Both
    // anchors stay in Media3's [-1,1] range, even when fully off screen.
    val anchorX get() = ((backgroundX-centerX)/width).coerceIn(-1.0,1.0)
    val anchorY get() = ((backgroundY-centerY)/height).coerceIn(-1.0,1.0)
}
