import SwiftUI

struct DatabaseSchemaView: View {
    let schema: SQLiteTableSchema
    let isLoading: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    sectionHeader(
                        title: DatabaseViewerLocalization.string("Columns"),
                        count: schema.columns.count
                    )
                    VStack(spacing: 0) {
                        ForEach(schema.columns) { column in
                            HStack(spacing: 10) {
                                Image(systemName: column.isPrimaryKey ? "key.fill" : "circle.fill")
                                    .font(.system(size: column.isPrimaryKey ? 11 : 5))
                                    .foregroundStyle(column.isPrimaryKey ? Color.orange : Color.secondary.opacity(0.5))
                                    .frame(width: 16)
                                Text(column.name)
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .frame(minWidth: 110, maxWidth: 220, alignment: .leading)
                                    .lineLimit(1)
                                Text(column.declaredType.isEmpty ? DatabaseViewerLocalization.string("ANY") : column.declaredType.uppercased())
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 6) {
                                    if column.isPrimaryKey {
                                        DatabaseStatusBadge("PK", tint: .orange)
                                    }
                                    if column.notNull {
                                        DatabaseStatusBadge("NOT NULL", tint: .blue)
                                    }
                                    if let defaultValue = column.defaultValue {
                                        Text(DatabaseViewerLocalization.format("Default: %@", defaultValue))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .overlay(alignment: .bottom) { Divider().opacity(0.5) }
                        }
                    }
                    .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
                }

                if !schema.foreignKeys.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        sectionHeader(
                            title: DatabaseViewerLocalization.string("Foreign Keys"),
                            count: schema.foreignKeys.count
                        )
                        VStack(spacing: 0) {
                            ForEach(schema.foreignKeys) { fk in
                                HStack(spacing: 8) {
                                    Image(systemName: "arrow.right.arrow.left")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                    Text(fk.fromColumn)
                                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                    Text("\(fk.toTable).\(fk.toColumn ?? "rowid")")
                                        .font(.system(size: 12, design: .monospaced))
                                    if fk.onDelete != "NO ACTION" {
                                        Text(DatabaseViewerLocalization.format("ON DELETE %@", fk.onDelete))
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                    }
                                    if fk.onUpdate != "NO ACTION" {
                                        Text(DatabaseViewerLocalization.format("ON UPDATE %@", fk.onUpdate))
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .overlay(alignment: .bottom) { Divider().opacity(0.5) }
                            }
                        }
                        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
                    }
                }

                if !schema.indexes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        sectionHeader(
                            title: DatabaseViewerLocalization.string("Indexes"),
                            count: schema.indexes.count
                        )
                        VStack(spacing: 0) {
                            ForEach(schema.indexes) { index in
                                HStack(spacing: 8) {
                                    Image(systemName: index.isUnique ? "bolt.fill" : "list.bullet.indent")
                                        .font(.system(size: 11))
                                        .foregroundStyle(index.isUnique ? Color.accentColor : Color.secondary)
                                    Text(index.name)
                                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    Text("(\(index.columns.joined(separator: ", ")))")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    if index.isUnique {
                                        DatabaseStatusBadge("UNIQUE", tint: .accentColor)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .overlay(alignment: .bottom) { Divider().opacity(0.5) }
                            }
                        }
                        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
                    }
                }

                if let ddl = schema.table.sql, !ddl.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            sectionHeader(title: "DDL", count: nil)
                            Spacer()
                            Button {
                                DatabaseClipboard.copy(ddl)
                            } label: {
                                Label(DatabaseViewerLocalization.string("Copy SQL"), systemImage: "doc.on.doc")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                        }
                        Text(ddl)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .padding(14)
        }
        .overlay(alignment: .topTrailing) {
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                    .padding(12)
            }
        }
    }

    private func sectionHeader(title: String, count: Int?) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
            if let count {
                Text("\(count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
