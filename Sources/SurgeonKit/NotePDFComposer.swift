// Kestrel Surgical — the local-first surgical AI agent (Northlatch Labs)
// Copyright (C) 2026 Northlatch Labs <opensource@northlatchlabs.com>
// SPDX-License-Identifier: LicenseRef-Commercial

import CoreGraphics
import CoreText
import CryptoKit
import Foundation

/// Native PDF composition of the export document. System frameworks only:
/// Core Text lays the text into a CGPDFContext, and a fixed-width byte
/// pass pins the metadata Quartz would otherwise stamp from the wall
/// clock (CreationDate, ModDate, and the trailer file ID). No third-party
/// dependency crosses the product boundary (ADR-003).
///
/// Tradeoff (journaled): CGPDFContext + Core Text over the
/// NSAttributedString/NSPrintOperation route because determinism is the
/// contract here — the print-path PDFs bake unpinnable system metadata,
/// while this route leaves exactly three moving byte regions, all
/// fixed-width and all canonicalized below.
public enum NotePDFComposer {
    /// Lays out the export document (note + approved codes + De-ID report
    /// footer) as PDF data. Deterministic: same input → identical bytes
    /// except the CreationDate metadata, which the caller may pin for tests.
    public static func pdfData(for document: String, title: String, pinnedDate: Date? = nil) -> Data {
        let raw = render(document: document, caseTitle: title)
        return MetadataPin.canonicalize(raw, stamp: pinnedDate ?? Date())
    }

    // MARK: - Page geometry (US Letter, points, origin bottom-left)

    private enum Page {
        static let size = CGSize(width: 612, height: 792)
        static let margin: CGFloat = 64
        static let contentWidth: CGFloat = size.width - 2 * margin
        /// Page 1: product masthead + case title + rule, measured from the
        /// top edge down to where body text may start.
        static let mastheadZone: CGFloat = 136
        /// Continuation pages: one-line running header + rule.
        static let runningHeaderZone: CGFloat = 64
        static let footerFloor: CGFloat = 22
        static let footerRuleGap: CGFloat = 6
        static let footerBodyGap: CGFloat = 12
        static let auditWidthReserve: CGFloat = 88
        static let auditLineHeight: CGFloat = 10.4
    }

    private static let productName = "Kestrel Surgical — Operative Note"
    private static let auditLinePrefix = "De-ID report"

    private static let ink = CGColor(srgbRed: 0.05, green: 0.05, blue: 0.05, alpha: 1)
    private static let secondaryInk = CGColor(srgbRed: 0.35, green: 0.35, blue: 0.35, alpha: 1)
    private static let ruleGray = CGColor(srgbRed: 0.72, green: 0.72, blue: 0.72, alpha: 1)

    // MARK: - Rendering

    private static func render(document: String, caseTitle: String) -> Data {
        let (body, auditLine) = BodyText.compose(document: document)
        let footerPlan = FooterPlan(auditLine: auditLine)
        let framesetter = CTFramesetterCreateWithAttributedString(body)

        let pageRanges = paginate(framesetter, over: body, footer: footerPlan)
        let output = NSMutableData()
        let consumer = CGDataConsumer(data: output)
        guard let consumer else { return Data() }
        let info: [CFString: Any] = [
            kCGPDFContextTitle: caseTitle,
            kCGPDFContextCreator: "Kestrel Surgical",
        ]
        guard let context = CGContext(consumer: consumer, mediaBox: nil, info as CFDictionary) else {
            return Data()
        }
        for (index, range) in pageRanges.enumerated() {
            context.beginPDFPage(nil)
            if index == 0 {
                drawMasthead(context, caseTitle: caseTitle)
            } else {
                drawRunningHeader(context, caseTitle: caseTitle)
            }
            let path = CGPath(rect: bodyRect(pageIndex: index, footer: footerPlan), transform: nil)
            let frame = CTFramesetterCreateFrame(framesetter, range, path, nil)
            CTFrameDraw(frame, context)
            drawFooter(context, plan: footerPlan, page: index + 1, of: pageRanges.count)
            context.endPDFPage()
        }
        context.closePDF()
        return output as Data
    }

