package com.dunehd.remote

import com.dunehd.remote.core.LogReader
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

class LogReaderTest {
    @Test
    fun readsOldAndCurrentInOrder() {
        val dir = Files.createTempDirectory("log-reader").toFile()
        try {
            val old = File(dir, "dune-remote.old.log").apply { writeText("old-line\n") }
            val current = File(dir, "dune-remote.log").apply { writeText("new-line\n") }
            val text = LogReader.readTail(maxBytes = 1024, files = listOf(old, current))
            assertEquals("old-line\nnew-line\n", text)
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun keepsTailWithinBudget() {
        val dir = Files.createTempDirectory("log-reader-tail").toFile()
        try {
            val current = File(dir, "dune-remote.log").apply { writeText("0123456789") }
            val text = LogReader.readTail(maxBytes = 4, files = listOf(current))
            assertEquals("6789", text)
            assertFalse(text.contains("0123"))
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun handlesEmptyAndMissingFiles() {
        val dir = Files.createTempDirectory("log-reader-empty").toFile()
        try {
            val missing = File(dir, "missing.log")
            val empty = File(dir, "empty.log").apply { writeText("") }
            assertTrue(LogReader.readTail(maxBytes = 128, files = listOf(missing, empty)).isEmpty())
            assertTrue(LogReader.readTail(maxBytes = 0, files = listOf(empty)).isEmpty())
        } finally {
            dir.deleteRecursively()
        }
    }
}
