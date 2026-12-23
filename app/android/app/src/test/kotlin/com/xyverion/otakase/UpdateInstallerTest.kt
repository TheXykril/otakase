package com.xyverion.otakase

import android.content.pm.PackageInstaller
import org.junit.Assert.assertEquals
import org.junit.Test

class UpdateInstallerTest {
    @Test
    fun showsAndroidsScreenWhenItWantsToAsk() {
        assertEquals(InstallStep.ASK, installStep(PackageInstaller.STATUS_PENDING_USER_ACTION, false))
    }

    @Test
    fun aRefusalWithoutAQuestionTriesTheSystemInstaller() {
        for (status in listOf(
            PackageInstaller.STATUS_FAILURE,
            PackageInstaller.STATUS_FAILURE_BLOCKED,
            PackageInstaller.STATUS_FAILURE_INVALID,
        )) {
            assertEquals(InstallStep.SYSTEM_INSTALLER, installStep(status, false))
        }
    }

    @Test
    fun neverAsksTwice() {
        assertEquals(InstallStep.STOPPED, installStep(PackageInstaller.STATUS_FAILURE_ABORTED, true))
        assertEquals(InstallStep.STOPPED, installStep(PackageInstaller.STATUS_FAILURE, true))
    }

    @Test
    fun reportsAFullDevice() {
        assertEquals(InstallStep.NO_SPACE, installStep(PackageInstaller.STATUS_FAILURE_STORAGE, false))
    }
}