    /// Walks the framesetter once per page body rect to learn the page
    /// count before any drawing — "n of m" footers need m up front. The
    /// draw pass repeats the identical walk, so layout is measured and
    /// drawn from the same deterministic inputs.
    private static func paginate(_ framesetter: CTFramesetter,
                                 over body: CFAttributedString,
                                 footer: FooterPlan) -> [CFRange] {
        let total = CFAttributedStringGetLength(body)
        var ranges: [CFRange] = []
        var location = 0
        while location < total {
            let path = CGPath(rect: bodyRect(pageIndex: ranges.count, footer: footer), transform: nil)
            let frame = CTFramesetterCreateFrame(
                framesetter, CFRange(location: location, length: 0), path, nil)
            let visible = CTFrameGetVisibleStringRange(frame)
            if visible.length <= 0 {
                // Unbreakable remainder: place it on one page rather than
                // loop forever; the page rect clips what cannot fit.
                ranges.append(CFRange(location: location, length: total - location))
                break
            }
            ranges.append(visible)
            location += visible.length
        }
        if ranges.isEmpty {
            ranges.append(CFRange(location: 0, length: 0))
        }
        return ranges
    }

    private static func bodyRect(pageIndex: Int, footer: FooterPlan) -> CGRect {
        let top = pageIndex == 0
            ? Page.size.height - Page.mastheadZone
            : Page.size.height - Page.runningHeaderZone
        let bottom = footer.ruleY + Page.footerBodyGap
        return CGRect(
            x: Page.margin, y: bottom,
            width: Page.contentWidth, height: top - bottom)
    }

    // MARK: - Page furniture

    private static func drawMasthead(_ context: CGContext, caseTitle: String) {
        drawSingleLine(
            context,
            text: CTLineCreateWithAttributedString(
                attributedText(productName, fontName: "Georgia-Bold" as CFString, size: 16, color: ink)),
            x: Page.margin, baselineY: Page.size.height - 84)
        drawSingleLine(
            context,
            text: CTLineCreateWithAttributedString(
                attributedText(caseTitle, fontName: "Georgia-Italic" as CFString, size: 11, color: secondaryInk)),
            x: Page.margin, baselineY: Page.size.height - 108)
        drawRule(context, y: Page.size.height - 122)
    }

    private static func drawRunningHeader(_ context: CGContext, caseTitle: String) {
        let full = "\(productName) · \(caseTitle)"
        let line = CTLineCreateWithAttributedString(
            attributedText(full, fontName: "Georgia" as CFString, size: 8.5, color: secondaryInk))
        if CTLineGetTypographicBounds(line, nil, nil, nil) <= Double(Page.contentWidth) {
            drawSingleLine(context, text: line, x: Page.margin, baselineY: Page.size.height - 44)
        } else {
            drawSingleLine(
                context,
                text: CTLineCreateWithAttributedString(
                    attributedText(productName, fontName: "Georgia" as CFString, size: 8.5, color: secondaryInk)),
                x: Page.margin, baselineY: Page.size.height - 44)
        }
        drawRule(context, y: Page.size.height - 54)
    }

    private static func drawFooter(_ context: CGContext, plan: FooterPlan, page: Int, of total: Int) {
        drawRule(context, y: plan.ruleY)
        if plan.auditLines > 0 {
            let box = CGRect(
                x: Page.margin, y: Page.footerFloor,
                width: Page.contentWidth - Page.auditWidthReserve,
                height: CGFloat(plan.auditLines) * Page.auditLineHeight)
            let path = CGPath(rect: box, transform: nil)
            CTFrameDraw(CTFramesetterCreateFrame(plan.framesetter, CFRange(), path, nil), context)
        }
        let pageNumber = CTLineCreateWithAttributedString(
            attributedText("Page \(page) of \(total)", fontName: "Menlo-Regular" as CFString, size: 8.5, color: secondaryInk))
        let width = CGFloat(CTLineGetTypographicBounds(pageNumber, nil, nil, nil))
        drawSingleLine(
            context, text: pageNumber,
            x: Page.size.width - Page.margin - width, baselineY: 30)
    }

