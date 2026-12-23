package com.readvibe.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.cos.COSBase
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.common.PDRectangle
import com.tom_roush.pdfbox.pdmodel.encryption.InvalidPasswordException
import com.tom_roush.pdfbox.pdmodel.interactive.annotation.PDAnnotationText
import com.tom_roush.pdfbox.pdmodel.interactive.documentnavigation.outline.PDOutlineItem
import com.tom_roush.pdfbox.text.PDFTextStripper
import java.io.Closeable
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest
import java.text.Normalizer
import java.util.LinkedHashMap
import java.util.Locale
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.locks.ReentrantReadWriteLock
import kotlin.concurrent.read
import kotlin.concurrent.write
import kotlin.math.sqrt

/** Owns document sessions and caches, with no Activity or Flutter channel dependency. */
internal class PdfDocumentEngine(context: Context) {
    private val cacheDir = context.applicationContext.cacheDir
    private val documents = ReentrantReadWriteLock(true)
    private val pdfTextLock = Any()
    private val cacheKeyLock = Any()
    private val cacheKeyMemo = object : LinkedHashMap<String, CacheKeyRecord>(32, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, CacheKeyRecord>?): Boolean =
            size > 32
    }
    private val boundsCacheLock = Any()
    private val contentBoundsCache = object : LinkedHashMap<String, ContentBounds>(128, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, ContentBounds>?): Boolean =
            size > 512
    }
    private val searchGeneration = AtomicLong(0L)
    private val renderGeneration = AtomicLong(0L)
    private val pageCacheWrites = AtomicInteger(0)
    private val ocrCacheWrites = AtomicInteger(0)
    private val regionSeq = AtomicInteger(0)
    private var pdfSession: PdfSession? = null
    private var ocrPdfSession: PdfSession? = null
    private var pdfTextSession: PdfTextSession? = null
    private val recognizer = lazy {
        TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build())
    }
    private val pdfOcrRecognizer get() = recognizer.value

    private data class CacheKeyRecord(
        val length: Long,
        val lastModified: Long,
        val key: String,
    )

    private data class ContentBounds(
        val left: Float,
        val top: Float,
        val right: Float,
        val bottom: Float,
    ) {
        fun toMap(): Map<String, Double> = mapOf(
            "left" to left.toDouble(),
            "top" to top.toDouble(),
            "right" to right.toDouble(),
            "bottom" to bottom.toDouble(),
        )

        companion object {
            val FULL = ContentBounds(0f, 0f, 1f, 1f)
        }
    }

    init {
        PDFBoxResourceLoader.init(context.applicationContext)
    }

    fun beginSearch(): Long = searchGeneration.incrementAndGet()
    fun cancelSearch() {
        searchGeneration.incrementAndGet()
    }
    fun currentSearchGeneration(): Long = searchGeneration.get()
    fun bumpRenderGeneration(): Long = renderGeneration.incrementAndGet()
    fun currentRenderGeneration(): Long = renderGeneration.get()

    fun execute(request: PdfRequest): Any? = when {
        // OCR runs MLKit inference outside documents.read so a 30s OCR never
        // starves mutating ops or page rendering behind the fair RWLock.
        request.operation == PdfOperation.OCR -> recognizePdfPageText(request.filePath, request.pageIndex)
        request.operation.mutatesDocument -> documents.write { perform(request) }
        else -> documents.read { perform(request) }
    }

    private fun perform(request: PdfRequest): Any? = with(request) {
        when (operation) {
            PdfOperation.PAGE_COUNT -> getPdfPageCount(filePath)
            PdfOperation.RENDER -> renderPdfPage(filePath, pageIndex, widthPx, maxHeightPx)
            PdfOperation.RENDER_REGION -> renderPdfPageRegion(
                filePath = filePath,
                pageIndex = pageIndex,
                widthPx = widthPx,
                heightPx = maxHeightPx,
                cropLeft = cropLeft,
                cropTop = cropTop,
                cropWidth = cropWidth,
                cropHeight = cropHeight,
            )
            PdfOperation.DETECT_CONTENT_BOUNDS -> detectPdfPageContentBounds(filePath, pageIndex)
            PdfOperation.CLEAR_CACHE -> {
                clearPdfCache(filePath)
                closePdfTextSession(filePath)
                null
            }
            PdfOperation.CLOSE_DOCUMENT -> {
                closeDocumentSessions(filePath)
                null
            }
            PdfOperation.SEARCH -> searchPdfText(filePath, query, searchGeneration)
            PdfOperation.OUTLINE -> getPdfOutline(filePath)
            PdfOperation.ANNOTATIONS -> getPdfTextAnnotations(filePath)
            PdfOperation.PASSWORD_CHECK -> isPdfPasswordProtected(filePath)
            PdfOperation.UNLOCK -> unlockPdf(filePath, password)
            PdfOperation.NOTE -> {
                syncPdfTextNote(filePath, pageIndex, noteId, contents)
                null
            }
            PdfOperation.OCR -> recognizePdfPageText(filePath, pageIndex)
            PdfOperation.PAGE_TEXT -> extractPdfPageText(filePath, pageIndex)
        }
    }

    private fun closeDocumentSessions(filePath: String) {
        val requested = runCatching { File(filePath).canonicalPath }
            .getOrDefault(File(filePath).absolutePath)
        if (pdfSession?.sourcePath == requested) {
            closePdfSession()
        }
        synchronized(pdfTextLock) {
            if (ocrPdfSession?.sourcePath == requested) {
                closeOcrPdfSession()
            }
        }
        closePdfTextSession(filePath)
    }

    fun closeRenderResources() = documents.write { closePdfSession() }

    fun closeAnalysisResources() = documents.write {
        closePdfTextSession()
        closeOcrPdfSession()
        if (recognizer.isInitialized()) runCatching { recognizer.value.close() }
        Unit
    }

    private class PdfSession(
        val sourcePath: String,
        val cacheKey: String,
        val descriptor: ParcelFileDescriptor,
        val renderer: PdfRenderer,
    ) : Closeable {
        override fun close() {
            renderer.close()
            descriptor.close()
        }
    }

    private class PdfTextSession(
        val sourcePath: String,
        val cacheKey: String,
        val document: PDDocument,
    ) : Closeable {
        private val pageTexts = LinkedHashMap<Int, String>(16, 0.75f, true)
        private var cachedCharacters = 0

        fun pageText(pageIndex: Int): String {
            pageTexts[pageIndex]?.let { return it }
            val stripper = PDFTextStripper().apply {
                startPage = pageIndex + 1
                endPage = pageIndex + 1
                sortByPosition = true
            }
            val text = stripper.getText(document).orEmpty()
            if (text.length <= 1 * 1024 * 1024) {
                while (cachedCharacters + text.length > 4 * 1024 * 1024 && pageTexts.isNotEmpty()) {
                    val oldest = pageTexts.entries.iterator().next()
                    cachedCharacters -= oldest.value.length
                    pageTexts.remove(oldest.key)
                }
                pageTexts[pageIndex] = text
                cachedCharacters += text.length
            }
            return text
        }

        override fun close() {
            pageTexts.clear()
            cachedCharacters = 0
            document.close()
        }
    }

    private fun pdfMemorySetting(): MemoryUsageSetting {
        val tempDir = File(cacheDir, "readvibe_pdf_temp")
        if (!tempDir.exists()) tempDir.mkdirs()
        return MemoryUsageSetting.setupMixed(32L * 1024L * 1024L).setTempDir(tempDir)
    }

    private fun computeRenderSize(
        pageWidth: Int,
        pageHeight: Int,
        requestedWidth: Int,
        maxHeight: Int,
        maxPixels: Long = 12_000_000L,
    ): Pair<Int, Int> {
        require(pageWidth > 0 && pageHeight > 0) { "PDF 页面尺寸无效" }
        var scale = requestedWidth.toDouble() / pageWidth.toDouble()
        val scaledHeight = pageHeight * scale
        if (scaledHeight > maxHeight) {
            scale *= maxHeight.toDouble() / scaledHeight
        }
        val projectedWidth = (pageWidth * scale).coerceAtLeast(1.0)
        val projectedHeight = (pageHeight * scale).coerceAtLeast(1.0)
        val projectedPixels = projectedWidth * projectedHeight
        if (projectedPixels > maxPixels) {
            scale *= sqrt(maxPixels.toDouble() / projectedPixels)
        }
        val targetW = (pageWidth * scale).toInt().coerceIn(1, requestedWidth.coerceAtLeast(1))
        val targetH = (pageHeight * scale).toInt().coerceIn(1, maxHeight)
        return targetW to targetH
    }

    private fun atomicReplace(temporary: File, target: File) {
        try {
            Files.move(
                temporary.toPath(),
                target.toPath(),
                StandardCopyOption.REPLACE_EXISTING,
                StandardCopyOption.ATOMIC_MOVE,
            )
        } catch (_: Throwable) {
            Files.move(
                temporary.toPath(),
                target.toPath(),
                StandardCopyOption.REPLACE_EXISTING,
            )
        }
    }

    private fun prunePdfPageCache(cacheRoot: File, keepFile: File, maxBytes: Long = 128L * 1024L * 1024L) {
        runCatching {
            val allFiles = cacheRoot.walkTopDown().filter { it.isFile }.toList()
            var total = allFiles.sumOf { it.length() }
            if (total <= maxBytes) return
            val targetFloor = (maxBytes * 3) / 4
            for (file in allFiles.sortedBy { it.lastModified() }) {
                if (file.absolutePath == keepFile.absolutePath) continue
                val size = file.length()
                if (file.delete()) {
                    total -= size
                    if (total <= targetFloor) break
                }
            }
        }
    }

    private fun getPdfPageCount(filePath: String): Int {
        val source = File(filePath)
        require(source.isFile && source.length() > 0) { "PDF 文件为空或无法读取" }
        val session = getPdfSession(source)
        require(session.renderer.pageCount > 0) { "PDF 不包含可显示页面" }
        return session.renderer.pageCount
    }

    private fun renderPdfPage(
        filePath: String,
        pageIndex: Int,
        requestedWidth: Int,
        requestedMaxHeight: Int = 8192,
    ): String {
        val source = File(filePath)
        require(source.isFile && source.length() > 0) { "PDF 文件为空或无法读取" }
        val widthPx = requestedWidth.coerceIn(480, 4096)
        val maxHeightPx = requestedMaxHeight.coerceIn(480, 8192)
        val cacheRoot = File(cacheDir, "readvibe_pdf_pages")
        if (!cacheRoot.exists()) cacheRoot.mkdirs()
        val session = getPdfSession(source)
        val cacheKey = session.cacheKey
        val cacheDirectory = File(cacheRoot, cacheKey)
        if (!cacheDirectory.exists()) cacheDirectory.mkdirs()
        val target = File(cacheDirectory, "${pageIndex}_${widthPx}_$maxHeightPx.png")
        if (target.isFile && target.length() > 0) {
            runCatching { target.setLastModified(System.currentTimeMillis()) }
            return target.absolutePath
        }

        val renderer = session.renderer
        require(pageIndex in 0 until renderer.pageCount) { "PDF 页码超出范围" }
        val temporary = File(cacheDirectory, "${pageIndex}_${widthPx}_$maxHeightPx.tmp")
        renderer.openPage(pageIndex).use { page ->
            val (bmpW, bmpH) = computeRenderSize(page.width, page.height, widthPx, maxHeightPx)
            val bitmap = Bitmap.createBitmap(bmpW, bmpH, Bitmap.Config.ARGB_8888)
            try {
                bitmap.eraseColor(Color.WHITE)
                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                if (temporary.exists()) temporary.delete()
                FileOutputStream(temporary).use { output ->
                    check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)) {
                        "PDF 页面图像写入失败"
                    }
                    output.flush()
                }
                atomicReplace(temporary, target)
            } finally {
                bitmap.recycle()
                if (temporary.exists()) temporary.delete()
            }
        }
        if (pageCacheWrites.incrementAndGet() % 8 == 0) {
            prunePdfPageCache(cacheRoot, target)
        }
        return target.absolutePath
    }

    /**
     * Renders a normalized sub-region `[cropLeft, cropTop, cropWidth, cropHeight]`
     * of a single PDF page directly at screen resolution for crisp high-DPI zoom
     * without allocating multi-hundred-MB full-page bitmaps.
     */
    private fun renderPdfPageRegion(
        filePath: String,
        pageIndex: Int,
        widthPx: Int,
        heightPx: Int,
        cropLeft: Float,
        cropTop: Float,
        cropWidth: Float,
        cropHeight: Float,
    ): String {
        val source = File(filePath)
        require(source.isFile && source.length() > 0) { "PDF 文件为空或无法读取" }
        val session = getPdfSession(source)
        val renderer = session.renderer
        require(pageIndex in 0 until renderer.pageCount) { "PDF 页码超出范围" }

        val cl = cropLeft.coerceIn(0f, 0.99f)
        val ct = cropTop.coerceIn(0f, 0.99f)
        val cw = cropWidth.coerceIn(0.01f, 1f - cl)
        val ch = cropHeight.coerceIn(0.01f, 1f - ct)

        val maxW = widthPx.coerceIn(320, 2400)
        val maxH = heightPx.coerceIn(320, 4096)

        val cacheRoot = File(cacheDir, "readvibe_pdf_pages")
        if (!cacheRoot.exists()) cacheRoot.mkdirs()
        val cacheDirectory = File(cacheRoot, session.cacheKey)
        if (!cacheDirectory.exists()) cacheDirectory.mkdirs()

        val qL = (cl * 1000f).toInt()
        val qT = (ct * 1000f).toInt()
        val qW = (cw * 1000f).toInt()
        val qH = (ch * 1000f).toInt()
        val baseName = "reg_${pageIndex}_${maxW}_${maxH}_${qL}_${qT}_${qW}_${qH}"
        val target = File(cacheDirectory, "$baseName.png")
        if (target.isFile && target.length() > 0) {
            runCatching { target.setLastModified(System.currentTimeMillis()) }
            return target.absolutePath
        }

        val seq = regionSeq.incrementAndGet()
        val temporary = File(cacheDirectory, "${baseName}_$seq.tmp")

        renderer.openPage(pageIndex).use { page ->
            val srcW = (page.width * cw).coerceAtLeast(1f)
            val srcH = (page.height * ch).coerceAtLeast(1f)
            var scale = minOf(maxW.toFloat() / srcW, maxH.toFloat() / srcH)
            val projectedPixels = (srcW * scale).toDouble() * (srcH * scale).toDouble()
            val maxRegionPixels = 8_000_000.0
            if (projectedPixels > maxRegionPixels) {
                scale *= sqrt(maxRegionPixels / projectedPixels).toFloat()
            }
            val bmpW = (srcW * scale).toInt().coerceIn(64, maxW)
            val bmpH = (srcH * scale).toInt().coerceIn(64, maxH)
            val sx = bmpW.toFloat() / srcW
            val sy = bmpH.toFloat() / srcH
            val matrix = Matrix().apply {
                postScale(sx, sy)
                postTranslate(-cl * page.width * sx, -ct * page.height * sy)
            }
            val bitmap = Bitmap.createBitmap(bmpW, bmpH, Bitmap.Config.ARGB_8888)
            try {
                bitmap.eraseColor(Color.WHITE)
                page.render(bitmap, null, matrix, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                FileOutputStream(temporary).use { output ->
                    check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)) {
                        "PDF 缩放区域图像写入失败"
                    }
                    output.flush()
                }
                atomicReplace(temporary, target)
            } finally {
                bitmap.recycle()
                if (temporary.exists()) temporary.delete()
            }
        }
        // Keep up to 32 recent cropped/zoom region files per document so
        // continuous scroll and auto-crop pages stay cached without disk bloat.
        if (pageCacheWrites.incrementAndGet() % 8 == 0) {
            runCatching {
                val oldRegions = cacheDirectory.listFiles { f ->
                    f.isFile && f.name.startsWith("reg_") && f.name.endsWith(".png")
                }?.sortedByDescending { it.lastModified() }.orEmpty()
                for (i in 32 until oldRegions.size) {
                    if (oldRegions[i].absolutePath != target.absolutePath) {
                        oldRegions[i].delete()
                    }
                }
            }
            prunePdfPageCache(cacheRoot, target)
        }
        return target.absolutePath
    }

    /**
     * Scans a fast low-resolution thumbnail (~360px wide) to locate the page's
     * ink bounding box for Auto-Crop White Margins. Ignores isolated 1-2px
     * speckles, adapts conservatively to lightly tinted scanned paper while
     * preserving dark slides/covers, adds a 2.5% breathing margin, and caches
     * results in a bounded in-memory LRU keyed by `(cacheKey, pageIndex)`.
     */
    private fun detectPdfPageContentBounds(
        filePath: String,
        pageIndex: Int,
    ): Map<String, Double> {
        val source = File(filePath)
        require(source.isFile && source.length() > 0) { "PDF 文件为空或无法读取" }
        val session = getPdfSession(source)
        val renderer = session.renderer
        require(pageIndex in 0 until renderer.pageCount) { "PDF 页码超出范围" }

        val memoKey = "${session.cacheKey}:$pageIndex"
        synchronized(boundsCacheLock) {
            contentBoundsCache[memoKey]?.let { return it.toMap() }
        }

        val bounds = renderer.openPage(pageIndex).use { page ->
            val (bmpW, bmpH) = computeRenderSize(
                pageWidth = page.width,
                pageHeight = page.height,
                requestedWidth = 360,
                maxHeight = 720,
                maxPixels = 260_000L,
            )
            if (bmpW < 12 || bmpH < 12) return@use ContentBounds.FULL
            val bitmap = Bitmap.createBitmap(bmpW, bmpH, Bitmap.Config.ARGB_8888)
            val pixels = IntArray(bmpW * bmpH)
            try {
                bitmap.eraseColor(Color.WHITE)
                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                bitmap.getPixels(pixels, 0, bmpW, 0, 0, bmpW, bmpH)
            } finally {
                bitmap.recycle()
            }
            computeContentBoundsFromPixels(pixels, bmpW, bmpH)
        }

        synchronized(boundsCacheLock) {
            contentBoundsCache[memoKey] = bounds
        }
        return bounds.toMap()
    }

    private fun computeContentBoundsFromPixels(
        pixels: IntArray,
        width: Int,
        height: Int,
    ): ContentBounds {
        // Ignore a 2px outer frame (~0.55% on 360px) so thin scanner-lid edge
        // seams on scanned pages do not defeat margin detection; full-bleed
        // content still reaches pixel 2 and expands back to 0.0 via breathing pad.
        val inset = if (width >= 48 && height >= 48) 2 else 0
        val xStart = inset
        val xEnd = width - inset
        val yStart = inset
        val yEnd = height - inset
        if (xEnd - xStart < 8 || yEnd - yStart < 8) return ContentBounds.FULL

        // Sample the outer border band to estimate paper background luminance.
        val borderHist = IntArray(256)
        var borderSamples = 0
        val band = minOf(3, (xEnd - xStart) / 4, (yEnd - yStart) / 4).coerceAtLeast(1)
        fun samplePixel(x: Int, y: Int) {
            val p = pixels[y * width + x]
            val luma = (77 * ((p ushr 16) and 0xff) +
                150 * ((p ushr 8) and 0xff) +
                29 * (p and 0xff)) shr 8
            borderHist[luma]++
            borderSamples++
        }
        for (dy in 0 until band) {
            val topY = yStart + dy
            val bottomY = yEnd - 1 - dy
            for (x in xStart until xEnd) {
                samplePixel(x, topY)
                if (bottomY > topY) samplePixel(x, bottomY)
            }
        }
        for (dx in 0 until band) {
            val leftX = xStart + dx
            val rightX = xEnd - 1 - dx
            for (y in (yStart + band) until (yEnd - band)) {
                samplePixel(leftX, y)
                if (rightX > leftX) samplePixel(rightX, y)
            }
        }

        var bgLuma = 255
        if (borderSamples > 0) {
            val half = borderSamples / 2
            var acc = 0
            for (v in 0..255) {
                acc += borderHist[v]
                if (acc >= half) {
                    bgLuma = v
                    break
                }
            }
        }
        var nearBg = 0
        val lo = (bgLuma - 14).coerceAtLeast(0)
        val hi = (bgLuma + 14).coerceAtMost(255)
        for (v in lo..hi) nearBg += borderHist[v]
        val uniformBorder = borderSamples > 0 && nearBg.toFloat() / borderSamples.toFloat() >= 0.72f

        // Default < 244 threshold for clean digital PDFs; adapt gently for
        // lightly tinted scanned paper (luma 205..247) while keeping dark
        // slides and full-bleed covers untouched.
        val inkThreshold = when {
            bgLuma >= 248 -> 244
            bgLuma in 205..247 && uniformBorder -> (bgLuma - 18).coerceIn(175, 244)
            else -> 244
        }

        val rowInk = IntArray(height)
        val colInk = IntArray(width)
        for (y in yStart until yEnd) {
            val rowOffset = y * width
            var rCount = 0
            for (x in xStart until xEnd) {
                val p = pixels[rowOffset + x]
                val luma = (77 * ((p ushr 16) and 0xff) +
                    150 * ((p ushr 8) and 0xff) +
                    29 * (p and 0xff)) shr 8
                if (luma < inkThreshold) {
                    rCount++
                    colInk[x]++
                }
            }
            rowInk[y] = rCount
        }

        // Ignore isolated 1-2px noise speckles while preserving real glyphs and thin rules.
        fun hasRealInk(counts: IntArray, idx: Int, start: Int, endExclusive: Int): Boolean {
            val c = counts[idx]
            if (c >= 3) return true
            if (c < 2) return false
            val prev = if (idx > start) counts[idx - 1] else 0
            val next = if (idx + 1 < endExclusive) counts[idx + 1] else 0
            return c + prev + next >= 6
        }

        var minY = yEnd
        var maxY = yStart - 1
        for (y in yStart until yEnd) {
            if (hasRealInk(rowInk, y, yStart, yEnd)) {
                if (y < minY) minY = y
                maxY = y
            }
        }
        var minX = xEnd
        var maxX = xStart - 1
        for (x in xStart until xEnd) {
            if (hasRealInk(colInk, x, xStart, xEnd)) {
                if (x < minX) minX = x
                maxX = x
            }
        }
        if (minX > maxX || minY > maxY) return ContentBounds.FULL

        val pad = 0.025f
        var left = (minX.toFloat() / width.toFloat() - pad).coerceIn(0f, 1f)
        var top = (minY.toFloat() / height.toFloat() - pad).coerceIn(0f, 1f)
        var right = ((maxX + 1).toFloat() / width.toFloat() + pad).coerceIn(0f, 1f)
        var bottom = ((maxY + 1).toFloat() / height.toFloat() + pad).coerceIn(0f, 1f)

        val minSpan = 0.35f
        if (right - left < minSpan) {
            val center = ((left + right) * 0.5f).coerceIn(minSpan * 0.5f, 1f - minSpan * 0.5f)
            left = (center - minSpan * 0.5f).coerceIn(0f, 1f - minSpan)
            right = (left + minSpan).coerceIn(minSpan, 1f)
        }
        if (bottom - top < minSpan) {
            val center = ((top + bottom) * 0.5f).coerceIn(minSpan * 0.5f, 1f - minSpan * 0.5f)
            top = (center - minSpan * 0.5f).coerceIn(0f, 1f - minSpan)
            bottom = (top + minSpan).coerceIn(minSpan, 1f)
        }

        if (!left.isFinite() || !top.isFinite() || !right.isFinite() || !bottom.isFinite() ||
            right <= left || bottom <= top
        ) {
            return ContentBounds.FULL
        }

        val tinyMargin = 0.03f
        if (left < tinyMargin && (1f - right) < tinyMargin &&
            top < tinyMargin && (1f - bottom) < tinyMargin
        ) {
            return ContentBounds.FULL
        }

        return ContentBounds(left = left, top = top, right = right, bottom = bottom)
    }

    private data class NormalizedPdfText(
        val text: String,
        val sourceStarts: IntArray,
        val sourceEnds: IntArray,
    )

    private fun isCjkCodePoint(codePoint: Int): Boolean =
        (codePoint in 0x3400..0x4dbf) ||
            (codePoint in 0x4e00..0x9fff) ||
            (codePoint in 0xf900..0xfaff) ||
            (codePoint in 0x3040..0x30ff) ||
            (codePoint in 0xac00..0xd7af) ||
            (codePoint in 0x20000..0x2ebef)

    private fun normalizePdfText(source: String): NormalizedPdfText {
        val text = StringBuilder(source.length)
        var starts = IntArray(source.length.coerceAtLeast(16))
        var ends = IntArray(source.length.coerceAtLeast(16))
        var outLen = 0
        fun appendMapping(start: Int, end: Int) {
            if (outLen >= starts.size) {
                val nextSize = starts.size * 2
                starts = starts.copyOf(nextSize)
                ends = ends.copyOf(nextSize)
            }
            starts[outLen] = start
            ends[outLen] = end
            outLen++
        }

        var offset = 0
        var whitespaceStart = -1
        var whitespaceEnd = -1
        var lastNonSpaceCodePoint = -1

        while (offset < source.length) {
            val codePoint = source.codePointAt(offset)
            val count = Character.charCount(codePoint)
            val end = offset + count
            val whitespace = Character.isWhitespace(codePoint) ||
                codePoint == 0x00a0 || codePoint == 0x3000 || codePoint == 0xfeff
            if (whitespace) {
                if (whitespaceStart < 0) whitespaceStart = offset
                whitespaceEnd = end
            } else {
                // Fast-path plain ASCII & standard BMP CJK without allocating
                // per-codepoint String + Normalizer objects on 1500-page scans.
                val fastSingleChar =
                    (codePoint in 0x21..0x7e) ||
                        (codePoint in 0x4e00..0x9fff) ||
                        (codePoint in 0x3001..0x303f)
                if (fastSingleChar) {
                    val lowerCp = if (codePoint in 'A'.code..'Z'.code) codePoint + 32 else codePoint
                    val joinCjkAcrossWrap =
                        lastNonSpaceCodePoint >= 0 &&
                            isCjkCodePoint(lastNonSpaceCodePoint) &&
                            isCjkCodePoint(lowerCp)
                    if (whitespaceStart >= 0 && text.isNotEmpty() && !joinCjkAcrossWrap) {
                        text.append(' ')
                        appendMapping(whitespaceStart, whitespaceEnd)
                    }
                    whitespaceStart = -1
                    text.append(lowerCp.toChar())
                    appendMapping(offset, end)
                    lastNonSpaceCodePoint = lowerCp
                } else {
                    val rawToken = String(Character.toChars(codePoint))
                    val nfkc = Normalizer.normalize(rawToken, Normalizer.Form.NFKC).lowercase(Locale.ROOT)
                    if (nfkc.isNotEmpty()) {
                        val firstOutCp = nfkc.codePointAt(0)
                        val joinCjkAcrossWrap =
                            lastNonSpaceCodePoint >= 0 &&
                                isCjkCodePoint(lastNonSpaceCodePoint) &&
                                isCjkCodePoint(firstOutCp)
                        if (whitespaceStart >= 0 && text.isNotEmpty() && !joinCjkAcrossWrap) {
                            text.append(' ')
                            appendMapping(whitespaceStart, whitespaceEnd)
                        }
                        whitespaceStart = -1
                        text.append(nfkc)
                        repeat(nfkc.length) {
                            appendMapping(offset, end)
                        }
                        lastNonSpaceCodePoint = nfkc.codePointBefore(nfkc.length)
                    } else {
                        whitespaceStart = -1
                    }
                }
            }
            offset = end
        }
        return NormalizedPdfText(text.toString(), starts.copyOf(outLen), ends.copyOf(outLen))
    }

    private fun compactSearchSnippet(
        source: String,
        snippetStart: Int,
        snippetEnd: Int,
        matchStart: Int,
        matchEnd: Int,
        leadingEllipsis: Boolean,
        trailingEllipsis: Boolean,
    ): Triple<String, Int, Int> {
        val sb = StringBuilder(snippetEnd - snippetStart + 2)
        if (leadingEllipsis) sb.append('…')
        var mappedStart = -1
        var mappedEnd = -1
        var pendingSpace = false
        for (idx in snippetStart until snippetEnd) {
            if (idx == matchStart && mappedStart < 0) {
                if (pendingSpace && sb.isNotEmpty() && sb.last() != '…') {
                    sb.append(' ')
                    pendingSpace = false
                }
                mappedStart = sb.length
            }
            val ch = source[idx]
            val ws = ch == '\r' || ch == '\n' || ch == '\t' || ch == ' ' || ch == '\u00a0'
            if (ws) {
                pendingSpace = true
            } else {
                if (pendingSpace && sb.isNotEmpty() && sb.last() != '…') {
                    sb.append(' ')
                }
                pendingSpace = false
                sb.append(ch)
            }
            if (idx + 1 == matchEnd && mappedEnd < 0) {
                mappedEnd = sb.length
            }
        }
        if (trailingEllipsis) sb.append('…')
        val finalStart = mappedStart.coerceIn(0, sb.length)
        val finalEnd = (if (mappedEnd >= finalStart) mappedEnd else finalStart).coerceIn(finalStart, sb.length)
        return Triple(sb.toString(), finalStart, finalEnd)
    }

    private fun searchPdfText(
        filePath: String,
        rawQuery: String,
        expectedSearchGen: Long,
    ): List<Map<String, Any>> {
        val query = normalizePdfText(rawQuery).text
        if (query.isEmpty()) return emptyList()
        return synchronized(pdfTextLock) {
            val session = getPdfTextSession(File(filePath))
            val results = mutableListOf<Map<String, Any>>()
            for (pageIndex in 0 until session.document.numberOfPages) {
                if (searchGeneration.get() != expectedSearchGen) return@synchronized emptyList()
                val source = runCatching { session.pageText(pageIndex) }.getOrDefault("")
                if (source.isEmpty()) continue
                val normalized = normalizePdfText(source)
                var match = normalized.text.indexOf(query)
                while (match >= 0 && results.size < 500) {
                    val normalizedEnd = match + query.length - 1
                    if (match >= normalized.sourceStarts.size || normalizedEnd >= normalized.sourceEnds.size) {
                        break
                    }
                    val sourceStart = normalized.sourceStarts[match]
                    val sourceEnd = normalized.sourceEnds[normalizedEnd]
                    var snippetStart = (sourceStart - 36).coerceAtLeast(0)
                    var snippetEnd = (sourceEnd + 56).coerceAtMost(source.length)
                    if (snippetStart > 0 && Character.isLowSurrogate(source[snippetStart])) {
                        snippetStart--
                    }
                    if (snippetEnd < source.length &&
                        snippetEnd > 0 &&
                        Character.isHighSurrogate(source[snippetEnd - 1])
                    ) {
                        snippetEnd++
                    }
                    val leadingEllipsis = snippetStart > 0
                    val trailingEllipsis = snippetEnd < source.length
                    val (snippet, snippetMatchStart, snippetMatchEnd) = compactSearchSnippet(
                        source = source,
                        snippetStart = snippetStart,
                        snippetEnd = snippetEnd,
                        matchStart = sourceStart,
                        matchEnd = sourceEnd,
                        leadingEllipsis = leadingEllipsis,
                        trailingEllipsis = trailingEllipsis,
                    )
                    results.add(
                        mapOf(
                            "pageIndex" to pageIndex,
                            "snippet" to snippet,
                            "matchedText" to source.substring(sourceStart, sourceEnd).replace(Regex("\\s+"), " "),
                            "snippetMatchStart" to snippetMatchStart,
                            "snippetMatchEnd" to snippetMatchEnd,
                        ),
                    )
                    match = normalized.text.indexOf(query, match + query.length)
                }
                if (results.size >= 500) break
            }
            results
        }
    }

    private fun getPdfOutline(filePath: String): List<Map<String, Any>> {
        return synchronized(pdfTextLock) {
            val session = getPdfTextSession(File(filePath))
            val outline = session.document.documentCatalog.documentOutline ?: return@synchronized emptyList()
            val pageMap = HashMap<COSBase, Int>(session.document.numberOfPages)
            for ((index, page) in session.document.pages.withIndex()) {
                pageMap[page.cosObject] = index
            }
            val results = mutableListOf<Map<String, Any>>()
            val visited = HashSet<COSBase>()
            var visitedNodes = 0

            fun appendItems(first: PDOutlineItem?, depth: Int) {
                if (depth > 32) return
                var item = first
                while (item != null && results.size < 5000 && visitedNodes < 20_000) {
                    visitedNodes++
                    val cos = item.cosObject
                    if (!visited.add(cos)) break
                    val page = runCatching { item.findDestinationPage(session.document) }.getOrNull()
                    val pageIndex = page?.cosObject?.let { pageMap[it] } ?: -1
                    val title = item.title?.trim().orEmpty()
                    val hasChildren = item.firstChild != null
                    if (title.isNotEmpty() && (pageIndex >= 0 || hasChildren)) {
                        results.add(
                            mapOf(
                                "title" to title,
                                "pageIndex" to pageIndex,
                                "depth" to depth.coerceIn(0, 12),
                            ),
                        )
                    }
                    appendItems(item.firstChild, depth + 1)
                    item = item.nextSibling
                }
            }
            appendItems(outline.firstChild, 0)
            results
        }
    }

    private fun getPdfTextAnnotations(filePath: String): List<Map<String, Any>> {
        return synchronized(pdfTextLock) {
            val session = getPdfTextSession(File(filePath))
            val results = mutableListOf<Map<String, Any>>()
            for (pageIndex in 0 until session.document.numberOfPages) {
                val annotations = runCatching { session.document.getPage(pageIndex).annotations }
                    .getOrNull() ?: continue
                for (annotation in annotations) {
                    val contents = annotation.contents?.trim().orEmpty()
                    if (contents.isEmpty()) continue
                    results.add(
                        mapOf(
                            "pageIndex" to pageIndex,
                            "annotationId" to annotation.annotationName.orEmpty(),
                            "contents" to contents.take(4000),
                        ),
                    )
                    if (results.size >= 2000) return@synchronized results
                }
            }
            results
        }
    }

    private fun isPdfPasswordProtected(filePath: String): Boolean {
        val source = File(filePath)
        require(source.isFile && source.length() > 0) { "PDF 文件为空或无法读取" }
        return try {
            PDDocument.load(source, pdfMemorySetting()).use { document -> document.isEncrypted }
        } catch (_: InvalidPasswordException) {
            true
        }
    }

    private fun unlockPdf(filePath: String, password: String): Int {
        val source = File(filePath)
        require(source.isFile && source.length() > 0) { "PDF 文件为空或无法读取" }
        clearPdfCache(filePath)
        val temporary = File(source.parentFile, "${source.name}.unlocking")
        if (temporary.exists()) temporary.delete()
        try {
            synchronized(pdfTextLock) {
                closePdfTextSession(filePath)
                PDDocument.load(source, password, pdfMemorySetting()).use { document ->
                    require(document.numberOfPages > 0) { "PDF 不包含可显示页面" }
                    document.setAllSecurityToBeRemoved(true)
                    document.save(temporary)
                }
            }
            require(temporary.isFile && temporary.length() > 0) { "PDF 解锁副本写入失败" }
            atomicReplace(temporary, source)
        } finally {
            if (temporary.exists()) temporary.delete()
        }
        return getPdfPageCount(filePath)
    }

    private fun syncPdfTextNote(
        filePath: String,
        pageIndex: Int,
        noteId: String,
        rawContents: String,
    ) {
        require(noteId.isNotBlank() && noteId.length <= 240) { "PDF 笔记标识无效" }
        val source = File(filePath)
        require(source.isFile && source.length() > 0) { "PDF 文件为空或无法读取" }
        clearPdfCache(filePath)
        val temporary = File(source.parentFile, "${source.name}.annotating")
        if (temporary.exists()) temporary.delete()
        try {
            synchronized(pdfTextLock) {
                closePdfTextSession(filePath)
                PDDocument.load(source, pdfMemorySetting()).use { document ->
                    require(pageIndex in 0 until document.numberOfPages) { "PDF 页码超出范围" }
                    if (document.isEncrypted) {
                        document.setAllSecurityToBeRemoved(true)
                    }
                    val page = document.getPage(pageIndex)
                    val mutableAnnotations = page.annotations.toMutableList()
                    mutableAnnotations.removeAll { annotation ->
                        annotation.annotationName == noteId
                    }
                    val contents = rawContents.trim().take(4000)
                    if (contents.isNotEmpty()) {
                        val pageBox = page.cropBox ?: page.mediaBox
                        val markerSize = 22f
                        val annotation = PDAnnotationText().apply {
                            annotationName = noteId
                            this.contents = contents
                            setOpen(false)
                            rectangle = markerRectForRotation(pageBox, markerSize, page.rotation)
                        }
                        mutableAnnotations.add(annotation)
                    }
                    page.annotations = mutableAnnotations
                    document.save(temporary)
                }
            }
            require(temporary.isFile && temporary.length() > 0) { "PDF 批注写入失败" }
            atomicReplace(temporary, source)
        } finally {
            if (temporary.exists()) temporary.delete()
        }
    }

    private fun markerRectForRotation(
        pageBox: PDRectangle,
        markerSize: Float,
        rotation: Int,
    ): PDRectangle {
        val margin = 12f
        val xMin = pageBox.lowerLeftX
        val yMin = pageBox.lowerLeftY
        val xMax = (pageBox.upperRightX - markerSize).coerceAtLeast(xMin)
        val yMax = (pageBox.upperRightY - markerSize).coerceAtLeast(yMin)
        val (x, y) = when (((rotation % 360) + 360) % 360) {
            90 -> (pageBox.lowerLeftX + margin) to (pageBox.lowerLeftY + margin)
            180 -> (pageBox.upperRightX - markerSize - margin) to (pageBox.lowerLeftY + margin)
            270 -> (pageBox.upperRightX - markerSize - margin) to (pageBox.upperRightY - markerSize - margin)
            else -> (pageBox.lowerLeftX + margin) to (pageBox.upperRightY - markerSize - margin)
        }
        return PDRectangle(
            x.coerceIn(xMin, xMax),
            y.coerceIn(yMin, yMax),
            markerSize,
            markerSize,
        )
    }

    /** Returns the page's own text layer, empty for a scan that carries none. */
    private fun extractPdfPageText(filePath: String, pageIndex: Int): String {
        val source = File(filePath)
        require(source.isFile && source.length() > 0) { "PDF 文件为空或无法读取" }
        return synchronized(pdfTextLock) {
            val session = getPdfTextSession(source)
            require(pageIndex in 0 until session.document.numberOfPages) { "PDF 页码超出范围" }
            session.pageText(pageIndex).trim()
        }
    }

    private fun recognizePdfPageText(filePath: String, pageIndex: Int): String {
        val source = File(filePath)
        require(source.isFile && source.length() > 0) { "PDF 文件为空或无法读取" }
        val ocrRoot = File(cacheDir, "readvibe_pdf_ocr")
        val cacheKey = pdfCacheKey(source)
        val cacheDirectory = File(ocrRoot, cacheKey)
        if (!cacheDirectory.exists()) cacheDirectory.mkdirs()
        val cached = File(cacheDirectory, "$pageIndex.txt")
        val emptyMarker = File(cacheDirectory, "$pageIndex.empty")
        if (cached.isFile && cached.length() > 0 && cached.length() <= 8 * 1024 * 1024) {
            runCatching { cached.setLastModified(System.currentTimeMillis()) }
            return cached.readText(Charsets.UTF_8)
        }
        if (emptyMarker.isFile) {
            return ""
        }

        // Hold documents.read ONLY while rasterizing the page bitmap; release
        // it before the multi-second MLKit OCR inference so page rendering and
        // mutating ops are never starved behind a 30s lock.
        val bitmap = documents.read {
            synchronized(pdfTextLock) {
                val session = getOcrPdfSession(source)
                require(pageIndex in 0 until session.renderer.pageCount) { "PDF 页码超出范围" }
                session.renderer.openPage(pageIndex).use { page ->
                    val (bmpW, bmpH) = computeRenderSize(page.width, page.height, 1800, 4096)
                    val rendered = Bitmap.createBitmap(bmpW, bmpH, Bitmap.Config.ARGB_8888)
                    try {
                        rendered.eraseColor(Color.WHITE)
                        page.render(rendered, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        rendered
                    } catch (error: Throwable) {
                        rendered.recycle()
                        throw error
                    }
                }
            }
        }
        val text = try {
            val image = InputImage.fromBitmap(bitmap, 0)
            Tasks.await(pdfOcrRecognizer.process(image), 30, TimeUnit.SECONDS).text.orEmpty().trim()
        } finally {
            bitmap.recycle()
        }
        if (text.isNotEmpty() && text.length <= 4 * 1024 * 1024) {
            val temporary = File(cacheDirectory, "$pageIndex.tmp")
            try {
                temporary.writeText(text, Charsets.UTF_8)
                atomicReplace(temporary, cached)
            } finally {
                if (temporary.exists()) temporary.delete()
            }
        } else if (text.isEmpty()) {
            runCatching { emptyMarker.writeBytes(ByteArray(0)) }
        }
        if (ocrCacheWrites.incrementAndGet() % 16 == 0) {
            prunePdfPageCache(ocrRoot, cached, maxBytes = 32L * 1024L * 1024L)
        }
        return text
    }

    private fun clearPdfCache(filePath: String) {
        val source = File(filePath)
        val cacheRoot = File(cacheDir, "readvibe_pdf_pages")
        val sourcePath = runCatching { source.canonicalPath }.getOrDefault(source.absolutePath)
        val keys = linkedSetOf<String>()
        val active = pdfSession
        if (active?.sourcePath == sourcePath) {
            keys.add(active.cacheKey)
            closePdfSession()
        }
        synchronized(pdfTextLock) {
            val activeOcr = ocrPdfSession
            if (activeOcr?.sourcePath == sourcePath) {
                keys.add(activeOcr.cacheKey)
                closeOcrPdfSession()
            }
        }
        if (source.isFile && source.length() > 0) keys.add(pdfCacheKey(source))
        for (key in keys) {
            val cacheDirectory = File(cacheRoot, key)
            if (cacheDirectory.isDirectory) cacheDirectory.deleteRecursively()
            val ocrDirectory = File(cacheDir, "readvibe_pdf_ocr/$key")
            if (ocrDirectory.isDirectory) ocrDirectory.deleteRecursively()
        }
        synchronized(boundsCacheLock) {
            for (key in keys) {
                val prefix = "$key:"
                contentBoundsCache.keys.removeAll { it.startsWith(prefix) }
            }
        }
    }

    private fun getPdfSession(source: File): PdfSession {
        val sourcePath = source.canonicalPath
        val cacheKey = pdfCacheKey(source)
        val active = pdfSession
        if (active != null && active.sourcePath == sourcePath && active.cacheKey == cacheKey) {
            return active
        }
        closePdfSession()
        val descriptor = ParcelFileDescriptor.open(source, ParcelFileDescriptor.MODE_READ_ONLY)
        try {
            val renderer = PdfRenderer(descriptor)
            return PdfSession(sourcePath, cacheKey, descriptor, renderer).also {
                pdfSession = it
            }
        } catch (error: Throwable) {
            descriptor.close()
            throw error
        }
    }

    private fun getOcrPdfSession(source: File): PdfSession {
        val sourcePath = source.canonicalPath
        val cacheKey = pdfCacheKey(source)
        val active = ocrPdfSession
        if (active != null && active.sourcePath == sourcePath && active.cacheKey == cacheKey) {
            return active
        }
        closeOcrPdfSession()
        val descriptor = ParcelFileDescriptor.open(source, ParcelFileDescriptor.MODE_READ_ONLY)
        try {
            val renderer = PdfRenderer(descriptor)
            return PdfSession(sourcePath, cacheKey, descriptor, renderer).also {
                ocrPdfSession = it
            }
        } catch (error: Throwable) {
            descriptor.close()
            throw error
        }
    }

    private fun getPdfTextSession(source: File): PdfTextSession {
        require(source.isFile && source.length() > 0) { "PDF 文件为空或无法读取" }
        val sourcePath = source.canonicalPath
        val cacheKey = pdfCacheKey(source)
        val active = pdfTextSession
        if (active != null && active.sourcePath == sourcePath && active.cacheKey == cacheKey) {
            return active
        }
        closePdfTextSession()
        val document = PDDocument.load(source, pdfMemorySetting())
        return PdfTextSession(sourcePath, cacheKey, document).also {
            pdfTextSession = it
        }
    }

    private fun closePdfSession() {
        val active = pdfSession ?: return
        pdfSession = null
        runCatching { active.close() }
    }

    private fun closeOcrPdfSession() {
        val active = ocrPdfSession ?: return
        ocrPdfSession = null
        runCatching { active.close() }
    }

    private fun closePdfTextSession(filePath: String? = null) {
        synchronized(pdfTextLock) {
            val active = pdfTextSession ?: return
            if (filePath != null) {
                val requested = runCatching { File(filePath).canonicalPath }
                    .getOrDefault(File(filePath).absolutePath)
                if (active.sourcePath != requested) return
            }
            pdfTextSession = null
            runCatching { active.close() }
        }
    }

    private fun pdfCacheKey(source: File): String {
        val canonicalPath = source.canonicalPath
        val fileLength = source.length()
        val fileModified = source.lastModified()
        synchronized(cacheKeyLock) {
            val cached = cacheKeyMemo[canonicalPath]
            if (cached != null &&
                cached.length == fileLength &&
                cached.lastModified == fileModified
            ) {
                return cached.key
            }
        }
        val digest = MessageDigest.getInstance("SHA-256")
        digest.update(canonicalPath.toByteArray(Charsets.UTF_8))
        digest.update(":$fileLength:$fileModified:".toByteArray(Charsets.UTF_8))
        RandomAccessFile(source, "r").use { input ->
            val sampleSize = 64 * 1024
            val buffer = ByteArray(sampleSize)
            val firstCount = input.read(buffer)
            if (firstCount > 0) digest.update(buffer, 0, firstCount)
            if (input.length() > sampleSize) {
                input.seek((input.length() - sampleSize).coerceAtLeast(0))
                val lastCount = input.read(buffer)
                if (lastCount > 0) digest.update(buffer, 0, lastCount)
            }
        }
        val key = digest.digest().joinToString("") { byte ->
            "%02x".format(byte.toInt() and 0xff)
        }
        synchronized(cacheKeyLock) {
            cacheKeyMemo[canonicalPath] = CacheKeyRecord(fileLength, fileModified, key)
        }
        return key
    }
}
