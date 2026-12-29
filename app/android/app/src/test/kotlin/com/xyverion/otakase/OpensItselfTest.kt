package com.xyverion.otakase

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OpensItselfTest {
    private val minute = 60 * 1000L

    @Test
    fun onlyAndroid10AndLaterAsk() {
        assertEquals(Allowed.YES, opensItself(28, allowed = false, littleMemory = false))
        assertEquals(Allowed.ASK, opensItself(29, allowed = false, littleMemory = false))
        assertEquals(Allowed.YES, opensItself(36, allowed = true, littleMemory = false))
    }

    @Test
    fun aDeviceWithLittleMemoryIsNotAsked() {
        assertEquals(Allowed.NEVER, opensItself(30, allowed = false, littleMemory = true))
        assertEquals(Allowed.YES, opensItself(28, allowed = false, littleMemory = true))
        assertEquals(Allowed.NEVER, drawsOver(30, allowed = false, littleMemory = true))
        assertEquals(Allowed.ASK, drawsOver(28, allowed = false, littleMemory = false))
    }

    @Test
    fun comesBackOnlyToSomeoneWhoWasThere() {
        assertTrue(opensAgain(wasInFront = true, age = minute, screenOn = true))
        assertFalse(opensAgain(wasInFront = false, age = minute, screenOn = true))
        assertFalse(opensAgain(wasInFront = true, age = minute, screenOn = false))
        assertFalse(opensAgain(wasInFront = true, age = 60 * minute, screenOn = true))
        assertFalse(opensAgain(wasInFront = true, age = -minute, screenOn = true))
    }
}
