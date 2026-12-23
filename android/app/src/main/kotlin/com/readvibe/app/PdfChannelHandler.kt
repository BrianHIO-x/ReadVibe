package com.readvibe.app

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.tom_roush.pdfbox.pdmodel.encryption.InvalidPasswordException
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import java.util.concurrent.PriorityBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

/** Channel adaptation only: document work never executes in a UI callback. */
internal class PdfChannelHandler(context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "com.readvibe.app/pdf_renderer")
    private val engine = PdfDocumentEngine(context)
    private val renderSequence = AtomicLong(0L)
    // Priority single-thread render executor: interactive page/zoom renders
    // jump ahead of older queued prefetch tasks, and newer requests win LIFO
    // within the same priority tier so rapid scrubbing lands instantly.
    private val renderExecutor: ThreadPoolExecutor = ThreadPoolExecutor(
        1,
        1,
        0L,
        TimeUnit.MILLISECONDS,
        PriorityBlockingQueue<Runnable>(),
    )
    private val analysisExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val replies = Executor { mainHandler.post(it) }
    @Volatile private var disposed = false
    private val analysisTasks = BackgroundTaskRunner(analysisExecutor, replies) { !disposed }

    private class PrioritizedTask(
        private val priority: Int,
        private val seq: Long,
        private val body: Runnable,
    ) : Runnable, Comparable<PrioritizedTask> {
        override fun run() = body.run()
        override fun compareTo(other: PrioritizedTask): Int {
            val prio = priority.compareTo(other.priority)
            if (prio != 0) return prio
            // Higher sequence (newer request) runs first for interactive renders.
            return other.seq.compareTo(seq)
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "cancelSearch") {
                engine.cancelSearch()
                result.success(null)
                return@setMethodCallHandler
            }
            if (call.method == "cancelPendingRenders") {
                engine.bumpRenderGeneration()
                result.success(null)
                return@setMethodCallHandler
            }
            val operation = PdfOperation.fromMethod(call.method)
            val filePath = call.argument<String>("filePath")
            if (operation == null) {
                result.notImplemented()
            } else if (disposed) {
                result.error("PDF_CLOSED", "PDF 服务已关闭", null)
            } else if (filePath.isNullOrBlank()) {
                result.error("PDF_PATH_INVALID", "PDF 文件路径无效", null)
            } else {
                val searchGen = if (operation == PdfOperation.SEARCH) {
                    engine.beginSearch()
                } else {
                    engine.currentSearchGeneration()
                }
                val isPrefetch = call.argument<Boolean>("prefetch") == true
                val renderGen = engine.currentRenderGeneration()
                val request = PdfRequest(
                    operation = operation,
                    filePath = filePath,
                    pageIndex = call.argument<Int>("pageIndex") ?: -1,
                    widthPx = call.argument<Int>("widthPx") ?: 1440,
                    maxHeightPx = call.argument<Int>("maxHeightPx") ?: 8192,
                    cropLeft = (call.argument<Number>("cropLeft")?.toFloat() ?: 0f).coerceIn(0f, 1f),
                    cropTop = (call.argument<Number>("cropTop")?.toFloat() ?: 0f).coerceIn(0f, 1f),
                    cropWidth = (call.argument<Number>("cropWidth")?.toFloat() ?: 1f).coerceIn(0.01f, 1f),
                    cropHeight = (call.argument<Number>("cropHeight")?.toFloat() ?: 1f).coerceIn(0.01f, 1f),
                    query = call.argument<String>("query").orEmpty(),
                    password = call.argument<String>("password").orEmpty(),
                    noteId = call.argument<String>("noteId").orEmpty(),
                    contents = call.argument<String>("contents").orEmpty(),
                    searchGeneration = searchGen,
                    renderGeneration = renderGen,
                )
                if (operation.analysis) {
                    analysisTasks.submit(
                        work = { engine.execute(request) },
                        onSuccess = result::success,
                        onError = { error -> deliverError(result, error) },
                    )
                } else {
                    val priority = when {
                        operation == PdfOperation.CLOSE_DOCUMENT ||
                            operation == PdfOperation.CLEAR_CACHE -> 0
                        operation == PdfOperation.PAGE_COUNT -> 1
                        isPrefetch -> 3
                        operation == PdfOperation.RENDER_REGION ||
                            operation == PdfOperation.DETECT_CONTENT_BOUNDS -> 1
                        else -> 2
                    }
                    val task = PrioritizedTask(
                        priority = priority,
                        seq = renderSequence.incrementAndGet(),
                        body = Runnable {
                            if (disposed) return@Runnable
                            if (isPrefetch && engine.currentRenderGeneration() != renderGen) {
                                replies.execute {
                                    if (!disposed) result.error("PDF_CANCELLED", "渲染已取消", null)
                                }
                                return@Runnable
                            }
                            try {
                                val value = engine.execute(request)
                                replies.execute {
                                    if (!disposed) result.success(value)
                                }
                            } catch (error: Throwable) {
                                replies.execute {
                                    if (!disposed) deliverError(result, error)
                                }
                            }
                        },
                    )
                    try {
                        renderExecutor.execute(task)
                    } catch (_: Throwable) {
                        result.error("PDF_CLOSED", "PDF 服务已关闭", null)
                    }
                }
            }
        }
    }

    private fun deliverError(result: MethodChannel.Result, error: Throwable) {
        result.error(
            if (error is InvalidPasswordException || error is SecurityException) {
                "PDF_PASSWORD_REQUIRED"
            } else {
                "PDF_RENDER_FAILED"
            },
            error.message ?: "PDF 已损坏、加密或不受支持",
            null,
        )
    }

    fun dispose() {
        if (disposed) return
        disposed = true
        engine.cancelSearch()
        engine.bumpRenderGeneration()
        channel.setMethodCallHandler(null)
        // Release on the owning worker after its active operation completes.
        // Queued tasks see disposed and skip work; the UI never waits for OCR.
        runCatching {
            renderExecutor.execute(
                PrioritizedTask(0, renderSequence.incrementAndGet()) {
                    engine.closeRenderResources()
                },
            )
        }
        runCatching { analysisExecutor.execute { engine.closeAnalysisResources() } }
        renderExecutor.shutdown()
        analysisExecutor.shutdown()
    }
}
