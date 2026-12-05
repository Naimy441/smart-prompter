import AppKit
import PDFKit
import UniformTypeIdentifiers

/// Turns a document on disk into clean, readable script text.
enum FileLoader {
    static let contentTypes: [UTType] = {
        var types: [UTType] = [.text, .plainText, .utf8PlainText, .pdf, .rtf, .rtfd, .html, .webArchive]
        for ext in ["md", "markdown", "docx", "doc", "odt", "txt", "fountain"] {
            if let t = UTType(filenameExtension: ext) { types.append(t) }
        }
        return types
    }()

    private static let richTypes: [String: NSAttributedString.DocumentType] = [
        "docx": .officeOpenXML, "doc": .docFormat, "rtf": .rtf, "rtfd": .rtfd,
        "odt": .openDocument, "html": .html, "htm": .html, "webarchive": .webArchive,
    ]

    static func load(_ url: URL) throws -> String {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        let ext = url.pathExtension.lowercased()
        let text: String
        switch ext {
        case "pdf":
            text = try loadPDF(url)
        case "pages", "key", "numbers":
            throw ListenerError(message: "Apple iWork files can't be read directly. In Pages choose File › Export To › Word or PDF, then open that.")
        case _ where richTypes[ext] != nil:
            let a = try NSAttributedString(url: url, options: [.documentType: richTypes[ext]!], documentAttributes: nil)
            text = a.string
        case "md", "markdown", "mdown", "mkd":
            text = stripMarkdown(try loadPlain(url))
        default:
            text = try loadPlain(url)
        }

        let cleaned = tidy(text)
        guard !cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ListenerError(message: ext == "pdf"
                ? "This PDF has no selectable text (it may be a scan)."
                : "No readable text found in “\(url.lastPathComponent)”.")
        }
        return cleaned
    }

    private static func loadPlain(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        if let s = String(data: data, encoding: .utf8) { return s }
        var enc = String.Encoding.utf8
        if let s = try? String(contentsOf: url, usedEncoding: &enc) { return s }
        for e in [String.Encoding.utf16, .windowsCP1252, .isoLatin1] {
            if let s = String(data: data, encoding: e) { return s }
        }
        throw ListenerError(message: "“\(url.lastPathComponent)” isn't a text file I can read.")
    }

    private static func loadPDF(_ url: URL) throws -> String {
        guard let doc = PDFDocument(url: url) else {
            throw ListenerError(message: "Couldn't open “\(url.lastPathComponent)”.")
        }
        var t = doc.string ?? ""
        // PDFs hard-wrap every line: rejoin hyphenated words and lines within a paragraph.
        t = t.replacingOccurrences(of: "\r\n?", with: "\n", options: .regularExpression)
        t = t.replacingOccurrences(of: "(\\p{L})-\\n(\\p{Ll})", with: "$1$2", options: .regularExpression)
        t = t.replacingOccurrences(of: "[ \\t]*\\n[ \\t]*\\n\\s*", with: "\u{0}", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\s*\\n\\s*", with: " ", options: .regularExpression)
        return t.replacingOccurrences(of: "\u{0}", with: "\n\n")
    }

    static func stripMarkdown(_ s: String) -> String {
        let rules: [(String, String)] = [
            ("(?s)^---\\n.*?\\n---\\n", ""),                       // front matter
            ("(?m)^[ \\t]*```.*$", ""),                                // code fences
            ("(?m)^[ \\t]*([-*_][ \\t]*){3,}$", ""),                      // horizontal rules
            ("(?m)^[ \\t]{0,3}#{1,6}\\s*", ""),                        // headings
            ("(?m)^[ \\t]{0,3}>[ \\t]?", ""),                             // quotes
            ("(?m)^[ \\t]*[-*+][ \\t]+(\\[[ xX]\\]\\s+)?", ""),           // bullets, checkboxes
            ("(?m)^[ \\t]*\\d+[.)]\\s+", ""),                          // numbered lists
            ("!\\[([^\\]]*)\\]\\([^)]*\\)", "$1"),                  // images
            ("\\[([^\\]]+)\\]\\([^)]*\\)", "$1"),                   // links
            ("(\\*\\*|__)(.+?)\\1", "$2"),                          // bold
            ("(?<![\\w*])[*_](?!\\s)(.+?)(?<!\\s)[*_](?![\\w*])", "$1"), // italics
            ("~~(.+?)~~", "$1"),
            ("`([^`]+)`", "$1"),
            ("<[^>\\n]+>", ""),                                     // inline HTML
        ]
        var t = s
        for (pattern, template) in rules {
            t = t.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return t
    }

    private static func tidy(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "\r\n?", with: "\n", options: .regularExpression)
        t = t.replacingOccurrences(of: "[\u{2028}\u{2029}\u{000B}\u{000C}]", with: "\n", options: .regularExpression)
        t = t.replacingOccurrences(of: "[\u{FFFC}\u{00AD}\u{200B}]", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "[ \\t\u{00A0}]+", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: " *\\n *", with: "\n", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
