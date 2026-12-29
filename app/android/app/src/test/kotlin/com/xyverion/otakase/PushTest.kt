package com.xyverion.otakase

import org.junit.Assert.*
import org.junit.Test

class PushTest {
    @Test fun theAddressKeepsItsColons() {
        assertEquals("dEf_1:APA91b-x:y", Push.addressIn("0:news:dEf_1:APA91b-x:y"))
    }

    @Test fun theDoorHasAnAddressOfItsOwn() {
        assertEquals("dEf_1:APA91b", Push.addressIn("0:door:dEf_1:APA91b", Door.name))
        assertNull(Push.addressIn("0:door:dEf_1:APA91b"))
    }

    @Test fun otherAnswersHaveNoAddress() {
        assertNull(Push.addressIn("0:other:dEf_1:APA91b"))
        assertNull(Push.addressIn("0:news:"))
        assertNull(Push.addressIn("dEf_1"))
        assertNull(Push.addressIn(""))
    }
}
