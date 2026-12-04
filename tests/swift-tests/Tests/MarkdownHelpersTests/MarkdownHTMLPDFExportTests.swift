import AppKit
import PDFKit
import WebKit
import XCTest
@testable import MarkdownHelpers

@MainActor
final class MarkdownHTMLPDFExportTests: XCTestCase {
    private let longValue = String(repeating: "WideValue", count: 28) + "ValueEnd"
    private let longHeader = String(repeating: "WideHeader", count: 24) + "HeaderEnd"
    private let prose = Array(repeating: "ordinary words of prose", count: 20).joined(separator: " ")
    private let cjkProse = "同一条视频内（不管多长）人、物、画风不漂，站位合理不乱跑，被挡住再出现还是原样。"

    private var tables: String {
        """
        | Measure | Meaning |
        | --- | --- |
        | Static | \(prose) |

        | Category | Value |
        | --- | --- |
        | Stable | \(longValue) |

        | # | First | Second |
        | --- | --- | --- |
        | 1 | \(longValue) | \(longValue) |

        | Mixed \(longHeader) | Description |
        | --- | --- |
        | Ordinary | \(String(repeating: prose + " ", count: 6)) |

        | 二级维度 | 一句话看什么 |
        | --- | --- |
        | 首尾帧与关键帧精度 | \(String(repeating: cjkProse, count: 6)) |

        <table><tr><th colspan="2">\(longHeader)</th></tr>
        <tr><td rowspan="2">Grouped</td><td>\(prose)</td></tr>
        <tr><td><a href="https://example.com"><em>\(longValue.prefix(120))</em>\(longValue.dropFirst(120))</a></td></tr></table>
        """
    }

    func testA4SerifPDFUsesPaperLayoutAndPreservesThePreview() async throws {
        let markdown = """
        # 中英文排版 Typography 2026

        中文正文 English text 12345.

        \(tables)
        """
        let harness = makeHarness(markdown: markdown, width: 500, margins: 40, font: .monospace)
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 0)
        let source = try await documentState(harness.webView)
        let session = try await DocumentExportSession.capture(from: harness.webView)
        defer { session.close() }
        let info = printInfo()
        info.orientation = .landscape
        info.scalingFactor = 0.5
        info.dictionary()[NSPrintInfo.AttributeKey.headerAndFooter] = true
        let view = try await session.preparePDF(style: .a4Serif, using: info)
        XCTAssertEqual(info.paperSize.width, 210 * 72 / 25.4, accuracy: 0.5)
        XCTAssertEqual(info.paperSize.height, 297 * 72 / 25.4, accuracy: 0.5)
        XCTAssertEqual(info.orientation, .portrait)
        XCTAssertEqual(info.scalingFactor, 1)
        XCTAssertEqual(info.dictionary()[NSPrintInfo.AttributeKey.headerAndFooter] as? Bool, false)
        let family = try await view.evaluateJavaScript("getComputedStyle(document.body).fontFamily") as? String
        XCTAssertEqual(family?.replacingOccurrences(of: "\"", with: ""),
                       DocumentExportSession.serifFontFamily.replacingOccurrences(of: "\"", with: ""))
        let pointSize = try await view.evaluateJavaScript("getComputedStyle(document.body).fontSize") as? String
        XCTAssertEqual(pointSize, "16px")
        XCTAssertEqual(view.mediaType, "print")
        let pdf = try await printPDF(view, session: session, info: info, name: "a4-serif")
        XCTAssertGreaterThan(pdf.pageCount, 0)
        for index in 0..<pdf.pageCount {
            let bounds = try XCTUnwrap(pdf.page(at: index)).bounds(for: .mediaBox)
            XCTAssertEqual(bounds.width, 210 * 72 / 25.4, accuracy: 0.5)
            XCTAssertEqual(bounds.height, 297 * 72 / 25.4, accuracy: 0.5)
        }
        assertCompleteText(["English text 12345.", longHeader, longValue, prose], in: pdf)
        assertWholeWords(["Typography", "Measure", "Static", "Category", "Stable"], in: pdf)
        assertTextInsidePages(pdf, paperMargins: true)
        let selection = try XCTUnwrap(pdf.findString("English text 12345.", withOptions: []).first)
        let font = try XCTUnwrap(selection.attributedString?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        XCTAssertEqual(font.pointSize, 12, accuracy: 0.1)
        if NSFont(name: "LiberationSerif", size: 12) != nil {
            XCTAssertTrue(font.fontName.hasPrefix("LiberationSerif"), font.fontName)
        }
        if NSFont(name: "NotoSerifCJKsc-Regular", size: 12) != nil {
            // The text layer can encode 文 as a radical, so locate the body's 中.
            let chineseSelection = try XCTUnwrap(pdf.findString("中", withOptions: []).last)
            let chineseFont = try XCTUnwrap(
                chineseSelection.attributedString?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
            XCTAssertTrue(chineseFont.fontName.hasPrefix("NotoSerifCJKsc"), chineseFont.fontName)
            XCTAssertEqual(chineseFont.pointSize, 12, accuracy: 0.1)
        }
        let after = try await documentState(harness.webView)
        XCTAssertEqual(after, source)
    }

    func testPDFStyleSwitchingRestoresThePreviewLayout() async throws {
        let markdown = """
        ```mermaid
        flowchart LR
            Start --> Finish
        ```

        \(tables)
        """
        _ = NSApplication.shared
        let html = MarkdownHTML.render(markdown: markdown, allowsScroll: true, vendorLoading: .inline,
                                       colorScheme: .light, documentFont: .georgia).html
        let harness = WebViewLayoutHarness(html: html, width: 900, isEditor: false, height: 600)
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 0, selectors: [".mermaid svg": 1])
        _ = try await harness.webView.evaluateJavaScript(
            "document.querySelector('.mermaid').style.transform = 'translate(80px, 20px) scale(2)'")
        let session = try await DocumentExportSession.capture(from: harness.webView)
        defer { session.close() }
        let info = printInfo()
        let view = try await session.preparePDF(style: .preview, using: info)
        let initial = try await documentState(view)
        let family = try await view.evaluateJavaScript("getComputedStyle(document.body).fontFamily") as? String
        let transformScript = "getComputedStyle(document.querySelector('.mermaid')).transform"
        let initialTransform = try await view.evaluateJavaScript(transformScript) as? String
        XCTAssertNotEqual(initialTransform, "none")
        let serifView = try await session.preparePDF(style: .a4Serif, using: info)
        let serifTransform = try await serifView.evaluateJavaScript(transformScript) as? String
        XCTAssertEqual(serifTransform, "none")
        let restored = try await session.preparePDF(style: .preview, using: info)
        XCTAssertTrue(restored === view)
        XCTAssertNil(restored.mediaType)
        let finalState = try await documentState(restored)
        let finalFamily = try await restored.evaluateJavaScript("getComputedStyle(document.body).fontFamily") as? String
        XCTAssertEqual(finalState, initial)
        XCTAssertEqual(finalFamily, family)
        let finalTransform = try await restored.evaluateJavaScript(transformScript) as? String
        XCTAssertEqual(finalTransform, initialTransform)
        session.close()
        do {
            _ = try await session.preparePDF(style: .a4Serif, using: info)
            XCTFail("A closed export session was reused")
        } catch is CancellationError {}
    }

