// Vendored verbatim from ggml-org/llama.cpp examples/llama.android/lib (commit cc83d7b4824f73cfdda4dfbb47ee39804f71b328)
// See android/third_party/README.md for provenance/update instructions.

package com.arm.aichat

import android.content.Context
import com.arm.aichat.internal.InferenceEngineImpl

/**
 * Main entry point for Arm's AI Chat library.
 */
object AiChat {
    /**
     * Get the inference engine single instance.
     */
    fun getInferenceEngine(context: Context) = InferenceEngineImpl.getInstance(context)
}
