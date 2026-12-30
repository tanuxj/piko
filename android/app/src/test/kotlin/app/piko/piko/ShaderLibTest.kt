package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class ShaderLibTest {
    @Test fun everyEffectBuildsACompleteFragmentShader() {
        assertTrue(ShaderLib.DEFS.size >= 36)
        for ((id, body) in ShaderLib.DEFS) {
            val src = ShaderLib.fragment(id)
            assertTrue("$id has fx()", body.contains("vec4 fx(vec2 uv, vec4 c)"))
            assertTrue("$id has main", src.contains("void main()"))
            assertEquals("$id braces balanced", src.count { it == '{' }, src.count { it == '}' })
            assertEquals("$id parens balanced", src.count { it == '(' }, src.count { it == ')' })
        }
        assertThrows(IllegalArgumentException::class.java) { ShaderLib.fragment("nope") }
    }

    @Test fun instancesParseValidateAndSkipInactive() {
        val list = EffectInstance.listFromJson(listOf(
            mapOf("id" to "bloom", "a" to 0.7, "b" to 0.2),
            mapOf("id" to "vhs", "on" to false, "a" to 0.5)))
        assertEquals(2, list.size)
        assertTrue(list[0].active); assertFalse(list[1].active)
        assertFalse(EffectInstance("glow", amount = 0f).active)
        assertThrows(IllegalArgumentException::class.java) { EffectInstance("nope") }
        assertThrows(IllegalArgumentException::class.java) { EffectInstance("glow", amount = 1.5f) }
        assertThrows(IllegalArgumentException::class.java) {
            EffectInstance.listFromJson(List(9) { mapOf("id" to "glow") })
        }
        assertTrue(EffectInstance.listFromJson(null).isEmpty())
    }
}