    private static func drawRule(_ context: CGContext, y: CGFloat) {
        context.setStrokeColor(ruleGray)
        context.setLineWidth(0.75)
        context.move(to: CGPoint(x: Page.margin, y: y))
        context.addLine(to: CGPoint(x: Page.size.width - Page.margin, y: y))
        context.strokePath()
    }

    private static func drawSingleLine(_ context: CGContext, text: CTLine, x: CGFloat, baselineY: CGFloat) {
        context.textPosition = CGPoint(x: x, y: baselineY)
        CTLineDraw(text, context)
    }

    /// A single-style attributed string; creation cannot fail for a valid
    /// string, and the fallback chain keeps the signature unwrap-free.
    private static func attributedText(_ string: String, fontName: CFString,
                                       size: CGFloat, color: CGColor) -> CFAttributedString {
        CFAttributedStringCreate(
            nil, string as CFString,
            [kCTFontAttributeName: CTFontCreateWithName(fontName, size, nil),
             kCTForegroundColorAttributeName: color] as CFDictionary)
            ?? CFAttributedStringCreate(nil, string as CFString, nil)
            ?? CFAttributedStringCreateMutable(nil, 0)
    }

    // MARK: - Body text (the serif/mono mix)

    /// The mix rule is a pure line-local predicate, so the same document
    /// always renders the same way: CPT entry lines (a five-digit code at
    /// line start) set in Menlo, section headings (all-caps banner or a
    /// trailing colon) in bold Georgia, all prose in Georgia.
    private enum BodyText {
        static func compose(document: String) -> (body: CFAttributedString, auditLine: String?) {
            let lines = document.components(separatedBy: "\n")
            var auditIndex: Int?
            for (index, line) in lines.enumerated()
            where line.trimmingCharacters(in: .whitespaces).hasPrefix(NotePDFComposer.auditLinePrefix) {
                auditIndex = index
            }
            let bodyLines = lines.enumerated()
                .filter { $0.offset != auditIndex }
                .map(\.element)
            let bodyText = bodyLines.joined(separator: "\n")

            let attr = CFAttributedStringCreateMutable(nil, 0)
            guard let attr else {
                return (CFAttributedStringCreate(nil, "" as CFString, nil) ?? CFAttributedStringCreateMutable(nil, 0), auditIndex.map { lines[$0] })
            }
            CFAttributedStringBeginEditing(attr)
            CFAttributedStringReplaceString(attr, CFRange(), bodyText as CFString)
            var location = 0
            for line in bodyLines {
                let length = (line as NSString).length
                if length > 0 {
                    let range = CFRange(location: location, length: length)
                    if NotePDFComposer.isCodeLine(line) {
                        CFAttributedStringSetAttribute(
                            attr, range, kCTFontAttributeName,
                            CTFontCreateWithName("Menlo-Regular" as CFString, 9.5, nil))
                        CFAttributedStringSetAttribute(
                            attr, range, kCTForegroundColorAttributeName, NotePDFComposer.ink)
                    } else if NotePDFComposer.isHeadingLine(line) {
                        CFAttributedStringSetAttribute(
                            attr, range, kCTFontAttributeName,
                            CTFontCreateWithName("Georgia-Bold" as CFString, 10.5, nil))
                        CFAttributedStringSetAttribute(
                            attr, range, kCTForegroundColorAttributeName, NotePDFComposer.ink)
                    } else {
                        CFAttributedStringSetAttribute(
                            attr, range, kCTFontAttributeName,
                            CTFontCreateWithName("Georgia" as CFString, 10.5, nil))
                        CFAttributedStringSetAttribute(
                            attr, range, kCTForegroundColorAttributeName, NotePDFComposer.ink)
                    }
                }
                location += length + 1
            }
            let full = CFRange(location: 0, length: CFAttributedStringGetLength(attr))
            let paragraph = withUnsafePointer(to: CGFloat(3.5)) { spacing in
                let setting = [CTParagraphStyleSetting(
                    spec: .lineSpacingAdjustment,
                    valueSize: MemoryLayout<CGFloat>.size,
                    value: spacing)]
                return CTParagraphStyleCreate(setting, setting.count)
            }
            CFAttributedStringSetAttribute(attr, full, kCTParagraphStyleAttributeName, paragraph)
            CFAttributedStringEndEditing(attr)
            return (attr, auditIndex.map { lines[$0] })
        }
    }

