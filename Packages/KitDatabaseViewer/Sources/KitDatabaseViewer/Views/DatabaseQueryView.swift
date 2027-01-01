import SwiftUI

struct DatabaseQueryView: View {
    @ObservedObject var viewModel: DatabaseViewerViewModel

    @State private var selectedCoordinate: (row: Int, column: Int)?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                DatabaseStatusBadge(DatabaseViewerLocalization.string("Read-only"),
                    systemImage: "lock.fill",
                    tint: .orange
                )
                Spacer(minLength: 8)

                Menu(DatabaseViewerLocalization.string("Examples")) {
                    Button(DatabaseViewerLocalization.string("List tables and views")) {
                        viewModel.setQueryText("SELECT name, type FROM sqlite_master WHERE type IN ('table', 'view') ORDER BY type, name;")
                        viewModel.runQuery()
                    }
                    Button(DatabaseViewerLocalization.string("Database schema DDL")) {
                        viewModel.setQueryText("SELECT type, name, tbl_name, sql FROM sqlite_master ORDER BY type, name;")
                        viewModel.runQuery()
                    }
                    Button(DatabaseViewerLocalization.string("SQLite version")) {
                        viewModel.setQueryText("SELECT sqlite_version() AS sqlite_version;")
                        viewModel.runQuery()
                    }
                }
                .fixedSize()

                Button {
                    viewModel.runQuery()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 10))
                        Text(DatabaseViewerLocalization.string("Run"))
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(viewModel.queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            TextEditor(text: Binding(
                get: { viewModel.queryText },
                set: { viewModel.setQueryText($0) }
            ))
            .font(.system(size: 13, design: .monospaced))
            .scrollContentBackground(.hidden)
            .padding(6)
            .frame(minHeight: 80, idealHeight: 100, maxHeight: 130)
            .background(DatabaseViewerPalette.opaqueGridBackground, in: RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.primary.opacity(0.14), lineWidth: 1)
            )
            .padding(.horizontal, 10)
            .padding(.bottom, 8)

            if let error = viewModel.queryError, !error.isEmpty {
                DatabaseErrorBanner(message: error)
            }

            if viewModel.isRunningQuery {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(DatabaseViewerLocalization.string("Running query…"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
            }

            if let result = viewModel.queryResult {
                resultInfoBar(result)
                Divider()
                DatabaseDataGridView(
                    columns: result.columns,
                    columnTypes: [],
                    primaryKeyColumns: [],
                    rows: result.rows,
                    startingRowNumber: 1,
                    sortColumn: nil,
                    sortAscending: true,
                    onSort: nil,
                    selectedRow: selectedCoordinate?.row,
                    selectedColumn: selectedCoordinate?.column,
                    onSelectCell: { row, col in
                        selectedCoordinate = (row, col)
                    }
                )
                if let coordinate = selectedCoordinate,
                   coordinate.row >= 0, coordinate.row < result.rows.count,
                   coordinate.column >= 0, coordinate.column < result.rows[coordinate.row].count,
                   coordinate.column < result.columns.count {
                    Divider()
                    DatabaseCellInspectorBar(
                        columnName: result.columns[coordinate.column],
                        value: result.rows[coordinate.row][coordinate.column]
                    )
                }
            } else if viewModel.queryError == nil && !viewModel.isRunningQuery {
                VStack(spacing: 8) {
                    Image(systemName: "terminal")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.secondary)
                    Text(DatabaseViewerLocalization.string("Run a SQL query to inspect results"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text(DatabaseViewerLocalization.string("Press ⌘↵ or click Run. Read-only mode protects your database."))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: viewModel.queryResult) { _, _ in
            selectedCoordinate = nil
        }
    }

    private func resultInfoBar(_ result: SQLiteQueryResult) -> some View {
        HStack(spacing: 10) {
            if result.columns.isEmpty {
                Text(DatabaseViewerLocalization.format("Executed %d statement(s)", result.statementCount))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(DatabaseViewerLocalization.format("%d columns · %d rows", result.columns.count, result.rows.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if result.wasTruncated {
                    Text(DatabaseViewerLocalization.string("Result truncated — add LIMIT to narrow results"))
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Text(String(format: "%.1f ms", result.elapsedMilliseconds))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }
}
