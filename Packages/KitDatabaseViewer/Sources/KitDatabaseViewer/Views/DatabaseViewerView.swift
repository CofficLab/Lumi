import SwiftUI

/// Database GUI surface for a local SQLite file: table/view sidebar, paged data grid,
/// schema inspector, and read-only SQL console.
public struct DatabaseViewerView: View {
    public let fileURL: URL

    @StateObject private var viewModel: DatabaseViewerViewModel

    public init(fileURL: URL, viewModel: DatabaseViewerViewModel? = nil) {
        self.fileURL = fileURL
        _viewModel = StateObject(wrappedValue: viewModel ?? DatabaseViewerViewModel())
    }

    public var body: some View {
        Group {
            if let tablesError = viewModel.tablesError, viewModel.tables.isEmpty {
                DatabaseMessageState(
                    systemImage: "externaldrive.badge.exclamationmark",
                    title: DatabaseViewerLocalization.string("Cannot Open Database"),
                    message: tablesError,
                    buttonTitle: DatabaseViewerLocalization.string("Retry"),
                    buttonAction: { viewModel.open(fileURL: fileURL) }
                )
            } else {
                splitLayout
            }
        }
        .background(DatabaseViewerPalette.opaqueGridBackground)
        .task(id: fileURL) {
            viewModel.openIfNeeded(fileURL: fileURL)
            await viewModel.runWatchLoop()
        }
        .onDisappear {
            viewModel.close()
        }
    }