    func testPDFAndPNGKeepWordsWholeAndPreserveWideText() async throws {
        for width: CGFloat in [500, 1200] {
            for margins in [0.0, 60.0] {
                let harness = makeHarness(markdown: tables, width: width, margins: margins)
                defer { harness.close() }
                let labels = ["Measure", "Static", "Category", "Stable", "Mixed", "Ordinary", "Grouped"]
                // The PDF text layer maps some CJK characters to radical code points
                // (二 → ⼆), so CJK text is checked in the export views, not in the PDF.
                let cjkCells = ["二级维度", "首尾帧与关键帧精度", cjkProse]
                let before = try await harness.layout(texts: labels, imageCount: 0)
                let source = try await documentState(harness.webView)
                // Legacy scrollbars occupy part of the view width.
                let viewportWidth = try await harness.webView.evaluateJavaScript(
                    "document.documentElement.clientWidth") as? Double
                let expectedWidth = CGFloat(try XCTUnwrap(viewportWidth))
                let name = "tables-\(Int(width))-margins-\(Int(margins))"

                let session = try await DocumentExportSession.capture(from: harness.webView)
                defer { session.close() }
                let imageView = try await session.webView(for: .png)
                let imageLines = try await cellLineCounts(of: cjkCells, in: imageView)
                XCTAssertEqual(imageLines.map { min($0, 2) }, [1, 1, 2], "\(name): \(imageLines)")
                let imagePDFData = try await imageView.pdf(configuration: WKPDFConfiguration())
                let imagePDF = try XCTUnwrap(PDFDocument(data: imagePDFData))
                XCTAssertEqual(imagePDF.page(at: 0)?.bounds(for: .mediaBox).width, expectedWidth)
                assertCompleteText([longHeader, longValue, prose], in: imagePDF)
                assertWholeWords(labels, in: imagePDF)
                assertTextInsidePages(imagePDF)
                try saveArtifact(try XCTUnwrap(imagePDF.dataRepresentation()), name: "\(name)-png-capture.pdf")
                let imageURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
                defer { try? FileManager.default.removeItem(at: imageURL) }
                try await session.writePNG(to: imageURL)
                let imageData = try Data(contentsOf: imageURL)
                let image = try XCTUnwrap(NSBitmapImageRep(data: imageData))
                XCTAssertEqual(image.pixelsWide, Int(expectedWidth * 2))
                try saveArtifact(imageData, name: "\(name).png")

                let pdfView = try await session.webView(for: .pdf)
                let pdfLines = try await cellLineCounts(of: cjkCells, in: pdfView)
                XCTAssertEqual(pdfLines.map { min($0, 2) }, [1, 1, 2], "\(name): \(pdfLines)")
                let pdf = try await printPDF(pdfView, session: session, name: name)
                XCTAssertTrue(session.isClosed)
                assertCompleteText([longHeader, longValue, prose], in: pdf)
                assertWholeWords(labels, in: pdf)
                assertTextInsidePages(pdf)

                let after = try await harness.layout(texts: labels, imageCount: 0)
                XCTAssertEqual(after, before)
                let finalSource = try await documentState(harness.webView)
                XCTAssertEqual(finalSource, source)
            }
        }
    }

    /// Drags the first column edge of the first table by `distance` points
    /// with synthetic pointer events, as the reader would.
    private func dragFirstColumnEdge(_ webView: WKWebView, by distance: Int) async throws {
        _ = try await webView.evaluateJavaScript("""
            (() => {
                const th = document.querySelector('.md-table-wrap th');
                const r = th.getBoundingClientRect();
                const fire = (type, x, buttons) => th.dispatchEvent(new PointerEvent(type, {
                    bubbles: true, cancelable: true, clientX: x, clientY: r.top + 5,
                    button: 0, buttons, pointerId: 1, isPrimary: true }));
                fire('pointermove', r.right - 2, 0);
                fire('pointerdown', r.right - 2, 1);
                fire('pointermove', r.right - 2 + \(distance), 1);
                fire('pointerup', r.right - 2 + \(distance), 0);
                return true;
            })()
            """)
    }

