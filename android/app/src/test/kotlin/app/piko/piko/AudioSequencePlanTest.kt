package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class AudioSequencePlanTest {
    private fun clip(id: String, start: Long = 0, end: Long = 1000) = mapOf<String,Any?>(
        "id" to id,"path" to "/owned/tone.wav","sourceInMs" to 0,"sourceOutMs" to end,
        "sourceDurationMs" to 8000,"startMs" to start,"volume" to .4,"fadeInMs" to 0,"fadeOutMs" to 0)

    @Test fun adjacentAndGappedClipsReuseASequenceWhileOverlapsMixSeparately() {
        val clips=AudioSequencePlan.read(listOf(clip("later",3000),clip("first"),
            clip("touching",1000),clip("overlap",500)),6000)
        val rows=AudioSequencePlan.pack(clips)
        assertEquals(listOf("first","touching","later"),rows[0].map { it.id })
        assertEquals(listOf("overlap"),rows[1].map { it.id })
        assertEquals(listOf("later","first","touching","overlap"),clips.map { it.id })
        assertEquals(4000L,rows[0].last().endMs)
    }
    @Test fun videoCutoffMuteAndOutOfRangePlacementsDoNotDestroySourceEdits() {
        val clips=AudioSequencePlan.read(listOf(clip("cutoff",5500,2000),clip("outside",7000),
            clip("muted")+("volume" to 0)),6000)
        assertEquals(500L,clips.first().audibleMs)
        assertEquals(2000L,clips.first().sourceOutMs)
        assertEquals(0L,clips[1].audibleMs)
        assertEquals(listOf("cutoff"),AudioSequencePlan.pack(clips).flatten().map { it.id })
    }
    @Test fun aSplitRetainsTheSameFadeAtEverySourceTimeIncludingTheBoundary() {
        val envelope=AudioGainEnvelope(500,4500,2000,1000)
        envelope.validate(8000)
        assertEquals(.25f,envelope.gainAtSourceUs(1_000_000.0),.0001f)
        assertEquals(.5f,envelope.gainAtSourceUs(1_500_000.0),.0001f)
        assertEquals(.5f,envelope.gainAtSourceUs(4_000_000.0),.0001f)
        assertEquals(0f,envelope.gainAtSourceUs(4_500_000.0),.0001f)
        assertEquals(0f,envelope.gainAtSourceUs(0.0),.0001f)
    }
    @Test fun malformedClipsCannotBypassValidationByBeingMutedOrOutsideTheVideo() {
        for (change in listOf(mapOf("startMs" to -1),mapOf("sourceOutMs" to 9000),
            mapOf("sourceInMs" to .5),mapOf("volume" to Double.NaN),mapOf("volume" to 1.1),
            mapOf("fadeOutMs" to 10001),mapOf("id" to ""),mapOf("envelope" to mapOf("sourceInMs" to 0)))) {
            assertThrows(IllegalArgumentException::class.java) { AudioSequencePlan.read(listOf(clip("bad",9000)+change),6000) }
        }
        assertThrows(IllegalArgumentException::class.java) { AudioSequencePlan.read(listOf(clip("same"),clip("same")),6000) }
        assertThrows(IllegalArgumentException::class.java) { AudioGainEnvelope(0,1000,900,900).validate(8000) }
    }
    @Test fun independentClipsOfTheSameFileKeepTheirOwnGainAndSourceRanges() {
        val rows=AudioSequencePlan.pack(AudioSequencePlan.read(listOf(clip("a"),
            clip("b",2000)+mapOf("sourceInMs" to 500,"sourceOutMs" to 2500,"volume" to .8)),6000))
        assertEquals(1,rows.size)
        assertEquals(500L,rows[0][1].sourceInMs)
        assertEquals(.8f,rows[0][1].volume,.0001f)
        assertEquals(.4f,rows[0][0].volume,.0001f)
    }
}
