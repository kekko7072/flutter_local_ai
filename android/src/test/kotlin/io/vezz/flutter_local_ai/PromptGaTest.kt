package io.vezz.flutter_local_ai

import android.graphics.Bitmap
import android.graphics.Color
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** Exercises the actual ML Kit request builder without an AICore device. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [26])
class PromptGaTest {
  private fun state() = LocalAiSessionService.SessionState(
    temperature = 0.4f,
    topK = 12,
    topP = 0.8f,
    maxOutputTokens = 128,
    systemInstruction = null,
    executionPolicy = LocalAiExecutionPolicy.ON_DEVICE_ONLY,
    androidCloudModelName = null,
  )

  @Test
  fun samplingOverridesDoNotChangeSessionDefaults() = runBlocking {
    val service = LocalAiSessionService(RuntimeEnvironment.getApplication())
    try {
      val state = state().apply { transcript.append("Hello") }
      val request = service.buildRequest(state, GenerationOverrides(topP = 0.6, topK = 7))
      assertEquals(0.6f, request.topP, 0.0001f)
      assertEquals(7, request.topK)
      assertEquals(128, request.maxOutputTokens)
      val next = service.buildRequest(state, null)
      assertEquals(0.8f, next.topP, 0.0001f)
      assertEquals(12, next.topK)
    } finally {
      service.cleanup()
    }
  }

  @Test
  fun failedTurnRetainsImageAndCommittedTurnDoesNotRecycleSdkBitmap() = runBlocking {
    val service = LocalAiSessionService(RuntimeEnvironment.getApplication())
    try {
      val bitmap = Bitmap.createBitmap(2, 2, Bitmap.Config.ARGB_8888)
      bitmap.eraseColor(Color.RED)
      val state = state().apply {
        transcript.append("Describe this")
        images.add(bitmap)
      }
      // Borrowed references must remain valid while a completed/cancelled
      // request unwinds. ImagePart itself is tested on ART: the vendor AAR's
      // URI constructor has stack-map bytecode rejected by desktop JVMs.
      val borrowedImages = state.images.toList()
      service.rewindTurn(state)
      assertSame(bitmap, state.images.single())
      assertFalse(bitmap.isRecycled)
      state.transcript.append("Try again")
      service.commitTurn(state, "A red square")
      assertTrue(state.images.isEmpty())
      assertFalse(bitmap.isRecycled)
      assertEquals(Color.RED, bitmap.getPixel(0, 0))
      assertSame(bitmap, borrowedImages.single())
      assertEquals(Color.RED, borrowedImages.single().getPixel(0, 0))
    } finally {
      service.cleanup()
    }
  }
  @Test
  fun snapshotRoundTripAndCompactionPreserveConfiguration() {
    val service = LocalAiSessionService(RuntimeEnvironment.getApplication())
    try {
      val source = state().apply { transcript.append("My city is Rome") }
      service.commitTurn(source, "Noted")
      val snapshot = service.exportState(source)
      val restored = state()
      service.restoreState(restored, snapshot)
      assertEquals(source.transcript.toString(), restored.transcript.toString())
      assertEquals(restored.transcript.length, restored.turnStart)
      val config = service.snapshotConfiguration(restored)
      service.compactState(restored, "The user lives in Rome.")
      assertFalse(restored.transcript.contains("Noted"))
      assertTrue(restored.transcript.contains("The user lives in Rome."))
      assertEquals(config, service.snapshotConfiguration(restored))
      val compacted = state()
      service.restoreState(compacted, service.exportState(restored))
      assertEquals(restored.transcript.toString(), compacted.transcript.toString())
    } finally { service.cleanup() }
  }

  @Test
  fun invalidOrMismatchedSnapshotsDoNotMutateTheTarget() {
    val service = LocalAiSessionService(RuntimeEnvironment.getApplication())
    try {
      val target = state()
      val snapshot = service.exportState(state())
      for (invalid in listOf("not json", snapshot.replace("android-mlkit", "apple-foundation-models"),
          snapshot.replace("ON_DEVICE_ONLY", "CLOUD_ONLY"),
          org.json.JSONObject(snapshot).put("configuration", "other").toString(),
          org.json.JSONObject(snapshot).put("version", 2).toString())) {
        val error = assertThrows(FlutterError::class.java) { service.restoreState(target, invalid) }
        assertEquals("INVALID_SESSION_SNAPSHOT", error.code)
        assertEquals("", target.transcript.toString())
      }
      service.compactState(target, "Retain this")
      val before = target.transcript.toString()
      val error = assertThrows(FlutterError::class.java) { service.restoreState(target, snapshot) }
      assertEquals("SESSION_NOT_EMPTY", error.code)
      assertEquals(before, target.transcript.toString())
    } finally { service.cleanup() }
  }

  @Test
  fun maintenanceRejectsPendingInputAndBusySessions() {
    val service = LocalAiSessionService(RuntimeEnvironment.getApplication())
    try {
      val target = state().apply { transcript.append("Pending") }
      assertEquals("SESSION_HAS_PENDING_INPUT", assertThrows(FlutterError::class.java) {
        service.exportState(target)
      }.code)
      assertEquals("SESSION_HAS_PENDING_INPUT", assertThrows(FlutterError::class.java) {
        service.compactState(target, "Summary")
      }.code)
      assertEquals("Pending", target.transcript.toString())
      target.transcript.clear()
      target.job = kotlinx.coroutines.Job()
      assertEquals("SESSION_BUSY", assertThrows(FlutterError::class.java) {
        service.exportState(target)
      }.code)
      target.job!!.cancel()
      target.images.add(Bitmap.createBitmap(1, 1, Bitmap.Config.ARGB_8888))
      assertEquals("SESSION_HAS_PENDING_INPUT", assertThrows(FlutterError::class.java) {
        service.exportState(target)
      }.code)
      target.images.clear()
      assertEquals("INVALID_SUMMARY", assertThrows(FlutterError::class.java) {
        service.compactState(target, "  ")
      }.code)
    } finally { service.cleanup() }
  }

}
