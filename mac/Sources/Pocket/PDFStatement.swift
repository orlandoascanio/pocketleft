import PDFKit
import PocketCore

/// Rebuilds a text PDF's transaction table from positioned text. The PDF's reading order
/// can put entire columns before one another and does not preserve empty debit or credit cells.
enum PDFStatement {
    private struct TextRun {
        var text: String
        var bounds: CGRect
    }

    private struct Header {
        let cells: [TextRun]
        let columns: StatementColumns

        init?(_ cells: [TextRun]) {
            guard var columns = StatementImport.columns(inHeader: cells.map(\.text)) else { return nil }
            // "Debit Amount" and "Credit Amount" describe a direction, even when they match "Amount".
            if columns.amount == columns.debit || columns.amount == columns.credit { columns.amount = nil }
            self.cells = cells
            self.columns = columns
        }

        func transaction(_ line: [TextRun]) -> [String]? {
            var fields = Array(repeating: [String](), count: cells.count)
            for run in line {
                func distance(to cell: TextRun) -> CGFloat {
                    min(abs(run.bounds.minX - cell.bounds.minX), abs(run.bounds.maxX - cell.bounds.maxX))
                }
                guard let index = cells.indices.min(by: { distance(to: cells[$0]) < distance(to: cells[$1]) }) else { continue }
                fields[index].append(run.text)
            }

            let date = fields[columns.date].joined(separator: " ")
            guard PDFStatement.matches(PDFStatement.dateRegex, date) else { return nil }
            let description = columns.description.map { fields[$0].joined(separator: " ") } ?? ""
            guard !PDFStatement.matches(PDFStatement.balanceRegex, description)
            else { return nil }

            func amount(_ index: Int?) -> String {
                guard let index else { return "" }
                let value = fields[index].joined(separator: " ")
                return PDFStatement.matches(PDFStatement.amountRegex, value) ? value : ""
            }
            return [date, description, amount(columns.amount), amount(columns.debit), amount(columns.credit)]
        }
    }

    private static let dateRegex = try! NSRegularExpression(pattern: #"^(?:\d{4}[-/.]\d{1,2}[-/.]\d{1,2}|\d{1,2}[-/.]\d{1,2}[-/.](?:\d{2}|\d{4})|\d{1,2}[ -][A-Za-z]{3,9}[ -](?:\d{2}|\d{4})|[A-Za-z]{3,9} \d{1,2},? \d{4})$"#)
    private static let balanceRegex = try! NSRegularExpression(pattern: #"^(?:(?:beginning|ending|opening|closing|previous|new|running|starting) balance|balance (?:brought|carried) forward|saldo (?:anterior|inicial|final))\b"#, options: .caseInsensitive)
    private static let amountRegex = try! NSRegularExpression(pattern: #"^\(?[+\-−]?\s*(?:[A-Z]{3}\s*)?\p{Sc}?\s*[+\-−]?(?:\d{1,3}(?:\s\d{3})+(?:[.,]\d{1,2})?|\d[\d.,]*)\s*\p{Sc}?\s*(?:[A-Z]{3}|CR|DR)?\s*-?\)?$"#, options: .caseInsensitive)

    private static func matches(_ regex: NSRegularExpression, _ value: String) -> Bool {
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return regex.firstMatch(in: value, options: [], range: range) != nil
    }

    static func rows(from data: Data) throws -> [[String]] {
        guard let document = PDFDocument(data: data) else {
            throw ReadError("Pocket couldn’t open this PDF. Download a fresh copy or export a CSV from your bank.")
        }
        guard !document.isLocked else {
            throw ReadError("This PDF is password protected. Open it in Preview and save an unlocked copy, or export a CSV from your bank.")
        }

        var hasText = false
        var labels = ["Date", "Description", "", "", ""]
        var rows: [[String]] = []
        var activeHeader: Header?
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let lines = autoreleasepool { textLines(on: page) }
            hasText = hasText || !lines.isEmpty
            let headers = lines.map(Header.init)
            // A page with its own header may start with an account summary.
            if headers.contains(where: { $0 != nil }) { activeHeader = nil }
            for (line, header) in zip(lines, headers) {
                if let header {
                    activeHeader = header
                    if header.columns.amount != nil { labels[2] = "Amount" }
                    if header.columns.debit != nil { labels[3] = "Debit" }
                    if header.columns.credit != nil { labels[4] = "Credit" }
                } else if let row = activeHeader?.transaction(line) {
                    rows.append(row)
                    guard rows.count <= StatementImport.maxRows else {
                        throw ReadError("This file has more than \(StatementImport.maxRows) rows. Export a shorter date range.")
                    }
                }
            }
        }
        guard hasText else {
            throw ReadError("This PDF has no selectable text. Export a text PDF or CSV from your bank.")
        }
        guard !rows.isEmpty else {
            throw ReadError("Pocket couldn’t find a transaction table with full dates and amount columns. Try exporting a CSV from your bank.")
        }
        return [labels] + rows
    }

    private static func textLines(on page: PDFPage) -> [[TextRun]] {
        guard let text = page.string else { return [] }
        var tokens: [TextRun] = []
        for token in text.split(whereSeparator: \.isWhitespace) {
            let range = NSRange(token.startIndex..<token.endIndex, in: text)
            guard let selection = page.selection(for: range) else { continue }
            // PDFKit can join adjacent columns in its text. Split again by its positioned
            // line selections before regrouping fragments into rows by their vertical positions.
            for fragment in selection.selectionsByLine() {
                guard let value = fragment.string?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty
                else { continue }
                let bounds = fragment.bounds(for: page)
                if !bounds.isEmpty { tokens.append(TextRun(text: value, bounds: bounds)) }
            }
        }

        // Use the first token's position as the anchor so nearby lines cannot gradually merge.
        tokens.sort { $0.bounds.midY > $1.bounds.midY }
        var lines: [[TextRun]] = []
        var start = tokens.startIndex
        while start < tokens.endIndex {
            let anchor = tokens[start].bounds
            let end = tokens[start...].firstIndex { anchor.midY - $0.bounds.midY > 3 } ?? tokens.endIndex
            lines.append(textRuns(in: tokens[start..<end]))
            start = end
        }
        return lines
    }

    private static func textRuns(in tokens: ArraySlice<TextRun>) -> [TextRun] {
        let ordered = tokens.sorted { $0.bounds.minX < $1.bounds.minX }
        guard var current = ordered.first else { return [] }
        var runs: [TextRun] = []
        for token in ordered.dropFirst() {
            let gap = token.bounds.minX - current.bounds.maxX
            if gap > max(6, token.bounds.height * 0.65) {
                runs.append(current)
                current = token
            } else {
                current.text += " " + token.text
                current.bounds = current.bounds.union(token.bounds)
            }
        }
        runs.append(current)
        return runs
    }

    private struct ReadError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