    private static func isCodeLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 5 else { return false }
        return trimmed.prefix(5).allSatisfy { $0.isASCII && $0.isNumber }
    }

    private static func isHeadingLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed == "PROCEDURE NOTE" || trimmed.hasSuffix(":")
    }

    // MARK: - Footer plan

    /// Everything about the footer is measured before drawing so the body
    /// can be told where to stop: the audit line wraps at the footer
    /// width, its measured line count sets the rule height, and the body
    /// clears it. No clipping, no collisions, all deterministic.
    private final class FooterPlan {
        let auditLine: String?
        let auditLines: Int
        let ruleY: CGFloat
        let framesetter: CTFramesetter

        init(auditLine: String?) {
            self.auditLine = auditLine
            let width = Page.contentWidth - Page.auditWidthReserve
            if let auditLine {
                let attr = CFAttributedStringCreate(
                    nil, auditLine as CFString,
                    [kCTFontAttributeName: CTFontCreateWithName("Menlo-Regular" as CFString, 8, nil),
                     kCTForegroundColorAttributeName: NotePDFComposer.secondaryInk] as CFDictionary)
                let setter = attr.map { CTFramesetterCreateWithAttributedString($0) }
                self.framesetter = setter
                    ?? CTFramesetterCreateWithAttributedString(
                        CFAttributedStringCreate(nil, "" as CFString, nil) ?? CFAttributedStringCreateMutable(nil, 0))
                let probe = CGPath(
                    rect: CGRect(x: 0, y: 0, width: width, height: 400), transform: nil)
                let frame = setter.map { CTFramesetterCreateFrame($0, CFRange(), probe, nil) }
                let laid = frame.flatMap { CTFrameGetLines($0) as? [CTLine] }
                self.auditLines = max(laid?.count ?? 1, 1)
            } else {
                self.framesetter = CTFramesetterCreateWithAttributedString(
                    CFAttributedStringCreate(nil, "" as CFString, nil) ?? CFAttributedStringCreateMutable(nil, 0))
                self.auditLines = 0
            }
            self.ruleY = Page.footerFloor + CGFloat(self.auditLines) * Page.auditLineHeight + Page.footerRuleGap
        }
    }

    // MARK: - Metadata pinning

    /// Quartz stamps three regions from the wall clock: the Info dict's
    /// CreationDate and ModDate, and the trailer's MD5 file ID (which it
    /// derives partly from the current time). All three are fixed-width,
    /// so canonicalizing them in place — same byte count, no xref shift —
    /// makes a pinned run byte-identical. The replacement file ID is the
    /// MD5 of everything before the /ID marker, so identical documents
    /// get identical IDs and different documents keep different ones.
    private enum MetadataPin {
        static func canonicalize(_ raw: Data, stamp: Date) -> Data {
            var bytes = Array(raw)
            let literal = Array(pdfDateLiteral(stamp).utf8)
            guard literal.count == 23 else { return raw }
            replaceQuartzDateLiterals(in: &bytes, with: literal)
            canonicalizeFileID(in: &bytes)
            return Data(bytes)
        }

        /// `D:YYYYMMDDHHmmSSZ00'00'` — exactly the shape and width Quartz
        /// writes, with the stamp rendered in UTC.
        static func pdfDateLiteral(_ date: Date) -> String {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
            let c = calendar.dateComponents(
                [.year, .month, .day, .hour, .minute, .second], from: date)
            return String(
                format: "D:%04d%02d%02d%02d%02d%02dZ00'00'",
                c.year ?? 0, c.month ?? 0, c.day ?? 0,
                c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
        }

        private static func replaceQuartzDateLiterals(in bytes: inout [UInt8], with literal: [UInt8]) {
            guard bytes.count >= 23 else { return }
            var i = 0
            while i + 23 <= bytes.count {
                if bytes[i] == 0x44, bytes[i + 1] == 0x3A,
                   (0..<14).allSatisfy({ isDigit(bytes[i + 2 + $0]) }),
                   isQuartzDateSuffix(Array(bytes[(i + 16)..<(i + 23)])) {
                    for (offset, byte) in literal.enumerated() {
                        bytes[i + offset] = byte
                    }
                    i += 23
                } else {
                    i += 1
                }
            }
        }

        private static func isDigit(_ byte: UInt8) -> Bool {
            byte >= 0x30 && byte <= 0x39
        }

        /// `Z00'00'` or an offset of the same width — Quartz writes one of
        /// these two 7-byte suffixes after the 14 date digits.
        private static func isQuartzDateSuffix(_ suffix: [UInt8]) -> Bool {
            guard suffix.count == 7 else { return false }
            if suffix == Array("Z00'00'".utf8) { return true }
            return (suffix[0] == 0x2B || suffix[0] == 0x2D)
                && isDigit(suffix[1]) && isDigit(suffix[2]) && suffix[3] == 0x27
                && isDigit(suffix[4]) && isDigit(suffix[5]) && suffix[6] == 0x27
        }

        private static func canonicalizeFileID(in bytes: inout [UInt8]) {
            guard let marker = firstOccurrence(of: Array("/ID".utf8), in: bytes, from: 0) else { return }
            var cursor = marker + 3
            guard skipWhitespace(in: bytes, from: &cursor), bytes[cursor] == 0x5B else { return }
            cursor += 1
            guard skipWhitespace(in: bytes, from: &cursor), bytes[cursor] == 0x3C else { return }
            let firstHex = cursor + 1
            guard isHexRun(bytes, at: firstHex, count: 32), bytes[firstHex + 32] == 0x3E else { return }
            var second = firstHex + 33
            guard skipWhitespace(in: bytes, from: &second), bytes[second] == 0x3C else { return }
            let secondHex = second + 1
            guard isHexRun(bytes, at: secondHex, count: 32), bytes[secondHex + 32] == 0x3E else { return }
            let digest = Insecure.MD5.hash(data: Data(bytes[0..<marker]))
            let hex = digest.map { String(format: "%02X", $0) }.joined()
            let replacement = Array(hex.utf8)
            guard replacement.count == 32 else { return }
            for offset in 0..<32 {
                bytes[firstHex + offset] = replacement[offset]
                bytes[secondHex + offset] = replacement[offset]
            }
        }

        private static func firstOccurrence(of needle: [UInt8], in bytes: [UInt8], from: Int) -> Int? {
            guard !needle.isEmpty, bytes.count >= needle.count else { return nil }
            var i = from
            while i + needle.count <= bytes.count {
                if (0..<needle.count).allSatisfy({ bytes[i + $0] == needle[$0] }) {
                    return i
                }
                i += 1
            }
            return nil
        }

        private static func skipWhitespace(in bytes: [UInt8], from index: inout Int) -> Bool {
            var i = index
            while i < bytes.count, bytes[i] == 0x20 || bytes[i] == 0x0A || bytes[i] == 0x0D || bytes[i] == 0x09 {
                i += 1
            }
            guard i < bytes.count else { return false }
            index = i
            return true
        }

        private static func isHexRun(_ bytes: [UInt8], at start: Int, count: Int) -> Bool {
            guard start + count < bytes.count else { return false }
            return (0..<count).allSatisfy { offset in
                let byte = bytes[start + offset]
                return isDigit(byte)
                    || (byte >= 0x41 && byte <= 0x46)
                    || (byte >= 0x61 && byte <= 0x66)
            }
        }
    }
}
