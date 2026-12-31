import SwiftUI

struct DatabaseDataGridView: View {
    let columns: [String]
    let columnTypes: [String]
    let primaryKeyColumns: Set<String>
    let rows: [[SQLiteValue]]
    let startingRowNumber: Int
    let sortColumn: String?
    let sortAscending: Bool
    let onSort: ((String) -> Void)?
    let selectedRow: Int?
    let selectedColumn: Int?
    let onSelectCell: (Int, Int) -> Void

    private let rowNumberWidth: CGFloat = 46
    private let rowHeight: CGFloat = 26

    var body: some View {
        if columns.isEmpty {
            DatabaseMessageState(
                systemImage: "checkmark.circle",
                title: DatabaseViewerLocalization.string("Statement Completed"),
                message: DatabaseViewerLocalization.string("The query returned no result columns.")
            )
        } else {
            VStack(spacing: 0) {
                ScrollView([.horizontal, .vertical]) {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        Section {
                            ForEach(0..<rows.count, id: \.self) { rowIndex in
                                rowView(at: rowIndex)
                            }
                            if rows.isEmpty {
                                Text(DatabaseViewerLocalization.string("No rows to display"))
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 18)
                            }
                        } header: {
                            headerView
                        }
                    }
                }
            }
            .background(DatabaseViewerPalette.opaqueGridBackground)
            .clipShape(Rectangle())
        }
    }

    private var widths: [CGFloat] {
        columns.enumerated().map { index, name in
            columnWidth(for: index, name: name)
        }
    }

    private func columnWidth(for index: Int, name: String) -> CGFloat {
        let headerCount = min(40, max(0, name.count))
        var estimated = CGFloat(headerCount) * 7.5 + 38
        let sampleCount = min(80, max(0, rows.count))
        var i = 0
        while i < sampleCount {
            if index < rows[i].count {
                let text = rows[i][index].cellText
                let sampleCountChars = min(36, max(0, text.count))
                let textWidth = CGFloat(sampleCountChars) * 7.2 + 22
                estimated = max(estimated, textWidth)
            }
            i += 1
        }
        return max(110, min(300, estimated))
    }

    private var headerView: some View {
        let columnWidths = widths
        return HStack(spacing: 0) {
            Text("#")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: rowNumberWidth, height: 32, alignment: .center)
                .background(DatabaseViewerPalette.opaqueHeaderBackground)
            ForEach(0..<columns.count, id: \.self) { index in
                headerCell(at: index, width: columnWidths[index])
            }
        }
        .frame(height: 32)
        .background(DatabaseViewerPalette.opaqueHeaderBackground)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    private func headerCell(at index: Int, width: CGFloat) -> some View {
        let name = index < columns.count ? columns[index] : ""
        let typeLabel = index < columnTypes.count ? columnTypes[index] : ""
        let isPrimaryKey = primaryKeyColumns.contains(name)
        let isSorted = sortColumn == name

        let content = VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if isPrimaryKey {
                    Image(systemName: "key.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.orange)
                }
                Text(name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(.primary)
                if isSorted {
                    Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            if !typeLabel.isEmpty {
                Text(typeLabel.uppercased())
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 8)
        .frame(width: width, height: 32, alignment: .leading)
        .background(DatabaseViewerPalette.opaqueHeaderBackground)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(width: 1)
        }

        return Group {
            if let onSort {
                Button {
                    onSort(name)
                } label: {
                    content
                }
                .buttonStyle(.plain)
            } else {
                content
            }
        }
        .help(isSorted
            ? (sortAscending ? DatabaseViewerLocalization.string("Sorted ascending — click to reverse") : DatabaseViewerLocalization.string("Sorted descending — click to clear sort"))
            : DatabaseViewerLocalization.string("Click to sort by this column"))
    }

    private func rowView(at rowIndex: Int) -> some View {
        let columnWidths = widths
        let row = rowIndex < rows.count ? rows[rowIndex] : []
        let isRowSelected = selectedRow == rowIndex
        let baseBackground: Color = isRowSelected
            ? Color.accentColor.opacity(0.12)
            : (rowIndex.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.03))

        return HStack(spacing: 0) {
            Text("\(startingRowNumber + rowIndex)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: rowNumberWidth, height: rowHeight, alignment: .center)
                .background(DatabaseViewerPalette.opaqueHeaderBackground)
            ForEach(0..<columns.count, id: \.self) { columnIndex in
                cellView(
                    row: row,
                    rowIndex: rowIndex,
                    columnIndex: columnIndex,
                    width: columnIndex < columnWidths.count ? columnWidths[columnIndex] : 140,
                    baseBackground: baseBackground
                )
            }
        }
        .frame(height: rowHeight)
        .background(baseBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.primary.opacity(0.05))
                .frame(height: 1)
        }
    }

    private func cellView(
        row: [SQLiteValue],
        rowIndex: Int,
        columnIndex: Int,
        width: CGFloat,
        baseBackground: Color
    ) -> some View {
        let value = columnIndex < row.count ? row[columnIndex] : .null
        let isSelected = selectedRow == rowIndex && selectedColumn == columnIndex
        let rightAligned = isNumericColumn(columnIndex, value: value)

        return HStack(spacing: 0) {
            Text(value.cellText)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(value.isNull ? Color.secondary : Color.primary)
                .italic(value.isNull)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(width: width, height: rowHeight, alignment: rightAligned ? .trailing : .leading)
        .background(isSelected ? Color.accentColor.opacity(0.2) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture {
            onSelectCell(rowIndex, columnIndex)
        }
        .overlay {
            if isSelected {
                Rectangle().stroke(Color.accentColor, lineWidth: 1)
            }
        }
        .contextMenu {
            Button(DatabaseViewerLocalization.string("Copy Cell Value")) {
                DatabaseClipboard.copy(value.copyText)
            }
            Divider()
            Button(DatabaseViewerLocalization.string("Copy Row as CSV")) {
                DatabaseClipboard.copy(DatabaseRowExporter.csvString(columns: columns, row: row))
            }
            Button(DatabaseViewerLocalization.string("Copy Row as TSV")) {
                DatabaseClipboard.copy(DatabaseRowExporter.tsvString(row: row))
            }
            Button(DatabaseViewerLocalization.string("Copy Row as JSON")) {
                DatabaseClipboard.copy(DatabaseRowExporter.jsonString(columns: columns, row: row))
            }
        }
    }

    private func isNumericColumn(_ index: Int, value: SQLiteValue) -> Bool {
        switch value {
        case .integer, .real:
            return true
        default:
            break
        }
        guard index < columnTypes.count else { return false }
        let upper = columnTypes[index].uppercased()
        return upper.contains("INT") || upper.contains("REAL") || upper.contains("FLOAT")
            || upper.contains("DOUBLE") || upper.contains("NUMERIC") || upper.contains("DECIMAL")
    }
}