    private var splitLayout: some View {
        #if os(macOS)
        HSplitView {
            sidebar
                .frame(minWidth: 170, idealWidth: 210, maxWidth: 320)
            detailPane
                .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
        }
        #else
        HStack(spacing: 0) {
            sidebar
                .frame(width: 200)
            Divider()
            detailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        #endif
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField(DatabaseViewerLocalization.string("Filter tables"), text: Binding(
                    get: { viewModel.sidebarFilterText },
                    set: { viewModel.setSidebarFilter($0) }
                ))
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                if !viewModel.sidebarFilterText.isEmpty {
                    Button {
                        viewModel.setSidebarFilter("")
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
            .padding(8)

            ZStack {
                List(selection: Binding(
                    get: { viewModel.selectedTableName },
                    set: { newValue in
                        if let newValue { viewModel.selectTable(newValue) }
                    }
                )) {
                    let tableItems = viewModel.visibleTables.filter { $0.type == .table }
                    let viewItems = viewModel.visibleTables.filter { $0.type == .view }

                    if !tableItems.isEmpty {
                        Section(header: sidebarSectionHeader(
                            title: DatabaseViewerLocalization.string("Tables"),
                            count: tableItems.count
                        )) {
                            ForEach(tableItems) { table in
                                sidebarRow(for: table)
                            }
                        }
                    }

                    if !viewItems.isEmpty {
                        Section(header: sidebarSectionHeader(
                            title: DatabaseViewerLocalization.string("Views"),
                            count: viewItems.count
                        )) {
                            ForEach(viewItems) { table in
                                sidebarRow(for: table)
                            }
                        }
                    }
                }

                if viewModel.isLoadingTables && viewModel.tables.isEmpty {
                    ProgressView()
                        .controlSize(.small)
                } else if viewModel.visibleTables.isEmpty {
                    Text(viewModel.tables.isEmpty
                        ? DatabaseViewerLocalization.string("No tables in this database")
                        : DatabaseViewerLocalization.string("No matching tables"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(12)
                }
            }

            Divider()

            Toggle(DatabaseViewerLocalization.string("Show system tables"), isOn: Binding(
                get: { viewModel.showSystemTables },
                set: { viewModel.setShowSystemTables($0) }
            ))
            .font(.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(DatabaseViewerPalette.opaqueHeaderBackground)
    }

    private func sidebarSectionHeader(title: String, count: Int) -> some View {
        HStack {
            Text(title)
                .font(.caption2)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
            Spacer()
            Text("\(count)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private func sidebarRow(for table: SQLiteTableInfo) -> some View {
        HStack(spacing: 7) {
            Image(systemName: sidebarIcon(for: table))
                .font(.system(size: 12))
                .foregroundStyle(table.type == .view ? Color.accentColor : Color.secondary)
            Text(table.name)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .tag(table.name)
        .padding(.vertical, 1)
    }

    private func sidebarIcon(for table: SQLiteTableInfo) -> String {
        if table.isVirtual { return "square.stack.3d.up" }
        return table.type == .view ? "eye" : "tablecells"
    }

    // MARK: - Detail pane

    private var detailPane: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            tabBar
            Divider()
            contentForSelectedSection
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "cylinder.split.1x2")
                .font(.system(size: 20))
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(fileURL.lastPathComponent)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(fileURL.deletingLastPathComponent().path)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            DatabaseStatusBadge(DatabaseViewerLocalization.string("Read-only"),
                systemImage: "lock.fill",
                tint: .orange
            )
            Button {
                viewModel.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.borderless)
            .help(DatabaseViewerLocalization.string("Reload database content"))
            .accessibilityLabel(DatabaseViewerLocalization.string("Reload database content"))
        }
        .padding(.horizontal, 12)
        .frame(height: 46)
        .background(DatabaseViewerPalette.opaqueHeaderBackground)
    }

    private var tabBar: some View {
        HStack(spacing: 10) {
            Picker("", selection: $viewModel.selectedSection) {
                Text(DatabaseViewerLocalization.string("Data")).tag(DatabaseViewerViewModel.Section.data)
                Text(DatabaseViewerLocalization.string("Schema")).tag(DatabaseViewerViewModel.Section.schema)
                Text("SQL").tag(DatabaseViewerViewModel.Section.query)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 230)

            if let selectedTableName = viewModel.selectedTableName, viewModel.selectedSection != .query {
                Text(selectedTableName)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 0)

            if viewModel.isLoadingRows || viewModel.isLoadingSchema {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.7)
                    .frame(width: 16, height: 16)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
        .background(DatabaseViewerPalette.opaqueHeaderBackground)
    }

    @ViewBuilder
    private var contentForSelectedSection: some View {
        switch viewModel.selectedSection {
        case .data:
            dataSection
        case .schema:
            if let schema = viewModel.schema {
                DatabaseSchemaView(schema: schema, isLoading: viewModel.isLoadingSchema)
            } else if let schemaError = viewModel.schemaError {
                DatabaseMessageState(
                    systemImage: "exclamationmark.triangle",
                    title: DatabaseViewerLocalization.string("Cannot Load Schema"),
                    message: schemaError,
                    buttonTitle: DatabaseViewerLocalization.string("Retry"),
                    buttonAction: { viewModel.refresh() }
                )
            } else if viewModel.selectedTableName == nil {
                DatabaseMessageState(
                    systemImage: "tablecells",
                    title: DatabaseViewerLocalization.string("Select a Table"),
                    message: DatabaseViewerLocalization.string("Choose a table or view in the sidebar to inspect its structure, or switch to SQL.")
                )
            } else {
                VStack(spacing: 8) {
                    ProgressView()
                    Text(DatabaseViewerLocalization.string("Loading schema…"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .query:
            DatabaseQueryView(viewModel: viewModel)
        }
    }

    private var dataSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    TextField(DatabaseViewerLocalization.string("Filter rows…"), text: Binding(
                        get: { viewModel.filterText },
                        set: { viewModel.setFilterText($0) }
                    ))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    if !viewModel.filterText.isEmpty {
                        Button {
                            viewModel.setFilterText("")
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 26)
                .frame(maxWidth: 280)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))

                Spacer(minLength: 0)

                if let page = viewModel.page {
                    Text(DatabaseViewerLocalization.format("%d columns", page.columns.count))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)

            if let rowsError = viewModel.rowsError {
                DatabaseErrorBanner(message: rowsError)
            }

            if let page = viewModel.page {
                DatabaseDataGridView(
                    columns: page.columns,
                    columnTypes: page.columnTypes,
                    primaryKeyColumns: page.primaryKeyColumns,
                    rows: page.rows,
                    startingRowNumber: max(1, page.firstRowNumber),
                    sortColumn: viewModel.sortColumn,
                    sortAscending: viewModel.sortAscending,
                    onSort: { column in
                        viewModel.toggleSort(for: column)
                    },
                    selectedRow: viewModel.selectedCell?.rowIndexInPage,
                    selectedColumn: viewModel.selectedCell?.columnIndex,
                    onSelectCell: { rowIndex, columnIndex in
                        viewModel.selectCell(rowIndex: rowIndex, columnIndex: columnIndex)
                    }
                )

                if let selectedCell = viewModel.selectedCell {
                    Divider()
                    DatabaseCellInspectorBar(
                        columnName: selectedCell.columnName,
                        value: selectedCell.value
                    )
                }

                Divider()
                paginationBar(page)
            } else if viewModel.selectedTableName == nil {
                DatabaseMessageState(
                    systemImage: "tablecells",
                    title: DatabaseViewerLocalization.string("No Table Selected"),
                    message: DatabaseViewerLocalization.string("Pick a table on the left, or run a SQL query in the SQL tab.")
                )
            } else {
                VStack(spacing: 8) {
                    ProgressView()
                    Text(DatabaseViewerLocalization.string("Loading rows…"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func paginationBar(_ page: SQLitePage) -> some View {
        HStack(spacing: 10) {
            Text(viewModel.rangeDescription(for: page))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 8)

            Menu {
                ForEach(DatabaseViewerViewModel.allowedPageSizes, id: \.self) { size in
                    Button("\(size)") {
                        viewModel.setPageSize(size)
                    }
                }
            } label: {
                Text(DatabaseViewerLocalization.format("%d / page", viewModel.pageSize))
                    .font(.system(size: 11))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            HStack(spacing: 4) {
                Button {
                    viewModel.previousPage()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .disabled(!viewModel.canGoPreviousPage)
                .help(DatabaseViewerLocalization.string("Previous page"))

                Text(DatabaseViewerLocalization.format("Page %d", viewModel.pageIndex + 1))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 48)

                Button {
                    viewModel.nextPage()
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .disabled(!viewModel.canGoNextPage)
                .help(DatabaseViewerLocalization.string("Next page"))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(DatabaseViewerPalette.opaqueHeaderBackground)
    }
}