    func testResizedColumnWidthsStayOutOfExports() async throws {
        _ = NSApplication.shared
        let markdown = "| Module | Notes |\n| --- | --- |\n| Auth | Short |"
        let html = MarkdownHTML.render(markdown: markdown, allowsScroll: true).html
        let harness = WebViewLayoutHarness(html: html, width: 500, isEditor: false,
                                          messageHandler: ExportTestHostMessages())
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 0)
        try await dragFirstColumnEdge(harness.webView, by: 120)
        let resizeMarkers = """
            document.querySelectorAll('colgroup[data-mdp-resize], .md-table-scroll, .mdp-columns-resized').length
            """
        let live = try await harness.webView.evaluateJavaScript(resizeMarkers) as? Int
        XCTAssertEqual(live, 3, "The drag resized the column")
        let session = try await DocumentExportSession.capture(from: harness.webView)
        defer { session.close() }
        let view = try await session.webView(for: .png)
        let exported = try await view.evaluateJavaScript(resizeMarkers) as? Int
        XCTAssertEqual(exported, 0)
        let after = try await harness.webView.evaluateJavaScript(resizeMarkers) as? Int
        XCTAssertEqual(after, 3, "Export leaves the document's widths alone")
    }

    func testFirstColumnResizeKeepsTheHorizontalScrollPosition() async throws {
        _ = NSApplication.shared
        let markdown = "| Module | Notes |\n| --- | --- |\n| Auth | \(longValue) |"
        let html = MarkdownHTML.render(markdown: markdown, allowsScroll: true).html
        let harness = WebViewLayoutHarness(html: html, width: 500, isEditor: false,
                                          messageHandler: ExportTestHostMessages())
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 0)
        let before = try await harness.webView.evaluateJavaScript("""
            (() => { const table = document.querySelector('table'); table.scrollLeft = 80; return table.scrollLeft; })()
            """) as? Double
        XCTAssertGreaterThan(before ?? 0, 0, "The table scrolls horizontally")
        try await dragFirstColumnEdge(harness.webView, by: 10)
        let after = try await harness.webView.evaluateJavaScript(
            "document.querySelector('.md-table-scroll')?.scrollLeft ?? -1") as? Double
        XCTAssertEqual(after ?? -1, before ?? 0, accuracy: 1)
    }

    func testExpandedTableControlsStayOutOfAllExports() async throws {
        _ = NSApplication.shared
        let markdown = "| Module | Notes |\n| --- | --- |\n| `AuthenticationService` | \(longValue) |"
        for format: DocumentExportSession.Format in [.pdf, .png, .paper] {
            let html = MarkdownHTML.render(markdown: markdown, allowsScroll: true).html
            let harness = WebViewLayoutHarness(html: html, width: 500, isEditor: false,
                                              messageHandler: ExportTestHostMessages())
            defer { harness.close() }
            _ = try await harness.layout(texts: [], imageCount: 0)
            let controls = try await harness.webView.evaluateJavaScript("document.querySelectorAll('.md-table-expand').length") as? Int
            XCTAssertEqual(controls, 1)
            let source = try await documentState(harness.webView)
            let session = try await DocumentExportSession.capture(from: harness.webView)
            defer { session.close() }
            let info = printInfo()
            info.scalingFactor = format == .paper ? 1.25 : 1
            let view = format == .paper
                ? try await session.preparePaper(using: info, pointSize: 12)
                : try await session.webView(for: format)
            let exportedControls = try await view.evaluateJavaScript("document.querySelectorAll('.md-table-actions').length") as? Int
            XCTAssertEqual(exportedControls, 0)
            let exportedWrappers = try await view.evaluateJavaScript("document.querySelectorAll('.md-table-wrap').length") as? Int
            XCTAssertEqual(exportedWrappers, 0, "No empty fullscreen-control space in any export format")
            let pdf: PDFDocument
            if format == .png {
                let data = try await view.pdf(configuration: WKPDFConfiguration())
                pdf = try XCTUnwrap(PDFDocument(data: data))
            } else {
                pdf = try await printPDF(view, session: session,
                                         info: DocumentExportSession.printInfoForPreparedPaper(info),
                                         name: "table-controls-\(format)")
            }
            assertWholeWords(["Module", "AuthenticationService"], in: pdf)
            assertCompleteText([longValue], in: pdf)
            assertTextInsidePages(pdf, paperMargins: format == .paper)
            let after = try await documentState(harness.webView)
            XCTAssertEqual(after, source)
        }
    }

    func testOverlappingPNGSavesMatchACompletedExport() async throws {
        let harness = makeHarness(markdown: "| Category | Value |\n| --- | --- |\n| Static | \(longValue) |")
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 0)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let referenceURL = directory.appendingPathComponent("reference.png")
        let reference = try await DocumentExportSession.capture(from: harness.webView)
        defer { reference.close() }
        try await reference.writePNG(to: referenceURL)
        let expected = try Data(contentsOf: referenceURL)
        XCTAssertNotNil(NSBitmapImageRep(data: expected))

        let session = try await DocumentExportSession.capture(from: harness.webView)
        defer { session.close() }
        let firstURL = directory.appendingPathComponent("first.png")
        let secondURL = directory.appendingPathComponent("second.png")
        async let first: Void = session.writePNG(to: firstURL)
        async let second: Void = session.writePNG(to: secondURL)
        _ = try await (first, second)
        XCTAssertEqual(try Data(contentsOf: firstURL), expected)
        XCTAssertEqual(try Data(contentsOf: secondURL), expected)
    }

    func testPNGWriteFailureAllowsRetryAndClosedSessionRejectsWrites() async throws {
        let harness = makeHarness(markdown: "PNG export example.")
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 0)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await DocumentExportSession.capture(from: harness.webView)
        defer { session.close() }
        do {
            try await session.writePNG(to: directory.appendingPathComponent("missing/output.png"))
            XCTFail("Writing to a missing directory succeeded")
        } catch {
            XCTAssertEqual((error as NSError).domain, NSCocoaErrorDomain)
        }
        let output = directory.appendingPathComponent("retry.png")
        try await session.writePNG(to: output)
        XCTAssertNotNil(NSBitmapImageRep(data: try Data(contentsOf: output)))

        session.close()
        let closedOutput = directory.appendingPathComponent("closed.png")
        do {
            try await session.writePNG(to: closedOutput)
            XCTFail("A closed export session was reused")
        } catch is CancellationError {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: closedOutput.path))
    }

    func testClosingSessionCancelsPNGPreparation() async throws {
        let harness = makeHarness(markdown: tables)
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 0)
        let session = try await DocumentExportSession.capture(from: harness.webView)
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: output) }
        let write = Task { try await session.writePNG(to: output) }
        await Task.yield()
        session.close()
        do {
            try await write.value
            XCTFail("PNG preparation continued after closing the session")
        } catch is CancellationError {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    func testCancellationAndRepeatedExportsLeavePaperPrintingIntact() async throws {
        let harness = makeHarness(markdown: tables)
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 0)
        _ = try await harness.webView.evaluateJavaScript("window.scrollTo(0, 120); document.querySelectorAll('table')[1].scrollLeft = 80;")
        let before = try await documentState(harness.webView)

        for attempt in 1...2 {
            let session = try await DocumentExportSession.capture(from: harness.webView)
            let view = try await session.webView(for: .pdf)
            let window = makeWindow()
            defer { window.close() }
            let operation = printOperation(view)
            let panel = CancellingPrintPanel()
            let imageURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
            defer { try? FileManager.default.removeItem(at: imageURL) }
            if attempt == 2 {
                panel.beforeCancel = { try await session.writePNG(to: imageURL) }
            }
            operation.printPanel = panel
            operation.showsPrintPanel = true
            let success = await session.runPrintOperation(operation, from: window)
            XCTAssertFalse(success)
            XCTAssertNil(panel.error)
            if attempt == 2 {
                XCTAssertNotNil(NSBitmapImageRep(data: try Data(contentsOf: imageURL)))
            }
            XCTAssertTrue(session.isClosed)
            let after = try await documentState(harness.webView)
            XCTAssertEqual(after, before)
        }

        let exported = try await DocumentExportSession.capture(from: harness.webView)
        let view = try await exported.webView(for: .pdf)
        _ = try await printPDF(view, session: exported, name: "repeated-export")
        let paperSession = try await DocumentExportSession.capture(from: harness.webView)
        let info = printInfo()
        let paperView = try await paperSession.preparePaper(using: info, pointSize: 12)
        let paper = try await printPDF(paperView, session: paperSession, info: info, name: "regular-print")
        assertCompleteText([longHeader, longValue, prose], in: paper)
        assertWholeWords(["Measure", "Static", "Category", "Stable", "Mixed", "Ordinary", "Grouped"], in: paper)
        assertTextInsidePages(paper, paperMargins: true)
        // A loose bound against tiled or blown-up pages. The 15px body on
        // 24px lines and `text-wrap: pretty` spill this sample onto page 5.
        XCTAssertLessThanOrEqual(paper.pageCount, 5)
        let after = try await documentState(harness.webView)
        XCTAssertEqual(after, before)
    }

    func testPDFTableContinuesAcrossPages() async throws {
        let rows = (1...70).map { "| Status\(String(format: "%03d", $0)) | \(prose) |" }.joined(separator: "\n")
        let harness = makeHarness(markdown: "| Label | Description |\n| --- | --- |\n\(rows)")
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 0)
        let session = try await DocumentExportSession.capture(from: harness.webView)
        let view = try await session.webView(for: .pdf)
        let pdf = try await printPDF(view, session: session, name: "multiple-pages")
        XCTAssertGreaterThan(pdf.pageCount, 1)
        assertWholeWords((1...70).map { "Status\(String(format: "%03d", $0))" }, in: pdf)
        assertCompleteText([prose], in: pdf)
        assertTextInsidePages(pdf)
    }

    func testEmergencyWrappingKeepsTheOriginalTextSize() async throws {
        let markdown = """
        Table export example.

        | Category | Value |
        | --- | --- |
        | Static | \(longValue) |

        Following text.
        """
        let harness = makeHarness(markdown: markdown)
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 0)
        let session = try await DocumentExportSession.capture(from: harness.webView)
        let view = try await session.webView(for: .pdf)
        let pdf = try await printPDF(view, session: session, name: "ordinary-table")
        XCTAssertEqual(try textBounds("Static", in: pdf).height,
                       try textBounds("Table export example.", in: pdf).height, accuracy: 0.1)
        assertWholeWords(["Category", "Static"], in: pdf)
        assertCompleteText([longValue], in: pdf)
        assertTextInsidePages(pdf)
    }

    func testDenseTablesScaleWithoutSplittingWordsOrShrinkingSurroundingText() async throws {
        let surroundingText = "Surrounding text."
        let reference = makeHarness(markdown: surroundingText)
        defer { reference.close() }
        _ = try await reference.layout(texts: [], imageCount: 0)
        let referenceSession = try await DocumentExportSession.capture(from: reference.webView)
        let referenceView = try await referenceSession.webView(for: .pdf)
        let referencePDF = try await printPDF(referenceView, session: referenceSession, name: "ordinary-text")
        let referenceHeight = try textBounds(surroundingText, in: referencePDF).height

        for (columns, rowCount) in [(16, 1), (20, 1), (40, 1), (20, 140)] {
            let heading = "| " + Array(repeating: "Category", count: columns).joined(separator: " | ")
                + " |\n| " + Array(repeating: "---", count: columns).joined(separator: " | ") + " |"
            let rows = (1...rowCount).map { row in
                "| Row\(String(format: "%03d", row)) | " + Array(repeating: "Static", count: columns - 1).joined(separator: " | ") + " |"
            }.joined(separator: "\n")
            let harness = makeHarness(markdown: "\(surroundingText)\n\n\(heading)\n\(rows)\n\nFollowing text.")
            defer { harness.close() }
            _ = try await harness.layout(texts: [], imageCount: 0)
            let session = try await DocumentExportSession.capture(from: harness.webView)
            let view = try await session.webView(for: .pdf)
            let pdf = try await printPDF(view, session: session, name: "dense-\(columns)-\(rowCount)")
            assertWholeWords(Array(repeating: "Category", count: columns)
                + Array(repeating: "Static", count: (columns - 1) * rowCount)
                + (1...rowCount).map { "Row\(String(format: "%03d", $0))" }, in: pdf)
            XCTAssertEqual(try textBounds(surroundingText, in: pdf).height, referenceHeight, accuracy: 0.1)
            XCTAssertEqual(try textBounds("Following text.", in: pdf).height, referenceHeight, accuracy: 0.1)
            if rowCount == 1 {
                XCTAssertEqual(pdf.pageCount, 1)
                let tableBottom = try textBounds("Row001", in: pdf).minY
                XCTAssertLessThan(try textBounds("Following text.", in: pdf).maxY, tableBottom)
            } else {
                XCTAssertGreaterThan(pdf.pageCount, 1)
            }
            assertTextInsidePages(pdf)
        }
    }

    func testPNGPreservesPreviewZoomAndReaderFont() async throws {
        let harness = makeHarness(markdown: "| Category | Value |\n|---|---|\n| Static | \(longValue) |",
                                  width: 600, zoom: 1.25, font: .georgia)
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 0)
        let session = try await DocumentExportSession.capture(from: harness.webView)
        defer { session.close() }
        let view = try await session.webView(for: .png)
        XCTAssertEqual(view.pageZoom, harness.webView.pageZoom)
        let sourceFont = try await harness.webView.evaluateJavaScript("getComputedStyle(document.body).fontFamily") as? String
        let exportFont = try await view.evaluateJavaScript("getComputedStyle(document.body).fontFamily") as? String
        XCTAssertEqual(sourceFont, exportFont)
        let data = try await view.pdf(configuration: WKPDFConfiguration())
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        assertWholeWords(["Category", "Static"], in: pdf)
        assertCompleteText([longValue], in: pdf)
        assertTextInsidePages(pdf)
        try saveArtifact(try XCTUnwrap(pdf.dataRepresentation()), name: "png-zoom-serif.pdf")
    }

    func testExportSnapshotPreservesRenderedMediaAndColors() async throws {
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"160\" height=\"50\"><rect width=\"160\" height=\"50\" fill=\"royalblue\"/></svg>"
        let image = "data:image/svg+xml;base64," + Data(svg.utf8).base64EncodedString()
        let markdown = """
        # Rendered content

        ![Image](\(image))

        $E = mc^2$

        ```swift
        let message = "Hello"
        ```

        ```mermaid
        flowchart LR
          A[Start] --> B[Finish]
        ```

        | Category | Value |
        | --- | --- |
        | Static | \(longValue) |
        """
        let html = MarkdownHTML.render(markdown: markdown, allowsScroll: true, vendorLoading: .inline,
                                       colorScheme: .dark, documentFont: .georgia).html
        let harness = WebViewLayoutHarness(html: html, width: 900, isEditor: false, height: 600)
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 1, selectors: [".katex": 1])
        let session = try await DocumentExportSession.capture(from: harness.webView)
        defer { session.close() }
        let mediaScript = """
            JSON.stringify({
                images: Array.from(document.images).map(i => [i.naturalWidth, i.naturalHeight]),
                math: document.querySelector('.katex')?.outerHTML,
                diagram: document.querySelector('.mermaid svg')?.outerHTML,
                code: document.querySelector('pre code')?.innerHTML,
                color: getComputedStyle(document.body).color
            })
            """
        let source = try await harness.webView.evaluateJavaScript(mediaScript) as? String
        for format: DocumentExportSession.Format in [.pdf, .png] {
            let view = try await session.webView(for: format)
            let exported = try await view.evaluateJavaScript(mediaScript) as? String
            XCTAssertEqual(exported, source)
            let scriptCount = try await view.evaluateJavaScript("document.scripts.length") as? Int
            XCTAssertEqual(scriptCount, 0)
        }
        let imageURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: imageURL) }
        try await session.writePNG(to: imageURL)
        try saveArtifact(Data(contentsOf: imageURL), name: "rendered-media.png")
        // The picture is the whole document at 2x, not an enlarged corner of
        // it: the blue image sits where the preview draws it.
        let imageCenter = try await harness.webView.evaluateJavaScript("""
            (() => {
                const box = document.querySelector('article img').getBoundingClientRect();
                return [box.left + box.width / 2 + scrollX, box.top + box.height / 2 + scrollY];
            })()
            """) as? [Double]
        let center = try XCTUnwrap(imageCenter)
        let picture = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: imageURL)))
        let sample = try XCTUnwrap(
            picture.colorAt(x: Int(center[0] * 2), y: Int(center[1] * 2))?.usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(sample.blueComponent, 0.7)
        XCTAssertLessThan(sample.redComponent, 0.45)
        let view = try await session.webView(for: .pdf)
        let pdf = try await printPDF(view, session: session, name: "rendered-media")
        assertWholeWords(["Rendered", "Start", "Finish", "Category", "Static"], in: pdf)
        assertCompleteText([longValue], in: pdf)
        assertTextInsidePages(pdf)

        let paperSession = try await DocumentExportSession.capture(from: harness.webView)
        let info = printInfo()
        let paperView = try await paperSession.preparePaper(using: info, pointSize: 12)
        // Diagram colours reach the paper palette through CSS variables; the
        // copy keeps the preview's SVG and only drops its pan/zoom.
        let transform = try await paperView.evaluateJavaScript("document.querySelector('.mermaid').style.transform") as? String
        XCTAssertEqual(transform, "")
        let diagramCount = try await paperView.evaluateJavaScript("document.querySelectorAll('.mermaid svg').length") as? Int
        XCTAssertEqual(diagramCount, 1)
        let paper = try await printPDF(paperView, session: paperSession, info: info, name: "paper-rendered-media")
        assertWholeWords(["Rendered", "Start", "Finish", "Category", "Static"], in: paper)
        assertCompleteText([longValue], in: paper)
        assertTextInsidePages(paper, paperMargins: true)

        let serifSession = try await DocumentExportSession.capture(from: harness.webView)
        defer { serifSession.close() }
        let serifInfo = printInfo()
        let serifView = try await serifSession.preparePDF(style: .a4Serif, using: serifInfo)
        let serifMedia = try await serifView.evaluateJavaScript("""
            [document.images.length, document.querySelectorAll('.katex').length,
             document.querySelectorAll('.mermaid svg').length, document.querySelectorAll('pre code').length]
            """) as? [Int]
        XCTAssertEqual(serifMedia, [1, 1, 1, 1])
        let serifPDF = try await printPDF(serifView, session: serifSession, info: serifInfo, name: "a4-serif-media")
        assertWholeWords(["Rendered", "Start", "Finish", "Category", "Static"], in: serifPDF)
        assertCompleteText([longValue], in: serifPDF)
        assertTextInsidePages(serifPDF, paperMargins: true)
        let after = try await harness.webView.evaluateJavaScript(mediaScript) as? String
        XCTAssertEqual(after, source)
    }

    func testPaperSettingsKeepAllColumnsAndSelectedBodySize() async throws {
        let headings = Array(repeating: "Category", count: 20).joined(separator: " | ")
        let dividers = Array(repeating: "---", count: 20).joined(separator: " | ")
        let values = Array(repeating: "Static", count: 19).joined(separator: " | ") + " | FinalColumn"
        let markdown = """
        Before table.

        | Mixed \(longHeader) | Description |
        | --- | --- |
        | Ordinary | \(prose) |

        | \(headings) |
        | \(dividers) |
        | \(values) |

        After table.
        """
        let cases: [(String, NSSize, NSPrintInfo.PaperOrientation, Int, CGFloat, DocumentFontSetting)] = [
            ("letter", NSSize(width: 612, height: 792), .portrait, 12, 1, .system),
            ("a4-landscape", NSSize(width: 595.28, height: 841.89), .landscape, 18, 1, .georgia),
            ("small", NSSize(width: 612, height: 792), .portrait, 6, 1, .system),
            ("large", NSSize(width: 612, height: 792), .portrait, 48, 1, .system),
            ("scaled", NSSize(width: 612, height: 792), .portrait, 12, 0.75, .georgia),
            ("scaled-up", NSSize(width: 612, height: 792), .portrait, 12, 1.25, .georgia),
            ("double", NSSize(width: 612, height: 792), .portrait, 12, 2, .system),
            ("half-landscape", NSSize(width: 595.28, height: 841.89), .landscape, 18, 0.5, .georgia),
        ]
        for (name, paperSize, orientation, pointSize, scale, font) in cases {
            let harness = makeHarness(markdown: markdown, font: font)
            defer { harness.close() }
            _ = try await harness.layout(texts: [], imageCount: 0)
            let source = try await documentState(harness.webView)
            let session = try await DocumentExportSession.capture(from: harness.webView)
            defer { session.close() }
            let info = printInfo()
            info.paperSize = paperSize
            info.orientation = orientation
            info.scalingFactor = scale
            let view = try await session.preparePaper(using: info, pointSize: pointSize)
            // macOS 15 WebKit leaves the body's CSS zoom out of client rects;
            // newer WebKit includes it. Measure the zoomed edge on both.
            let headerEdge = try await view.evaluateJavaScript("""
                (() => {
                    const th = document.querySelector('th');
                    const rect = th.getBoundingClientRect();
                    const zoom = parseFloat(document.body.style.zoom) || 1;
                    const zoomed = Math.abs(rect.width - th.offsetWidth * zoom) < Math.abs(rect.width - th.offsetWidth);
                    return zoomed ? rect.right : rect.right * zoom;
                })()
                """) as? Double
            let headerRight = try XCTUnwrap(headerEdge)
            let outputInfo = DocumentExportSession.printInfoForPreparedPaper(info)
            XCTAssertEqual(info.scalingFactor, scale)
            let pdf = try await printPDF(view, session: session, info: outputInfo, name: "paper-\(name)")
            assertWholeWords(Array(repeating: "Category", count: 20)
                + Array(repeating: "Static", count: 19) + ["FinalColumn", "Ordinary", "Mixed"], in: pdf)
            assertCompleteText([prose], in: pdf)
            // PDFKit can insert the adjacent column between parts of a long cell.
            let columnRight = MarkdownHTML.printPageMarginSidePoints + headerRight * 0.75
            assertCompleteText([longHeader], in: pdf, columnRight: columnRight)
            for text in ["Before table.", "After table."] {
                let selection = try XCTUnwrap(pdf.findString(text, withOptions: []).first)
                let font = try XCTUnwrap(selection.attributedString?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
                XCTAssertEqual(font.pointSize, CGFloat(pointSize) * scale, accuracy: 0.1, name)
            }
            assertTextInsidePages(pdf, paperMargins: true)
            let after = try await documentState(harness.webView)
            XCTAssertEqual(after, source)
        }
    }

    func testPaperPreparationRefitsWhenOnlyPrintScaleChanges() async throws {
        let harness = makeHarness(markdown: tables)
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 0)
        let session = try await DocumentExportSession.capture(from: harness.webView)
        defer { session.close() }
        let info = printInfo()
        for scale: CGFloat in [1, 1.25, 0.75, 1] {
            info.scalingFactor = scale
            let view = try await session.preparePaper(using: info, pointSize: 12)
            let width = try await view.evaluateJavaScript("parseFloat(document.body.style.width)") as? Double
            let expected = (info.paperSize.width - 2 * MarkdownHTML.printPageMarginSidePoints) / scale * 96 / 72
            XCTAssertEqual(try XCTUnwrap(width), expected, accuracy: 1)
            let fits = try await view.evaluateJavaScript("""
                [...document.querySelectorAll('table')].every(table =>
                    table.getBoundingClientRect().right <= document.body.getBoundingClientRect().right + 1)
                """) as? Bool
            XCTAssertEqual(fits, true)
        }
    }

    func testPaperPreparationRestoresLayoutAfterSettingsChangesAndCancellation() async throws {
        let harness = makeHarness(markdown: tables)
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 0)
        let source = try await documentState(harness.webView)
        let session = try await DocumentExportSession.capture(from: harness.webView)
        let info = printInfo()
        let view = try await session.preparePaper(using: info, pointSize: 12)
        let initial = try await documentState(view)
        info.orientation = .landscape
        _ = try await session.preparePaper(using: info, pointSize: 24)
        info.orientation = .portrait
        _ = try await session.preparePaper(using: info, pointSize: 12)
        let restored = try await documentState(view)
        XCTAssertEqual(restored, initial)

        let window = makeWindow()
        defer { window.close() }
        let operation = printOperation(view, info: info)
        operation.printPanel = CancellingPrintPanel()
        operation.showsPrintPanel = true
        let success = await session.runPrintOperation(operation, from: window)
        XCTAssertFalse(success)
        XCTAssertTrue(session.isClosed)
        do {
            _ = try await session.preparePaper(using: info, pointSize: 18)
            XCTFail("A closed print session was reused")
        } catch is CancellationError {}
        let after = try await documentState(harness.webView)
        XCTAssertEqual(after, source)
    }

    func testPaperPreparationRejectsInvalidPaperAndAppliesTheLatestSettings() async throws {
        let harness = makeHarness(markdown: tables)
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 0)
        let session = try await DocumentExportSession.capture(from: harness.webView)
        defer { session.close() }
        let info = printInfo()
        info.paperSize = NSSize(width: 72, height: 72)
        do {
            _ = try await session.preparePaper(using: info, pointSize: 12)
            XCTFail("Paper narrower than the margins was accepted")
        } catch {
            XCTAssertEqual((error as NSError).domain, "doc.md-preview.export")
        }
        info.paperSize = NSSize(width: 612, height: 792)
        let first = Task { try await session.preparePaper(using: info, pointSize: 18) }
        await Task.yield()
        let last = Task { try await session.preparePaper(using: info, pointSize: 12) }
        _ = try await first.value
        let view = try await last.value
        let size = try await view.evaluateJavaScript("getComputedStyle(document.body).fontSize") as? String
        XCTAssertEqual(size, "16px")
    }

    func testNestedTablesAndMergedCellsPreserveTextAndFrontmatter() async throws {
        let nestedLabels = (1...20).map { String(format: "Nested%02d", $0) }
        let nestedCells = nestedLabels.map { "<td>\($0)</td>" }.joined()
        let markdown = """
        ---
        title: Export example
        ---

        <table>
        <thead><tr><th rowspan="2">Region</th><th colspan="2">\(longHeader)</th></tr>
        <tr><th>North</th><th>South</th></tr></thead>
        <tbody><tr><td rowspan="2">Grouped</td><td>\(longValue)</td><td>East</td></tr>
        <tr><td colspan="2"><table><tr>\(nestedCells)</tr></table></td></tr></tbody>
        </table>

        Following text.
        """
        let harness = makeHarness(markdown: markdown)
        defer { harness.close() }
        _ = try await harness.layout(texts: [], imageCount: 0)
        let frontmatterScript = "document.querySelector('.md-frontmatter')?.outerHTML"
        let frontmatter = try await harness.webView.evaluateJavaScript(frontmatterScript) as? String
        XCTAssertNotNil(frontmatter)
        for format: DocumentExportSession.Format in [.pdf, .png, .paper] {
            let session = try await DocumentExportSession.capture(from: harness.webView)
            defer { session.close() }
            let info = printInfo()
            let view: WKWebView
            if format == .paper { view = try await session.preparePaper(using: info, pointSize: 12) }
            else { view = try await session.webView(for: format) }
            let exportedFrontmatter = try await view.evaluateJavaScript(frontmatterScript) as? String
            XCTAssertEqual(exportedFrontmatter, frontmatter)
            let pdf: PDFDocument
            if format == .png {
                let data = try await view.pdf(configuration: WKPDFConfiguration())
                pdf = try XCTUnwrap(PDFDocument(data: data))
                try saveArtifact(data, name: "nested-png-capture.pdf")
            } else {
                pdf = try await printPDF(view, session: session, info: info,
                                         name: format == .paper ? "paper-nested" : "nested")
            }
            assertWholeWords(nestedLabels + ["Region", "North", "South", "Grouped", "East"], in: pdf)
            assertCompleteText([longHeader, longValue, "Following text."], in: pdf)
            assertTextInsidePages(pdf, paperMargins: format == .paper)
        }
    }

    private func makeHarness(markdown: String, width: CGFloat = 900, margins: Double = 0,
                             zoom: CGFloat = 1, font: DocumentFontSetting = .system) -> WebViewLayoutHarness {
        _ = NSApplication.shared
        let html = MarkdownHTML.render(
            markdown: markdown, allowsScroll: true, vendorLoading: .lazy,
            colorScheme: .light, documentFont: font,
            readerLayout: .init(isCustomized: true, marginsPercent: margins)
        ).html
        return WebViewLayoutHarness(html: html, width: width, isEditor: false, zoom: zoom, height: 600)
    }

    private func documentState(_ view: WKWebView) async throws -> String? {
        try await view.evaluateJavaScript("""
            JSON.stringify({
                article: document.querySelector('article').outerHTML,
                rootClass: document.documentElement.className,
                scroll: [scrollX, scrollY],
                tables: Array.from(document.querySelectorAll('table')).map(t => t.scrollLeft)
            })
            """) as? String
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    private func printInfo() -> NSPrintInfo {
        let info = NSPrintInfo()
        info.paperSize = NSSize(width: 612, height: 792)
        return info
    }

    private func printOperation(_ view: WKWebView, info: NSPrintInfo? = nil) -> NSPrintOperation {
        let info = info ?? printInfo()
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = false
        let operation = view.printOperation(with: info)
        operation.view?.frame = view.bounds
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        return operation
    }

    private func printPDF(_ view: WKWebView, session: DocumentExportSession? = nil,
                          info: NSPrintInfo? = nil, name: String) async throws -> PDFDocument {
        let window = makeWindow()
        defer { window.close() }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: output) }
        let operation = printOperation(view, info: info)
        operation.printInfo.jobDisposition = .save
        operation.printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = output
        let owner: DocumentExportSession
        if let session { owner = session }
        else { owner = try await DocumentExportSession.capture(from: view) }
        let success = await owner.runPrintOperation(operation, from: window)
        XCTAssertTrue(success, "Printing did not complete")
        let data = try Data(contentsOf: output)
        try saveArtifact(data, name: "\(name).pdf")
        return try XCTUnwrap(PDFDocument(data: data))
    }

    private func saveArtifact(_ data: Data, name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["MDP_PDF_ARTIFACTS"] else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent(name))
    }

    private func textBounds(_ text: String, in pdf: PDFDocument) throws -> CGRect {
        let selection = try XCTUnwrap(pdf.findString(text, withOptions: []).first)
        return selection.bounds(for: try XCTUnwrap(selection.pages.first))
    }

    private func assertCompleteText(_ values: [String], in pdf: PDFDocument, columnRight: CGFloat? = nil,
                                    file: StaticString = #filePath, line: UInt = #line) {
        let content: String
        if let columnRight {
            content = (0..<pdf.pageCount).compactMap { index in
                guard let page = pdf.page(at: index) else { return nil }
                var bounds = page.bounds(for: .mediaBox)
                bounds.size.width = columnRight
                return page.selection(for: bounds)?.string
            }.joined()
        } else {
            content = pdf.string ?? ""
        }
        let text = content.filter { !$0.isWhitespace }
        for value in values {
            XCTAssertTrue(text.contains(value.filter { !$0.isWhitespace }),
                          "PDF lost text: \(value)", file: file, line: line)
        }
    }

    /// Distinct line tops of the first table cell containing each text.
    private func cellLineCounts(of texts: [String], in webView: WKWebView) async throws -> [Int] {
        let result = try await webView.callAsyncJavaScript("""
            return texts.map(text => {
                const cell = [...document.querySelectorAll('th, td')].find(cell => cell.textContent.includes(text));
                if (!cell) return 0;
                const range = document.createRange();
                range.selectNodeContents(cell);
                const tops = new Set([...range.getClientRects()].filter(rect => rect.width > 0).map(rect => Math.round(rect.top)));
                return tops.size;
            });
            """, arguments: ["texts": texts], in: nil, contentWorld: .page)
        return try XCTUnwrap(result as? [Int])
    }

    private func assertWholeWords(_ words: [String], in pdf: PDFDocument,
                                  file: StaticString = #filePath, line: UInt = #line) {
        for (word, occurrences) in Dictionary(grouping: words, by: { $0 }) {
            let matches = pdf.findString(word, withOptions: [])
            XCTAssertGreaterThanOrEqual(matches.count, occurrences.count,
                "Missing or split occurrence of \(word)", file: file, line: line)
            for match in matches {
                XCTAssertEqual(match.selectionsByLine().count, 1, "Split word: \(word)", file: file, line: line)
            }
        }
    }

    private func assertTextInsidePages(_ pdf: PDFDocument, paperMargins: Bool = false,
                                       file: StaticString = #filePath, line: UInt = #line) {
        for index in 0..<pdf.pageCount {
            guard let page = pdf.page(at: index) else { continue }
            var bounds = page.bounds(for: .mediaBox)
            if paperMargins {
                bounds.origin.x += MarkdownHTML.printPageMarginSidePoints
                bounds.size.width -= 2 * MarkdownHTML.printPageMarginSidePoints
                bounds.origin.y += MarkdownHTML.printPageMarginBottomPoints
                bounds.size.height -= MarkdownHTML.printPageMarginTopPoints + MarkdownHTML.printPageMarginBottomPoints
            }
            bounds = bounds.insetBy(dx: -1, dy: -1)
            for character in 0..<page.numberOfCharacters {
                let rect = page.characterBounds(at: character)
                if !rect.isEmpty {
                    XCTAssertTrue(bounds.contains(rect), "Text outside page \(index + 1)", file: file, line: line)
                }
            }
        }
    }
}

@MainActor
private final class CancellingPrintPanel: NSPrintPanel {
    var beforeCancel: (() async throws -> Void)?
    var error: Error?

    override func beginSheet(using printInfo: NSPrintInfo, on parentWindow: NSWindow,
                             completionHandler handler: ((NSPrintPanel.Result) -> Void)? = nil) {
        Task {
            do { try await beforeCancel?() }
            catch { self.error = error }
            handler?(.cancelled)
        }
    }
}

@MainActor
private final class ExportTestHostMessages: NSObject, WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {}
}
