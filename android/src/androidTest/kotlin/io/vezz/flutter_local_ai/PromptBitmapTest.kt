package io.vezz.flutter_local_ai

import android.graphics.Bitmap
import android.graphics.Color
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.google.mlkit.genai.prompt.ImagePart
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

/** Run on ART: ML Kit's optimized ImagePart bytecode is not desktop-JVM safe. */
@RunWith(AndroidJUnit4::class)
class PromptBitmapTest {
  @Test
  fun completedTurnLeavesRequestBitmapReadable() = runBlocking {
    val service = LocalAiSessionService(
      InstrumentationRegistry.getInstrumentation().targetContext
    )
    try {
      val bitmap = Bitmap.createBitmap(2, 2, Bitmap.Config.ARGB_8888)
      bitmap.eraseColor(Color.RED)
      val state = LocalAiSessionService.SessionState(
        temperature = 0.4f, topK = 12, topP = null, maxOutputTokens = 128,
        systemInstruction = null,
        executionPolicy = LocalAiExecutionPolicy.ON_DEVICE_ONLY,
        androidCloudModelName = null,
      ).apply {
        transcript.append("Describe this")
        images.add(bitmap)
      }
      val request = service.buildRequest(state, null)
      service.commitTurn(state, "A red square")
      assertTrue(state.images.isEmpty())
      val borrowed = (request.contents.single().parts.first() as ImagePart).bitmap
      assertSame(bitmap, borrowed)
      assertFalse(borrowed.isRecycled)
      assertEquals(Color.RED, borrowed.getPixel(0, 0))
    } finally {
      service.cleanup()
    }
  }
}
